//
//  ClaudeCodeAlerts.swift
//  boringNotch
//
//  Listens for Claude Code hook events on a local port and turns them into
//  "needs you" alerts: a task finished, or Claude is waiting for approval.
//
//  Claude Code's hooks (see CLAUDE_CODE_ALERTS.md) POST their JSON input to
//  http://127.0.0.1:<port>/claude-code. Only loopback connections are accepted.
//

import AppKit
import Combine
import Defaults
import Network

extension Defaults.Keys {
    /// Show Claude Code "done" / "needs approval" alerts in the notch.
    static let claudeCodeAlertsEnabled = Key<Bool>("claudeCodeAlertsEnabled", default: true)
}

struct ClaudeCodeAlert: Identifiable, Equatable {
    enum Kind: Equatable {
        case done
        case needsApproval
        case needsInput
    }

    let id: String  // session_id
    var kind: Kind
    var project: String
    var message: String?
    /// Bundle ID of the app Claude Code runs in (Claude, Terminal, iTerm…).
    var sourceBundleID: String?
    var date: Date

    var title: String {
        switch kind {
        case .done: return "Done"
        case .needsApproval: return "Needs approval"
        case .needsInput: return "Needs your input"
        }
    }

    /// Short word for the closed notch.
    var shortTitle: String {
        switch kind {
        case .done: return "Done"
        case .needsApproval, .needsInput: return "Waiting"
        }
    }

    var symbol: String {
        switch kind {
        case .done: return "checkmark.circle.fill"
        case .needsApproval: return "hand.raised.fill"
        case .needsInput: return "questionmark.bubble.fill"
        }
    }

    var needsAttention: Bool { kind != .done }
}

@MainActor
final class ClaudeCodeAlertCenter: ObservableObject {
    static let shared = ClaudeCodeAlertCenter()
    static let port: UInt16 = 47823

    /// Alerts by session, newest first.
    @Published private(set) var alerts: [ClaudeCodeAlert] = []
    /// The alert the closed notch is showing right now, if any.
    @Published private(set) var current: ClaudeCodeAlert?

    private var listener: NWListener?
    private var activationObserver: NSObjectProtocol?
    private var hideTask: Task<Void, Never>?

    /// How long a "Done" alert stays in the closed notch when you are already
    /// looking at the app it came from.
    private let glanceSeconds: Double = 4
    /// "Done" alerts are dropped after this long even if never seen.
    private let doneExpiry: TimeInterval = 15 * 60

    private init() {}

    // MARK: - Lifecycle

    func start() {
        guard listener == nil else { return }
        startListener()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor in self?.appActivated(bundleID) }
        }
    }

    private func startListener() {
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { connection in
                HookConnection(connection: connection).start()
            }
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state {
                    NSLog("ClaudeCodeAlerts: listener failed: \(error)")
                }
            }
            listener.start(queue: .global(qos: .utility))
            self.listener = listener
        } catch {
            NSLog("ClaudeCodeAlerts: could not listen on \(Self.port): \(error)")
        }
    }

    // MARK: - Events

    /// Handles one hook payload (Claude Code's hook JSON input).
    func handle(payload: [String: Any], sourceBundleID: String?) {
        guard Defaults[.claudeCodeAlertsEnabled] else { return }
        guard let event = payload["hook_event_name"] as? String else { return }
        let session = (payload["session_id"] as? String) ?? "unknown"
        let cwd = payload["cwd"] as? String
        let project = cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Claude Code"
        let source = sourceBundleID?.isEmpty == false ? sourceBundleID : nil

        switch event {
        case "Stop":
            // stop_hook_active means a Stop hook already made Claude continue.
            if payload["stop_hook_active"] as? Bool == true { return }
            upsert(ClaudeCodeAlert(id: session, kind: .done, project: project, message: nil,
                                   sourceBundleID: source, date: Date()))
        case "Notification":
            let type = payload["notification_type"] as? String
            let message = payload["message"] as? String
            switch type {
            case "idle_prompt":
                // "Claude is waiting for your input" after a finished turn: the
                // Done alert already covers it, so only add one if none exists.
                if !alerts.contains(where: { $0.id == session }) {
                    upsert(ClaudeCodeAlert(id: session, kind: .done, project: project, message: nil,
                                           sourceBundleID: source, date: Date()))
                }
            case "auth_success":
                return
            case "elicitation_dialog":
                upsert(ClaudeCodeAlert(id: session, kind: .needsInput, project: project, message: message,
                                       sourceBundleID: source, date: Date()))
            default:  // permission_prompt, or older versions without a type
                upsert(ClaudeCodeAlert(id: session, kind: .needsApproval, project: project, message: message,
                                       sourceBundleID: source, date: Date()))
            }
        case "UserPromptSubmit", "PostToolUse", "SessionEnd":
            // You answered, or Claude is working again: the alert is stale.
            dismiss(session: session)
        default:
            return
        }
    }

    private func upsert(_ alert: ClaudeCodeAlert) {
        alerts.removeAll { $0.id == alert.id || isExpired($0) }
        alerts.insert(alert, at: 0)
        show(alert)
    }

    private func show(_ alert: ClaudeCodeAlert) {
        hideTask?.cancel()
        current = alert
        // If you are already looking at the app it came from, just flash it.
        if let source = alert.sourceBundleID,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == source {
            scheduleGlanceHide(for: alert)
        }
    }

    private func scheduleGlanceHide(for alert: ClaudeCodeAlert) {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.glanceSeconds))
            guard !Task.isCancelled, self.current?.id == alert.id else { return }
            if alert.kind == .done {
                self.dismiss(session: alert.id)
            } else {
                // Still waiting on you, but you are in the right app: just hide
                // it from the closed notch. It stays in the expanded list.
                self.current = nil
            }
        }
    }

    /// Switching to the app an alert came from counts as seeing it.
    private func appActivated(_ bundleID: String?) {
        guard let bundleID, bundleID != Bundle.main.bundleIdentifier else { return }
        if let current, current.sourceBundleID == bundleID {
            scheduleGlanceHide(for: current)
        }
        alerts.removeAll { isExpired($0) }
    }

    func dismiss(session: String) {
        alerts.removeAll { $0.id == session }
        if current?.id == session {
            hideTask?.cancel()
            current = alerts.first(where: { $0.needsAttention })
        }
    }

    func dismissAll() {
        hideTask?.cancel()
        alerts.removeAll()
        current = nil
    }

    /// Brings the app the session runs in to the front.
    func open(_ alert: ClaudeCodeAlert) {
        let bundleID = alert.sourceBundleID ?? ClaudeAppWatcher.claudeBundleIDs.first!
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
        if alert.kind == .done {
            dismiss(session: alert.id)
        } else if current?.id == alert.id {
            current = nil
        }
    }

    func icon(for alert: ClaudeCodeAlert) -> NSImage {
        if let id = alert.sourceBundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return ClaudeAppWatcher.shared.claudeIcon
    }

    private func isExpired(_ alert: ClaudeCodeAlert) -> Bool {
        alert.kind == .done && Date().timeIntervalSince(alert.date) > doneExpiry
    }
}

// MARK: - Minimal HTTP handling

/// Reads one HTTP request, replies 204 and hands the JSON body to the center.
private final class HookConnection {
    private let connection: NWConnection
    private var buffer = Data()
    private static let maxSize = 1 << 20

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        // Loopback only: the listener is bound to 127.0.0.1, but double-check.
        if case .hostPort(let host, _) = connection.endpoint {
            let text = "\(host)"
            guard text.hasPrefix("127.") || text == "::1" || text.hasPrefix("::ffff:127.") else {
                connection.cancel()
                return
            }
        }
        connection.start(queue: .global(qos: .utility))
        receive()
    }

    private func receive() {
        // The closure keeps this object alive until the request is done.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
            if let data { self.buffer.append(data) }
            if self.tryFinish() { return }
            if isComplete || error != nil || self.buffer.count > Self.maxSize {
                self.connection.cancel()
                return
            }
            self.receive()
        }
    }

    /// Returns true once a whole request was read and answered.
    private func tryFinish() -> Bool {
        guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let headerText = String(decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self)
        var headers: [String: String] = [:]
        for line in headerText.split(separator: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerEnd.upperBound
        guard buffer.count - bodyStart >= length else { return false }
        let body = buffer[bodyStart..<(bodyStart + length)]

        let response = "HTTP/1.1 204 No Content\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })

        // The custom header keeps web pages from posting here: a browser
        // can't send it cross-origin without a CORS preflight we never answer.
        if headers["x-claude-code-hook"] != nil,
           let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            let source = headers["x-source-app"]
            Task { @MainActor in
                ClaudeCodeAlertCenter.shared.handle(payload: payload, sourceBundleID: source)
            }
        }
        return true
    }
}

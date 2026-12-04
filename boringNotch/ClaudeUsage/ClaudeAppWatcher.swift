//
//  ClaudeAppWatcher.swift
//  boringNotch
//
//  Watches for the Claude desktop app becoming frontmost and asks the notch
//  to pop open on the Claude usage tab.
//

import AppKit
import Combine
import Defaults

@MainActor
final class ClaudeAppWatcher: ObservableObject {
    static let shared = ClaudeAppWatcher()

    /// Bundle IDs of the Claude desktop app.
    static let claudeBundleIDs: Set<String> = ["com.anthropic.claudefordesktop"]

    /// Called when Claude becomes active. The app delegate opens the notch.
    var onClaudeActivated: (() -> Void)?
    /// Called when another app becomes active after Claude.
    var onClaudeDeactivated: (() -> Void)?

    private var observer: NSObjectProtocol?
    /// True while the Claude desktop app is the frontmost app.
    @Published private(set) var claudeIsFrontmost = false

    private init() {}

    /// The Claude app's own icon, for the closed-notch live activity.
    lazy var claudeIcon: NSImage = {
        for id in Self.claudeBundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        return NSImage(systemSymbolName: "sparkle", accessibilityDescription: "Claude") ?? NSImage()
    }()

    func start() {
        guard observer == nil else { return }
        // Claude may already be in front when Boring Notch launches.
        if let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           Self.claudeBundleIDs.contains(id) {
            claudeIsFrontmost = true
            ClaudeUsageManager.shared.refreshIfStale()
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor in
                self?.handleActivation(bundleID: bundleID)
            }
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
    }

    private func handleActivation(bundleID: String?) {
        let isClaude = bundleID.map { Self.claudeBundleIDs.contains($0) } ?? false
        if isClaude {
            guard !claudeIsFrontmost else { return }
            claudeIsFrontmost = true
            ClaudeUsageManager.shared.refreshIfStale()
            if Defaults[.claudeUsageAutoOpen] {
                onClaudeActivated?()
            }
        } else if claudeIsFrontmost {
            // Ignore Boring Notch itself taking focus (e.g. clicking the notch).
            if bundleID == Bundle.main.bundleIdentifier { return }
            claudeIsFrontmost = false
            onClaudeDeactivated?()
        }
    }
}

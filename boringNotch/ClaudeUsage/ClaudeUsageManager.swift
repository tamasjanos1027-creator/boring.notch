//
//  ClaudeUsageManager.swift
//  boringNotch
//
//  Fetches Claude plan usage from claude.ai using the user's own session.
//  Read-only: it only issues GET requests.
//

import Combine
import Defaults
import Foundation

@MainActor
final class ClaudeUsageManager: ObservableObject {
    static let shared = ClaudeUsageManager()

    @Published private(set) var usage: ClaudeUsageResponse?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isSignedIn: Bool = ClaudeKeychain.load() != nil

    private let base = URL(string: "https://claude.ai")!
    private var refreshTimer: Timer?
    private var refreshTask: Task<Void, Never>?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    private init() {
        scheduleTimer()
        if isSignedIn { refresh() }
    }

    // MARK: Session

    /// Accepts either the bare cookie value (sk-ant-sid01-...) or a full
    /// "sessionKey=..." / Cookie header pasted from the browser.
    func setSessionKey(_ raw: String) {
        let key = Self.extractSessionKey(from: raw)
        guard !key.isEmpty else { return }
        ClaudeKeychain.save(key)
        Defaults[.claudeUsageOrgUUID] = nil
        isSignedIn = true
        errorMessage = nil
        refresh()
    }

    func setSession(sessionKey: String, lastActiveOrg: String?) {
        ClaudeKeychain.save(sessionKey)
        Defaults[.claudeUsageOrgUUID] = lastActiveOrg.flatMap(Self.extractUUID)
        isSignedIn = true
        errorMessage = nil
        refresh()
    }

    func signOut() {
        ClaudeKeychain.delete()
        Defaults[.claudeUsageOrgUUID] = nil
        usage = nil
        lastUpdated = nil
        errorMessage = nil
        isSignedIn = false
    }

    static func extractSessionKey(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for part in trimmed.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            if pair.hasPrefix("sessionKey=") {
                return String(pair.dropFirst("sessionKey=".count))
            }
        }
        return trimmed
    }

    static func extractUUID(from raw: String) -> String? {
        let decoded = raw.removingPercentEncoding ?? raw
        let pattern = "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
        guard let range = decoded.range(of: pattern, options: .regularExpression) else { return nil }
        return String(decoded[range]).lowercased()
    }

    // MARK: Refresh

    func scheduleTimer() {
        refreshTimer?.invalidate()
        let minutes = max(1, Defaults[.claudeUsageRefreshMinutes])
        refreshTimer = Timer.scheduledTimer(withTimeInterval: minutes * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Refreshes unless data is fresher than `minAge` seconds.
    func refreshIfStale(minAge: TimeInterval = 30) {
        if let lastUpdated, Date().timeIntervalSince(lastUpdated) < minAge { return }
        refresh()
    }

    func refresh() {
        guard let key = ClaudeKeychain.load() else {
            isSignedIn = false
            return
        }
        refreshTask?.cancel()
        isLoading = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.fetchUsage(sessionKey: key)
                guard !Task.isCancelled else { return }
                self.usage = result
                self.lastUpdated = Date()
                self.errorMessage = nil
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isLoading = false
        }
    }

    private func fetchUsage(sessionKey: String) async throws -> ClaudeUsageResponse {
        let org: String
        if let cached = Defaults[.claudeUsageOrgUUID] {
            org = cached
        } else {
            org = try await fetchOrganization(sessionKey: sessionKey)
            Defaults[.claudeUsageOrgUUID] = org
        }

        do {
            let data = try await get("/api/organizations/\(org)/usage", sessionKey: sessionKey)
            return try JSONDecoder().decode(ClaudeUsageResponse.self, from: data)
        } catch ClaudeUsageError.http(let code) where code == 404 || code == 403 {
            // Cached org may be stale (e.g. switched accounts). Look it up again once.
            Defaults[.claudeUsageOrgUUID] = nil
            let fresh = try await fetchOrganization(sessionKey: sessionKey)
            Defaults[.claudeUsageOrgUUID] = fresh
            let data = try await get("/api/organizations/\(fresh)/usage", sessionKey: sessionKey)
            return try JSONDecoder().decode(ClaudeUsageResponse.self, from: data)
        }
    }

    private func fetchOrganization(sessionKey: String) async throws -> String {
        let data = try await get("/api/organizations", sessionKey: sessionKey)
        guard let orgs = try? JSONDecoder().decode([ClaudeOrganization].self, from: data) else {
            throw ClaudeUsageError.unexpectedResponse
        }
        // Prefer the org that has the consumer chat capability (Pro / Max plan).
        if let chat = orgs.first(where: { ($0.capabilities ?? []).contains("chat") }) {
            return chat.uuid
        }
        guard let first = orgs.first else { throw ClaudeUsageError.noOrganization }
        return first.uuid
    }

    private func get(_ path: String, sessionKey: String) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "GET"
        request.setValue("sessionKey=\(sessionKey)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://claude.ai/settings/usage", forHTTPHeaderField: "Referer")
        request.setValue("https://claude.ai", forHTTPHeaderField: "Origin")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeUsageError.unexpectedResponse }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            throw ClaudeUsageError.sessionExpired
        default:
            throw ClaudeUsageError.http(http.statusCode)
        }
    }
}

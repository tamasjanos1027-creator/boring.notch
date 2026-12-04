//
//  ClaudeUsageModels.swift
//  boringNotch
//
//  Claude plan usage (claude.ai > Settings > Usage) shown in the notch.
//
//  NOTE: claude.ai has no public API for plan usage. These models mirror the
//  private JSON the claude.ai Usage settings page loads from
//  GET https://claude.ai/api/organizations/{org_uuid}/usage
//  It is undocumented and may change without notice.
//

import Defaults
import Foundation

/// One usage window, e.g. the 5-hour session limit or the weekly limit.
struct ClaudeUsageWindow: Codable, Equatable {
    /// Percent of the limit used, 0...100.
    let utilization: Double
    /// When this window resets. Nil when nothing has been used yet.
    let resetsAt: Date?

    enum CodingKeys: String, CodingKey {
        case utilization
        case resetsAt = "resets_at"
    }

    init(utilization: Double, resetsAt: Date?) {
        self.utilization = utilization
        self.resetsAt = resetsAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        utilization = (try? c.decode(Double.self, forKey: .utilization)) ?? 0
        if let raw = try? c.decodeIfPresent(String.self, forKey: .resetsAt) {
            resetsAt = ClaudeUsageWindow.parseDate(raw)
        } else {
            resetsAt = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(utilization, forKey: .utilization)
        if let resetsAt {
            try c.encode(ISO8601DateFormatter().string(from: resetsAt), forKey: .resetsAt)
        }
    }

    static func parseDate(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    /// 0...1 for progress bars.
    var fraction: Double { min(max(utilization / 100, 0), 1) }
}

/// Response of /api/organizations/{org}/usage. Unknown keys are ignored and
/// every window is optional so a field rename degrades gracefully.
struct ClaudeUsageResponse: Decodable, Equatable {
    let fiveHour: ClaudeUsageWindow?
    let sevenDay: ClaudeUsageWindow?
    let sevenDayOpus: ClaudeUsageWindow?
    let sevenDaySonnet: ClaudeUsageWindow?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case sevenDayOpus = "seven_day_opus"
        case sevenDaySonnet = "seven_day_sonnet"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try? c.decodeIfPresent(ClaudeUsageWindow.self, forKey: .fiveHour)
        sevenDay = try? c.decodeIfPresent(ClaudeUsageWindow.self, forKey: .sevenDay)
        sevenDayOpus = try? c.decodeIfPresent(ClaudeUsageWindow.self, forKey: .sevenDayOpus)
        sevenDaySonnet = try? c.decodeIfPresent(ClaudeUsageWindow.self, forKey: .sevenDaySonnet)
    }
}

/// Entry of GET /api/organizations.
struct ClaudeOrganization: Decodable {
    let uuid: String
    let name: String?
    let capabilities: [String]?
}

enum ClaudeUsageError: LocalizedError {
    case notSignedIn
    case sessionExpired
    case noOrganization
    case http(Int)
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in to Claude"
        case .sessionExpired: return "Claude session expired, sign in again"
        case .noOrganization: return "No Claude organization found"
        case .http(let code): return "claude.ai returned HTTP \(code)"
        case .unexpectedResponse: return "Unexpected response from claude.ai"
        }
    }
}

extension Defaults.Keys {
    /// Show Claude usage whenever the Claude desktop app is in front.
    static let claudeUsageAutoOpen = Key<Bool>("claudeUsageAutoOpen", default: true)
    /// true: drop the whole notch open for a few seconds. false (default): show the
    /// compact live activity (Claude icon left, 5-hour % right) in the closed notch.
    static let claudeUsageExpandOnFocus = Key<Bool>("claudeUsageExpandOnFocus", default: false)
    /// Seconds the notch stays open after Claude is activated (if not hovered).
    static let claudeUsageAutoOpenDuration = Key<Double>("claudeUsageAutoOpenDuration", default: 5)
    /// Minutes between background refreshes.
    static let claudeUsageRefreshMinutes = Key<Double>("claudeUsageRefreshMinutes", default: 5)
    /// Cached organization UUID (not secret).
    static let claudeUsageOrgUUID = Key<String?>("claudeUsageOrgUUID", default: nil)
}

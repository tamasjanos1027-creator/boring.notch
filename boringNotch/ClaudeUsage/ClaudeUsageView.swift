//
//  ClaudeUsageView.swift
//  boringNotch
//
//  The "Claude" tab inside the open notch.
//

import SwiftUI

struct ClaudeUsageView: View {
    @ObservedObject private var manager = ClaudeUsageManager.shared
    @ObservedObject private var codeAlerts = ClaudeCodeAlertCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !codeAlerts.alerts.isEmpty {
                ClaudeCodeAlertList()
            }
            if !manager.isSignedIn {
                signedOut
            } else if let usage = manager.usage {
                rows(for: usage)
            } else if let error = manager.errorMessage {
                message(error, systemImage: "exclamationmark.triangle.fill")
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading usage…").foregroundStyle(.gray)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { manager.refreshIfStale() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkle")
                .foregroundStyle(Color.claudeOrange)
            Text("Claude usage")
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            if let error = manager.errorMessage, manager.usage != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(error)
            }
            if manager.isLoading {
                ProgressView().controlSize(.mini)
            } else if let updated = manager.lastUpdated {
                Text("Updated \(updated, style: .relative) ago")
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }
            Button {
                manager.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.gray)
        }
    }

    @ViewBuilder
    private func rows(for usage: ClaudeUsageResponse) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let w = usage.fiveHour {
                UsageRow(title: "Current session", window: w)
            }
            if let w = usage.sevenDay {
                UsageRow(title: "Weekly · all models", window: w)
            }
            if let w = usage.sevenDayOpus, w.utilization > 0 {
                UsageRow(title: "Weekly · Opus", window: w)
            } else if let w = usage.sevenDaySonnet, w.utilization > 0 {
                UsageRow(title: "Weekly · Sonnet", window: w)
            }
            if usage.fiveHour == nil && usage.sevenDay == nil {
                message("No usage limits reported for this plan", systemImage: "info.circle")
            }
        }
    }

    private var signedOut: some View {
        VStack(spacing: 8) {
            Text("Sign in to Claude to see your usage here.")
                .foregroundStyle(.gray)
            Button("Sign in…") {
                ClaudeSignInWindowController.shared.show()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Label(text, systemImage: systemImage)
                .foregroundStyle(.gray)
            if !manager.isSignedIn || manager.errorMessage == ClaudeUsageError.sessionExpired.errorDescription {
                Button("Sign in again…") { ClaudeSignInWindowController.shared.show() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Claude Code sessions that finished or are waiting on you.
private struct ClaudeCodeAlertList: View {
    @ObservedObject private var center = ClaudeCodeAlertCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(center.alerts.prefix(2)) { alert in
                HStack(spacing: 8) {
                    Image(nsImage: center.icon(for: alert))
                        .resizable()
                        .frame(width: 18, height: 18)
                    Image(systemName: alert.symbol)
                        .foregroundStyle(ClaudeCodeAlertActivity.color(for: alert))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(alert.project) · \(alert.title)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let message = alert.message {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.gray)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(alert.date, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.gray)
                    Button(alert.kind == .done ? "Open" : "Go") {
                        center.open(alert)
                    }
                    .controlSize(.small)
                    Button {
                        center.dismiss(session: alert.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.gray)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            }
            if center.alerts.count > 2 {
                Text("+\(center.alerts.count - 2) more sessions")
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }
        }
    }
}

private struct UsageRow: View {
    let title: String
    let window: ClaudeUsageWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                Spacer()
                Text("\(Int(window.utilization.rounded()))%")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(color)
                if let reset = window.resetsAt {
                    Text("resets \(Self.resetText(reset))")
                        .font(.caption)
                        .foregroundStyle(.gray)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: max(6, geo.size.width * window.fraction))
                }
            }
            .frame(height: 6)
            .animation(.smooth, value: window.fraction)
        }
    }

    private var color: Color {
        switch window.utilization {
        case ..<60: return .claudeOrange
        case ..<85: return .yellow
        default: return .red
        }
    }

    /// "in 2h 14m" when soon, otherwise "Tue 9:00 AM".
    static func resetText(_ date: Date) -> String {
        let seconds = date.timeIntervalSinceNow
        if seconds <= 0 { return "now" }
        if seconds < 24 * 3600 {
            let h = Int(seconds) / 3600
            let m = (Int(seconds) % 3600) / 60
            return h > 0 ? "in \(h)h \(m)m" : "in \(m)m"
        }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE j:mm")
        return f.string(from: date)
    }
}

extension Color {
    static let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)
}

#Preview {
    ClaudeUsageView()
        .frame(width: 600, height: 150)
        .background(.black)
}

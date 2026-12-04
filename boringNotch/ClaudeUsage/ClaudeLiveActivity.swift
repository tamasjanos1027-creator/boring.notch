//
//  ClaudeLiveActivity.swift
//  boringNotch
//
//  Compact closed-notch view while the Claude app is in front, laid out like
//  the music live activity: Claude icon on the left, 5-hour usage on the right.
//

import Defaults
import SwiftUI

enum ClaudeLiveActivityMetrics {
    /// Size of the Claude icon.
    static func iconSize(notchHeight: CGFloat) -> CGFloat {
        max(0, notchHeight - 12)
    }

    /// Width of each "ear", the same as the music live activity so the notch
    /// is the same size. Both ears match so the notch stays centred.
    static func earWidth(notchHeight: CGFloat) -> CGFloat {
        // Music uses notchHeight - 12; a few points more fit "42%" in full.
        max(26, notchHeight - 12)
    }

    /// Extra width the activity adds to the closed notch (used for the hover chin).
    static func extraWidth(notchHeight: CGFloat) -> CGFloat {
        2 * earWidth(notchHeight: notchHeight) + 20
    }
}

extension ClaudeAppWatcher {
    /// Whether the closed notch should currently show the Claude live activity.
    var showsLiveActivity: Bool {
        claudeIsFrontmost && Defaults[.claudeUsageAutoOpen] && !Defaults[.claudeUsageExpandOnFocus]
    }
}

struct ClaudeLiveActivity: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var manager = ClaudeUsageManager.shared
    @ObservedObject private var watcher = ClaudeAppWatcher.shared

    private var height: CGFloat { vm.effectiveClosedNotchHeight }

    var body: some View {
        HStack {
            Image(nsImage: watcher.claudeIcon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(
                    width: ClaudeLiveActivityMetrics.iconSize(notchHeight: height),
                    height: ClaudeLiveActivityMetrics.iconSize(notchHeight: height)
                )
                .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))
                .frame(width: ClaudeLiveActivityMetrics.earWidth(notchHeight: height), alignment: .trailing)

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)

            percentage
                .frame(
                    width: ClaudeLiveActivityMetrics.earWidth(notchHeight: height),
                    height: max(0, height - 12),
                    alignment: .leading
                )
        }
        .frame(height: height, alignment: .center)
        .onAppear { manager.refreshIfStale() }
    }

    @ViewBuilder
    private var percentage: some View {
        if let window = manager.usage?.fiveHour {
            // Big number, small % sign. Never truncated: 100% just uses a
            // slightly smaller number so it still fits.
            let value = Int(window.utilization.rounded())
            HStack(alignment: .lastTextBaseline, spacing: 0) {
                Text("\(value)")
                    .font(.system(size: value >= 100 ? 11 : 12.5, weight: .semibold).monospacedDigit())
                Text("%")
                    .font(.system(size: 8.5, weight: .semibold))
            }
                .foregroundStyle(Self.color(for: window.utilization))
                .fixedSize()
                .contentTransition(.numericText())
                .animation(.smooth, value: window.utilization)
        } else if !manager.isSignedIn || manager.errorMessage != nil {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.yellow)
        } else {
            ProgressView().controlSize(.mini)
        }
    }

    static func color(for utilization: Double) -> Color {
        switch utilization {
        case ..<60: return .claudeOrange
        case ..<85: return .yellow
        default: return .red
        }
    }
}

// MARK: - Claude Code "needs you" alert

enum ClaudeCodeAlertMetrics {
    /// Same width on both sides, wide enough for "Waiting" plus its symbol.
    static func earWidth(notchHeight: CGFloat) -> CGFloat {
        max(66, notchHeight - 12)
    }
    static func extraWidth(notchHeight: CGFloat) -> CGFloat {
        2 * earWidth(notchHeight: notchHeight) + 20
    }
}

extension ClaudeCodeAlertCenter {
    /// Whether the closed notch should show a Claude Code alert right now.
    var showsLiveActivity: Bool {
        current != nil && Defaults[.claudeCodeAlertsEnabled]
    }
}

/// Closed-notch view for a Claude Code alert: pulsing Claude icon on the left,
/// "Done" or "Waiting" on the right.
struct ClaudeCodeAlertActivity: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var center = ClaudeCodeAlertCenter.shared
    @State private var pulse = false

    private var height: CGFloat { vm.effectiveClosedNotchHeight }

    var body: some View {
        if let alert = center.current {
            HStack {
                Image(nsImage: ClaudeAppWatcher.shared.claudeIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(
                        width: ClaudeLiveActivityMetrics.iconSize(notchHeight: height),
                        height: ClaudeLiveActivityMetrics.iconSize(notchHeight: height)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))
                    .scaleEffect(pulse ? 1.0 : 0.82)
                    .opacity(pulse ? 1.0 : 0.7)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = true }
                    .frame(width: ClaudeCodeAlertMetrics.earWidth(notchHeight: height), alignment: .trailing)

                Rectangle()
                    .fill(.black)
                    .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)

                HStack(spacing: 4) {
                    Image(systemName: alert.symbol)
                        .font(.system(size: 11, weight: .semibold))
                    Text(alert.shortTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(Self.color(for: alert))
                .fixedSize()
                .frame(
                    width: ClaudeCodeAlertMetrics.earWidth(notchHeight: height),
                    height: max(0, height - 12),
                    alignment: .leading
                )
            }
            .frame(height: height, alignment: .center)
            .id(alert.id + "\(alert.date.timeIntervalSince1970)")
        }
    }

    static func color(for alert: ClaudeCodeAlert) -> Color {
        alert.kind == .done ? .green : .claudeOrange
    }
}

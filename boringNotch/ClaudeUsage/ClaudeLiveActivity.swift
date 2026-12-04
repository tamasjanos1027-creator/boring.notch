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
    /// Width of the right-hand "ear" that holds the percentage.
    static func rightWidth(notchHeight: CGFloat) -> CGFloat {
        max(38, notchHeight - 12)
    }

    static func leftWidth(notchHeight: CGFloat) -> CGFloat {
        max(0, notchHeight - 12)
    }

    /// Extra width the activity adds to the closed notch (used for the hover chin).
    static func extraWidth(notchHeight: CGFloat) -> CGFloat {
        leftWidth(notchHeight: notchHeight) + rightWidth(notchHeight: notchHeight) + 20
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
                    width: ClaudeLiveActivityMetrics.leftWidth(notchHeight: height),
                    height: ClaudeLiveActivityMetrics.leftWidth(notchHeight: height)
                )
                .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)

            percentage
                .frame(
                    width: ClaudeLiveActivityMetrics.rightWidth(notchHeight: height),
                    height: max(0, height - 12),
                    alignment: .center
                )
        }
        .frame(height: height, alignment: .center)
        .onAppear { manager.refreshIfStale() }
    }

    @ViewBuilder
    private var percentage: some View {
        if let window = manager.usage?.fiveHour {
            Text("\(Int(window.utilization.rounded()))%")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Self.color(for: window.utilization))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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
    static func rightWidth(notchHeight: CGFloat) -> CGFloat { 72 }
    static func extraWidth(notchHeight: CGFloat) -> CGFloat {
        ClaudeLiveActivityMetrics.leftWidth(notchHeight: notchHeight) + rightWidth(notchHeight: notchHeight) + 20
    }
}

extension ClaudeCodeAlertCenter {
    /// Whether the closed notch should show a Claude Code alert right now.
    var showsLiveActivity: Bool {
        current != nil && Defaults[.claudeCodeAlertsEnabled]
    }
}

/// Closed-notch view for a Claude Code alert: pulsing app icon on the left,
/// "Done" or "Waiting" on the right.
struct ClaudeCodeAlertActivity: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var center = ClaudeCodeAlertCenter.shared
    @State private var pulse = false

    private var height: CGFloat { vm.effectiveClosedNotchHeight }

    var body: some View {
        if let alert = center.current {
            HStack {
                Image(nsImage: center.icon(for: alert))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(
                        width: ClaudeLiveActivityMetrics.leftWidth(notchHeight: height),
                        height: ClaudeLiveActivityMetrics.leftWidth(notchHeight: height)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))
                    .scaleEffect(pulse ? 1.0 : 0.82)
                    .opacity(pulse ? 1.0 : 0.7)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = true }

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
                .frame(
                    width: ClaudeCodeAlertMetrics.rightWidth(notchHeight: height),
                    height: max(0, height - 12),
                    alignment: .center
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

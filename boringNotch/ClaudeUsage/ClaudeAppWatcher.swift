//
//  ClaudeAppWatcher.swift
//  boringNotch
//
//  Watches for the Claude desktop app becoming frontmost and asks the notch
//  to pop open on the Claude usage tab.
//

import AppKit
import Defaults

@MainActor
final class ClaudeAppWatcher {
    static let shared = ClaudeAppWatcher()

    /// Bundle IDs of the Claude desktop app.
    static let claudeBundleIDs: Set<String> = ["com.anthropic.claudefordesktop"]

    /// Called when Claude becomes active. The app delegate opens the notch.
    var onClaudeActivated: (() -> Void)?
    /// Called when another app becomes active after Claude.
    var onClaudeDeactivated: (() -> Void)?

    private var observer: NSObjectProtocol?
    private(set) var claudeIsFrontmost = false

    private init() {}

    func start() {
        guard observer == nil else { return }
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

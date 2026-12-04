//
//  ClaudeSignIn.swift
//  boringNotch
//
//  A small window that loads claude.ai/login in a WKWebView. Once the user is
//  signed in, the sessionKey cookie is copied into the Keychain and the
//  web view's data is thrown away.
//

import AppKit
import SwiftUI
import WebKit
import Defaults

@MainActor
final class ClaudeSignInWindowController: NSObject, NSWindowDelegate {
    static let shared = ClaudeSignInWindowController()

    private var window: NSWindow?
    private var webView: WKWebView?
    private var pollTimer: Timer?

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        // Present as Safari so Google sign-in does not reject the embedded view.
        webView.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.load(URLRequest(url: URL(string: "https://claude.ai/login")!))
        self.webView = webView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sign in to Claude"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForSession() }
        }
    }

    private func checkForSession() {
        guard let store = webView?.configuration.websiteDataStore.httpCookieStore else { return }
        store.getAllCookies { [weak self] cookies in
            let claude = cookies.filter { $0.domain.hasSuffix("claude.ai") }
            guard let session = claude.first(where: { $0.name == "sessionKey" })?.value,
                  !session.isEmpty
            else { return }
            let org = claude.first(where: { $0.name == "lastActiveOrg" })?.value
            Task { @MainActor in
                guard let self, self.window != nil else { return }
                ClaudeUsageManager.shared.setSession(sessionKey: session, lastActiveOrg: org)
                self.close()
            }
        }
    }

    func close() {
        window?.close()
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            self.pollTimer?.invalidate()
            self.pollTimer = nil
            self.webView?.stopLoading()
            self.webView = nil
            self.window = nil
        }
    }
}

/// Settings > Claude pane.
struct ClaudeUsageSettings: View {
    @ObservedObject private var manager = ClaudeUsageManager.shared
    @State private var pastedKey = ""
    @State private var autoOpen = Defaults[.claudeUsageAutoOpen]
    @State private var expand = Defaults[.claudeUsageExpandOnFocus]
    @State private var duration = Defaults[.claudeUsageAutoOpenDuration]
    @State private var refreshMinutes = Defaults[.claudeUsageRefreshMinutes]
    @State private var codeAlerts = Defaults[.claudeCodeAlertsEnabled]

    var body: some View {
        Form {
            Section {
                Toggle("Show usage when the Claude app is in front", isOn: $autoOpen)
                    .onChange(of: autoOpen) { _, v in Defaults[.claudeUsageAutoOpen] = v }
                Toggle("Drop the whole notch open instead of the compact view", isOn: $expand)
                    .onChange(of: expand) { _, v in Defaults[.claudeUsageExpandOnFocus] = v }
                    .disabled(!autoOpen)
                Text("Compact view: Claude icon on the left and your 5-hour usage on the right of the closed notch, like the music player. Hover over it to open the full Claude tab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Slider(value: $duration, in: 2...15, step: 1) {
                        Text("Keep it open for")
                    }
                    .onChange(of: duration) { _, v in Defaults[.claudeUsageAutoOpenDuration] = v }
                    Text("\(Int(duration))s").monospacedDigit().foregroundStyle(.secondary)
                }
                .disabled(!autoOpen || !expand)
                Picker("Refresh every", selection: $refreshMinutes) {
                    Text("1 minute").tag(1.0)
                    Text("5 minutes").tag(5.0)
                    Text("15 minutes").tag(15.0)
                }
                .onChange(of: refreshMinutes) { _, v in
                    Defaults[.claudeUsageRefreshMinutes] = v
                    manager.scheduleTimer()
                }
            } header: {
                Text("Behaviour")
            }

            Section {
                Toggle("Show Claude Code alerts in the notch", isOn: $codeAlerts)
                    .onChange(of: codeAlerts) { _, v in
                        Defaults[.claudeCodeAlertsEnabled] = v
                        if !v { ClaudeCodeAlertCenter.shared.dismissAll() }
                    }
                Text("When a Claude Code task finishes or is waiting for your approval, the closed notch shows the app it runs in and \"Done\" or \"Waiting\". Hover to see which project, and click Open to jump to it. Needs the Claude Code hooks from CLAUDE_CODE_ALERTS.md.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Claude Code")
            }

            Section {
                if manager.isSignedIn {
                    HStack {
                        Label("Signed in", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Button("Refresh now") { manager.refresh() }
                        Button("Sign out", role: .destructive) { manager.signOut() }
                    }
                    if let error = manager.errorMessage {
                        Text(error).foregroundStyle(.red).font(.caption)
                    }
                } else {
                    Button("Sign in with claude.ai…") {
                        ClaudeSignInWindowController.shared.show()
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Or paste your claude.ai sessionKey cookie")
                    HStack {
                        SecureField("sk-ant-sid01-…", text: $pastedKey)
                        Button("Save") {
                            manager.setSessionKey(pastedKey)
                            pastedKey = ""
                        }
                        .disabled(pastedKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("Find it in a browser signed in to claude.ai: Developer Tools > Storage (Application) > Cookies > https://claude.ai > sessionKey. It is stored only in your Mac's Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Account")
            } footer: {
                Text("Uses the same private endpoint as claude.ai's Settings > Usage page. It is unofficial and may stop working if Anthropic changes it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Claude")
    }
}

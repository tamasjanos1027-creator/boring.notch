# Claude usage in Boring Notch

This fork adds a **Claude** tab to Boring Notch that shows your claude.ai plan usage
(the same numbers as claude.ai > Settings > Usage):

- **Current session** (5-hour limit): percent used and when it resets
- **Weekly · all models**: percent used and when it resets
- **Weekly · Opus / Sonnet** when your plan reports a separate model limit

Whenever the **Claude desktop app** comes to the front, the notch drops down on the
Claude tab for a few seconds (5 by default), then tucks back. Hover over it to keep it open.
Switching to another app closes it straight away.

## Build and run

1. Quit the Boring Notch you have installed now (menu bar icon > Quit), so the two don't fight over the notch.
2. Install Xcode 16 or newer from the Mac App Store, open it once and let it install its components.
3. Unzip `boring.notch-claude-usage.zip` and open `boringNotch.xcodeproj`.
4. Xcode downloads the Swift packages automatically (wait for "Package resolution" to finish).
5. Select the **boringNotch** target > **Signing & Capabilities** and set **Team** to your Apple ID
   ("Add an Account…" if none). If Xcode complains about the bundle identifier, change it to something
   unique like `com.<yourname>.boringNotch`. Do the same for the **BoringNotchXPCHelper** target.
6. Pick the **boringNotch** scheme and press **⌘R**. To keep it, use Product > Archive > Distribute App >
   Copy App, and drag the app into /Applications.

## Sign in

Open Boring Notch **Settings > Claude**:

- **Sign in with claude.ai…** opens a small claude.ai login window. Email login works best;
  Google login may be refused inside embedded windows.
- Or paste your **sessionKey** cookie: in a browser signed in to claude.ai, open Developer Tools >
  Application (Chrome) / Storage (Safari) > Cookies > https://claude.ai, copy the `sessionKey` value
  (starts with `sk-ant-sid01-`), paste it and press Save.

The session is stored only in your Mac's Keychain. The app only makes read-only GET requests to claude.ai.

In the same pane you can turn the auto-open off, change how long it stays open, and how often it refreshes.

## When it breaks

The numbers come from `https://claude.ai/api/organizations/{org}/usage`, the private endpoint the
claude.ai Usage page itself uses. Anthropic can change it at any time. Code lives in
`boringNotch/ClaudeUsage/`:

| File | What it does |
| --- | --- |
| `ClaudeUsageModels.swift` | JSON shape of the usage response, settings keys |
| `ClaudeUsageManager.swift` | Fetches org + usage, refresh timer, errors |
| `ClaudeAppWatcher.swift` | Detects the Claude app (`com.anthropic.claudefordesktop`) coming to the front |
| `ClaudeUsageView.swift` | The notch tab UI |
| `ClaudeSignIn.swift` | Sign-in window, Settings pane |
| `ClaudeKeychain.swift` | Keychain storage for the session |

Hooks into Boring Notch itself: `NotchViews.claude` (enums/generic.swift), the tab list
(TabSelectionView.swift), the view switch (ContentView.swift), the Settings sidebar (SettingsView.swift)
and `setupClaudeUsageWatcher()` in boringNotchApp.swift.

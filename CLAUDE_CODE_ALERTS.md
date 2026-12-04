# Claude Code alerts in Boring Notch

When a Claude Code task **finishes** or is **waiting for your approval**, the closed notch shows the
app the session runs in (Claude, Terminal, iTerm…) with a pulsing icon on the left and **Done** or
**Waiting** on the right. Hover to open the Claude tab: it lists the sessions by project with an
**Open** button that brings that app to the front.

- **Waiting** stays until you answer: it clears once the approved tool has run, or when you send a new prompt.
- **Done** clears as soon as you switch back to the app the session runs in. If you are already there, it only flashes for a few seconds.
- Unseen "Done" alerts drop off after 15 minutes. Turn the feature off in Settings > Claude.

## How it works

Boring Notch listens on `http://127.0.0.1:47823/claude-code` (loopback only). Claude Code hooks
POST their JSON input there. Add this to `~/.claude/settings.json` (merge with any `hooks` you have):

```json
{
  "hooks": {
    "Stop":             [{ "hooks": [{ "type": "command", "timeout": 3, "command": "curl -s -m 1 -o /dev/null -X POST -H \"X-Claude-Code-Hook: 1\" -H \"X-Source-App: ${__CFBundleIdentifier:-}\" --data-binary @- http://127.0.0.1:47823/claude-code || true" }] }],
    "Notification":     [{ "hooks": [{ "type": "command", "timeout": 3, "command": "…same command…" }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "timeout": 3, "command": "…same command…" }] }],
    "PostToolUse":      [{ "hooks": [{ "type": "command", "timeout": 3, "command": "…same command…" }] }],
    "PostToolUseFailure": [{ "hooks": [{ "type": "command", "timeout": 3, "command": "…same command…" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "timeout": 3, "command": "…same command…" }] }]
  }
}
```

`__CFBundleIdentifier` is set by macOS to the app Claude Code was started from, which is how the
notch knows which icon to show and which app to open. When Boring Notch isn't running, `curl` fails
instantly and the hook does nothing. Sessions started before the hooks were added pick them up only
after a restart.

Code: `boringNotch/ClaudeUsage/ClaudeCodeAlerts.swift` (listener and state),
`ClaudeCodeAlertActivity` in `ClaudeLiveActivity.swift` (closed notch), `ClaudeCodeAlertList` in
`ClaudeUsageView.swift` (Claude tab).

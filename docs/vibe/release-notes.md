**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.1.1

**This release updates the Mac app only. Keep [device firmware v1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0). Devices already running that firmware need no reflash.**

## Fewer false Codex completion alerts

Vibe checks the session and turn to filter completion events from background suggestions, automatic reviews, autonomous goal turns and child tasks. Repeated callbacks for the same turn trigger one alert. Restarting Vibe clears the history of the last 128 completed turns.

Missing, delayed or unrecognized session records can cause missed alerts. Check Codex for task status. Approval requests and questions still use separate checks.

## How to update

1. Download the DMG or ZIP and verify it with `SHA256SUMS.txt`. Both support Apple Silicon and Intel Macs running macOS 13 or later.
2. Quit Vibe Companion, replace the app in Applications and reopen it. Startup refreshes the helper. Keep your existing Codex integration.
3. The app uses ad-hoc signing without Apple notarization. Confirm launch or renew permissions if macOS prompts you. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.1/docs/vibe/install.md) and [alert behavior](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.1/docs/vibe/agents.md).

Local verification covers universal packaging, native hook processes, repeated callbacks and audio playback. Clean installations, physical Intel Macs and on-device alerts remain unverified.

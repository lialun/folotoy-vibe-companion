**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.0.7

**This update is for the Mac app only. Keep [device firmware 1.0.4](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.0.4). No reflash is needed.**

## Fewer false Codex approval alerts

Codex can request permission before automatic review begins. This used to trigger repeated alerts when several conversations were running. Vibe now filters subagent callbacks and checks the reviewer for the current session and turn. Questions and task completions still trigger separate alerts. Vibe never approves requests or changes your Codex permission settings.

When Vibe cannot verify that a request needs a person, it stays silent. If automatic review later hands a request to you without a new event, Vibe may miss it. Check Codex for pending decisions.

## How to update

1. Download either the DMG or the ZIP. The universal app supports Apple Silicon and Intel Macs running macOS 13 or later. Verify the file with `SHA256SUMS.txt`.
2. Quit Vibe Companion, replace the app in Applications and reopen it. Startup refreshes the existing helper automatically. You can keep your current Codex integration.
3. The app uses ad-hoc signing without Apple notarization. Confirm launch or renew permissions if macOS prompts you. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.7/docs/vibe/install.md) and [alert behavior](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.7/docs/vibe/agents.md).

## Build and verification

Run `bash macos/build.sh` for the universal packages and native tests, and `./tools/validate.sh` for the complete repository checks. Tests cover automatic review, manual approvals, subagents and callbacks across turns. Live manual approval, clean installation, physical Intel hardware and device chime and screen wake remain unverified.

**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.1.0

**Speak a request. Review the text. Get a heads-up when your AI finishes.**

Place the cursor in Codex or Claude Code. Hold the upper button and say “Give this page a dark mode.” Release to review the text, then tap the lower button to send. Move on to your next task. When a job finishes or needs your approval, the screen on your desk lights up and shows which Mac needs you.

**[Device firmware](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/FoloToy-AI-Passport-full.bin) · [Mac DMG](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.dmg) · [Mac ZIP](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.zip) · [Installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.md)**

## New in 1.1.0

- **Stay connected with the screen off.** Idle devices keep active Wi-Fi and Bluetooth connections while reducing repeated messages and unnecessary retries. A new task alert wakes the screen. It goes back to sleep when the alert clears.
- **More room for voice and radio.** Recording and radio playback reuse memory at different times. Station lists take up only the space they need, and network setup and transfers use less temporary memory.
- **Connect your own agent on your terms.** Choose alerts, quotas or both in the Mac app. Check connectivity and data formats without triggering a notification on your desk.

## One companion for up to four Macs

Press **Control + Option + K** on the Mac you want to use. Bluetooth works on its own when office Wi-Fi is off limits. With both connections active, one can fill gaps in the other during dictation. Check remaining quotas and reset times on the rotating home screen instead of opening several dashboards.

## Get started

1. Update the device and every Mac to **1.1.0** together. Connect via USB data cable and choose local firmware in the [official web flasher](https://ai-passport.folotoy.cn/tools/web-flasher/). Write this release's merged `FoloToy-AI-Passport-full.bin` at `0x0`. Save important settings first. A full flash may reset pairings and settings.
2. Download either the DMG or ZIP for macOS 13 or later on Apple Silicon or Intel. Quit the old app and replace it in Applications. The app is ad-hoc signed without Apple notarization. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.md) for first launch and permissions.
3. Click Connect, check the computer name and confirm with the upper button. For alerts, install an [agent integration](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/agents.md). For dictation, set up BlackHole 2ch, a compatible Mac input method for transcription and Accessibility permission.

To build from source, run `./tools/validate.sh --firmware` for the merged firmware and `bash macos/build.sh` for the universal Mac app. Check downloads against `SHA256SUMS.txt`.

**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.1.0

Turn a FoloToy AI Passport into a wireless dictation button for your Mac. Hold to speak and release to finish. When Codex, Claude Code or another agent finishes a task or needs you, the display lights up. Check remaining quotas and reset times on the same screen.

**[Device firmware](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/FoloToy-AI-Passport-full.bin) · [Mac DMG](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.dmg) · [Mac ZIP](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.zip) · [Installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.md)**

## New in 1.1.0

- **Stay connected with the screen off.** Idle devices keep active Wi-Fi and Bluetooth connections while reducing repeated messages and unnecessary retries. A new task alert wakes the screen. It goes back to sleep when the alert clears.
- **More room for voice and radio.** Recording and radio playback reuse memory at different times. Station lists take up only the space they need, and network setup and transfers use less temporary memory.
- **Connect your own agent on your terms.** Choose alerts, quotas or both in the Mac app. Check connectivity and data formats without triggering a notification on your desk.

## One companion for up to four Macs

Choose Switch to this Mac in the menu bar or use your custom shortcut. Bluetooth works on its own when office Wi-Fi is off limits. With both connections active, one can fill gaps in the other during dictation. Check remaining quotas and reset times on the rotating home screen instead of opening several dashboards.

## Get started

Supports macOS 13 or later on Apple Silicon and Intel Macs.

1. **Install the firmware and Mac app.** Follow the instructions on the [Vibe Companion firmware page](https://ai-passport.folotoy.cn/plays/2174/). Then download and install the Mac app from [GitHub Releases](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0).
2. **Connect the device.** Use Bluetooth, Wi-Fi or both. With both connections active, audio travels over both links so one can fill gaps in the other. Click Connect in the app and confirm the computer name on the device the first time you pair.
3. **Set up permissions as needed.** Allow Bluetooth or local network access when prompted. For dictation, follow the [setup guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.md) to configure audio, your input method and Accessibility access. Skip voice setup if you only want agent alerts and quotas.
4. **Connect your agents.** Open Agent alerts in the Mac app and install the integrations you use. The device can then receive task alerts and show the quotas or balances each service provides.

Save important settings before flashing as a full install may reset pairings and settings. The Mac app is ad-hoc signed without Apple notarization.

To build from source, run `./tools/validate.sh --firmware` for the merged firmware and `bash macos/build.sh` for the universal Mac app. Check downloads against `SHA256SUMS.txt`.

**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.1.3

This release updates both the Mac app and the device firmware. Update the Mac first, then choose the device path below.

## How to update

1. **Mac app** — Requires macOS 13 or later on Apple Silicon or Intel. For public versions 1.1.2 and earlier, quit the app and replace it in Applications using the DMG or ZIP. Keep its name and location. This build uses the existing signing identity and is not notarized by Apple. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/install.md) if macOS asks for permission again.
2. **Devices with System update** — Once the new firmware is live in the [community listing](https://ai-passport.folotoy.cn/plays/2174/), hold Settings and open Device settings → System update. Connect the device to Wi-Fi, keep the battery above 50%, stop radio playback and pause the focus timer. Press Settings twice to confirm. Keep the device powered. Bluetooth disconnects briefly during installation.
3. **Older Vibe devices without that menu** — Use `Vibe-USB-migration.zip` and check the [segmented USB migration guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/release.md) for compatibility. Avoid a full erase. Flashing the first-install image `FoloToy-AI-Passport-full.bin` over a configured device can reset settings and pairings.

## Changes

- **You confirm device updates.** The Mac checks on connection and every 12 hours while connected. Look for an update in the status bar and beside Device settings under More functions. Bluetooth and voice remain available during checks. Downloads start after confirmation and support resume, error reporting, signature checks and rollback after a failed first boot.
- **Automatic Mac updates.** Click the version in the sidebar to check or adjust settings. GitHub is the default source, with third-party GH-Proxy as a fallback on network failure. The app verifies both signatures and waits for an idle moment before restarting.
- **Dictation across consecutive presses.** Preserve the previous phrase when pressing again quickly. Use audio receipts to reduce redundant traffic during Bluetooth congestion.

## Verification scope

Device tests covered Bluetooth alone, dual links, dictation after standby and consecutive presses. Firmware installation, download recovery and rollback were exercised with an isolated source. Community review is separate, so the device may not find this version immediately after the GitHub release.

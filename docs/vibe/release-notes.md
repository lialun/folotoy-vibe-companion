**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.0.3

**One Vibe Companion for home, work and your multi-computer workflow.**

Reconnect as you move between home and work, or switch quickly between two computers at the same desk. Both Wi-Fi and Bluetooth carry voice, keys and alerts, so you can choose a connection that fits your home network, office LAN or a corporate environment where the device cannot join Wi-Fi.

## What's new

- **Reconnect between home and work:** remember up to four paired computers with independent authorizations. Confirm each computer once on the device; another paired computer can reconnect when the previous session is released.
- **Switch two computers with one shortcut:** use Switch to this Mac in the destination app or menu bar, or press the configurable shortcut, Control + Option + K by default. Previously approved computers can hand over without another device confirmation.
- **Clear, lightweight feedback:** a brief Vibe Companion switched message appears near the top of the computer screen without stealing focus or intercepting clicks. The device wakes and shows its connection notice.
- **Wi-Fi and Bluetooth for different networks:** use either link on its own, or connect both for complementary voice delivery. When the device cannot join corporate Wi-Fi, connect directly over Bluetooth for voice input, Enter, Agent alerts and radio.
- **Tasks on multiple computers, alerts on one device:** paired computers can send Agent alerts even when they do not own the input session. Notices identify the source computer. Alerts wait while recording and trailing audio are being delivered, keeping voice first.
- **Manage paired computers in one place:** Device settings > Paired computers reads the device registry and identifies the current input computer. Rename computers, enable or disable their Agent alerts, and remove pairings.
- **Smoother voice startup and richer diagnostics:** retain microphone audio while the computer prepares input to improve the start of short recordings. Standby diagnostics now include voice and radio usage time and battery history.

## Install and upgrade

Update the firmware and every desktop app to **1.0.3**. Each new computer still needs initial confirmation on the device. Quick switching is available only to previously approved computers and waits until voice, keys and settings operations are idle.

Universal Apple Silicon/Intel DMG and ZIP packages are included; follow `INSTALL.txt`. macOS may require refreshing the app's existing Accessibility permission after updating. Keep the computer awake and the app running. The computer supplies any internet access required by speech recognition, radio and online quotas.

Flash the merged `FoloToy-AI-Passport-full.bin` from `0x0`; this may reset Wi-Fi, settings and pairings. To retain settings, follow the repository firmware-layout guide for a compatible application-partition upgrade. The extended pairing registry requires pairing again after downgrading to older firmware. Verify downloaded files with `SHA256SUMS.txt`.

## Build from source

Activate ESP-IDF 5.5.3 and run `./tools/validate.sh` for host tests, firmware build and merged-image verification. On macOS, `bash macos/build.sh` creates universal packages and runs native tests. GitHub Actions rebuilds the release tag and uploads packages after its release gates pass.

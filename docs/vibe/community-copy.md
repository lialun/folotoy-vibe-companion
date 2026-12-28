**English** · [简体中文](community-copy.zh_CN.md)

# Vibe Companion · Mac Dictation and AI Task Alerts

## Overview

Speak a request, review the text and get a heads-up when your AI finishes.

Click into Codex, Claude Code or a chat on your Mac. Hold the upper button to dictate, release to review, then tap the lower button for Enter. Get on with your work. When a job finishes or needs your approval, the display lights up and tells you which Mac needs you. See remaining quotas, balances and reset times on the same screen.

Remember up to four Macs. Use Bluetooth when office Wi-Fi is off limits. Connect both for complementary voice delivery. Between tasks, start a focus timer, check the weather or listen to the radio.

Requires the Mac app. A compatible input method handles transcription. Alerts and quotas vary by service. The images show device and Mac interfaces with sample data. Quotas rotate on the home screen. Task alerts wake the display.

## Instructions

1. **Install the Mac app and firmware 1.1.3.** Use macOS 13 or later on Apple Silicon or Intel. Download the DMG or ZIP, quit the previous app and replace it in Applications. Use the community page for a new device. For existing Vibe devices, see the upgrade instructions below to keep settings and pairings. Find downloads at https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.3 .
2. **Connect the device.** Use Bluetooth, Wi-Fi or both. When both are active, one can fill gaps in the other during dictation. Allow Bluetooth or local network access when prompted. In the connection and voice panel, match the last digits shown on the device and click Connect. Check the computer name and press the upper button to confirm once per Mac. Keep the Mac awake and the app running. If you chose Later, reopen Functions → Device settings → Connect computer.
3. **Set up dictation.** Install BlackHole 2ch from the app guide and restart the Mac. In a compatible input method such as WeType, select BlackHole 2ch as the microphone. Match the hold-to-talk shortcut in both apps. The default is left Control + left Option + V. Allow Vibe Companion under System Settings → Privacy & Security → Accessibility. Click a text field. From Home, hold the upper button to talk, release to check the text and tap the lower button for Enter. Remove and re-add the app if access needs refreshing after an update. Skip this step for alerts alone.
4. **Connect your agents.** Install your integrations under Agent alerts and keep your usual login active. Check quotas on Home. Tap Settings to advance pages or hold for Functions. Sources with independent queries usually refresh every five minutes. Claude Code updates during use. Keep the OpenCode Go and DeepSeek Harness plugin hosts running and reload them after updates. Update custom adapters with the latest integration prompt. Automatic refresh needs a queryable source and a persistent service.
5. **Switch Macs.** Finish recording and saving changes. Choose Switch to this Mac in the menu bar or app on the destination Mac. You can customize the shortcut in the connection and voice panel. Only one Mac receives input at a time. Manage names, alerts and pairings in Device settings → Paired computers.

**Optional Wi-Fi.** Choose Wi-Fi on the first screen or hold Settings and open Functions → Device settings → Wi-Fi. Join the displayed Vibe-Setup hotspot from a phone. If setup does not open within ten seconds, visit http://192.168.4.1/ . Select a 2.4 GHz network, enter its password and connect. The hotspot closes after saving. For first use, still click Connect on the Mac and confirm on the device. Reopen Wi-Fi to retry or change networks. Bluetooth pauses during setup and resumes afterwards. Allow local network access and make sure the Mac and device can reach each other. Bluetooth works independently. Online recognition, radio and online quota queries use the Mac's internet connection.

**Update an existing device.** Update the Mac app first. Hold Settings, open Device settings → System update and wait for the check. Stop the radio and pause the focus timer. Connect the device to Wi-Fi and keep the battery above 50%. Press Settings twice to confirm and keep the device powered until it restarts and reconnects. If your older Vibe installation has no such menu, follow the segmented USB migration guide on the release page. A full erase or full image can remove settings and pairings.

**Update the Mac app.** Click the version in the sidebar to check manually or turn off automatic updates. GitHub is the default source. GH-Proxy is the fallback if the connection fails.

## Changes

v1.1.3

- The device shows a new version and waits for your confirmation before downloading. Resume interrupted downloads and roll back after a failed first boot.
- The Mac app supports automatic updates and can read hold-to-talk shortcuts from WeType and Doubao.
- Keep speech flowing between quick presses and reduce duplicate traffic when Bluetooth is busy.

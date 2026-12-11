**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.0.5

**Voice input, Agent alerts and quota management, with quick switching between Macs.**

This desktop-only release adds Cursor and Kimi Code integrations.

## What's new

- **Cursor alerts:** notify the device on completion or failure; cancellation, ordinary edits and subagents do not trigger alerts.
- **Kimi Code alerts:** native plugin support for completion, approval and failure events.
- **Quota management:** reuse existing Cursor desktop login, Kimi Code CLI credentials or an official API key. Refresh without a conversation prerequisite, preserving separate windows, reset times and account isolation.
- Retain existing Agents, voice input and switching between up to four computers. Wi-Fi and Bluetooth continue to operate independently or complement delivery.

## Upgrade and use

**Upgrade the Mac app to 1.0.5 and keep device firmware 1.0.4. No new firmware is published and no flash is required. Devices older than 1.0.4 must first install firmware from the previous 1.0.4 release.**

Download the universal DMG or ZIP and replace the desktop app. Packages use free ad-hoc signing and are not Apple notarized; macOS may request confirmation on first launch. Renew Accessibility or local-network permission if requested after upgrading.

Install the Cursor integration in Agent alert settings. For Kimi Code, prepare the plugin, copy its install command, execute it inside Kimi Code, then run `/reload` or start a new session. Preparing files alone does not install the plugin. For encrypted Cursor credentials, use manual quota refresh to authorize Keychain access when needed; background reads do not prompt. See the [setup guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.5/docs/vibe/native-agents.md).

## Validation and limitations

- Universal arm64/x86_64 build, complete repository gate, isolated authentication and local HTTP fault tests, real Hook subprocess execution, production firmware C protocol tests and mounted-package tests passed.
- Cursor/Kimi Code are not installed on the test Mac. Real native clients, live account APIs and Cursor Keychain authorization UI remain unverified. Physical Intel runtime and device end-to-end acceptance were not run this round.
- Uses native client conventions and official service endpoints, without third-party proxy quota queries. Upstream changes may require adaptation. Query failures never fabricate zero or full allowances.

## Build from source

Run `bash macos/build.sh` to create universal desktop packages and run native tests; `./tools/validate.sh` runs the complete repository gate. Verify downloads with `SHA256SUMS.txt`. This release uses manual GitHub Release publication of desktop packages and does not run firmware publication.

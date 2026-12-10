**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.0.4

**Voice input, Agent alerts and quota management, with quick switching between Macs.**

Speak into your current Mac, get notified when an Agent finishes or needs attention, check quotas, and switch computers with a shortcut.

## Four core experiences

1. **Voice input:** use device keys for speech and Enter with your configured Mac input method. Wi-Fi and Bluetooth work independently or complement voice delivery with merging and deduplication. Bluetooth connects directly where the device cannot join corporate Wi-Fi.
2. **Agent alerts:** receive supported completion, approval and question events, depending on each integration. Alerts from paired computers identify their source while prioritizing recording and trailing audio.
3. **Agent quota management:** display separate allowance percentages, reset times and currency balances. Paginate multiple metrics, rotate valid pages and hide expired observations. Independently queryable sources refresh without a conversation; Claude Code updates during actual use.
4. **Computer switching:** remember up to four individually approved Macs. When idle, press Control + Option + K on the destination Mac or choose Switch to this Mac in its menu bar/app. The shortcut is configurable; approve each computer once on the device.

## New and fixed in v1.0.4

- Add Antigravity quotas and DeepSeek Harness balance collection, preserving independent windows and original currencies.
- Query Codex, Antigravity, OpenCode Go and DeepSeek Harness initially and normally every five minutes when their login and required service are ready, without a conversation prerequisite.
- Expand pagination across Agents and metrics. Never combine currencies, fabricate missing quotas or turn collection failures into error alerts.
- Improve Agent alert compatibility and clean up desktop quota subprocesses on timeout, cancellation and abnormal output.
- Release processed packets and parse trees promptly, keep only necessary committed cache data, and transfer diagnostic output directly to the sender. Reduce duplicate allocations and improve loaded statistics reads and Bluetooth station-list synchronization.
- Update the custom-Agent integration prompt for initial queries, independent polling and unload cleanup.

## Install and upgrade

**Install the latest device firmware and upgrade Vibe Companion on every Mac to the latest desktop app together. Both versions are 1.0.4 for this release. Connect after both updates are complete.**

Follow the [installation guide](install.md). Universal Apple Silicon/Intel DMG and ZIP packages are provided. Intel compilation passed, but Intel hardware was unavailable in this acceptance round. macOS may require refreshing Accessibility permission after updating. Keep the computer awake and the app running; online recognition, radio and quota queries use its internet connection.

Retain the Agent's existing login. Restart or reload existing OpenCode Go, DeepSeek Harness and similar services after their plugins are updated. Existing custom adapters must apply the latest integration prompt; companion updates do not rewrite third-party adapters. Independent scheduled polling is not promised for Claude Code.

Flash the merged `FoloToy-AI-Passport-full.bin` from `0x0`; this may reset Wi-Fi, settings and pairings. Use a compatible application-partition upgrade from the [firmware-layout guide](../development/engineering/firmware-layout.md#flashing-and-stored-data) to retain settings. Verify downloads with `SHA256SUMS.txt`.

## Build from source

Activate ESP-IDF 5.5.3 and run `./tools/validate.sh` for host tests, firmware build and merged-image verification. On macOS, `bash macos/build.sh` creates universal packages and runs native tests. GitHub Actions rebuilds the release tag and uploads packages after all release gates pass.

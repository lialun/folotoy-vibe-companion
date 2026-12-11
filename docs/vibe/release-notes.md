**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.0.6

**Voice input, Agent alerts and quota management, with quick switching between Macs.**

This desktop-only release fixes Antigravity child-task alerts and repeated notifications of the same turn.

## What's new

- **Antigravity:** verify the root conversation's user turn before completion or failure alerts. Suppress child Stops and delayed duplicates of the same turn, while retaining independent alerts for new turns with identical prompts.
- **DeepSeek Harness:** no longer accept events when its Agent service cannot identify root Agents, preventing unknown child events from becoming root alerts.
- **Other Agents:** audit completion events and parent-session filters. Keep native Stop/SubagentStop separation in current Codex without adding legacy compatibility.
- Retain voice input, existing Agent alerts and quotas, and switching between up to four computers. Wi-Fi and Bluetooth continue to operate independently or complement delivery.

## Upgrade and use

**Upgrade the Mac app to 1.0.6 and keep device firmware 1.0.4. No flash is needed and no new firmware is published. Devices older than 1.0.4 should first install firmware from the previous 1.0.4 release.**

Quit the old app, replace it with the universal app from the DMG or ZIP, then restart. The existing Antigravity helper refreshes at desktop startup; no extra Hook is needed. For DSH, prepare the updated plugin in companion settings, update it inside DSH and reload the service. A desktop update alone does not replace DSH's installed plugin copy.

Packages use free ad-hoc signing and are not Apple notarized. Renew launch confirmation or Accessibility/local-network permissions if macOS requests them. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.6/docs/vibe/install.md) and [Agent setup and audit](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.6/docs/vibe/agents.md).

## Validation and limitations

- Complete repository gate, universal arm64/x86_64 build, real Hook subprocesses, authenticated loopback IPC, child isolation, delayed transcript writes and duplicates beyond three seconds passed, alongside package and existing audio/network regression tests.
- Antigravity transcript reads run in the background with bounded size, deadlines and retries, adding no device memory use. Unverifiable identity or turn information suppresses the candidate.
- If Antigravity reports only a parent waiting on children and omits the final parent Stop, an alert can still be missed. Other Stop hooks continuing execution afterwards can still cause early alerts.
- Live multi-Agent acceptance, individual real-account acceptance of the other Agents and physical Intel runtime remain unverified. Source/fixture audits are not live-client acceptance. Desktop launch and device reconnection were observed after installing the fix candidate.

## Build from source

Run `bash macos/build.sh` to build universal desktop packages and execute native tests, and `./tools/validate.sh` for the complete gate. Verify downloads with `SHA256SUMS.txt`. This Release contains desktop assets only.

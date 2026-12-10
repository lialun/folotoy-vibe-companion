**English** · [简体中文](publication.zh_CN.md)

# v1.0.4 publication materials

This page maintains publication copy, artwork and claim boundaries. Refer to the live GitHub Release and community page for actual publication status.

## Positioning

**Voice input, Agent alerts and quotas, with quick switching between Macs.**

Speak into your Mac, receive Agent alerts, check quotas and switch computers.

Present voice input, Agent alerts, Agent quota management and computer switching in that order. Explain dual-link delivery as a connection feature, with the Pomodoro timer, weather and radio as supporting capabilities.

## Copy to use

| Destination | Suggested content |
| --- | --- |
| GitHub Release title | `v1.0.4` |
| GitHub Release opening | Voice input, Agent alerts and quotas, with quick Mac switching. |
| Community title | Vibe Companion · Voice input and Agent assistant |
| Short community summary | Voice input, Agent alerts and quotas, with quick Mac switching. |

- [Complete GitHub Release copy](release-notes.md): changes, upgrade guidance and source builds.
- [Complete community copy](community-copy.md): separate overview, instructions and changes for their corresponding publication fields.
- [Chinese release copy](release-notes.zh_CN.md) and [Chinese community copy](community-copy.zh_CN.md).

## Publication artwork

Use the first image as the cover and the second in the detail gallery. Both are 1200 × 1600 portrait images in an exact 3:4 ratio, following the existing project identity. They are feature illustrations, not hardware screenshots; quota values are examples. They are documentation/publication assets and are not embedded in firmware.

![Computer switching, dual-link voice and quotas](../../assets/brand/vibe-companion-core-features-v104.png)

[Editable cover SVG](../../assets/brand/vibe-companion-core-features-v104.svg)

![Complementary links under different network conditions](../../assets/brand/vibe-companion-dual-link-v104.png)

[Editable dual-link SVG](../../assets/brand/vibe-companion-dual-link-v104.svg)

## Claims to preserve

- Switching is between individually approved Macs, with one input computer at a time and idle-operation requirements. It is not simultaneous input to multiple computers.
- Complementary links carry voice between the device and the current computer, with gap filling and deduplication. They do not replace the computer's internet access or guarantee operation when both paths fail.
- Independent polling for Codex, Antigravity, OpenCode Go and DeepSeek Harness depends on the existing login and required service. Claude Code updates during use. Do not claim independent polling for every installed Agent.
- Quotas reflect actual provider observations, not inferred local token usage. Different currencies remain separate.
- Updated plugins may require a host-service reload. Existing custom adapters must apply the new integration prompt; companion updates do not rewrite them.

## Acceptance record

The final `af1dd1d0…` firmware candidate passed the complete build gate and two on-device rounds of four Agents with sixteen metrics each, including replacements. All 64 segments were accepted and statistics reads did not time out. Read-only Bluetooth station-list synchronization and a continuous 60-second connection window passed. This is the specified scope, not acceptance of every load, platform or long-duration audio workload. Intel compilation passed without Intel hardware; actual concurrent audio and final physical-screen observation remain unverified in this round.

Formal publication builds version `1.0.4` from reviewed source through the `v1.0.4` tag workflow. Record rebuilt artifact identities separately from the acceptance candidate. Users must install the latest device firmware and upgrade the desktop app on every Mac together.

[简体中文](community-copy.zh_CN.md) · **English**

# Vibe Companion · Voice input and Agent assistant

## Overview

Speak into your current Mac, receive Agent alerts, and check quotas at a glance. Switch quickly between Macs, with complementary Wi-Fi and Bluetooth connections.

## Instructions

1. **Upgrade both sides together:** install the latest device firmware and update Vibe Companion on every Mac to the latest desktop app (1.0.4 for this release). Connect after both updates are complete. Downloads and installation guides: https://github.com/lialun/folotoy-vibe-companion/releases/latest .
2. Choose Bluetooth or Wi-Fi, click Connect in the app, and confirm the computer name on the device for its first connection. Approve up to four Macs, once each. Keep the computer awake and the app running.
3. Follow the app's voice-input setup and Accessibility authorization guide. On Home, the upper key starts voice input and the lower key sends Enter. Other pages label their physical-key actions. Except for Home voice and Enter, the first gesture on a dark screen only wakes it.
4. Install integrations under Agent alerts and retain the Agent's normal login. Independently queryable sources normally refresh every five minutes without a conversation. OpenCode Go and DeepSeek Harness need their plugin host service to remain running; restart or reload it after a plugin update. Custom Agents can use the latest Connect your own Agent prompt, but need a reliable quota query and a persistent plugin or service. Existing adapters must apply the new prompt. Claude Code updates during actual use.
5. Return to Home to see quota pages. They rotate automatically; press the settings key to advance manually. Voice, timers and alerts take priority.

Switch computers: press Control + Option + K on the destination Mac, or choose Switch to this Mac in its menu bar/app. The shortcut is configurable. Finish voice, key and settings operations before switching; one computer receives input at a time. On that computer, Device settings > Paired computers manages names, per-computer alerts and pairings.

Wi-Fi setup: open Functions > Device settings > Wi-Fi on the device. Join its displayed Vibe-Setup hotspot from a phone. If no setup page opens after ten seconds, visit http://192.168.4.1/ . Select a network and save; the device returns Home once connected. Wi-Fi requires a mutually reachable LAN. Bluetooth temporarily disconnects during setup and resumes when setup completes or closes. Bluetooth can also connect directly without first joining Wi-Fi on the device.

Dual-link delivery improves the device-to-computer connection. Online speech recognition, radio and quota queries still require the computer's relevant internet access. Delivery is not guaranteed when both links fail. A full flash may reset settings and pairing; a desktop update may require refreshing Accessibility permission.

## Changes

v1.0.4

- Voice input: retain microphone audio during preparation to improve short-recording startup. Wi-Fi and Bluetooth work independently or complement voice delivery.
- Agent alerts: collect alerts from paired computers with their source identified. Accept mixed-case event IDs consistently while prioritizing recording and trailing audio.
- Agent quotas: independently queryable sources refresh without a conversation prerequisite. Add Antigravity quotas and DeepSeek balances, automatic pagination and separate currencies.
- Computer switching: use a configurable shortcut, menu bar or Switch to this Mac on the destination computer. Previously approved Macs hand over when idle without another device confirmation. Manage computer names, alert permissions and pairings.
- Stability: reduce duplicate quota requests, committed cache data and diagnostic buffers; improve Bluetooth station-list synchronization and query cleanup on timeout, cancellation or abnormal output. Custom Agents can apply the new integration prompt.

Install the latest device firmware and upgrade every Mac app together. Restart or reload existing plugin services after updating.

**English** · [简体中文](community-copy.zh_CN.md)

# Vibe Companion · Built for Vibe Coding

## Overview

> ⚠️ **Install the Vibe Companion Mac app before you start. The core features require the desktop app as well as the firmware.**
>
> Requires macOS 13 or later · [Download the Mac app](https://github.com/lialun/folotoy-vibe-companion/releases/latest)

**Dictation, coding agent alerts and AI usage tracking in one device.**

#### 🎙️ Code by voice

Describe a feature, talk through a design or request changes using a voice input tool such as WeType or Doubao.

#### 📶 Bluetooth + Wi-Fi dual-link audio

Built for the network restrictions and patchy Wi-Fi common in offices.

- Personal devices can’t join the company Wi-Fi? Connect directly over Bluetooth.
- The office network isolates devices? Bluetooth can still carry your voice to the Mac.
- Weak signal? Bluetooth and Wi-Fi carry speech together. The Mac removes duplicates and fills gaps in one stream with frames from the other.

**Across four weak Wi-Fi tests, all 4,243 audio frames arrived with no dropped frames or playback interruptions.**

#### 🔔 Coding agent alerts

Choose from 10 built-in coding agent integrations or connect a custom agent. The screen lights up when a task finishes, needs approval or awaits your answer.

#### 📊 AI usage tracking

See remaining quotas, balances and reset times across multiple AI services.

#### 💻 One companion for multiple Macs

Pair up to four Macs. Switch where you dictate while still receiving task alerts from the others.

## Instructions

**Install the [Vibe Companion Mac app](https://github.com/lialun/folotoy-vibe-companion/releases/latest) first.** Open the DMG, drag the app into Applications and launch it. Dictation, task alerts and quotas all require the app.

**Connect** — For a new device, install the firmware from this page. In Connection & voice, match the last digits and choose Connect. Check the Mac name on the device and press the upper button to confirm. Keep the Mac awake and the app running.

**Alerts and quotas** — Install integrations under Agent alerts and stay signed in to the services. Tap Settings to browse quotas. Skip voice setup if you only need alerts and quotas.

**Dictation** — Install BlackHole 2ch and restart your Mac. Choose BlackHole 2ch as the microphone in WeType or Doubao and enable hold-to-talk. Select the same input method in Vibe Companion and allow Accessibility when prompted. Hold the upper button to speak, release to review and tap the lower button for Enter.

**Switch Macs** — Choose Switch to this Mac in the menu bar on the destination Mac. Confirm each Mac on the device when connecting for the first time.

**Wi-Fi** — Bluetooth works independently. Wireless updates require Wi-Fi. Hold Settings, select Device settings → Wi-Fi and join the Vibe-Setup hotspot on your phone. If setup does not open within ten seconds, visit http://192.168.4.1/ . Select a 2.4 GHz network, enter its password and connect. The hotspot closes and Bluetooth resumes after saving. Use the same menu to retry or switch networks.

**Upgrade an existing device** — Update the Mac app first. Hold Settings and open Device settings → System update. With the battery above 50%, stop the radio, pause the focus timer and press Settings twice to confirm. Keep the device powered. If the menu is missing, follow the [segmented USB migration guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/release.md) to preserve settings and pairings.

## Changes

v1.1.3

- **Wireless firmware updates.** Confirm when to install and keep your settings and pairings.
- **Automatic Mac updates.** The app installs updates when idle, outside dictation and pairing.
- **Fixed clipped speech.** Pressing again quickly preserves the end of the previous phrase.

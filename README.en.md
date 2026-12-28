**English** · [简体中文](README.md)

# Vibe Companion · Built for Vibe Coding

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

![A Codex completion alert from Studio Mac on the AI Passport beside a laptop](assets/brand/v110-real/desk.png)

**Upgrading** — Install the new Mac app first. If System update is missing, use the [USB migration package](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.3/Vibe-USB-migration.zip) to keep settings and pairings. [Migration guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/release.md)

## First-time setup

Supports macOS 13 or later on Apple Silicon and Intel Macs.

1. **Install the app and firmware.** Download and install the Mac app from [GitHub Releases](https://github.com/lialun/folotoy-vibe-companion/releases/latest). For a new device, follow the [community installation guide](https://ai-passport.folotoy.cn/plays/2174/).
2. **Connect the device.** Use Bluetooth, Wi-Fi or both. With both connections active, audio travels over both links so one can fill gaps in the other. Click Connect in the app and confirm the computer name on the device the first time you pair.
3. **Set up permissions as needed.** Allow Bluetooth or local network access when prompted. For dictation, follow the [setup guide](docs/vibe/install.md) to configure audio, your input method and Accessibility access. Skip voice setup if you only want agent alerts and quotas.
4. **Connect your agents.** Open Agent alerts in the Mac app and install the integrations you use. The device can then receive task alerts and show the quotas or balances each service provides.

<details>
<summary>View the agent settings in the Mac app</summary>

![Agent alerts in the Mac app with available integrations and installation status](assets/brand/v110-real/agents.png)

[Agent setup](docs/vibe/agents.md) · [Connect your own agent](docs/vibe/agents-custom.md)

</details>

## Dictation and task alerts

<table>
<tr>
<td width="36%"><img src="assets/brand/v110-real/dictation.png" alt="Holding the upper button with the recording timer running"></td>
<td valign="middle">

**Hold to speak**

Click a text field on your Mac. Hold the upper button to speak and release to finish. Your Mac input method transcribes the audio. Tap the lower button to send Enter.

**Receive task alerts**

When a task finishes or needs approval or an answer, the screen lights up with the computer name, agent and event. Approve requests in the original app.

**Standby**

The device keeps active Bluetooth and Wi-Fi connections while reducing repeated messages with the screen off. It returns to standby when the alert clears.

</td>
</tr>
</table>

## Check quotas

The home screen cycles through remaining quotas, reset times and account balances. Tap the bottom Settings button to turn the page. Available data and alerts vary by service.

<p align="center">
  <img width="30%" src="assets/brand/v110-real/codex.png" alt="Codex weekly quota and reset time">
  <img width="30%" src="assets/brand/v110-real/claude.png" alt="Claude Code five-hour and weekly quotas">
  <img width="30%" src="assets/brand/v110-real/dsh.png" alt="DeepSeek balances by currency">
</p>

<details>
<summary>Supported agents, alerts and quota sources</summary>

| Agent | Alerts | Quotas |
| --- | --- | --- |
| Codex | Completion, approval, supported tool questions | Reuses the existing login and available allowance windows |
| Claude Code | Completion, approval, questions | Five-hour and weekly allowances from status-line callbacks |
| OpenCode | Completion, approval, questions, failure | Go five-hour, weekly and monthly allowances |
| Antigravity | IDE/CLI alerts; see event coverage | Independent quota polling with the existing login |
| Cursor (development) | IDE completion and failure | Desktop login, plan percentages and resets |
| Kimi Code (development) | Native-plugin completion, approval and failure | Native plan quotas with a fresh CLI login or existing key |
| DeepSeek Harness | Completion, approval, questions | Original-currency balances from the native account or existing API key |
| ZCode, Gemini CLI, Qwen Code | Built-in integrations; see event coverage | Real quota data through a query-capable adapter |
| Your own Agent | Task events through local callbacks | Percentages, multiple windows, model quotas or monetary balances |

[Quota guide](docs/vibe/quotas.md) · [Cursor and Kimi Code setup](docs/vibe/native-agents.md)

</details>

## Switch Macs

<table>
<tr>
<td valign="middle">

One device remembers up to four Macs. Confirm each Mac once when pairing.

On the Mac you want to use, choose Switch to this Mac from the menu bar or the app. You can also **customize the switching shortcut** in the connection and voice panel.

The device shows the name of the active Mac. Only that Mac receives dictation and Enter. Other paired Macs can still send task alerts.

</td>
<td width="36%"><img src="assets/brand/v110-real/two-macs.png" alt="One device between two laptops, connected to Studio Mac"></td>
</tr>
</table>

<details>
<summary>Choose a connection</summary>

- **Bluetooth** connects directly to a nearby Mac when the device cannot join Wi-Fi.
- **Wi-Fi** works when the device and Mac can reach each other on the same local network.
- **With both connected**, the Mac merges the audio streams and removes duplicates to reduce gaps when a connection falters.

[Wi-Fi setup and switching Macs](docs/vibe/connections.md) · [Dual-link audio](docs/vibe/voice-dual-link.md)

</details>

## Weather, focus timer and radio

- **Weather** — Choose a city in the app. Tap Settings to see current conditions, rain over the next six hours, air quality and a three-day forecast.
- **Focus timer** — Hold the lower button on the weather page, then tap Settings to start, pause or resume.
- **Radio** — Add stations to My stations in the app and save. Open Functions → Radio on the device. Tap Settings to change stations. Hold the upper button to dictate and release to resume the live stream.

Keep your Mac awake and the app running for dictation, alerts and radio. Online transcription, quota queries and radio use the Mac's internet connection. [Full controls and setup guide](docs/vibe/README.md)

*The desk scenes are illustrative renders. Device and Mac interfaces show sample data.*

## Development and contributions

The firmware targets ESP-IDF 5.5.3. The native Mac app uses Swift, SwiftUI and AppKit.

```bash
# Repository checks and host tests
./tools/validate.sh --static

# Full validation and merged firmware with ESP-IDF 5.5.3 activated
./tools/validate.sh

# Universal app, native tests, DMG and ZIP on macOS
bash macos/build.sh
```

[Packaging](docs/vibe/release.md) · [UI and memory design](docs/vibe/DESIGN.md) · [Contribute](.github/CONTRIBUTING.md) · [Support](.github/SUPPORT.md)

## Credits and license

Built on the official [FoloToy AI Passport](https://github.com/FoloToy/ai-passport)
firmware and BSP, with references from
[passport-os](https://github.com/manchunx7-bit/passport-os) and
[folo-ai-passport-voice](https://github.com/manchunx7-bit/folo-ai-passport-voice).
Agent adapters draw on [agent-notify](https://github.com/hellolib/agent-notify),
[agent-notify-dsh](https://github.com/wanfanggreat/agent-notify-dsh), and
[PeonPing](https://github.com/PeonPing/peon-ping).
Weather: [Open-Meteo](https://open-meteo.com/). Station search:
[Radio Browser](https://www.radio-browser.info/).

A community project, not an official FoloToy release. Project code is
[MIT licensed](LICENSE). Fonts, icons, and firmware dependencies retain their
respective licenses; release packages include third-party notices.
See [asset and license records](assets/README.md).

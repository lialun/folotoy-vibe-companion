**English** · [简体中文](README.md)

# Vibe Companion

**Hold to dictate on your Mac. When your AI finishes a task, the screen on your desk lights up.**

[Get the 1.1.0 firmware and Mac app](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0) · [Setup guide](docs/vibe/README.md) · [Community page](https://ai-passport.folotoy.cn/plays/2174/)

![Vibe Companion: voice input and AI quotas](assets/brand/vibe-companion-hero.png)

Bring remaining allowances and task alerts from everyday Agents such as Codex, Claude Code and OpenCode Go to AI Passport beside you. Express ideas with voice input and keep quotas and task status in view, so you can focus on the work in front of you.

## One companion for your multi-computer workflow

Use a computer at home, another at work, or two side by side. Vibe Companion remembers up to four paired computers with independent authorizations. Confirm each once; another approved computer can reconnect when the current session is released.

Press **Control + Option + K** on the computer you want to use to switch input there. Customize the shortcut or use the menu bar/app. Paired computers need no further device confirmation. A brief desktop notice and device wake-up confirm the switch while your input cursor stays in place.

Other paired computers can send Agent alerts too, with the source computer named on each notice. Alerts wait through recording and audio drain. Manage computer names, alert permissions and pairings under Device settings > Paired computers.

## Wi-Fi and Bluetooth for the way you work

Choose a connection for your home network, office LAN or a corporate environment where the device cannot join Wi-Fi. **Connect directly over Bluetooth when the device cannot use company Wi-Fi**, with voice input, Enter, Agent alerts and radio.

Either link supports full device communication. Connect both for complementary voice delivery. The device connection is separate from the computer's internet access, which supplies online speech recognition, radio and quota services.

## Two links working together, so you can keep speaking

Voice delivery has been reworked for a wider range of network conditions. Stronger short-term buffering and missing-audio recovery reduce interruptions from brief jitter and congestion, while recording takes priority in the audio workspace.

Send voice over Wi-Fi and Bluetooth at the same time. The computer merges the audio and removes duplicate copies. When one link briefly drops a packet, the other can fill the gap. If one disconnects, a usable surviving link can keep carrying your voice, reducing interruptions and missing speech.

Using only Wi-Fi or Bluetooth also benefits from short audio history and missing-block repair. Choose the connection that fits your office, home or other environment.
Dual-link voice requires both links to be connected and matching updated firmware and desktop software.

## A desktop app that keeps setup together

Discover and connect devices, configure voice input, integrate Agents and adjust everyday settings in one companion app. Keep the device beside you and manage it from your computer.

![Vibe Companion desktop app: connection and voice setup](assets/brand/vibe-companion-desktop.png)

## Keep your attention on creating

| The experience | What it brings you |
| --- | --- |
| More natural input | Use your voice to enter ideas on your computer and reduce long stretches of typing. |
| More continuous speech | Wi-Fi and Bluetooth back each other up, reducing the impact of brief packet loss or a single-link disconnection. |
| Easier multi-computer work | Reconnect between home and work, or switch two computers with a shortcut. |
| Less checking, timely alerts | Paired computers can send alerts identifying the source computer. |
| Allowances at a glance | See remaining allowances and reset times from your everyday Agents, updated automatically. |
| A fit for your workflow | Set up built-in integrations with a click, or connect your own Agent for alerts and quotas. |

![Quotas from multiple Agents](assets/brand/vibe-companion-quotas.png)

## Agent alerts and quotas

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

Install built-in integrations in the desktop app and reuse your existing Agent login. To connect your own Agent, copy the app's prompt and let your coding Agent add alert and quota callbacks.
Update the device firmware and every Mac to 1.1.0 together. [Set up Cursor and Kimi Code](docs/vibe/native-agents.md).
Fields depend on the data each Agent provides. Unavailable data is quietly skipped. [Agent integration](docs/vibe/agents.md) · [Quota guide](docs/vibe/quotas.md)

## More beside you

Focus with a Pomodoro timer, browse weather or enjoy the radio. Radio pauses for voice input and resumes afterward. Adjust appearance, city, stations and everyday settings in the desktop app.

## Start in three steps

1. **Upgrade both sides.** Install the latest firmware from the [FoloToy play page](https://ai-passport.folotoy.cn/plays/2174/) and upgrade the [desktop app](https://github.com/lialun/folotoy-vibe-companion/releases) on every Mac to the latest version together.
2. **Connect.** Choose Bluetooth or Wi-Fi, click Connect in the app, and confirm on the device.
3. **Enable.** Install Agent integrations. Follow the app's guide for voice input, audio and shortcut setup.

![Bluetooth and Wi-Fi connection](assets/brand/vibe-companion-connect.png)

[Installation and permissions](docs/vibe/install.md) · [Device connection](docs/vibe/connections.md) · [Features and buttons](docs/vibe/README.md)

The current desktop app supports macOS 13 and later on Apple Silicon and Intel. Speech recognition uses a compatible input method. Keep the computer awake and the app running; the computer fetches radio and online quota data.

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

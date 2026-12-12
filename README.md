[English](README.en.md) · **简体中文**

# Vibe 伴侣

**按住说话，Mac 打字。交给 AI 的任务做完了，桌边的小屏会亮起来。**

[下载 1.1.0 固件和 Mac App](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0) · [三步开始](#三步开始) · [查看玩法](https://ai-passport.folotoy.cn/plays/2174/)

![Vibe 伴侣：语音输入、额度管理](assets/brand/vibe-companion-hero.png)

把 Codex、Claude Code、OpenCode Go 等常用 Agent 的剩余额度与任务提醒，集中到桌边的 AI 护照上。用语音表达想法，用小屏掌握额度与任务状态，让注意力留给正在做的事。

## 一台伴侣，跟上你的多电脑工作流

家里一台、公司一台，或两台电脑同时开工，Vibe 伴侣都能跟着你切换。最多记住四台已配对电脑，首次确认后保留授权；原电脑释放连接后，另一台自动接续。

两台电脑并排使用时，在想输入的电脑上按 **Control + Option + K**，即可“切到本机”。快捷键可修改，也能从菜单栏或 App 切换。已配对电脑无需再次在设备上确认，电脑轻提示、设备自动亮屏，输入光标留在原位。

其他已配对电脑也能发送 Agent 提醒，弹窗标明来源电脑；录音和尾音发送期间暂缓提醒。电脑名称、提醒开关和配对记录，在 App“设备设置 → 已配对电脑”统一管理。

## Wi-Fi 与蓝牙，跟上你的使用环境

家庭网络、办公室局域网，或不便让设备接入 Wi-Fi 的企业网络，都能选择适合的连接方式。**设备连不上公司 Wi-Fi，也能通过蓝牙直接连接电脑**，使用语音输入、回车、Agent 提醒与收音机。

Wi-Fi 与蓝牙均支持完整设备通信；两条链路同时可用时，还能协同传输语音。设备连接与电脑上网相互独立，输入法语音识别、收音机和在线额度使用电脑的联网能力。

## 双链路协同，安心表达每一个想法

围绕多种网络条件重新优化语音传输：增强短时缓存与缺块恢复，减少抖动、临时拥堵造成的中断和漏音。语音优先使用音频缓存，连续表达更可靠。

Wi-Fi 与蓝牙同时传输语音，电脑自动合并、去重。一条链路短暂丢包，另一条就能补位；一条断开，只要另一条仍然可用，就能继续承载语音，减少中断与漏字。

只有 Wi-Fi 或蓝牙时，也有短时缓存与缺块补发。支持两种连接方式，更适配办公室、家中等不同环境。
启用双链路聚合需同时连接 Wi-Fi 和蓝牙，并使用配套的新版固件与桌面端。

## 配套桌面端，让连接与配置更直观

从设备发现、连接确认，到语音配置、Agent 接入，常用设置都集中在配套 App。设备放在手边，配置在电脑上完成。

![Vibe 伴侣桌面端：连接与语音配置](assets/brand/vibe-companion-desktop.png)

## 把注意力留给创作

| 核心体验 | 为你带来的改变 |
| --- | --- |
| 语音输入，表达更自然 | 用语音把想法输入电脑，减少长段文字输入的负担。 |
| 双链路聚合，表达更连贯 | Wi-Fi 与蓝牙互相补位，减少短暂丢包或单条链路中断对语音的影响。 |
| 多电脑切换，工作自然接续 | 家里与公司自动接续，两台电脑可用快捷键快速切换。 |
| 任务提醒，减少来回查看 | 多台已配对电脑都能发送提醒，设备显示来源电脑名称。 |
| 额度管理，余量一目了然 | 常用 Agent 的剩余额度与重置时间集中展示，自动更新。 |
| 自由接入，适配你的工作流 | 常用 Agent 一键集成，也能接入自己的 Agent，拓展提醒与额度展示。 |

![多款 Agent 额度展示](assets/brand/vibe-companion-quotas.png)

## Agent 提醒与额度

| Agent | 提醒 | 额度 |
| --- | --- | --- |
| Codex | 完成、审批、支持工具 Hook 的提问 | 复用已有登录，展示账户提供的额度窗口 |
| Claude Code | 完成、审批、提问 | 从状态栏回调采集五小时／每周额度 |
| OpenCode | 完成、审批、提问、失败 | Go 套餐五小时／每周／每月额度 |
| Antigravity | IDE／CLI 任务提醒，事件范围见文档 | 复用已有登录，独立定时查询额度 |
| Cursor（开发版） | IDE 完成、出错 | 复用桌面登录，读取套餐比例与重置时间 |
| Kimi Code（开发版） | 原生插件完成、审批、出错 | 有效 CLI 登录或已有 Key 的原生套餐额度 |
| DeepSeek Harness | 完成、审批、提问 | 原生账户或已有 API Key 的独立币种余额 |
| ZCode、Gemini CLI、Qwen Code | 支持内置提醒集成，事件范围见文档 | 可通过支持查询的适配器接入真实额度 |
| 自己的 Agent | 支持本机回调的任务提醒 | 支持百分比、多个窗口、模型额度或金额余额 |

在桌面端安装常用 Agent 集成，沿用已有登录。想接入自己的 Agent，复制 App 内的提示词交给大模型，完成提醒与额度回调适配。
请将设备固件和各台 Mac 的桌面端一起更新至 1.1.0。[Cursor 和 Kimi Code 接入说明](docs/vibe/native-agents.zh_CN.md)。
具体字段取决于 Agent 提供的数据，获取不到时安静跳过。[查看接入说明](docs/vibe/agents.zh_CN.md) · [额度说明](docs/vibe/quotas.zh_CN.md)

## 不止工作提醒

番茄钟帮你专注，天气随手可看，收音机陪你休息。语音输入时电台暂停，结束后自动恢复。外观、城市、电台和日常设置都能在桌面 App 调整。

## 三步开始

1. **配套升级。** 从 [FoloToy 玩法页](https://ai-passport.folotoy.cn/plays/2174/) 安装最新版设备固件，同时将各台 Mac 的[桌面 App](https://github.com/lialun/folotoy-vibe-companion/releases) 升级至最新版。
2. **连接。** 选择蓝牙或 Wi-Fi，在电脑点击设备“连接”，再在设备上按键确认。
3. **开启。** 安装 Agent 集成；语音输入按 App 内引导完成音频和快捷键设置。

![蓝牙与 Wi-Fi 连接](assets/brand/vibe-companion-connect.png)

[安装与授权](docs/vibe/install.zh_CN.md) · [设备连接](docs/vibe/connections.zh_CN.md) · [功能与按键](docs/vibe/README.zh_CN.md)

当前桌面端支持 macOS 13 及以上，兼容 Apple Silicon 和 Intel。语音识别由兼容的输入法提供。使用时保持电脑唤醒、App 运行；收音机和在线额度由电脑联网获取。

## 开发与贡献

固件使用 **ESP-IDF 5.5.3**，客户端使用 **Swift、SwiftUI 和 AppKit**，不打包 Electron。

```bash
# 仓库检查与主机测试，不需要设备
./tools/validate.sh --static

# 完整验证与合并固件构建；先激活 ESP-IDF 5.5.3
./tools/validate.sh

# macOS 通用 App、原生测试、DMG 和 ZIP；在 Mac 上运行
bash macos/build.sh
```

[构建与打包](docs/vibe/release.zh_CN.md) ·
[交互、UI 与内存规范](docs/vibe/DESIGN.zh_CN.md) ·
[参与贡献](.github/CONTRIBUTING.zh_CN.md) · [反馈问题](.github/SUPPORT.zh_CN.md)

## 致谢与许可

基于官方 [FoloToy AI Passport](https://github.com/FoloToy/ai-passport) 固件及 BSP，参考
[passport-os](https://github.com/manchunx7-bit/passport-os) 和
[folo-ai-passport-voice](https://github.com/manchunx7-bit/folo-ai-passport-voice)。
Agent 接入参考 [agent-notify](https://github.com/hellolib/agent-notify)、
[agent-notify-dsh](https://github.com/wanfanggreat/agent-notify-dsh) 和
[PeonPing](https://github.com/PeonPing/peon-ping)。天气来自
[Open-Meteo](https://open-meteo.com/)，电台搜索使用
[Radio Browser](https://www.radio-browser.info/)。

这是社区项目，并非 FoloToy 官方发行版。项目代码采用 [MIT 许可](LICENSE)，
字体、图标和固件依赖保留各自许可，发行包附带第三方声明。
详见[素材与许可记录](assets/README.zh_CN.md)。

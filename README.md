[English](README.en.md) · **简体中文**

# Vibe 伴侣 · 为 Vibe Coding 而生

> ⚠️ **使用前必须安装 Vibe 伴侣 Mac 桌面客户端，仅刷入固件无法使用核心功能。**
>
> 支持 macOS 13 及以上版本 · [下载桌面客户端](https://github.com/lialun/folotoy-vibe-companion/releases/latest)

**语音输入、Coding Agent 任务提醒、AI 额度监控，一台设备搞定。**

#### 🎙️ 用语音编程

说出你的开发需求、设计思路和修改意见，支持微信输入法、豆包输入法等主流语音输入工具。

#### 📶 蓝牙 + Wi-Fi 双路传输

专为复杂办公网络环境设计。

- 公司 Wi-Fi 有接入限制？蓝牙直连，无需配网。
- 办公网络开启了设备隔离？仍可使用蓝牙传输语音。
- 无线信号不稳定？蓝牙与 Wi-Fi 同时传输，自动去重、互补丢帧。

**四组弱网实测，4,243 帧语音全部送达，零丢帧、零播放中断。**

#### 🔔 Coding Agent 任务提醒

支持 10 款主流 Coding Agent，也支持自定义接入。任务完成、等待审批、需要你回答问题时，设备主动亮屏提醒。

#### 📊 AI 额度监控

集中展示多个 AI 服务的剩余额度、账户余额和重置时间。

#### 💻 多台 Mac，一台伴侣

最多配对四台 Mac，快速切换语音输入目标，同时接收其他电脑的任务提醒。

![桌边的 AI Passport 显示来自 Studio Mac 的 Codex 任务完成提醒](assets/brand/v110-real/desk.png)

**老用户请先更新 Mac 客户端。** 设备没有“系统更新”入口时，请按[USB 分段迁移指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/release.zh_CN.md)升级，避免完整刷机清除配置和配对。

## 第一次使用

支持 macOS 13 及以上版本，兼容 Apple Silicon 和 Intel Mac。

1. **安装客户端和固件。** 打开 [GitHub 发布页](https://github.com/lialun/folotoy-vibe-companion/releases/latest)下载并安装 Mac 客户端。新设备按[官方社区页面](https://ai-passport.folotoy.cn/plays/2174/)提示安装固件。
2. **连接设备。** 蓝牙和 Wi-Fi 都可以单独使用，也可以同时连接。两者都连上时，语音会通过两条路径传输，一路丢失的片段可以由另一路补上。在客户端点“连接”，首次连接时在设备上确认电脑名称。
3. **按需授权和配置。** 按客户端提示允许蓝牙或局域网访问。要用语音输入，再按[设置指南](docs/vibe/install.zh_CN.md)配置音频、输入法和辅助功能权限。只用 Agent 提醒和额度时可以跳过语音设置。
4. **接入 Agent。** 在客户端打开“Agent 提醒”，选择常用的 Agent 并安装集成。接入后，设备就能接收任务提醒，并显示该服务提供的额度或余额。

<details>
<summary>查看 Mac 客户端的 Agent 设置界面</summary>

![Mac 客户端的 Agent 提醒页面，显示各项集成与安装状态](assets/brand/v110-real/agents.png)

[Agent 接入指南](docs/vibe/agents.zh_CN.md) · [接入自己的 Agent](docs/vibe/agents-custom.zh_CN.md)

</details>

## 语音输入与任务提醒

<table>
<tr>
<td width="36%"><img src="assets/brand/v110-real/dictation.png" alt="按住设备上键，屏幕显示正在输入和录音时长"></td>
<td valign="middle">

**按住说话**

在 Mac 上选中输入框，按住设备上键说话，松开结束。文字由 Mac 上的输入法识别，短按下键可发送回车。

**接收任务提醒**

任务完成、需要审批或等待回答时，设备会亮屏并显示电脑名称、Agent 和提醒内容。需要审批时，回到对应应用处理。

**熄屏待机**

熄屏后保留已连接的蓝牙和 Wi-Fi，减少重复通信。提醒结束后，设备自动回到待机状态。

</td>
</tr>
</table>

## 查看额度

设备首页会轮播剩余额度、重置时间和账户余额。短按最下方的设置键可以翻页。不同服务提供的数据和提醒类型各有不同。

<p align="center">
  <img width="30%" src="assets/brand/v110-real/codex.png" alt="Codex 每周剩余额度与重置时间">
  <img width="30%" src="assets/brand/v110-real/claude.png" alt="Claude Code 五小时与每周额度">
  <img width="30%" src="assets/brand/v110-real/dsh.png" alt="DeepSeek 分币种余额">
</p>

<details>
<summary>查看支持的 Agent、提醒类型和额度来源</summary>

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

[额度说明](docs/vibe/quotas.zh_CN.md) · [Cursor 与 Kimi Code 接入](docs/vibe/native-agents.zh_CN.md)

</details>

## 切换电脑

<table>
<tr>
<td valign="middle">

一台设备最多记住四台 Mac，每台只需首次配对时确认。

在想用的 Mac 上，从菜单栏或客户端选择“切到本机”。也可以在“连接与语音”里**自定义切换快捷键**。

切换成功后，设备会显示当前电脑名称。语音和回车只发给当前电脑，其他已配对的 Mac 仍可发送任务提醒。

</td>
<td width="36%"><img src="assets/brand/v110-real/two-macs.png" alt="两台 Mac 之间的设备显示已连接 Studio Mac"></td>
</tr>
</table>

<details>
<summary>选择连接方式</summary>

- **蓝牙**适合设备不方便加入 Wi-Fi 的场合，可以直接连接附近的 Mac。
- **Wi-Fi** 适合设备和 Mac 在同一局域网、能互相访问的环境。
- **同时连接**时，Mac 会把两路语音合并、去重，减少网络波动造成的漏音。

[配网与切换电脑](docs/vibe/connections.zh_CN.md) · [双路语音说明](docs/vibe/voice-dual-link.zh_CN.md)

</details>

## 查看天气、使用番茄钟和收听电台

- **天气** — 在客户端选择城市，短按设备设置键翻页，查看当前天气、未来六小时降雨、空气质量和三日预报。
- **番茄钟** — 在天气页长按下键进入番茄钟，短按设置键开始、暂停或继续计时。
- **收音机** — 在客户端把电台加入“我的电台”并保存，在设备上打开“功能 → 收音机”。短按设置键换台，按住上键说话时电台暂停，松开后恢复直播。

使用语音、任务提醒和收音机时，请保持 Mac 唤醒、客户端运行。在线语音识别、额度查询和电台需要 Mac 联网。[查看完整操作指南](docs/vibe/README.zh_CN.md)

*桌面场景为写实示意图，设备和客户端界面使用示例数据。*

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

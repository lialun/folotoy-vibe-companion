**简体中文** · [English](release-notes.md)

# Vibe 伴侣 v1.1.0

把 FoloToy AI Passport 变成 Mac 的无线语音输入器。按住说话，松手结束。Codex、Claude Code 等 Agent 完成任务或需要你处理时，设备会亮屏提醒。剩余额度和重置时间也能直接在设备上查看。

![桌边的 Vibe 伴侣显示 Codex 任务完成提醒](https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/main/assets/brand/v110-real/desk.png)

*桌面场景为写实示意图，界面使用示例数据。*

**[下载设备固件](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/FoloToy-AI-Passport-full.bin) · [Mac DMG](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.dmg) · [Mac ZIP](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.zip) · [安装指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.zh_CN.md)**

## 1.1.0 的变化

- **熄屏也能等消息。** 保留已连接的 Wi-Fi 和蓝牙，空闲时减少重复通信和无效重连。新任务提醒会点亮屏幕，提醒结束后自动回到待机。
- **给语音和电台留出更多内存。** 录音与电台分时复用缓冲区，电台列表按实际内容存储，配网和传输时也减少了临时占用。
- **自己的 Agent，按需接入。** 在 Mac 上可选仅提醒、仅额度或两者都要。新版接入助手可先检查连接和数据格式，调试时不打扰手边的设备。

## 一台伴侣，最多记住四台 Mac

在目标 Mac 的菜单栏点「切到本机」，或使用自定义快捷键。公司网络不方便接入时，蓝牙可以单独用。两路都连上时，Wi-Fi 和蓝牙互相补上漏掉的语音片段。首页还能轮播常用 Agent 的剩余额度和重置时间，少开几个用量页面。

## 开始使用

支持 macOS 13 及以上版本，兼容 Apple Silicon 和 Intel Mac。

1. **安装固件和客户端。** 打开 [Vibe 伴侣固件页](https://ai-passport.folotoy.cn/plays/2174/)，按网页提示安装固件。再从 [GitHub Releases](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0) 下载并安装 Mac 客户端。
2. **连接设备。** 蓝牙和 Wi-Fi 都可以单独使用，也可以同时连接。两者都连上时，语音会通过两条路径传输，一路丢失的片段可以由另一路补上。在客户端点“连接”，首次连接时在设备上确认电脑名称。
3. **按需授权和配置。** 按客户端提示允许蓝牙或局域网访问。要用语音输入，再按[设置指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.zh_CN.md)配置音频、输入法和辅助功能权限。只用 Agent 提醒和额度时可以跳过语音设置。
4. **接入 Agent。** 在客户端打开“Agent 提醒”，选择常用的 Agent 并安装集成。接入后，设备就能接收任务提醒，并显示该服务提供的额度或余额。

完整安装固件可能重置配对和设置，请先记下重要配置。Mac 客户端采用 ad-hoc 签名，未经 Apple 公证。

从源码构建可运行 `./tools/validate.sh --firmware` 生成合并固件，运行 `bash macos/build.sh` 生成 Mac 通用版。下载文件可用 `SHA256SUMS.txt` 核对。

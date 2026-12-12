**简体中文** · [English](release-notes.md)

# Vibe 伴侣 v1.1.0

**按住说需求，松手看文字。AI 做完了，桌边亮屏提醒你。**

把光标放进 Codex 或 Claude Code，按住上键说「把这页改成深色模式」，松手核对文字，短按下键发送。接下来尽管去做别的事。任务完成或需要你确认时，抬眼就能看到是哪台 Mac 在等你。

<img src="https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/v1.1.0/assets/brand/v110/1-voice.png" width="100" alt="按住说话，Mac 打字"> <img src="https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/v1.1.0/assets/brand/v110/2-alerts.png" width="100" alt="任务完成，抬眼就知"> <img src="https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/v1.1.0/assets/brand/v110/3-quota.png" width="100" alt="AI 额度还剩多少"> <img src="https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/v1.1.0/assets/brand/v110/4-switch.png" width="100" alt="多台 Mac 一键切换"> <img src="https://raw.githubusercontent.com/lialun/folotoy-vibe-companion/v1.1.0/assets/brand/v110/5-dual.png" width="100" alt="语音双路互相补位">

*功能插画。语音转写由 Mac 上的兼容输入法完成。*

**[下载设备固件](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/FoloToy-AI-Passport-full.bin) · [Mac DMG](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.dmg) · [Mac ZIP](https://github.com/lialun/folotoy-vibe-companion/releases/download/v1.1.0/VibeCompanion-1.1.0-macOS.zip) · [安装指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.zh_CN.md)**

## 1.1.0 的变化

- **熄屏也能等消息。** 保留已连接的 Wi-Fi 和蓝牙，空闲时减少重复通信和无效重连。新任务提醒会点亮屏幕，提醒结束后自动回到待机。
- **给语音和电台留出更多内存。** 录音与电台分时复用缓冲区，电台列表按实际内容存储，配网和传输时也减少了临时占用。
- **自己的 Agent，按需接入。** 在 Mac 上可选仅提醒、仅额度或两者都要。新版接入助手可先检查连接和数据格式，调试时不打扰手边的设备。

## 一台伴侣，最多记住四台 Mac

在目标 Mac 按 **Control + Option + K** 切换输入。公司网络不方便接入时，蓝牙可以单独用。两路都连上时，Wi-Fi 和蓝牙互相补上漏掉的语音片段。首页还能轮播常用 Agent 的剩余额度和重置时间，少开几个用量页面。

## 开始使用

1. 请将设备和各台 Mac 一起升级到 **1.1.0**。用 USB 数据线连接设备，在[官方刷机工具](https://ai-passport.folotoy.cn/tools/web-flasher/)选择安装本地固件，将本页的 `FoloToy-AI-Passport-full.bin` 从 `0x0` 写入。完整刷机可能清除设置和配对，请先记下重要配置。
2. macOS 13 及以上的 Apple Silicon 和 Intel Mac 均可使用。下载 DMG 或 ZIP，退出旧版后替换“应用程序”中的 App。应用采用 ad-hoc 签名，未经 Apple 公证。首次打开或更新权限请参考[安装指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/install.zh_CN.md)。
3. 在 App 点「连接」，核对电脑名后按设备上键。只想接收提醒，可直接安装 [Agent 集成](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.0/docs/vibe/agents.zh_CN.md)。想用语音，再配置 BlackHole 2ch、兼容输入法和辅助功能权限。

从源码构建可运行 `./tools/validate.sh --firmware` 生成合并固件，运行 `bash macos/build.sh` 生成 Mac 通用版。下载文件可用 `SHA256SUMS.txt` 核对。

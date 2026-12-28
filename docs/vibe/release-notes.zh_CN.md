**简体中文** · [English](release-notes.md)

# Vibe 伴侣 v1.1.3

本次同时更新 Mac 客户端和设备固件。请先更新 Mac，再按设备当前版本选择升级方式。

## 如何升级

1. **Mac 客户端**　支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac。使用公开版 1.1.2 或更早版本时，退出旧版，下载 DMG 或 ZIP，在“应用程序”原位替换，保留原应用名。沿用固定签名，未经 Apple 公证。若系统要求重新授权，请按[安装指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/install.zh_CN.md)操作。
2. **设备已有“系统更新”**　[官方社区](https://ai-passport.folotoy.cn/plays/2174/)上线新版后，长按设置键，进入“设备设置 → 系统更新”。设备连接 Wi-Fi、电量超过 50% 时，退出电台、暂停专注，按两次设置键确认安装。安装时保持供电，蓝牙会暂时断开。
3. **旧版 Vibe 没有该入口**　使用本次发布的 `Vibe-USB-migration.zip`，按[分段迁移指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.3/docs/vibe/release.zh_CN.md)核对兼容性。请勿擦除全片。完整镜像 `FoloToy-AI-Passport-full.bin` 用于首次安装，直接覆盖已有设备可能重置配对和配置。

## 更新内容

- **设备更新由你确认。** Mac 在连接时及持续连接每 12 小时检查一次。状态栏和“更多功能 → 设备设置”会提示新版。检查期间保留蓝牙和语音，确认后才下载。支持断点续传、错误提示、签名校验和首次启动失败回滚。
- **Mac 自动升级。** 点击左下角版本号可检查更新或调整设置。默认先访问 GitHub，连接失败后使用第三方 GH-Proxy。校验清单和安装包签名，等待空闲时重启。
- **连续语音更完整。** 快速松开再按时保留前一段尾音。遇到蓝牙拥塞时，利用已收到的语音反馈减少重复传输。

## 验证范围

已在实机验证纯蓝牙、双链路、待机后录音及连续按键。设备升级、断线续传和回滚使用隔离测试源验证。社区版本独立审核，GitHub 发版后设备可能暂时查不到新版。

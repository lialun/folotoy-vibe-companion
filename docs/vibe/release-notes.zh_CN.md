**简体中文** · [English](release-notes.md)

# Vibe 伴侣 v1.1.1

**本次仅更新 Mac 客户端。设备固件沿用 [v1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0)，已安装该固件的设备无需重新刷机。**

## 减少 Codex 任务完成误报

伴侣会核对会话和轮次，过滤后台建议、自动审核、目标自动续跑和子任务发出的完成事件。重复收到同一轮的完成回调时，只提醒一次。重启伴侣会清空最近 128 个完成轮次的去重记录。

如果会话记录缺失、写入延迟或无法识别，伴侣可能跳过真实的完成提醒。请以 Codex 中的任务状态为准。审批和提问继续独立处理。

## 更新方法

1. 下载 DMG 或 ZIP，并用 `SHA256SUMS.txt` 核对文件。支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac。
2. 退出伴侣，替换“应用程序”中的旧版并重新打开。启动时会更新提醒助手，已有的 Codex 集成可以保留。
3. 应用采用临时签名，未经 Apple 公证。若 macOS 提示，请确认打开或重新授权。详见[安装指南](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.1/docs/vibe/install.zh_CN.md)和[提醒说明](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.1/docs/vibe/agents.zh_CN.md)。

本地验证覆盖通用安装包、原生 Hook 进程、重复回调和音频播放。尚未验证全新系统安装、Intel 实机运行和设备端提醒。

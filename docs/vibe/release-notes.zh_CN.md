**简体中文** · [English](release-notes.md)

# Vibe 伴侣 v1.0.7

**本次仅更新 Mac 桌面端。设备继续使用 [1.0.4 固件](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.0.4)，无需重新刷机。**

## 修复 Codex 审批误报

多个对话同时运行时，Codex 可能在自动审核开始前就发出权限请求。伴侣现在会过滤子任务回调，并核对当前会话和轮次的审核方，避免将自动审核显示为“等待审批”。提问和任务完成仍会独立提醒。伴侣不会替你批准请求，也不会更改 Codex 的权限设置。

若无法确认请求需要人工处理，伴侣会保持静默。自动审核后来转交人工时，如果 Codex 没有再发出事件，伴侣可能漏报。请以 Codex 内的待办为准。

## 更新方法

1. 下载 DMG 或 ZIP，任选其一。通用版支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac。可用 `SHA256SUMS.txt` 核对文件。
2. 退出旧版伴侣，替换“应用程序”中的 App，再打开新版。启动时会自动更新已安装的提醒助手，无需重新安装 Codex 集成。
3. 本版采用 ad-hoc 签名，未经 Apple 公证。如 macOS 提示，请重新确认启动或相关权限。详见[安装说明](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.7/docs/vibe/install.zh_CN.md)和[提醒机制](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.7/docs/vibe/agents.zh_CN.md)。

## 构建与验证

运行 `bash macos/build.sh` 构建通用版并执行原生测试，运行 `./tools/validate.sh` 完成仓库验证。测试覆盖自动审核、人工审批、子任务及跨轮次回调。真实人工审批、全新系统安装、Intel 真机运行和设备端提示音与亮屏仍待验证。

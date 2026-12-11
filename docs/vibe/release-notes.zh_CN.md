[English](release-notes.md) · **简体中文**

# Vibe 伴侣 v1.0.6

**语音输入、Agent 提醒、额度管理，多台电脑快捷切换。**

本次仅更新桌面端，修复 Antigravity 子任务误提醒与同轮重复推送。

## 本次更新

- **Antigravity**：发送完成或失败提醒前核验主会话的用户轮次，过滤子任务 Stop。同一轮延迟重复回调只提醒一次；相同提示词的新用户轮次仍独立提醒。
- **DeepSeek Harness**：无法读取主 Agent 列表时不再默认放行，避免将子任务事件误当作主任务提醒。
- **其他 Agent**：逐个核查完成事件与父会话过滤；新版 Codex 原生区分 Stop／SubagentStop，保持原逻辑，不做旧版兼容。
- 保留语音输入、既有 Agent 提醒与额度管理，以及最多四台电脑切换。Wi-Fi 和蓝牙继续支持独立使用与协同传输。

## 升级与使用

**将 Mac 桌面端升级到 1.0.6，设备继续使用 1.0.4 固件，无需刷机。本次不发布新固件；设备若早于 1.0.4，请先安装上一版发布的 1.0.4 固件。**

退出旧版桌面应用，用 DMG 或 ZIP 内的通用应用替换后重新启动。Antigravity 既有 helper 会随桌面启动更新，无需增加 Hook。DSH 需要在伴侣的集成设置中准备新版插件，在 DSH 内更新并重新加载；仅更新桌面应用不会替换 DSH 已安装的插件副本。

软件使用免费 ad-hoc 签名，未经 Apple 公证；系统若要求，请重新确认启动或辅助功能／本地网络权限。详见 [安装说明](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.6/docs/vibe/install.zh_CN.md)和 [Agent 接入与检查结果](https://github.com/lialun/folotoy-vibe-companion/blob/v1.0.6/docs/vibe/agents.zh_CN.md)。

## 验证与限制

- 完整仓库检查、通用 arm64/x86_64 构建、真实 Hook 子进程、本机认证 IPC、子任务隔离、延迟写盘和超过三秒的重复回调测试通过，并验证安装包及原有音频／网络回归。
- Antigravity 会话读取在后台进行，有读取量、时限及重试上限，不增加设备内存占用。无法核实身份或轮次时跳过提醒。
- 如果 Antigravity 只报告仍在等待子任务，却不再发送主任务最终 Stop，仍可能漏提醒；其他 Stop Hook 在之后要求继续运行时，也可能出现提前提醒。
- 实际多 Agent 会话、其他 Agent 的逐个真实账号验收及 Intel 真机运行仍待验证；源码与样本检查不等于真实客户端验收。安装后已确认桌面应用启动并重新连接设备。

## 源码构建

运行 `bash macos/build.sh` 构建通用桌面包并执行原生测试，运行 `./tools/validate.sh` 执行完整检查。用 `SHA256SUMS.txt` 校验下载；此 Release 仅含桌面资源。

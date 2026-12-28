[English](publication.md) · **简体中文**

# v1.1.4 发布素材

本文件集中维护发布文案、图片与表述边界。线上发布状态以 GitHub Release 和固件网站的实际页面为准。

## Vibe 伴侣 · 为 Vibe Coding 而生

[GitHub 发布说明](release-notes.zh_CN.md) · [社区介绍、操作步骤与更新日志](community-copy.zh_CN.md)

玩法 2174 在横排列表里的封面宽约 100 像素。以下五张功能示意图均为 1200 × 1600，按顺序使用，第一张为封面。

<img src="../../assets/brand/v113/1-voice.png" width="100" alt="语音编程">
<img src="../../assets/brand/v113/2-dual.png" width="100" alt="蓝牙和 Wi-Fi 双路传输">
<img src="../../assets/brand/v113/3-alerts.png" width="100" alt="Coding Agent 任务提醒">
<img src="../../assets/brand/v113/4-quota.png" width="100" alt="AI 额度">
<img src="../../assets/brand/v113/5-mac.png" width="100" alt="桌面端的连接和语音设置">

前四张是功能插画，第五张展示 桌面端的实际界面，使用示例数据。README 中的三张场景图单独使用。

## 表述边界

- 多电脑切换发生在已授权的 Mac 之间，一次由一台电脑接收输入；切换需等待相关操作空闲。不是同时向多台电脑输入。
- 双链路用于设备与当前电脑之间的语音传输，可协同、补缺、去重；不等于替代电脑互联网连接，也不保证两条链路都失效时继续工作。
- Codex、Antigravity、OpenCode Go、DeepSeek Harness 的独立定时查询需原有登录和对应服务就绪。Claude Code 随使用更新；不能写成所有 Agent 装好就能独立轮询。
- 额度是来源实际提供的剩余信息，不是用本地 token 消耗推算的额度。不同币种分别展示。
- 升级插件后可能需要重载服务。已有自定义 Agent 适配器需应用新版接入提示词，不会随伴侣更新被自动改写。

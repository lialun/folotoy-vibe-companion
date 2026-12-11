[English](native-agents.md) · **简体中文**

# Cursor 与 Kimi Code 接入

此接入从桌面端 1.0.5 起提供；设备继续使用现有 1.0.4 固件，无需为此刷入新固件。

这两个桌面适配器复用已发布固件的自定义 Agent 提醒和额度协议，不增加固件任务、队列、字库或缓存容量；来源数量与多段样本内存预算继续有界。

## Cursor

在“Agent 提醒 → Cursor”安装集成。伴侣向 `~/.cursor/hooks.json` 合并一个原生 `stop` 命令，保留其他字段和处理器；格式损坏或版本未知时不改写。移除只删除伴侣自己的命令，私有备份沿用已有安装规则。伴侣从启动环境继承 `CURSOR_CONFIG_DIR` 时，可用它覆盖 Hooks 目录。

只有 `status: completed` 和 `status: error` 产生提醒。取消、未知状态、子任务和普通文件编辑不提醒。会话与轮次标识仅作元数据，不转发提示词、回答正文或会话记录。本次不宣称支持审批／提问回调或远程云端事件。

额度复用 Cursor 桌面登录：只读打开其 SQLite 状态库，仅查询 `cursorAuth/accessToken`，不复制整个数据库，也不导入浏览器 Cookie。支持明文 JWT 与 `cursor-safe-storage:v1:` 加密会话；后者使用原生 **Cursor Safe Storage** 钥匙串项。后台读取关闭认证 UI；需要确认时，请手动点“刷新额度”，在系统提示中授权。成功查询后复查凭据原文，无需再次请求钥匙串授权。

请求只发往 `https://cursor.com/api/usage-summary`，保留接口提供的 Included／Auto／API 比例、账期重置时间及适用的个人／团队池回退。这是官方站点的 Dashboard 接口，不承诺公开 API 的长期稳定性；缺失或异常数据不补成满额或零。

## Kimi Code

点击“准备插件”，再点“复制安装命令”。在 Kimi Code 中执行该命令，确认本地来源后运行 `/reload` 或开启新会话。命令为 `/plugins install` 加绝对目录路径，不额外加引号；当前原生解析器会拼回其余路径参数，包含 `Application Support` 中的普通空格。

准备的 `kimi.plugin.json` 只订阅 `Stop`、`PermissionRequest`、`StopFailure`。续接回合、取消和子任务不提醒；每个命令设两秒宿主超时，helper 的输入读取也有界。不安装外部日志监听器或 LaunchAgent。

准备文件不等于安装成功。伴侣只读检查当前第一版 `$KIMI_CODE_HOME/plugins/installed.json`、插件启用状态和实际托管 manifest，不改写 Kimi 的 TOML、登记文件或托管副本。现有定时器在后台检查原生配置元数据；安装／禁用／移除后会触发重新检测，唤醒运行时通常十秒内更新。Kimi 正在运行的会话仍可能需要 `/reload`。更新 manifest 后需重新安装准备目录，卸载则在 `/plugins` 中禁用或移除。

额度使用当前中国区 CLI 的 `~/.kimi-code/credentials/kimi-code.json`（可由 `KIMI_CODE_HOME` 覆盖），请求 `GET https://api.kimi.com/coding/v1/usages`。凭据只读，要求属于当前用户且权限私有；伴侣不续期 CLI token、不改写登录文件，也不创建 Agent 的设备身份。token 过期时由 Agent 更新其自身登录。

也支持伴侣启动环境中已有的 `KIMI_CODE_API_KEY`。显式 Key 模式下，`KIMI_CODE_BASE_URL` 只接受规范的 `https://api.kimi.com/coding/v1` 或 `https://api.kimi.ai/coding/v1`。CLI OAuth 不发往覆盖地址或其他区域；不查询第三方中转站。这里展示 Kimi Code 套餐额度，不是 Moonshot 按量余额。

五小时、每周和每月 Total 分别展示；月度 Code 占比不作为另一份独立额度。旧计数窗口沿用其报告的时长；同一重置窗口内，矛盾的零比例不能盖过明确的耗尽计数。缺失窗口不显示。

## 生命周期、隐私与限制

检测到安装后首次查询，随后每五分钟刷新，不依赖对话；重复配置不重复采集，重连不绕过错误退避。休眠和移除取消工作并隔离迟到响应，手动刷新可重试认证。HTTP 有总时限和 128 KiB 响应上限，不跟随重定向，不使用 Cookie／凭据存储，并有界处理 Retry-After。登录失效或账号变化会清理对应样本。账号标识哈希后才发送，凭据和响应正文不写日志。

若 Agent 的配置目录依赖 Finder 未继承的环境变量，需以相同覆盖环境启动伴侣。这一版面向当前原生客户端约定，不宣称支持旧版 Kimi Wire-only 客户端或其他 Cursor 登录存储位置。

## 复用与验证

- [CodexBar，MIT](https://github.com/steipete/CodexBar/tree/d4cbf1187d37fa947095c7ae920ceca71081dca0)：参考 Cursor 认证／OSCrypt，以及 Kimi 额度结构和生命周期。
- [AgentMeter，MIT](https://github.com/fdtorres1/AgentMeter/tree/34688430cc1fa430607246357fa7c175f5440f99)：参考 Cursor 汇总、套餐和额度池映射。
- [Cursor Hooks](https://cursor.com/docs/hooks)、[Kimi Hooks](https://www.kimi.com/code/docs/en/kimi-code-cli/customization/hooks.html)与[原生插件](https://www.kimi.com/code/docs/en/kimi-code-cli/customization/plugins.html)。

完整许可由 `tools/package_notices.py` 打包。测试使用隔离目录、合成私有凭据、加密 token、本机真实 HTTP 服务和打包后的真实 Hook 子进程；`macos/build.sh` 还将 Swift 生成的提醒与额度向量交给未修改的生产固件 C 解析器验证，覆盖配置保留、实际登记与仅准备文件的区别、取消、账号隔离、认证 UI 控制、损坏／超大数据及超时。这些检查不冒充本机真实 Cursor／Kimi 安装、钥匙串授权或真实账户验收。

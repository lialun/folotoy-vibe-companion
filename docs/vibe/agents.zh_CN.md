[English](agents.md) · **简体中文**

# Agent 通知

Vibe 伴侣接收本机 Agent 的生命周期事件，向配对设备发送简短提醒。
设备亮屏、显示 Agent 和事件，并播放现有提示音。语音优先，无需云端推送账号。

## 集成范围

| Agent | 接入方式 | 配置的事件 |
| --- | --- | --- |
| Codex | 用户命令 Hook | Stop、PermissionRequest，以及实际提供回调的仅匹配提问工具的 PreToolUse |
| Claude Code | 用户命令 Hook | Stop、PermissionRequest、提问工具 PreToolUse、MCP 交互请求 Notification |
| OpenCode 2 | 原生 V2 服务端插件 | 执行完成／失败、审批请求、表单创建 |
| DeepSeek Harness | 原生 Cordis 插件包 | 本轮停止、审批请求、用户问题、错误 |
| ZCode | hooks.enabled + hooks.events | Stop、PermissionRequest |
| Gemini CLI | 用户命令 Hook | AfterAgent、Notification(ToolPermission) |
| Qwen Code | 用户命令 Hook | Stop、PermissionRequest、支持的提问工具 PreToolUse |
| Antigravity IDE 和 CLI | 共用用户命令 Hook | Stop，区分完成和出错 |
| Cursor IDE | 原生 hooks.json 命令 | stop：完成／出错，过滤取消 |
| Kimi Code | 原生本地插件 | Stop、PermissionRequest、StopFailure |

这是适配器能力，不代表所有版本、所有入口已经通过端到端实测。客户端区分检测到、
已安装和实际收到事件。Gemini、ZCode 暂未配置通用的结构化提问回调。Codex 的工具
Hook 可能存在覆盖例外。Stop 只报告自身停止边界，其他插件仍可能让 Agent 继续工作。
首条提醒立即转发；同一 Agent、同一已知会话，首条之后一秒内的其他类型提醒也忽略，
忽略事件不延长这个窗口。不同 Agent／会话互不影响，缺少会话标识时不做会话合并。
保留原有三秒精确事件重试去重，电脑端记录有界。不保存延迟候选，不依赖取消回调。
普通工具成功／失败、泛化的空闲、启动和已处理事件均不产生提醒。

详见 [Cursor 与 Kimi Code](native-agents.zh_CN.md)：安装、额度读取、Cursor 手动授权与验证限制。Kimi 仅准备文件不代表已安装，需在原生插件管理中启用。

## Codex 完成提醒

[隐藏任务也可能触发 Stop](https://github.com/openai/codex/issues/56795)。助手核对本机会话文件首行
`session_meta` 和最近的 `task_started`，只接受会话和轮次均匹配的桌面或 CLI 交互主任务。
有轮次来源时，只接受手动输入、编辑消息和恢复中断任务。旧版缺少来源字段时仍须匹配交互会话和轮次。
后台建议、自动审核、目标自动续跑及无法核实的完成事件保持静默。助手不会把会话文件内容发给设备。

伴侣在内存中记住最近 128 个已接受的 Codex 完成轮次，重启后清空。临时会话、文件尚未写入、
超出扫描限制或会话格式变化可能导致漏报。启动新版伴侣即可刷新助手。

## Codex 审批提醒

Codex 可能在[自动审核前触发 PermissionRequest](https://github.com/openai/codex/issues/28833)。
伴侣会过滤子任务回调，优先检查是否需要用户操作的明确信号或审核方字段。
两者都缺失时，助手读取 Hook 指向的会话文件中最近一条完整的 `turn_context`。
会话和轮次必须匹配，审核方须为 `user`，且策略允许提示。无法核实的请求保持静默。
自动审核不会进入最近事件或设备提醒。提问和完成仍使用各自的 Hook。

助手只检查 `$CODEX_HOME/sessions`（默认为 `~/.codex/sessions`）内属于当前用户的本地会话文件。
从文件末尾分块回查最多 64 MiB，扫描时间预算为 100 毫秒。路径和文件内容均留在助手进程内。
助手返回 `{}`，审批决定仍由 Codex 处理。若自动审核随后转交人工且 Codex 没有再次发出信号，
伴侣可能无法提醒，请以 Codex 内的待办为准。启动新版伴侣即可更新助手。

## Antigravity 额度

「Agent 提醒」中的 Antigravity 额度会自动更新。伴侣启动、Passport 连接或重连时
立即查询正在运行的独立 IDE，以及单独安装的 `agy` 1.5.22 或更高版本。查询成功后
每五分钟更新一次。两端报告同一登录账号时，
合并为一组 Antigravity 额度并显示最新读数。不同账号或无法确认账号时，按来源分别
展示。卡片会显示可用的账号、来源和查询时间。

伴侣按账号结果向支持额度的 Passport 发送卡片。同一账号显示为 **Antigravity**，
分开的结果标为 **Antigravity IDE** 和 **Antigravity CLI**。账号邮箱仅在 Mac 显示。

伴侣按需查询 IDE 的本地服务。服务提供分组汇总时，卡片会显示每组的 5 小时额度和
每周额度，以及对应的剩余百分比和重置时间。缺失的窗口显示为不可用。IDE 只提供
各模型数据时，卡片会显示模型额度，不推断时间窗口。IDE 更新可能改变这个内部接口。
查询结果保留在内存中，设备缓存到期后自动隐藏，账号邮箱不传至设备。

CLI 查询输出上限为 1 MiB，每条命令的查询期限为 15 秒。超时、取消或输出超限时，伴侣先请求终止并给予短暂宽限，必要时强制结束本次调用拥有的子进程／独立进程组，等待子进程退出并关闭管道。Claude 状态栏包装器对原命令采用相同清理，标准输入使用有期限的非阻塞写入，不遗留阻塞线程。清理不会选择已有 Agent 服务或调用者的进程组。

## 会话名称

只有现有提醒事件直接携带的可读对话名才符合展示条件。没有名称时，继续展示 Agent
名称和提醒状态。Session ID、UUID、项目目录、表单／通知标题、提问或回答的片段都不
作为对话名。不为此增加元数据查询、会话文件／数据库读取、生命周期监听、标题缓存或
自动生成名称。

以下为 2026-11-10 核对当前接入契约的结果：

| Agent | 现有提醒事件是否提供对话名？ | 核对的契约 |
| --- | --- | --- |
| Codex | 未文档化此字段 | [Hook 输入](https://learn.chatgpt.com/docs/hooks#common-input-fields)提供会话标识，没有对话标题。 |
| Claude Code | 已接入的提醒事件未文档化此字段 | [`session_title`](https://code.claude.com/docs/en/hooks#sessionstart-input) 文档列于 SessionStart 和 UserPromptSubmit，本项目未订阅这两个事件。 |
| OpenCode 2 | V2 2.2.5 提醒事件结构无此字段 | 完成／审批事件携带会话标识；表单创建事件的标题属于表单。[会话 API](https://opencode.ai/docs/build/plugins/server/)需要读取会话元数据。 |
| DeepSeek Harness | 已订阅的请求／回合／错误事件及 Session header 没有对话标题 | 独立的[会话标题服务](https://deepseek-harness.github.io/deepseek-harness/en/reference/subsystems/session-title)需要补查标题。 |
| ZCode | 未文档化此字段 | [Hook 输入契约](https://zcode.z.ai/en/docs/hooks)列出会话标识和事件字段。 |
| Gemini CLI | 未文档化此字段 | [公共及提醒事件输入](https://geminicli.com/docs/hooks/reference/)提供会话标识和通知／回合内容，没有会话标题。 |
| Qwen Code | 当前提醒事件输入类型无此字段 | [Hook 类型](https://github.com/QwenLM/qwen-code/blob/754792b8d199c603360fe6e712544b7fe10be953/packages/core/src/hooks/types.ts)区分会话标识和通知标题。 |

因此，针对这些契约暂不实现会话名展示。设备协议、固定提醒队列和浮窗保持现有布局与
内存占用。未来某个 Agent 版本支持时，先重新核对实际提醒事件；产品其他位置能查到
标题，不代表符合这项约定。

## 安装

打开伴侣的「Agent 提醒」，重新检测，为需要的 Agent 安装集成。安装器增量合并自己
的条目，保留其他配置，建立私有备份；移除时仅删除自己的条目。JSON/JSONC 会序列化
为 JSON；注释、排版保留在备份中，重写后的文件不保留。格式损坏或不支持时拒绝重写。
支持客户端进程继承的自定义配置目录环境变量。Finder 启动的 App 可能没有继承终端的
变量；使用自定义目录时，需让伴侣在相同环境中启动。

Antigravity IDE 和 CLI 的本地会话只需安装一次。伴侣把一条具名 `Stop` Hook 写入
[共用的全局 Hook 文件](https://antigravity.google/docs/hooks/)。安装后请重新打开
相应会话。回合结束且后台任务都已完成时发送完成提醒。执行错误或达到回合执行限制时
发送出错提醒。取消或仍有后台任务时不发完成提醒。需要支持 Antigravity 的 Passport
固件才能接收提醒，两个入口在设备上都显示为 **Antigravity**。

仅安装能够产生人工关注提醒的回调：Codex 3 个、Claude Code 4 个、Qwen Code 3 个、
Gemini CLI 2 个、ZCode 2 个。Claude 的第四个回调仅匹配实际 MCP 表单／URL 请求，
不处理空闲和重复的延迟审批通知。OpenCode 只订阅四种提醒事件；DSH 保留四个提醒
监听，均移除开始／已回复／已取消等辅助事件。更新会移除自己的旧回调，保留其他
Hook 和已有文件描述；Codex 各项带有用途状态说明。伴侣启动时更新已准备的原生
插件文件；对应 Agent／服务端需重新加载，才能运行新代码。

Codex 必须在自身完成 Hook 信任审查：终端输入 `/hooks`，桌面版进入「设置 → Hooks」。
伴侣不修改信任记录。其他 Agent 安装后重新打开或重新加载会话。Codex 本地桌面和
终端使用用户级 Hook；远程／云端会话不在本地 helper 的覆盖范围。
OpenCode 插件以 V2、2.2.5 为基线，不适用于旧 V1 接口；同一服务端下的终端和桌面
会话均可使用该服务端插件。

DSH 的「准备插件」会生成本地插件包；检测到 `dsh` 命令时，通过 DSH 自身的插件命令
安装到 `web` 配置。桌面配置归 DSH App 管理，需在它的插件管理器中添加生成的目录。
准备后点击「复制插件路径」，在 DSH 中打开「插件」→「添加插件」，粘贴路径后点击
「安装」。也可以点击「显示插件」在 Finder 中定位。
仅准备文件不显示为安装成功，不绕过 DSH 去修改包管理锁文件或桌面配置。

「测试提醒」只检查伴侣到设备的链路，实际收到 Agent 事件才检查到适配器。
屏幕和声音仍需观察。伴侣必须保持运行，电脑保持唤醒，设备可以连接。

## 传输、隐私和耗电

桌面端统一发送小写 UUID 事件 ID，也会规范化旧版辅助进程传来的事件 ID。
设备兼容大写、小写及混合大小写的 UUID 事件 ID，回执保留接收到的原始大小写，
并按可信电脑和事件 ID 的小写形式对 Wi-Fi／蓝牙重试统一去重。
电脑身份和配对凭证沿用原有校验规则。

通用架构的 App 可执行文件也提供命令行 Hook helper，无需 Python、额外守护进程或
固定端口。App 监听系统分配的本机 UDP 端口，把随机令牌和端口写入当前账户私有文件。
helper 每次重新读取，因此重启、换端口不需要重新安装集成。helper 的输入大小与等待
时间均有限，返回空 JSON 对象和成功退出码，不批准、不拒绝、不回答 Agent 的请求。
DSH 的原生 waterfall 监听器即便转发出错，也原样返回后续处理的结果。

桌面端标准事件只保留 Agent、事件类型、会话标识、简短项目目录名和时间，不转发或
轮询提示词、回答、工具参数、会话文件和凭据。发送到设备的只有固定 Agent／事件编码、
随机事件 ID、过期时间，通过原有配对局域网连接传输。本机 IPC 与设备配对使用不同
令牌。同一账户的其他程序可以读取本地端点，这不是同一账户程序之间的隔离边界。

桌面端最多发送四次，五秒未确认则过期；离线事件直接丢弃，不在重新连接后补发。
设备使用 272 字节固定队列／去重结构：四条待处理事件、十六个近期 ID、一条当前事件。
不新增设备任务、套接字、PCM 缓冲、定时器或保活。待处理事件十秒后过期；提醒最多
显示五秒，有新事件时可在两秒后替换。紧凑浮窗下的原页面继续运行，番茄倒计时不停止。
第一次实体按键按下时关闭当前提醒及已经排队的提醒，然后继续执行这次按键的原有功能，
不额外增加点击或确认。保留近期 ID，重试包不会让提醒重新出现，新事件仍可正常到达。
提醒不写 Flash。

浮窗仅占 240 × 320 屏幕的 x=8..211、y=118..197，保留语音区、状态栏和右侧按键栏。
小型状态徽标搭配 16 px Agent 名称、20 px 事件文字，分别适配暖亮色与暗色主题。
在原页面之后直接绘制，不创建子控件、截图、背景遮罩或新的字体／图片资源。
原有 26 KiB LVGL 池及收音机／语音缓冲均不变。绘制状态增加四个静态字节，回调记录与
临时绘制使用原有 LVGL 池。目标链接结果中 BSS 段计入对齐后增加八字节，LVGL 池
仍为 26 KiB。在同一页面、同样整帧重绘条件下，主机测得浮窗最多增加 376 字节绘制峰值
（测得整帧峰值最高 19,832 字节）。这是 64 位主机结果，不等于设备堆测量。
两种主题、十种背景、2,000 次显示／关闭后，
LVGL 留存分配没有增长，浮窗外像素完全一致，关闭后原页面完整恢复。

录音期间延后新提醒。原有音频任务使用常驻语音 PCM 播放提示音，收到语音按键时让出。
收音机若正在工作，先释放播放资源，提示音后通过同一任务重新连接。现有收音机的内存
和网络限制仍然存在，本功能不声称修复它们。实际待机电流与最差情况堆／栈增量仍需
硬件测量；272 字节只描述状态结构本身。

## 参考与验证

适配器综合参考 [agent-notify](https://github.com/hellolib/agent-notify)、
[agent-notify-dsh](https://github.com/wanfanggreat/agent-notify-dsh)、
[PeonPing](https://github.com/PeonPing/peon-ping)。MIT 许可保留于 `assets/licenses/`
并进入分发包。接口核对了各 Agent 官方文档和 OpenCode 2.2.5 插件包。

主机测试覆盖八种事件转换、选择性与幂等配置合并／移除、换端点后的独立 helper 进程
投递、DSH 后续处理结果与异常保持、OpenCode 主会话过滤及忽略 idle、固定队列过期／
去重，以及现有音频生命周期回归。真实会话验收仍按入口分别进行：在每个已安装 Agent
触发完成、审批、支持的提问，确认设备亮屏、提示一次、不重复，以及语音输入及时。

## 额度与自定义 Agent

同一集成入口提供[额度采集](quotas.zh_CN.md)。“接入自己的 Agent”会准备提醒、额度或两者的提示词，支持自检、数据校验、桌面回执和可复用的 Node.js 模块，详见[本机回调协议](agents-custom.zh_CN.md)。

## 多台电脑

已配对、正在运行 Vibe 伴侣的电脑，只要能通过局域网或已有的 BLE 连接到达设备，
都可以发送 Agent 提醒。发送提醒不会接管输入，也不会切换语音／回车所属电脑。
发送提醒只使用已有链路，不会主动建立 BLE 连接。只有当前输入电脑的蓝牙连接使用流式传输参数，
其他提醒连接保留原有空闲策略。设备弹窗显示来源电脑名称。录音和尾音发送期间，提醒暂存在来源电脑，最长保留两分钟，
过期后丢弃。每台电脑最多暂存八条提醒，重试沿用同一事件标识，设备合并两条链路的重复消息。

在 **设备设置 → 已配对电脑** 中，当前输入电脑读取设备保存的配对名单，
支持修改电脑显示名称、开关各台电脑的 Agent 提醒、解除配对。
设备确认保存后，界面才显示新设置。电脑端保留完整名称，设备使用改名预览中的英文或拼音名称。
删除其他电脑不会断开当前输入；删除本机则断开本机。
录音和尾音发送期间暂缓管理操作。设备最多记住四台电脑，同时 BLE 连接仍受已有的两条链路容量限制。

已有配对凭据自动迁移。扩展记录使用 `VTC2`，旧固件无法读取这个格式，
降级旧固件后需要重新配对。使用此功能时，请安装配套的桌面端与设备固件。

## 主任务完成与重复提醒

桌面端 1.0.6在发送前核验 Antigravity Stop 候选事件，包括出错情况在内，均要求 `fullyIdle=true`。存在父／根会话标识时直接排除子会话；对不提供标识的版本，在独立后台队列中读取宿主自己的会话记录，通过已完成的 `USER_EXPLICIT`／`USER_INPUT` 步骤确认用户轮次，并排除首条系统消息带父级 sender 的子会话。轮次键使用步骤编号和时间，不使用提示词正文；相同提示词的新用户轮次仍独立提醒。最多保留 128 条、24 小时的轮次去重记录，覆盖通用三秒窗口之外的重复回调；伴侣进程退出后清空。

只接受三个标准 Antigravity brain 目录下、匹配会话 ID、属于当前用户的普通文件，拒绝末级符号链接。最多流式扫描 16 MiB，每条 JSONL 上限 256 KiB，每次扫描限时 200 毫秒。最多等待 32 个候选事件，为宿主延迟写盘在约四秒内有限重试。缺失、未写完整、超限或无法判定身份时不猜测完成。会话路径只在经过认证的本机回环 IPC 中传递，不把路径或正文写入日志或设备提醒。不增加 Hook、守护进程、固件缓存或任务。更新并重启桌面端即可刷新既有 helper。

父任务只上报 `fullyIdle=false` 时，不根据子任务 Stop 猜测父任务完成，仍等待可核验的父任务最终 Stop；某些上游版本可能不再发送该回调。其他 Stop Hook 也可能在伴侣返回之后要求继续执行，伴侣无法观察其决定。这些情况仍可能出现主任务漏提醒或提前提醒，需要宿主提供完整生命周期信息才能彻底处理。

### 逐个 Agent 的子任务完成检查

| Agent | 核查的完成路径 | 结果 |
| --- | --- | --- |
| Antigravity | 子任务可能发送普通 Stop 且不带父会话标识 | 增加上述主轮次核验与有界轮次去重 |
| Codex | 0.175.0 将子任务结束发送为 SubagentStop | 保留现有 Stop 订阅，不增加旧版兼容 |
| Claude Code | 主任务 Stop 与子任务 SubagentStop 分开 | 忽略子任务结束事件，不改完成路径 |
| OpenCode | 查询会话并检查 parentID、parentSessionID、parent.id | 保留既有主会话过滤；查询失败不提醒 |
| DeepSeek Harness | 通过 Agent 服务 roots 识别主 Agent | 修正未知、缺失或异常 roots 时默认放行的问题 |
| ZCode | 子任务 Stop Hook 转换为 SubagentStop | 未订阅，不改完成路径 |
| Gemini CLI | 主轮次 AfterAgent；本地子任务执行器没有 AfterAgent 分发 | 未发现相同的子任务完成路径 |
| Qwen Code | Stop 与 SubagentStop 分开 | 未订阅子任务结束事件，不改完成路径 |
| Cursor | stop 与 subagentStop 分开，并拒绝 subagent_type | 保留既有过滤 |
| Kimi Code | Stop 与 SubagentStop 分开 | 原生插件未订阅子任务结束事件 |

此检查基于源码契约和隔离样本，不代表全部 Agent 的真实账号验收，也不保证消除所有重试／续跑造成的提醒。审批、提问事件保持原策略，不当作完成处理。DSH 用户需要通过集成设置更新已安装插件，并重启／重新加载服务，新的主 Agent 过滤才会生效。自定义适配器仍负责上报子任务身份与稳定的事件标识。

参考：[Antigravity Hooks](https://antigravity.google/docs/hooks/)、[实际子任务载荷](https://github.com/rimio-ai/rimz/blob/main/docs/externals/agent-adapter/antigravity-reference.md)、[Entire 的父任务等待修复](https://entire.com/gh/entireio/cli/commit/b96ae0f4f31a5fbc51bd126410ed824eec6110ce)、[Codex 0.175.0 生命周期](https://github.com/openai/codex/blob/rust-v0.175.0/codex-rs/core/src/hook_runtime.rs)、[Claude Hooks](https://code.claude.com/docs/en/hooks)、[ZCode 子任务生命周期](https://github.com/zai-org/ZCode/blob/main/apps/zcode-cli/docs/design/v2/tool/07-subagent.md)、[Gemini 子任务执行器](https://github.com/google-gemini/gemini-cli/blob/main/packages/core/src/agents/local-executor.ts)、[Qwen Hooks](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/hooks.md)、[Cursor Hooks](https://cursor.com/docs/hooks)、[Kimi Hooks](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/customization/hooks.md)。

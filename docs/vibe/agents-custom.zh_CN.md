<p align="right"><strong>简体中文</strong> · <a href="agents-custom.md">English</a></p>

# 接入自己的 Agent

在 **Agent 提醒 → 接入自己的 Agent** 选择“提醒和额度”“仅提醒”或“仅额度”。把 v5 提示词连同目标产品、版本和运行方式交给能在这台 Mac 上执行命令的编程 Agent。打开面板会准备当前用户专用的 helper。已有 schema 1 回调继续可用。升级时保留 source、账号归属和其他 Hook，替换旧采集任务，避免重复安装。

提醒与额度独立验收。没有可用额度接口时仍可接入提醒。只在使用时获得真实数据的来源支持被动更新。有独立只读查询和常驻插件或服务时，才能承诺空闲自动刷新。`--quota` 只接收样本，查询由适配器完成。

## 先验证连接，再校验样本

在实际运行插件的 Mac 用户环境下执行以下命令。它们不会触发提醒、写入额度或查询供应商。正式接入前，确认第一条检查返回 `reachable` 且 `bridge_version` 为 5，再做样本校验。优先使用返回的 `examples.notify` 和 `examples.quota`，包含当前时间及防误发的 `test_only` 标记。

```sh
bridge="$HOME/Library/Application Support/io.github.vibecompanion.mac/agent-bridge"
"$bridge" --check
```

```sh
printf '%s\n' '{"schema":1,"test_only":true,"source":"my-agent","name":"My Agent","event":"completed","session_id":"s1","event_id":"turn-1"}' |
  "$bridge" --notify --check
printf '{"schema":1,"test_only":true,"source":"my-agent","name":"My Agent","sample_id":"sample-1","observed_at":%s,"items":[{"label":"Weekly","remaining":73.5}]}\n' "$(date +%s)" |
  "$bridge" --quota --check
```

| 结果 | 含义和处理 |
| --- | --- |
| `reachable`，退出 0 | 桌面接收器已回复本机探测。仍需验证插件回调和设备显示。 |
| `companion_unreachable`，退出 3 | 未收到回复。启动新版伴侣，重新打开接入面板，核对同一 Mac 用户、路径、执行权限和沙箱。远程主机或容器无法直接调用 Mac 本机路径。 |
| `valid`，退出 0 | 仅通过本地校验，未转发。 |
| 退出 2 | 按 `code` 和 `field` 修正，例如 `items[0].remaining` 须为数字。`expired` 表示样本过期。检查是否误用毫秒，是否及时关闭 stdin。 |
| 无 JSON 或只返回 `{}` | 检查 helper 版本和参数。旧版不支持自检，勿发送合成样本。 |

## 让真实回调返回桌面端处理结果

真实适配器使用 `--notify --receipt` 或 `--quota --receipt`。用参数数组直接启动 helper，向 stdin 写单个 UTF-8 JSON 对象后立即关闭。只构造约定字段，勿传宿主原始事件。校验和回执模式会拒绝多余字段。测试样本含 `test_only`，不得用于正式回调。异步执行，超时一秒，内部消费输出和退出码，任何失败都不能阻塞任务或改变审批决定。保留不带 `--receipt` 的旧调用时，即使失败也只返回 `{}`。

| 状态或错误 | 说明 |
| --- | --- |
| `accepted`，退出 0 | 桌面端已记录提醒或保留当前额度。仍需单独核对设备。 |
| `alerts_disabled`，退出 0 | “最近事件”已有记录。打开“设备提醒”后再用新事件验证。 |
| `duplicate` / `suppressed`，退出 4 | 重复标识，或同一会话首条提醒后一秒内的重叠事件。检查映射，勿换 ID 重发。 |
| `older` / `capacity` / `rejected`，退出 4 | 已有更新观察、超出七个来源的保留范围，或处理时已失效。 |
| `receipt_unknown`，退出 3 | 未收到回执，可能已处理。先核对“最近事件”或额度卡。 |
| `companion_outdated`，退出 3 | 更新并重启伴侣，重新打开接入面板。 |
| `test_only` / `unexpected_field`，退出 2 | 样本误发或字段不符合约定。只用真实数据重新构造对象。 |

回执的 `scope` 为 `desktop`。检查设备连接及提醒开关，单独确认硬件显示。报告时区分样本校验、真实宿主触发和设备验收。

## 可选的 Node.js 模块

面板顶部显示打开时的本机接收器状态。“查看接入文件”可定位中英文指南及 helper 旁的 `vibe-client-v1/client.mjs` 及刷新模块。Node.js 18+ 无需安装 npm 包。应用管理该目录，请把自己的适配器放在外部。其他语言可直接调用 helper。

```js
import { homedir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
const dir = join(homedir(), 'Library/Application Support/io.github.vibecompanion.mac')
const { createClient } = await import(pathToFileURL(join(dir, 'vibe-client-v1/client.mjs')))
const client = createClient({source:'my-agent', name:'My Agent'})
const info = await client.check()
if (info.status !== 'reachable' || info.bridge_version !== 5) throw Error(info.code || 'version')
if ((await client.notify(info.examples.notify, true)).status !== 'valid') throw Error('notify')
if ((await client.quota(info.examples.quota, true)).status !== 'valid') throw Error('quota')
console.log('valid')
```

把示例身份换成专属的 `source` 和 `name`。每个来源只创建一个客户端。`notify(fields, true)` 和 `quota(fields, true)` 仅校验，省略第二个参数则真实提交并返回回执。客户端自动补齐 schema、来源和名称。

主动采集可使用 `const feed = client.startQuota({account, read, onResult})`。`account(signal)` 返回稳定匿名账号，`read(signal)` 使用已有登录态查询并返回新鲜的 `items` 数组，两个函数都要响应取消。模块设置八秒超时，查询前后核对账号，生成新样本 ID 和时间，并执行下文的刷新调度。遇到限流时抛出带 `retryAfterMs` 的错误。`onResult` 接收回执或失败原因。唤醒时调用 `feed.resume()`，禁用、卸载或退出时调用 `feed.stop()`。被动来源只在收到真实新观察时调用 `quota`。

## 任务提醒

参数：`--notify`。

```json
{"schema":1,"source":"my-agent","name":"My Agent","event":"completed","session_id":"session-123","event_id":"turn-456"}
```

事件为 `completed`、`approval`、`input`、`failed`。映射真实的主任务事件，过滤子任务、暂时 idle 和正常取消。同一事件重试时保留 `event_id`，不同事件使用不同标识。设备显示传入的 Agent 名称。

## 额度

正式调用 `--quota` 时，把下例的时间替换为真实 Unix 秒。`observed_at` 不得晚于当前时间，`resets_at` 须晚于采集时间且相距不超过 366 天。省略未知可选字段，不填 null。

```json
{"schema":1,"source":"my-agent","name":"My Agent","account":"opaque-account","sample_id":"observation-123","observed_at":1790000000,"items":[{"label":"Weekly","remaining":73.5,"window_minutes":10080,"resets_at":1790100000}]}
```

使用 Agent 已有登录态提供的真实额度，不用本机 Token 计数或估算的上限。`remaining` 为剩余百分比，范围 0–100，零是合法值。周期分钟数为 0–527040 的整数，周期和重置时间均可省略。独立金额余额可将 `remaining` 替换为 `"amount":"12.50","currency":"USD"`。金额为非负十进制字符串，整数部分 1–12 位，最多两位小数，币种为三个大写英文字母。同一项不能混用余额与百分比。一次按展示顺序提交同一来源的全部额度，每次一至 32 项。

桌面端为每个 `source` 保留一份当前样本。`account` 可省略，默认值为 `local`。切换账号时使用稳定的匿名账号标识。若需同时显示多张卡片，各卡片应使用不同且稳定的来源。

重发同一次观察时，保留 `sample_id` 和 `observed_at`。样本 930 秒后过期，每项也会在其重置时间到达后隐藏；重发不会续期。桌面端与设备最多保留七个有效额度来源。

### 自动刷新

支持独立查询时，使用已有常驻插件或服务，在配置生效、加载或恢复时立即查询一次，随后独立每五分钟采集，不依赖对话活动。只保留一个定时器和一个在途请求，任务回调不能绕过冷却。查询需有超时，失败退避十／二十分钟，遵循更长的 Retry-After。退出、禁用、卸载时取消定时器和在途请求；恢复只查一次最新数据，不补积压周期。

伴侣启动或 Passport 建立认证连接时，会原子替换 helper 同目录的
`quota-refresh.json`。适配器监视父目录，并在原有定时器中补查文件以防遗漏。
文件只包含 `schema:1`、唯一代号 `generation` 和 Unix 毫秒时间 `requested_at_ms`。
只处理启动后发出、仍在 60 秒内的新代号，每个代号最多一次。已有在途查询时复用结果；
否则可跳过正常轮询间隔，并遵循失败退避和 Retry-After。使用原有只读查询并通过
`--quota` 回传新样本，卸载时关闭文件监视。

仅通过已验证的只读额度接口复用 Agent 原有登录，不创建对话、不发起付费模型请求，也不读取会话正文或浏览器 Cookie。如果只有使用时回调，应明确标为仅被动支持，重放旧观察不能冒充自动刷新。没有常驻生命周期时，需说明所需后台方案，不能声称退出 Agent 后仍持续采集。helper 和设备不会自行获取凭据、查询供应商或为适配器提供定时器。

新的成功查询即使数值不变，也使用新 sample_id 和实际 observed_at；重试则保留两者。失败、缺失静默跳过，不填 0% 或推断满额。设备自动为每个来源均衡分页，每页最多四项。适配器只发送一份观察，不用单独拆页；不同 Agent 使用不同且稳定的 source。

## 字段限制与隐私

- `source`：稳定的小写 ASCII 标识，匹配 `[a-z0-9][a-z0-9._-]{0,63}`；自定义来源不能冒用内置来源身份。
- `name`：1–32 字节可打印 ASCII；每项 `label`：1–24 字节可打印 ASCII，兼容设备固定字库。
- 会话、事件、账号、样本标识：最多 200 字节 UTF-8。来源、账号、会话标识在传至设备前进行摘要处理。
- JSON 输入：额度最多 8192 字节，提醒最多 4096 字节。只转发展示元数据，不传凭据、提示词、回复、工具参数和文件内容。

回调不阻塞任务，保留已有 Hook，并提供仅移除适配器自身配置且停止采集器的卸载方法。验证无对话首次采集、空闲持续刷新、退避、重复启动保护、睡眠恢复、取消、账号切换和有效期。切换账号时丢弃旧请求结果。分别报告合成校验、真实回调和设备验证。

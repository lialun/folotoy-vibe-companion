**English** · [简体中文](agents.zh_CN.md)

# Agent notifications

Vibe Companion receives local Agent lifecycle events and forwards short alerts
to the paired toy. The toy wakes its screen, displays the Agent and event, and
plays its existing chime. Voice retains priority. No cloud push account is needed.

## Integration coverage

| Agent | Adapter | Events configured |
| --- | --- | --- |
| Codex | User command hooks | Stop, PermissionRequest, question-only PreToolUse where emitted |
| Claude Code | User command hooks | Stop, PermissionRequest, question-only PreToolUse, MCP elicitation Notification |
| OpenCode 2 | Native V2 server plugin | execution succeeded/failed, permission asked, form created |
| DeepSeek Harness | Native Cordis bundle | turn stopping, approval request, user questions, error |
| ZCode | hooks.enabled + hooks.events | Stop, PermissionRequest |
| Gemini CLI | User command hooks | AfterAgent, Notification(ToolPermission) |
| Qwen Code | User command hooks | Stop, PermissionRequest, supported question-only PreToolUse |
| Antigravity IDE and CLI | Shared user command hook | Stop, classified as completion or failure |
| Cursor IDE | Native hooks.json command | stop: completed/error; cancellation filtered |
| Kimi Code | Native local plugin | Stop, PermissionRequest, StopFailure |

These are adapter capabilities, not a claim that every release or entry point
has passed an end-to-end test. The app distinguishes detection, installation,
and receipt of a real event. Gemini and ZCode have no general structured-question
callback configured. Codex tool hooks can have coverage exceptions. A Stop hook
reports its own stop boundary, not proof that another plugin will not continue
work. The first alert is forwarded immediately. For one Agent and known session,
additional alerts within one second of that first alert are suppressed across
event kinds. The window does not extend when a callback is suppressed. Other
Agents/sessions remain independent; missing session identities are not grouped.
Existing exact-event retry filtering remains three seconds, with bounded desktop
bookkeeping. There is no delayed candidate queue or cancellation hook.
Ordinary tool successes/failures, generic idle, startup and resolved events do
not generate alerts.

See [Cursor and Kimi Code](native-agents.md) for setup, quota access, manual Cursor authorization and verification limits. Kimi preparation alone is not installation; activate it in the native plugin manager.

## Codex completion alerts

[Hidden threads can also emit Stop](https://github.com/openai/codex/issues/56795). The helper checks
the local rollout header (`session_meta`) and latest `task_started` for a matching interactive
desktop or CLI root turn. When attribution is present, only composer input, message edits and
resumed interrupted tasks qualify. Older records without attribution still require matching
interactive session and turn IDs. Background suggestions, automatic reviews, autonomous goal
turns and unverifiable completions stay silent. Transcript contents never reach the device.

The app remembers the last 128 accepted Codex completion keys until restart. Ephemeral sessions,
delayed writes, scan limits or format changes can cause missed alerts. Launch the updated app
to refresh the helper.

## Codex approval alerts

Codex can run [PermissionRequest before automatic review](https://github.com/openai/codex/issues/28833).
Vibe ignores child hooks and checks for an explicit user-input signal or reviewer.
When neither is present, the helper checks the latest complete `turn_context` in
the session file named by the hook. The session and turn must match, the reviewer
must be `user`, and the policy must allow prompts. Unverified requests stay silent.
This keeps automatic reviews out of recent events and device alerts. Questions
and completion use their own hooks.

The helper checks only local, user-owned rollout files under `$CODEX_HOME/sessions`
(normally `~/.codex/sessions`). It searches up to 64 MiB from the end in bounded
blocks with a 100 ms scan budget. Paths and file contents stay in the helper.
It returns `{}` and leaves approval decisions to Codex. A later handoff from
automatic review to a person can be missed if Codex emits no new signal.
Check Codex for pending decisions. Launch the updated app to refresh the helper.

## Antigravity quotas

The Antigravity card in **Agent notifications** updates automatically. The
companion queries the running standalone IDE and the separately installed
`agy` 1.5.22 or later when each is available, at startup, on Passport
connection or reconnection, and every five minutes after a successful query.
The same signed-in account has
one Antigravity result with the latest reading. Different accounts and
unconfirmed account identities have separate results. Each result shows the
available account, source, and query time.

The companion sends one quota card per account result to a compatible Passport.
A shared account uses the title **Antigravity**. Separate results are labeled
**Antigravity IDE** and **Antigravity CLI**. Account addresses stay on the Mac.

The companion reads the IDE's local service on demand. When the service supplies
group totals, the card shows each group's five-hour and weekly windows, including
their remaining percentages and reset times. Missing windows show as unavailable.
An IDE that only supplies per-model quota shows those readings without assigning
them a time window. IDE updates can change this private interface. Quota results
are kept in memory and expire from the device cache; account addresses remain on the Mac.

CLI probes cap output at 1 MiB and each command has a 15-second query deadline. On timeout, cancellation or oversized output, the companion requests termination, allows a short grace period, then force-stops its owned child/group when needed, waits for the child to exit and closes its pipe handles. The Claude status-line wrapper applies the same cleanup to its original command, with bounded non-blocking stdin delivery. Existing Agent services and the caller's process group are never selected for cleanup.

## Session names

Only a readable conversation name carried directly by the existing alert event
qualifies for display. Missing names leave the Agent and action unchanged.
Session IDs, UUIDs, project directories, form/notification titles and excerpts
from prompts or replies are not conversation names. Do not add metadata queries,
transcript/database reads, lifecycle listeners, title caches or generated names
to fill this gap.

The current integration contracts were checked on 2026-11-10:

| Agent | Existing alert event provides a conversation name? | Contract checked |
| --- | --- | --- |
| Codex | No documented field | [Hook inputs](https://learn.chatgpt.com/docs/hooks#common-input-fields) provide identity, not a conversation title. |
| Claude Code | No documented field in the configured alert events | [`session_title`](https://code.claude.com/docs/en/hooks#sessionstart-input) is documented for SessionStart and UserPromptSubmit, which this integration does not subscribe to. |
| OpenCode 2 | No field in the V2 2.2.5 alert schemas | Execution/permission events carry session identity; a created form's title names the form. The [session API](https://opencode.ai/docs/build/plugins/server/) would require reading session metadata. |
| DeepSeek Harness | No conversation title in the subscribed request/turn/error payloads or Session header | The separate [session-title service](https://deepseek-harness.github.io/deepseek-harness/en/reference/subsystems/session-title) requires a title lookup. |
| ZCode | No documented field | The [hook input contract](https://zcode.z.ai/en/docs/hooks) documents session identity and event-specific fields. |
| Gemini CLI | No documented field | The [base and alert inputs](https://geminicli.com/docs/hooks/reference/) expose identity and notification/agent content, not a session title. |
| Qwen Code | No field in the current alert input types | The [hook types](https://github.com/QwenLM/qwen-code/blob/754792b8d199c603360fe6e712544b7fe10be953/packages/core/src/hooks/types.ts) distinguish session identity from notification titles. |

Accordingly, session-name display is not implemented for these contracts. The
device protocol, fixed alert queue and overlay retain their existing layout and
memory footprint. Recheck the actual alert contract before enabling a name for
any future Agent version; a title available elsewhere in that product does not
meet this policy.

## Installation

Open **Agent notifications** in the companion, refresh detection, then install
an integration for each desired Agent. Installers merge owned entries, preserve
unrelated settings, make private backups, and remove only their own entries.
JSON/JSONC is serialized to JSON; comments and formatting are retained in the
backup, not in the rewritten file. Malformed/unsupported shapes fail without
rewriting that file. Custom configuration homes are honored when inherited by
the app. A desktop app launched by Finder may not inherit terminal environment
overrides; use the matching configuration home when launching the companion.

Install Antigravity once for local IDE and CLI sessions. The companion adds
one named `Stop` entry to the [shared global Hooks file](https://antigravity.google/docs/hooks/).
Reopen the sessions after installation. A finished turn produces a completion
alert. An execution error or reported execution limit produces a failure alert.
Cancellation and stops with work still running produce no completion alert.
Install Passport firmware with Antigravity support to receive these alerts.
Both sources appear as **Antigravity** on Passport.

Only callbacks that can produce an attention-seeking alert are installed:
Codex 3, Claude Code 4, Qwen Code 3, Gemini CLI 2 and ZCode 2. Claude's fourth
callback is limited to actual MCP form/URL requests; idle and duplicate delayed
permission notifications are excluded. OpenCode subscribes to four alert
events; DSH registers four alert listeners. Both omit start/replied/cancelled
bookkeeping. Config updates remove owned legacy callbacks while preserving
unrelated hooks and existing file descriptions. Codex callbacks have identifiable
status messages. Prepared native plugins are refreshed on companion startup;
reload the corresponding Agent/server to activate their new code.

Codex requires its own hook trust review: CLI `/hooks`, or desktop Settings >
Hooks. The companion never edits hook trust records. Restart/reload other Agent
sessions after installation. Local Codex desktop and CLI share the user hook
configuration; remote/cloud sessions are not covered by the local helper.
The OpenCode plugin targets V2 (2.2.5 baseline), not the older V1 plugin API.
It is a server plugin usable by terminal and desktop sessions on that server.

For DSH, **Prepare plugin** stages a local bundle. With a detected `dsh` CLI it
installs into the `web` profile using DSH's own plugin command. The desktop
profile is owned by DSH's app; add the staged directory in its plugin manager.
After preparation, click **Copy plugin path**, open **Plugins > Add plugin** in
DSH, paste the path and click **Install**. Use **Show plugin** to locate it in Finder.
Staging alone is not shown as a successful installation. It does not hand-edit
DSH package-manager lockfiles or a desktop profile behind the application's back.

A test alert checks companion-to-device delivery only. Receipt of a real event
checks the Agent adapter. Screen rendering and sound still require observation.
The companion must be running, the computer awake, and the toy reachable.

## Transport, privacy and power

Desktop emits lowercase UUID event IDs, including events from older helpers.
The device accepts uppercase, lowercase and mixed-case UUID event IDs, echoes
the received spelling in acknowledgements, and deduplicates their lowercase
form per trusted computer across Wi-Fi/BLE retries. Computer identities and
pairing credentials retain their existing validation rules.

The universal app executable also supplies a bounded command-line hook helper;
users need no Python, extra daemon or fixed port. The app listens on an
OS-assigned loopback UDP port and writes a random token plus port to an
account-private endpoint file. Every helper invocation rereads it, so port
changes and restarts do not require reinstalling integrations. The helper has
bounded input size/time and returns an empty JSON object with exit status zero.
It never approves, denies or answers an Agent request. Native DSH waterfall
listeners return the exact continuation result even if forwarding fails.

Normalized desktop events include Agent, event kind, session identity, a short
project basename and timestamp. Prompts, responses, tool arguments, transcript
files and credentials are not forwarded or polled. Only the fixed Agent/event
codes, random event ID and expiry travel to the toy using its existing
paired LAN connection. Desktop IPC and device pairing use separate tokens.
Same-account programs can read the local endpoint; it is not an isolation
boundary against other programs running as that account.

Desktop sends at most four LAN attempts and expires an unacknowledged alert
after five seconds. Offline alerts are dropped instead of replayed later.
Device state is a 272-byte fixed queue/deduplication structure: four pending
items, sixteen recent IDs and one active item. There is no new task, socket,
PCM buffer, timer or keepalive on the toy. Queued events expire after ten
seconds. A compact overlay is visible for up to five seconds; a fresh queued
event can replace it after two seconds. The original page continues underneath,
including Pomodoro deadlines. The first physical press closes the notice and
its already-queued backlog, then continues the original gesture without an
extra click or confirmation. Recent IDs remain remembered to suppress retries.
New events can still arrive normally. Notices do not write Flash.

The overlay occupies only x=8..211, y=118..197 on the 240 x 320 display, leaving
the voice area, status bar and key rail intact. A small semantic badge precedes
the 16 px Agent name and 20 px action, with distinct warm-light/dark palettes.
It draws after the original page without child widgets, a screenshot, a backdrop
or a new font/image asset. The existing 26 KiB LVGL pool and radio/voice buffers
remain unchanged. Packed draw state adds four static bytes; callback bookkeeping
and transient drawing use the existing LVGL pool. The target link map shows an
eight-byte increase in the BSS section including alignment; the pool remains
26 KiB. On the same live page with equal full-frame invalidation, host rendering
measured at most 376 extra peak bytes for drawing the overlay (largest tested
full-frame peak: 19,832 bytes). This 64-bit host measurement is not a target heap
measurement. Across both themes, ten backgrounds and 2,000
show/hide cycles, retained LVGL allocation did not grow and all pixels outside
the overlay stayed identical. Dismissal restored the original rendered page.

Recording defers a new alert. The existing audio owner uses the resident voice
PCM block for the chime, yielding when a voice press arrives. Radio, if active,
is released for the chime and subsequently reconnects through the same owner.
Existing radio memory/network limitations remain; this feature does not claim
to fix them. Actual standby-current and worst-case heap/stack deltas need board
measurements; the 272-byte figure describes the state structure only.

## References and verification

The adapter design combines [agent-notify](https://github.com/hellolib/agent-notify),
[agent-notify-dsh](https://github.com/wanfanggreat/agent-notify-dsh), and
[PeonPing](https://github.com/PeonPing/peon-ping). Their MIT notices are included
in `assets/licenses/` and distributable packages. API contracts were checked
against official Agent documentation and the OpenCode 2.2.5 plugin package.

Host checks cover eight Agent mappings, selective/idempotent configuration
merge/removal, actual helper-process delivery after endpoint replacement,
DSH continuation identity/error propagation, OpenCode root filtering and idle
suppression, fixed-queue expiry/deduplication, and existing audio lifecycle
regressions. Complete real-session acceptance remains entry-point specific:
trigger completion, approval and a supported question in each installed Agent,
then verify wake, one chime, no duplicate and timely voice input on the toy.

## Quotas and custom Agents

The same integration controls provide [quota collection](quotas.md). **Connect your own Agent** prepares a prompt for alerts, quotas or both, with connectivity checks, payload validation, desktop receipts and an optional Node.js module. See [the local callback contract](agents-custom.md).

## Multiple computers

Every previously paired computer running Vibe Companion can deliver Agent alerts
when it can reach the device over LAN or an existing BLE attachment. Sending an
alert does not acquire the input session or change the voice/Enter computer.
Sending an alert uses existing links and never initiates a BLE connection. Only
the current input computer receives streaming BLE parameters; observer links
retain the existing idle policy. The popup identifies the source computer. During recording and retained audio drain,
alerts wait on their source computer and expire after two minutes; stale alerts
are discarded. Each desktop queue holds at most eight events, retries use the
same event identity, and the device deduplicates copies from both links.

In **Device settings > Paired computers**, the current input computer reads the
authoritative device registry. Rename a computer, toggle its Agent alerts, or
remove its pairing there. Changes become visible after device acknowledgement.
The desktop retains Unicode names; the device uses the Latin label shown in the
rename preview. Removing a different computer leaves the current input session intact. Removing
the current computer disconnects it. Recording and audio drain take priority over
management operations. Up to four computers can be remembered; concurrent BLE
attachments remain limited by the existing two-link capacity.

Existing pairing credentials migrate automatically. The extended registry uses
`VTC2`; earlier firmware does not understand this format. A firmware downgrade
requires pairing again. Keep matching desktop and device builds for this feature.

## Root-task completion and duplicate alerts

Desktop 1.0.6 validates Antigravity Stop candidates before delivery. `fullyIdle` must be true, including errors. Explicit parent/root conversation metadata rejects child sessions. For versions omitting that metadata, a dedicated utility queue reads the host's own transcript to identify a completed `USER_EXPLICIT` / `USER_INPUT` step and reject an initial system message with a parent sender. The turn key uses the step index and timestamp, never prompt text. Identical prompts on different user steps remain independent. A bounded 128-entry, 24-hour cache suppresses repeated notifications of that turn beyond the generic three-second window; it is cleared when the companion process exits.

Only transcript paths under the three standard Antigravity brain directories are accepted, with matching conversation ID, current-user ownership, regular files and no final symlink. Reads stream at most 16 MiB, bound each JSONL record to 256 KiB and each pass to 200 ms. Up to 32 candidates can wait; retries finish within approximately four seconds to accommodate late host writes. Missing, partial, oversized or unclassifiable transcripts suppress the candidate rather than guessing a completion. Transcript paths stay in authenticated local loopback IPC; neither paths nor contents enter device alerts or logs. No extra Hook, daemon, firmware buffer or task is added. Update/restart the desktop so its existing helper is refreshed.

A parent reporting only `fullyIdle=false` is not synthesized as complete from a child's Stop. The desktop waits for a verifiable final parent Stop; some upstream versions can omit it. Other Stop hooks may also continue execution after our hook returns; this integration cannot inspect their decisions. These cases can still produce missing or early root notifications and require native lifecycle information to resolve fully.

### Per-Agent child-completion audit

| Agent | Checked completion path | Result |
| --- | --- | --- |
| Antigravity | Children can emit ordinary Stop without parent metadata | Add root-turn verification and bounded per-turn deduplication above |
| Codex | 0.175.0 routes child termination to SubagentStop | Existing Stop subscription retained; no legacy compatibility added |
| Claude Code | Main Stop and child SubagentStop are separate | Child terminal events are ignored; no completion-path change |
| OpenCode | Authoritative session lookup checks parentID, parentSessionID and parent.id | Existing root filter retained; failed lookups suppress alerts |
| DeepSeek Harness | Agent service roots identify main Agents | Fix unknown/missing/throwing roots to suppress alerts instead of accepting children |
| ZCode | Child Stop hooks are remapped to SubagentStop | Not subscribed; no completion-path change |
| Gemini CLI | Main-turn AfterAgent; local subagent executor has no AfterAgent dispatch | No equivalent child-completion path found |
| Qwen Code | Stop and SubagentStop are separate | Not subscribed to child terminal events; no completion-path change |
| Cursor | stop and subagentStop are separate; subagent_type rejected | Existing filtering retained |
| Kimi Code | Stop and SubagentStop are separate | Existing native plugin omits child terminal events |

This is a source-contract and isolated-fixture audit, not live-account acceptance of every Agent or a guarantee against every retry/continuation notification. Approval/question events retain their existing policy and are not treated as completion. DSH users must update the installed plugin from the integration settings and restart/reload the service for its changed root filter to take effect. Custom adapters remain responsible for reporting child identity and stable occurrence IDs.

References: [Antigravity Hooks](https://antigravity.google/docs/hooks/), [captured child payloads](https://github.com/rimio-ai/rimz/blob/main/docs/externals/agent-adapter/antigravity-reference.md), [Entire's parent-wait fix](https://entire.com/gh/entireio/cli/commit/b96ae0f4f31a5fbc51bd126410ed824eec6110ce), [Codex 0.175.0 lifecycle](https://github.com/openai/codex/blob/rust-v0.175.0/codex-rs/core/src/hook_runtime.rs), [Claude hooks](https://code.claude.com/docs/en/hooks), [ZCode child lifecycle](https://github.com/zai-org/ZCode/blob/main/apps/zcode-cli/docs/design/v2/tool/07-subagent.md), [Gemini subagent executor](https://github.com/google-gemini/gemini-cli/blob/main/packages/core/src/agents/local-executor.ts), [Qwen hooks](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/hooks.md), [Cursor hooks](https://cursor.com/docs/hooks), [Kimi hooks](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/customization/hooks.md).

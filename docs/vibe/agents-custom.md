<p align="right"><a href="agents-custom.zh_CN.md">简体中文</a> · <strong>English</strong></p>

# Connect your own Agent

Open **Agent alerts → Connect your own Agent** and select alerts, quotas or both. Give the v5 prompt, target product, version and runtime details to a coding Agent that can run commands on this Mac. The sheet checks the desktop receiver when opened. Use Show integration files to locate this bilingual guide and the staged the current user's helper. Existing schema 1 callbacks still work. Preserve source/account identities and unrelated hooks when upgrading. Replace any previous collector to avoid duplicates.

Verify each feature independently. Alerts work without a quota API. Usage-time data supports passive updates. Idle refresh requires both a read-only query and a persistent plugin or service. The adapter queries the provider and `--quota` receives observations.

## Check the connection and validate samples

Run these commands as the Mac user running the plugin. They do not trigger alerts, store quotas or contact the provider. Confirm `reachable` and `bridge_version` 5 before sending any data. Use fresh `examples.notify` and `examples.quota` from this reply. They include `test_only` to prevent accidental publication.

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

| Result | Meaning and action |
| --- | --- |
| `reachable`, exit 0 | The desktop receiver replied. Verify the plugin callbacks and device display separately. |
| `companion_unreachable`, exit 3 | No reply. Start the updated app, reopen the sheet and check the Mac user, path, executable permissions and sandbox. A remote host or container cannot directly invoke the local Mac path. |
| `valid`, exit 0 | Local validation passed. Nothing was forwarded. |
| Exit 2 | Fix `code` and `field`, for example a nonnumeric `items[0].remaining`. For `expired`, check sample age. Check for milliseconds and close stdin promptly. |
| Missing JSON or just `{}` | Check the helper version and arguments. Older helpers do not support these checks. Do not send synthetic samples to them. |

## Request desktop receipts for real callbacks

Use `--notify --receipt` or `--quota --receipt` for live submissions. Launch the helper directly with an argument array, write one UTF-8 JSON object to stdin and close it immediately. Construct only the documented fields. Both diagnostic modes reject unexpected fields. Never submit a sample marked `test_only` as real data. Run asynchronously with a one-second timeout. Consume stdout and exit codes inside the adapter so failures cannot block the task or change approval decisions. Legacy calls without `--receipt` continue to print `{}` even on failure.

| Status or code | Interpretation |
| --- | --- |
| `accepted`, exit 0 | The desktop recorded the alert or retained the current quota. Check the device separately. |
| `alerts_disabled`, exit 0 | The alert appears in Recent events. Enable device alerts and verify with a new event. |
| `duplicate` / `suppressed`, exit 4 | Repeated identity or overlap within one second of the first alert in this session. Check event mapping. Keep IDs stable. |
| `older` / `capacity` / `rejected`, exit 4 | A newer observation exists, the sample fell outside the seven retained sources or it was invalid at processing time. |
| `receipt_unknown`, exit 3 | The request may have been processed. Check Recent events or the quota card before retrying. |
| `companion_outdated`, exit 3 | Update and restart the companion and reopen the sheet. |
| `test_only` / `unexpected_field`, exit 2 | A fixture or extra field was submitted. Build a fresh payload from real metadata. |

The receipt has `scope` set to `desktop`. Verify the device connection, alert toggle and physical display separately. Report sample validation, real host callbacks and device acceptance independently.

## Optional Node.js module

The sheet checks the desktop receiver when opened. Use Show integration files to locate this bilingual guide and the staged `vibe-client-v1/client.mjs` and its refresh module next to the helper. Node.js 18+ requires no npm packages. Keep adapter code outside this app-managed folder. Other languages can invoke the helper directly.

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

Replace the sample `source` and `name` with your own identity. Create one client per source. `notify(fields, true)` and `quota(fields, true)` validate locally. Omit the second argument to submit real data and receive a receipt. The client adds schema, source and name.

For active polling use `const feed = client.startQuota({account, read, onResult})`. Return an opaque stable ID from `account(signal)` and a fresh normalized `items` array from `read(signal)` using the host login. Both functions must honor cancellation. The module uses an eight-second timeout, checks the account before and after the query, generates sample IDs and timestamps, and implements the schedule below. For rate limits throw an error carrying `retryAfterMs`. The `onResult` callback receives the receipt or a failure code. Call `feed.resume()` on wake and `feed.stop()` on disable, unload or exit. Passive sources call `quota` only on a real new observation.

## Task alerts

Argument: `--notify`.

```json
{"schema":1,"source":"my-agent","name":"My Agent","event":"completed","session_id":"session-123","event_id":"turn-456"}
```

Events are `completed`, `approval`, `input`, and `failed`. Map actual root-task events; exclude child tasks, temporary idle, and normal cancellation. Keep the same `event_id` across retries and use a new one for each occurrence. The device displays the supplied Agent name.

## Quotas

For `--quota`, replace the example timestamps with actual Unix seconds. `observed_at` cannot be in the future. `resets_at` must be after capture and within 366 days of it. Omit unknown optional fields instead of sending null.

```json
{"schema":1,"source":"my-agent","name":"My Agent","account":"opaque-account","sample_id":"observation-123","observed_at":1790000000,"items":[{"label":"Weekly","remaining":73.5,"window_minutes":10080,"resets_at":1790100000}]}
```

Use actual allowance data from the Agent’s existing login. Skip local token counts and inferred limits. `remaining` is percent left, from 0 to 100; zero is valid. Window minutes (integer 0–527040) and reset timestamps are optional. For independent monetary balances, replace `remaining` with `"amount":"12.50","currency":"USD"`. Use a nonnegative decimal string with 1–12 integer digits and up to two decimal places, plus a three-letter uppercase currency code. Keep balances and percentages in separate items. Send all metrics for a source in one observation with one to 32 items, in their display order.

The desktop keeps one current sample per `source`. The optional `account` defaults to `local`. Use a stable opaque account ID for account changes. Separate simultaneous cards need distinct stable sources.

Keep `sample_id` and `observed_at` unchanged when retrying the same observation. Samples expire after 930 seconds, and each row disappears when its reset time passes. A replay never extends the lifetime. The desktop/device retain at most seven live quota sources.

### Automatic refresh

For independently queryable sources, use an existing persistent plugin/service to query once when configured, loaded or resumed, then every five minutes independently of conversation activity. Maintain one timer and one in-flight request. Do not let task callbacks bypass cooldown. Apply bounded timeouts and ten/twenty-minute failure backoff, honoring a longer Retry-After. Cancel timers and pending requests on exit, disable or uninstall; resume with one current query rather than replaying missed intervals.

The companion also atomically replaces `quota-refresh.json` next to the helper
on startup and after a Passport authenticates. Watch the parent directory, and
check again on the existing timer if a watch event is missed. The document
contains only `schema:1`, `generation` (a unique ID), and `requested_at_ms`
(Unix milliseconds). Handle a new generation once, within 60 seconds and
only if it was issued after the adapter started. An in-flight query satisfies
the request. Otherwise the signal can skip the normal polling interval while
still honoring failure backoff and Retry-After. Publish a fresh sample through
`--quota` using the same read-only query. Close the watcher on unload.

Only query a verified read-only quota endpoint with the Agent's existing login. Do not create conversations, make paid inference calls or read conversation contents/browser cookies. If the source only exposes usage-time callbacks, report it as passive-only; replaying a prior observation cannot simulate automatic refresh. If no persistent runtime exists, explain the required background setup rather than claiming collection works after the Agent exits. The helper and device do not fetch credentials, query custom providers or schedule the adapter themselves.

A new successful query gets a new sample ID and actual observation timestamp even when the values are unchanged. Retries retain both. Failures/missing values are skipped, never filled with 0% or inferred full allowance. The device balances every source across pages of up to four metrics. The adapter sends a single observation and leaves pagination to the companion and firmware. Distinct Agents need distinct stable source IDs.

## Field limits and privacy

- `source`: stable lowercase ASCII identifier matching `[a-z0-9][a-z0-9._-]{0,63}`; custom sources cannot impersonate built-in identities.
- `name`: 1–32 printable ASCII bytes; item `label`: 1–24 printable ASCII bytes, compatible with the device’s fixed font.
- Session, event, account and sample identifiers: at most 200 UTF-8 bytes. Source/account/session identifiers are hashed before device transport.
- JSON input: at most 8192 bytes for quotas and 4096 bytes for notifications. Only display metadata is forwarded; credentials, prompts, replies, tool inputs and file contents stay outside the callback.

Keep callbacks non-blocking, preserve existing hooks, and provide an uninstall that removes only the adapter’s entries and stops its collector. Validate first-run collection without a conversation, continued idle polling, backoff, duplicate-start protection, sleep/resume, cancellation, account changes and freshness. Discard pending results from a previous account. Report synthetic validation, real callbacks and device checks separately.

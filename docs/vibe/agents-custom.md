<p align="right"><a href="agents-custom.zh_CN.md">简体中文</a> · <strong>English</strong></p>

# Connect your own Agent

In the desktop app, open **Agent alerts → Connect your own Agent**, then copy the prompt to your coding Agent. The v3 prompt describes task alerts and unattended quota refresh. Existing adapters must be upgraded with this prompt; preserve source/account identities and replace the old activity timer instead of adding a second collector. Opening the sheet prepares the account-private helper at `~/Library/Application Support/io.github.vibecompanion.mac/agent-bridge`.

Launch the helper with an argument array, send one UTF-8 JSON object through stdin and close stdin. It finishes within one second, prints `{}`, and never grants approval or changes the Agent’s decision. Missing/offline companions are skipped. No additional server or push account is needed.

## Task alerts

Argument: `--notify`.

```json
{"schema":1,"source":"my-agent","name":"My Agent","event":"completed","session_id":"session-123","event_id":"turn-456"}
```

Events are `completed`, `approval`, `input`, and `failed`. Map actual root-task events; exclude child tasks, temporary idle, and normal cancellation. Keep the same `event_id` across retries and use a new one for each occurrence. The device displays the supplied Agent name.

## Quotas

Argument: `--quota`. Replace the timestamps with the actual observation and reset times, in Unix seconds.

```json
{"schema":1,"source":"my-agent","name":"My Agent","account":"opaque-account","sample_id":"observation-123","observed_at":1790000000,"items":[{"label":"Weekly","remaining":73.5,"window_minutes":10080,"resets_at":1790100000}]}
```

Use actual allowance data from the Agent’s existing login, not local token counts or inferred limits. `remaining` is percent left, from 0 to 100; zero is valid. Window minutes and reset timestamps are optional. For independent monetary balances, replace `remaining` with `"amount":"12.50","currency":"USD"`. Send all metrics for a source in one observation with one to 32 items, in their display order.

Keep `sample_id` and `observed_at` unchanged when retrying the same observation. Samples expire after 930 seconds, and each row disappears when its reset time passes. A replay never extends the lifetime. The desktop/device retain at most seven live quota sources.

Use an existing persistent plugin/service to query once when configured, loaded or resumed, then every five minutes independently of conversation activity. Maintain one timer and one in-flight request. Do not let task callbacks bypass cooldown. Apply bounded timeouts and ten/twenty-minute failure backoff, honoring a longer Retry-After. Cancel timers and pending requests on exit, disable or uninstall; resume with one current query rather than replaying missed intervals.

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

Keep callbacks non-blocking, preserve existing hooks, and provide an uninstall that removes only the adapter’s entries and stops its collector. Validate first-run collection without a conversation, continued idle polling, backoff, duplicate-start protection, sleep/resume, cancellation, account changes and freshness. The copied v3 prompt includes these requirements.

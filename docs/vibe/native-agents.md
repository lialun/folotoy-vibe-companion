**English** · [简体中文](native-agents.zh_CN.md)

# Cursor and Kimi Code integrations

Available in desktop 1.0.5 or later. Existing 1.0.4 device firmware supports its metadata protocol; no firmware update is needed.

These desktop adapters reuse the released custom-Agent alert and quota protocol. They do not add firmware tasks, queues, fonts or cache capacity. The existing bounded source and multipart-memory budgets remain in effect.

## Cursor

Install the integration in **Agent alerts > Cursor**. The companion merges one native `stop` command into `~/.cursor/hooks.json`, retaining unrelated fields and handlers. Malformed configuration or an unknown schema is not rewritten. Removal deletes only the companion's handler. Private backups follow the existing installer policy. `CURSOR_CONFIG_DIR` can override this hooks-directory location for companion launches that inherit it.

Only `status: completed` and `status: error` produce alerts. Aborts, unknown statuses, subagent callbacks and ordinary file edits do not. Session and generation identifiers are metadata; prompts, response text and transcripts are never forwarded. This integration does not claim approval or question callbacks, or remote/cloud delivery.

Quotas reuse the Cursor desktop login from its local state database. The adapter opens SQLite read-only and selects only `cursorAuth/accessToken`; it neither copies the database nor imports browser cookies. Plain JWTs and `cursor-safe-storage:v1:` encrypted sessions are supported. The latter use the native **Cursor Safe Storage** Keychain item. Background reads disable authentication UI. If access needs confirmation, use **Refresh quotas** and explicitly approve the system prompt. A successful read rechecks the stored credential without another Keychain prompt.

Requests go only to `https://cursor.com/api/usage-summary`. They retain available included/Auto/API percentages, billing reset time and supported personal/team-pool fallbacks. This is a first-party dashboard interface, not a guaranteed public API contract. Missing or malformed data is not converted to full or zero quota.

## Kimi Code

Use **Prepare plugin**, then **Copy installation command**. Execute that command in Kimi Code, confirm the local plugin source and run `/reload` or start a new session. The command is `/plugins install` followed by the absolute local directory, without extra quotes. The current native command joins the remaining path arguments, including the ordinary spaces in `Application Support`.

The prepared `kimi.plugin.json` subscribes only to `Stop`, `PermissionRequest` and `StopFailure`. Stop continuations, cancellation and subagent events stay silent. Each helper has a two-second host timeout and a bounded stdin reader. No external log watcher or LaunchAgent is installed.

Preparing files is not installation. Readiness is checked from the current version-1 `$KIMI_CODE_HOME/plugins/installed.json` record, its enabled state and the actual managed manifest. The companion does not edit Kimi's TOML, plugin registry or managed copies. Its existing timer checks native configuration metadata in the background; install/disable/remove changes trigger re-detection, normally within ten seconds while awake. Kimi may still require `/reload` for the running session. Reinstall the prepared directory when updating the manifest; disable or remove it in `/plugins` to uninstall.

Quotas use the current China CLI credential at `~/.kimi-code/credentials/kimi-code.json` (or `KIMI_CODE_HOME`) and `GET https://api.kimi.com/coding/v1/usages`. Credentials are read-only and must be owned by the user with private permissions. The companion never refreshes a CLI token, writes its credentials or creates an Agent device identity. Expired tokens require the Agent to renew its own login.

An existing `KIMI_CODE_API_KEY` inherited by the companion is also supported. With that explicit key, `KIMI_CODE_BASE_URL` may select only the canonical `https://api.kimi.com/coding/v1` or `https://api.kimi.ai/coding/v1` base. CLI OAuth credentials are never sent to an override or another region. Third-party proxies are not queried. This is Kimi Code subscription usage, not Moonshot pay-as-you-go balance.

Reported five-hour, weekly and monthly Total windows are independent. Monthly Code share is not counted as another allowance. Legacy count windows retain their reported duration. Contradictory zero ratios cannot override explicit exhaustion counts for the same reset window. Missing windows remain absent.

## Lifecycle, privacy and limits

Native collectors query after detected installation, then every five minutes without conversation activity. Reconfiguration is single-flight; reconnect does not bypass failure backoff. Sleep and removal cancel work and fence late results. A manual refresh can retry authentication. HTTP requests have a total deadline, a 128 KiB body limit, no redirects, no cookie/credential store and bounded Retry-After handling. Authentication loss or an account change clears the affected sample. Account identity is hashed before delivery; secrets and response bodies are not logged.

A configuration home changed outside Finder's inherited environment requires launching the companion with the same override. These first adapters target the current native client contracts; older Kimi Wire-only clients and alternate Cursor login stores are not claimed as supported.

## Reuse and verification

- [CodexBar, MIT](https://github.com/steipete/CodexBar/tree/d4cbf1187d37fa947095c7ae920ceca71081dca0): Cursor auth/OSCrypt and Kimi usage schemas/lifecycle references.
- [AgentMeter, MIT](https://github.com/fdtorres1/AgentMeter/tree/34688430cc1fa430607246357fa7c175f5440f99): the Cursor summary/plan/pool mapping reference.
- [Cursor hooks](https://cursor.com/docs/hooks), [Kimi hooks](https://www.kimi.com/code/docs/en/kimi-code-cli/customization/hooks.html) and [native plugins](https://www.kimi.com/code/docs/en/kimi-code-cli/customization/plugins.html).

Retained licenses are included by `tools/package_notices.py`. Tests use isolated homes, synthetic private credentials, encrypted-token fixtures, a real loopback HTTP server and actual packaged hook subprocesses. `macos/build.sh` also runs Swift-generated alert/quota vectors through the unchanged production C firmware parsers. These checks cover config preservation, registration versus staging, cancellation, account fencing, authentication UI gating, malformed/oversized data and deadlines. They do not constitute real Cursor/Kimi installation, Keychain authorization or live-account acceptance on this machine.

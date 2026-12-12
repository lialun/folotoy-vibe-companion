// Optional Node.js integration for a persistent plugin. No provider access on import.
// Pass only normalized metadata. Keep helper stdout private to this process.
import { execFile } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { fileURLToPath } from 'node:url'
import { startQuotaPolling } from './quota-refresh.mjs'

const executable = fileURLToPath(new URL('../agent-bridge', import.meta.url))
const failure = code => ({ok:false, code})

function invoke(helper, args, payload) {
  return new Promise(resolve => {
    try {
      const input = payload ? JSON.stringify(payload) : ''
      if (Buffer.byteLength(input) > (args.includes('--quota') ? 8192 : 4096)) {
        return resolve(failure('input_too_large'))
      }
      const child = execFile(helper, args, {
        timeout:1000, killSignal:'SIGKILL', maxBuffer:8192,
        env:{HOME:process.env.HOME, PATH:'/usr/bin:/bin', VIBE_AGENT_ENDPOINT:process.env.VIBE_AGENT_ENDPOINT}
      }, (error, stdout) => {
        try {
          const result = JSON.parse(stdout)
          if (typeof result.ok === 'boolean' && (!result.ok || !error)) return resolve(result)
        } catch {}
        resolve(failure(error?.code === 'ENOENT' ? 'helper_missing' : 'helper_unavailable'))
      })
      child.stdin.on('error', () => {})
      child.stdin.end(input)
    } catch { resolve(failure('invalid_input')) }
  })
}

export function createClient({source, name, helper=executable, clock=Date.now}) {
  const identity = {schema:1, source, name}
  const check = () => invoke(helper, ['--check'])
  const submit = (flag, fields, dryRun) => invoke(helper, [flag, dryRun ? '--check' : '--receipt'], {...identity, ...fields})
  function notify(fields, dryRun=false) {
    const {event, session_id, event_id, is_subagent, parent_session_id, test_only} = fields ?? {}
    return submit('--notify', {event, session_id, event_id, is_subagent, parent_session_id, test_only}, dryRun)
  }
  function quota(fields, dryRun=false) {
    const {sample_id, observed_at, account, items, test_only} = fields ?? {}
    if (!Array.isArray(items) || !items.length || items.length > 32) return Promise.resolve(failure('invalid_items'))
    const metrics = items.map(item => {
      const {label, remaining, window_minutes, resets_at, amount, currency} = item ?? {}
      return {label, remaining, window_minutes, resets_at, amount, currency}
    })
    return submit('--quota', {sample_id, observed_at, account, items:metrics, test_only}, dryRun)
  }

  // One client per source and plugin lifetime. account() returns an opaque ID.
  // read(signal) must fetch fresh data, honor cancellation and return normalized items.
  let collector
  function startQuota({account, read, onResult=()=>{}}) {
    if (collector) return collector
    let next=0, failures=0, active, stopped=false
    async function tick(refresh=false) {
      if (stopped || active || (clock()<next && (!refresh || failures))) return
      active = new AbortController()
      const {signal} = active
      const timeout = setTimeout(() => active.abort(), 8000)
      timeout.unref?.()
      next = clock()+300000
      let result
      try {
        const owner = await account(signal)
        signal.throwIfAborted()
        if (!owner || typeof owner !== 'string') {
          result=failure('account_missing')
          throw Error()
        }
        const items = await read(signal)
        const observed_at = clock()/1000
        signal.throwIfAborted()
        const current=await account(signal)
        signal.throwIfAborted()
        if (owner !== current) {
          result=failure('account_changed')
          throw Error()
        }
        if (!Array.isArray(items) || !items.length) {
          result=failure('invalid_items')
          throw Error()
        }
        // A desktop outage must not impose provider backoff on reconnect.
        failures=0
        clearTimeout(timeout)
        result = await quota({account:owner, sample_id:randomUUID(), observed_at, items})
      } catch (error) {
        if (stopped) return
        failures=Math.min(2, failures+1)
        const delay=Number.isFinite(error?.retryAfterMs) ? error.retryAfterMs : 0
        next=clock()+Math.max(failures===1 ? 600000 : 1200000, delay)
        result ??= failure(signal.aborted ? 'query_timeout' : 'query_failed')
      } finally {
        clearTimeout(timeout)
        active=undefined
      }
      if (!stopped) {
        try { await onResult(result) } catch {}
      }
    }
    const cancel = startQuotaPolling({helper, tick, clock})
    collector={
      resume:() => tick(true),
      stop() {
        if (stopped) return
        stopped=true
        cancel()
        active?.abort()
        collector=undefined
      }
    }
    return collector
  }
  return {check, notify, quota, startQuota}
}

// Black-box integration. Only the staged files and the copied prompts are available.
import assert from 'node:assert/strict'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { readFile, writeFile, rename } from 'node:fs/promises'
import { randomUUID } from 'node:crypto'
import { setTimeout as wait } from 'node:timers/promises'

assert.ok(process.env.VIBE_AGENT_ENDPOINT && homedir().includes("Vibe 'client' "))
const dir=join(homedir(),'Library/Application Support/io.github.vibecompanion.mac')
const combined=await readFile(join(homedir(),'提醒和额度.mjs'),'utf8')
for (const name of ['agents-custom.md','agents-custom.zh_CN.md']) {
  const guide=await readFile(join(dir,'vibe-client-v1',name),'utf8')
  assert.ok(guide.includes(combined),'installed guide must match the executable prompt')
}
for (const choice of ['仅提醒','仅额度','提醒和额度']) {
  await import(pathToFileURL(join(homedir(),choice+'.mjs')))
}
const {createClient}=await import(pathToFileURL(join(dir,'vibe-client-v1/client.mjs')))
const client=createClient({source:'example-agent', name:'Example Agent'})
const {examples}=await client.check()
assert.equal((await client.notify(examples.notify)).code,'test_only')
assert.equal((await client.quota(examples.quota)).code,'test_only')
const event={session_id:'task',event_id:'request',event:'approval'}
assert.equal((await client.notify({...event,is_subagent:true})).code,'subagent')
assert.equal((await client.notify({...event,event:'idle'})).code,'unsupported_event')
assert.equal((await client.notify(event,true)).status,'valid')
assert.equal((await client.notify(event)).status,'accepted')
assert.equal((await client.notify(event)).status,'duplicate')
const usage={sample_id:'usage',observed_at:Date.now()/1000,items:[{label:'Day',remaining:0}]}
assert.equal((await client.quota({...usage,observed_at:Date.now()})).field,'observed_at')
assert.equal((await client.quota(usage,true)).status,'valid')
assert.equal((await client.quota(usage)).status,'accepted')

async function until(ready) {
  const end=Date.now()+3000
  while (!ready() && Date.now()<end) await wait(10)
  assert.ok(ready())
}
let calls=0
const receipts=[]
const options={
  account:async()=> 'opaque-account',
  read:async signal=>{
    signal.throwIfAborted()
    calls++
    return [{label:'Day',remaining:0},{label:'Balance',amount:'1.25',currency:'USD'}]
  },
  onResult:result=>receipts.push(result.status)
}
const feed=client.startQuota(options)
assert.equal(client.startQuota(options),feed)
await until(()=>receipts.length===1)
const notice=JSON.stringify({schema:1,requested_at_ms:Date.now(),generation:randomUUID()})
async function publish() {
  await writeFile(join(dir,'.new'),notice)
  await rename(join(dir,'.new'),join(dir,'quota-refresh.json'))
}
await publish()
await until(()=>receipts.length===2)
await publish()
await wait(80)
assert.deepEqual(receipts,['accepted','accepted'])
assert.equal(calls,2)
await Promise.all([feed.resume(),feed.resume()])
assert.equal(calls,3)
feed.stop()
await feed.resume()
assert.equal(calls,3)

// Advance five minutes without a conversation, wake or connection notice.
const originalInterval=globalThis.setInterval
let timerTick, idleFeed, idleNow=Date.now()-600000
const idleResults=[]
try {
  globalThis.setInterval=(fn,ms)=>{
    timerTick=fn
    return originalInterval(fn,ms)
  }
  const idle=createClient({source:'idle-test',name:'Idle',clock:()=>idleNow})
  idleFeed=idle.startQuota({...options,onResult:r=>idleResults.push(r.status)})
} finally {globalThis.setInterval=originalInterval}
await until(()=>idleResults.length===1)
idleNow+=299999
await timerTick()
await wait(20)
assert.equal(idleResults.length,1)
idleNow++
await timerTick()
await until(()=>idleResults.length===2)
assert.deepEqual(idleResults,['accepted','accepted'])
idleFeed.stop()

let now=Date.now(), failures=0
const delayed=createClient({source:'another',name:'Another',clock:()=>now})
const backoff=delayed.startQuota({
  account:async()=> 'acct',
  read:async()=>{
    failures++
    throw Object.assign(Error(),{retryAfterMs:failures===1?900000:0})
  }
})
await until(()=>failures===1)
now+=600000
await backoff.resume()
assert.equal(failures,1)
now+=300000
await backoff.resume()
assert.equal(failures,2)
now+=1199999
await backoff.resume()
assert.equal(failures,2)
now++
await backoff.resume()
assert.equal(failures,3)
backoff.stop()
let owner='old',changed
const switching=client.startQuota({
  account:async()=>owner,
  read:async()=>{owner='new';return usage.items},
  onResult:result=>{changed=result}
})
await until(()=>changed)
assert.equal(changed.code,'account_changed')
switching.stop()
const endpoint=process.env.VIBE_AGENT_ENDPOINT
const results=[]
let reconnecting
try {
  process.env.VIBE_AGENT_ENDPOINT=join(dir,'offline')
  reconnecting=client.startQuota({...options,onResult:r=>results.push(r)})
  await until(()=>results.length===1)
  assert.equal(results[0].code,'receipt_unknown')
} finally {process.env.VIBE_AGENT_ENDPOINT=endpoint}
await reconnecting.resume()
assert.equal(results[1].status,'accepted')
reconnecting.stop()
let pending,late=false
const closing=client.startQuota({
  account:async()=>owner,
  read:signal=>new Promise(resolve=>{pending=()=>resolve(usage.items);signal.addEventListener('abort',pending)}),
  onResult:()=>{late=true}
})
await until(()=>pending)
closing.stop()
await wait(80)
assert.equal(late,false)
console.log('External client PASS (all prompt scripts, real desktop receipts, refresh, retry, switch, stop)')

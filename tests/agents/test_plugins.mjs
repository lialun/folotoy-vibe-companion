import assert from 'node:assert/strict'
import {register} from '../../macos/agents/dsh/index.js'
import {createAdapter} from '../../macos/agents/opencode/adapter.mjs'
const events=new Map(), notices=[],root={session:{header:{id:'root',cwd:'/project'}}},child={session:{header:{id:'child'}}}
register({on:(name,callback)=>events.set(name,callback),get:()=>({roots:()=>[root]})},(kind,payload)=>notices.push({kind,payload}))
assert.equal(events.has('agent/created'),false)
let invoked=0
const answer=Promise.resolve({answer:'unchanged'})
assert.equal(events.get('approval/request')({agent:root,id:'r'},()=>{invoked++;return answer}),answer)
assert.equal(invoked,1);assert.equal(notices.at(-1).kind,'approval');assert.equal(notices.at(-1).payload.session_id,'root')
assert.equal(events.get('user-questions/request')({agent:root},()=>answer),answer)
const failure=new Error('original')
assert.throws(()=>events.get('approval/request')({agent:root},()=>{throw failure}),error=>error===failure)
events.get('agent/turn-stopping')({agent:child});assert.equal(notices.filter(x=>x.kind==='completed').length,0)
events.get('agent/turn-stopping')({agent:root});assert.equal(notices.at(-1).kind,'completed')
const broken=new Map()
register({on:(key,callback)=>broken.set(key,callback),get:()=>{throw Error('service unavailable')}},()=>{throw Error('bridge unavailable')})
assert.equal(broken.get('approval/request')({agent:root},()=>answer),answer)
// Missing/broken service is unknown lineage, never evidence of a root.
for (const get of [undefined,()=>undefined,()=>({}),()=>({roots:()=>undefined}),()=>{throw Error('unavailable')}]) {
  const handlers=new Map(), unexpected=[]
  register({on:(key,fn)=>handlers.set(key,fn),get},(...args)=>unexpected.push(args))
  for (const agent of [root,child]) handlers.get('agent/turn-stopping')({agent})
  assert.equal(handlers.get('approval/request')({agent:child},()=>answer),answer)
  assert.equal(unexpected.length,0)
}
const sent=[]
const adapter=createAdapter({getSession:async id=>({id,parentID:id==='child'?'root':undefined,directory:'/tmp/project'}),forward:(kind,payload)=>sent.push({kind,payload})})
for(const type of ['session.execution.succeeded','permission.asked','form.created','session.execution.failed']) await adapter.event({type,data:{sessionID:'root',requestID:'q'}})
assert.deepEqual(sent.map(x=>x.kind),['completed','approval','input','failed'])
await adapter.event({type:'session.execution.succeeded',data:{sessionID:'child'}})
await adapter.event({type:'form.created',id:'e-form',data:{form:{sessionID:'root',id:'question'}}})
assert.equal(sent.at(-1).payload.request_id,'question')
await adapter.event({type:'session.status',data:{sessionID:'root',status:{type:'idle'}}})
assert.equal(sent.length,5)
let ignoredLookups=0
const quiet=createAdapter({getSession:async()=>{ignoredLookups++;return {}},forward:()=>{throw Error('must ignore lifecycle noise')}})
for(const type of ['session.execution.started','session.execution.interrupted','permission.replied','form.replied','form.cancelled','session.status']) await quiet.event({type,data:{sessionID:'root'}})
assert.equal(ignoredLookups,0)
await createAdapter({getSession:async()=>{throw Error('gone')},forward:()=>{throw Error('must not send')}}).event({type:'permission.asked',data:{sessionID:'s'}})
console.log('Agent native plugins: PASS (waterfall identity, errors, root filter, V2 mapping, idle suppression)')

const {normalizeGo,createQuotaCollector}=await import('../../macos/agents/opencode/quota.mjs')
let clock=1790000000000,calls=0,delivered=[]
const meter=(percent,status='ok')=>({percent,status,resetsAt:new Date(clock+86400000).toISOString()})
const go={usage:{rolling:meter(25),weekly:meter(100,'rate-limited'),monthly:meter(0)}}
assert.deepEqual(normalizeGo(go,'org-private',clock).items.map(x=>x.remaining),[75,0,100])
assert.equal(normalizeGo({usage:{...go.usage,rolling:meter(true)}},'org',clock),undefined)
assert.equal(normalizeGo({usage:{...go.usage,monthly:{...meter(10),resetsAt:'invalid'}}},'org',clock),undefined)
const integration={connection:{active:async()=>({id:'selected'}),resolve:async()=>({type:'oauth',access:'synthetic-test-token',metadata:{orgID:'org-test'}})}}
const fetcher=async(url,options)=>{calls++;assert.equal(url,'https://opencode.ai/zen/go/v1/usage');assert.equal(options.redirect,'error');assert.equal(options.headers['x-opencode-org-id'],'org-test');return {ok:true,text:async()=>JSON.stringify(go)}}
const collector=createQuotaCollector({integration,fetcher,clock:()=>clock,forward:x=>delivered.push(x)})
await collector.tick() // Configuration/startup requires no conversation.
assert.equal(calls,1);assert.equal(delivered.length,1)
assert.equal(JSON.stringify(delivered).includes('org-test'),false);assert.equal(JSON.stringify(delivered).includes('synthetic-test-token'),false)
collector.activity();await collector.tick();assert.equal(calls,1)
clock+=300000;await collector.tick();assert.equal(calls,2)
clock+=3300000;await collector.tick();assert.equal(calls,3) // Still refresh after an idle hour.
collector.close();collector.activity();await collector.tick();assert.equal(calls,3)
let badCalls=0
const bad=createQuotaCollector({integration,clock:()=>clock,fetcher:async()=>{badCalls++;return {ok:false,headers:new Map()}}})
await bad.tick();await bad.tick(true);assert.equal(badCalls,1)
clock+=300000;await bad.tick();assert.equal(badCalls,1)
clock+=300000;await bad.tick();assert.equal(badCalls,2) // Retry without activity after ten-minute backoff.
bad.close()
const reconnect=createQuotaCollector({integration,fetcher,clock:()=>clock,forward:x=>delivered.push(x)})
const beforeReconnect=calls
await reconnect.tick();await Promise.all([reconnect.tick(true),reconnect.tick(true)])
assert.equal(calls,beforeReconnect+2)
reconnect.close()
const unsafe=createQuotaCollector({integration:{connection:{active:async()=>({}),resolve:async()=>({type:'key',key:'private',metadata:{orgID:'org',server:'https://other.example'}})}},fetcher:async()=>{throw Error('credential must not leave allowed origin')},forward:()=>{throw Error('must not send')}})
unsafe.activity();await new Promise(r=>setImmediate(r));unsafe.close()
console.log('OpenCode Go quota: PASS (three real windows, zero, selected login, cadence, expiry, retry, bounded destination)')

const { startQuotaPolling }=await import('../../macos/agents/shared/quota-refresh.mjs')
const { mkdtemp, rename, rm, writeFile }=await import('node:fs/promises')
const { tmpdir }=await import('node:os')
const { join }=await import('node:path')
const { randomUUID }=await import('node:crypto')
const dir=await mkdtemp(join(tmpdir(),'vibe-quota-watch-'))
try {
  const publish=async notice=>{
    await writeFile(join(dir,'.new'),JSON.stringify(notice))
    await rename(join(dir,'.new'),join(dir,'quota-refresh.json'))
  }
  const stale={schema:1,generation:randomUUID(),requested_at_ms:Date.now()-1000}
  await publish(stale)
  let requests=0
  const stop=startQuotaPolling({helper:join(dir,'agent-bridge'),intervalMS:20,tick:refresh=>{if(refresh)requests++}})
  try {
    const next={schema:1,generation:randomUUID(),requested_at_ms:Date.now()}
    await publish(next)
    const deadline=Date.now()+1200
    while (!requests && Date.now()<deadline) await new Promise(resolve=>setTimeout(resolve,10))
    assert.equal(requests,1)
    await publish(next)
    await publish(stale)
    await new Promise(resolve=>setTimeout(resolve,70))
    assert.equal(requests,1)
  } finally { stop() }
  await publish({schema:1,generation:randomUUID(),requested_at_ms:Date.now()})
  await new Promise(resolve=>setTimeout(resolve,70))
  assert.equal(requests,1)
} finally { await rm(dir,{recursive:true}) }
console.log('External quota refresh notice: PASS (atomic replacement, stale and repeated notice filtering, unload)')

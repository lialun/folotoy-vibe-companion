import assert from 'node:assert/strict'
import {normalizeAPI,normalizePlatform,createQuotaCollector,installQuota} from '../../macos/agents/dsh/quota.mjs'
let now=1790000000000
const summary={status:'ready',value:[{currency:'CNY',balance:'1.004'},{currency:'USD',balance:'2.40'}],bonusWallets:[{currency:'CNY',balance:'.004'}]}
const normalized=normalizePlatform(summary,'account-private',now)
assert.deepEqual(normalized.items.map(x=>x.amount),['1.01','2.40'])
assert.equal(JSON.stringify(normalized).includes('account-private'),false)
assert.equal(normalizePlatform({...summary,status:'failed'},'a',now),undefined)
assert.equal(normalizePlatform({...summary,value:[{currency:'CNY',balance:'-2.00'}]},'a',now),undefined)
assert.equal(normalizePlatform({...summary,value:[{currency:'XYZ',balance:'2'}]},'a',now),undefined)
assert.deepEqual(normalizeAPI({is_available:false,balance_infos:[{currency:'CNY',total_balance:'0.000000'}]},'a',now).items[0],{label:'Balance CNY',amount:'0.00',currency:'CNY'})
assert.equal(normalizeAPI({is_available:true,balance_infos:[{currency:'USD',total_balance:'1e3'}]},'a',now).items[0].amount,'1000.00')
for(const value of ['NaN','Infinity','',true,'-1','99999999999999','1e99'])assert.equal(normalizeAPI({is_available:true,balance_infos:[{currency:'CNY',total_balance:value}]},'a',now),undefined)
let calls=0,forwarded=[]
const session={origin:'https://platform.deepseek.com',token:'private-token',userId:'private-user'}
const account={getPlatformSession:async()=>session,getBalance:async client=>{calls++;assert.ok(client.locale);return summary}}
const ctx={get:name=>name==='deepseekAccount'?account:undefined}
const collector=createQuotaCollector({ctx,clock:()=>now,forward:x=>forwarded.push(x)})
await Promise.all([collector.tick(),collector.tick()]);assert.equal(calls,1);assert.equal(forwarded.length,1)
now+=299999;await collector.tick();assert.equal(calls,1)
await Promise.all([collector.tick(true),collector.tick(true)]);assert.equal(calls,2)
now+=3300001;await collector.tick();assert.equal(calls,3);assert.notEqual(forwarded[0].sample_id,forwarded[1].sample_id)
assert.equal(JSON.stringify(forwarded).includes('private-'),false)
collector.close();now+=300000;await collector.tick(true);assert.equal(calls,3)
let identityReads=0
const switched=createQuotaCollector({ctx:{get:()=>({getPlatformSession:async()=>({...session,token:++identityReads===1?'first':'second'}),getBalance:async()=>summary})},forward:()=>assert.fail('account switched')})
await switched.tick();switched.close()
let keyReads=0,apiCalls=0
const credentials={resolve:async ref=>{assert.equal(ref,'DEEPSEEK_API_KEY');keyReads++;return {value:'secret-api-key'}}}
const api=createQuotaCollector({ctx:{get:n=>n==='credentials'?credentials:undefined},clock:()=>now,forward:x=>forwarded.push(x),fetcher:async(url,options)=>{
 apiCalls++;assert.equal(url,'https://api.deepseek.com/user/balance');assert.equal(options.redirect,'error');assert.equal(options.headers.authorization,'Bearer secret-api-key')
 return new Response(JSON.stringify({is_available:true,balance_infos:[{currency:'USD',total_balance:'10.99'}]}))
}})
await api.tick();assert.equal(apiCalls,1);assert.equal(keyReads,2);assert.equal(forwarded.at(-1).items[0].amount,'10.99');assert.equal(JSON.stringify(forwarded).includes('secret-api-key'),false);api.close()
let failures=0
const unavailable=createQuotaCollector({ctx:{get:n=>n==='credentials'?credentials:undefined},clock:()=>now,fetcher:async()=>{failures++;return new Response('',{status:429,headers:{'retry-after':'1800'}})},forward:()=>assert.fail('failure is not zero')})
await unavailable.tick();now+=1200000;await unavailable.tick(true);assert.equal(failures,1);now+=600000;await unavailable.tick();assert.equal(failures,2);unavailable.close()
let release
const pending=createQuotaCollector({ctx:{get:()=>({getPlatformSession:async()=>session,getBalance:()=>new Promise(resolve=>{release=resolve})})},forward:()=>assert.fail('disposed result')})
const work=pending.tick();await new Promise(r=>setImmediate(r));pending.close();await work;release(summary);await new Promise(r=>setImmediate(r))
let oversize=false
const huge=createQuotaCollector({ctx:{get:()=>credentials},fetcher:async()=>new Response('x'.repeat(32769)),forward:()=>assert.fail('oversized data'),report:()=>{oversize=true}})
await huge.tick();assert.ok(oversize);huge.close()
let disposed
const effects={get:()=>undefined,effect:fn=>{disposed=fn();return disposed}}
installQuota(effects);disposed()
console.log('DSH balance: PASS (native account/API key, exact currency totals, zero/malformed, idle cadence, single-flight, identity change, backoff, bounded response and unload)')

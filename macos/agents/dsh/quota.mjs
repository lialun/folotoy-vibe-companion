import { spawn } from 'node:child_process'
import { createHash, randomUUID } from 'node:crypto'
import { startQuotaPolling } from "../shared/quota-refresh.mjs"
const helper = "__VIBE_HELPER__"
const digest = value => createHash('sha256').update(value).digest('hex')
export function forwardQuota(payload) {
  try {
    const child = spawn(helper, ['--vibe-quota-hook', 'dsh'], {detached:true, stdio:['pipe','ignore','ignore']})
    child.on('error',()=>{});child.stdin.on('error',()=>{})
    child.stdin.end(JSON.stringify(payload));child.unref()
  } catch {}
}
// Decimal arithmetic avoids rounding a wallet through binary floating point.
function decimal(value) {
  if (typeof value!=='string' || value.length>64) throw Error('invalid balance')
  const m=/^(\d*)(?:\.(\d*))?(?:e([+-]?\d{1,2}))?$/i.exec(value)
  if (!m || !(m[1] || m[2])) throw Error('invalid balance')
  const scale=(m[2]?.length ?? 0)-Number(m[3] ?? 0)
  if (Math.abs(scale)>80) throw Error('invalid balance')
  return {digits:BigInt((m[1] || '')+(m[2] || '')),scale}
}
function total(values) {
  const numbers=values.map(decimal),scale=Math.max(2,...numbers.map(x=>x.scale))
  const sum=numbers.reduce((n,x)=>n+x.digits*10n**BigInt(scale-x.scale),0n)
  const unit=10n**BigInt(scale-2),cents=(sum+unit/2n)/unit
  if (cents>99999999999999n) throw Error('balance out of display range')
  return `${cents/100n}.${String(cents%100n).padStart(2,'0')}`
}
function sample(items,account,now) {
  if (!items.length || !Number.isFinite(now)) return
  return {schema:1,source:'dsh-deepseek',name:'DeepSeek',account:digest(account),sample_id:randomUUID(),observed_at:now/1000,items}
}
export function normalizePlatform(body,account,now=Date.now()) {
  if (body?.status!=='ready' || !Array.isArray(body.value) || (body.bonusWallets!==undefined && !Array.isArray(body.bonusWallets))) return
  const wallets=[...body.value,...(body.bonusWallets ?? [])]
  if (wallets.length>8) return
  try {
    const currencies=new Map()
    for (const row of wallets) {
      if (!['CNY','USD'].includes(row?.currency)) return
      const values=currencies.get(row.currency) ?? [];values.push(row.balance);currencies.set(row.currency,values)
    }
    // Recharge and promotional wallets sum only within their own currency.
    return sample([...currencies].map(([currency,values])=>({label:`Balance ${currency}`,amount:total(values),currency})),account,now)
  } catch { return }
}
export function normalizeAPI(body,account,now=Date.now()) {
  if (typeof body?.is_available!=='boolean' || !Array.isArray(body.balance_infos) || body.balance_infos.length>2) return
  try {
    const used=new Set(),items=[]
    for (const row of body.balance_infos) {
      if (!['CNY','USD'].includes(row?.currency) || used.has(row.currency)) return
      used.add(row.currency);items.push({label:`Balance ${row.currency}`,amount:total([row.total_balance]),currency:row.currency})
    }
    return sample(items,account,now)
  } catch { return }
}
const client = {version:'vibe-companion-dsh/0.8.0',locale:'en-US',timezoneOffsetSeconds:-new Date().getTimezoneOffset()*60}
function platformIdentity(session) {
  if (!session || typeof session.origin!=='string' || typeof session.token!=='string' || !session.token) return
  return digest(JSON.stringify([session.origin,session.userId ?? null,session.token]))
}
export function createQuotaCollector({ctx,fetcher=fetch,forward=forwardQuota,clock=()=>Date.now(),timeoutMS=15000,report=()=>{}}) {
  let closed=false,busy=false,next=0,failures=0,controller
  const get=name=>{try{return ctx.get?.(name)}catch{return undefined}}
  async function key() {
    const hit=await get('credentials')?.resolve?.('DEEPSEEK_API_KEY')
    const value=typeof hit==='string'?hit:hit?.value
    return typeof value==='string' && value.length>0 && value.length<=8192?value:undefined
  }
  async function read(signal) {
    const account=get('deepseekAccount')
    if (account?.getBalance && account?.getPlatformSession) {
      const before=platformIdentity(await account.getPlatformSession())
      if (before) {
        const balance=await account.getBalance(client)
        const after=platformIdentity(await account.getPlatformSession())
        if (signal.aborted || before!==after) return
        return normalizePlatform(balance,`platform:${before}`,clock())
      }
    }
    // Ask only the host's named official API-key reference, never scan files,
    // browser state, other providers, or send the key to a configurable origin.
    const credential=await key();if (!credential || signal.aborted) return
    const response=await fetcher('https://api.deepseek.com/user/balance',{method:'GET',headers:{authorization:`Bearer ${credential}`,accept:'application/json'},signal,redirect:'error'})
    if (!response.ok) {
      const retry=response.headers?.get('retry-after'),seconds=Number(retry),date=Date.parse(retry ?? '')
      const wait=Number.isFinite(seconds) && seconds>0?seconds*1000:Number.isFinite(date)?date-clock():0
      if (wait>0) next=Math.max(next,clock()+Math.min(wait,86400000))
      throw Error('unavailable')
    }
    let text=''
    // Bound the body while streaming, rather than after allocating it all.
    if (response.body?.getReader) {
      const reader=response.body.getReader();let bytes=0;const chunks=[]
      try {for (;;) {const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>32768)throw Error('oversize');chunks.push(value)} }
      finally {await reader.cancel().catch(()=>{})}
      const joined=new Uint8Array(bytes);let offset=0;for(const chunk of chunks){joined.set(chunk,offset);offset+=chunk.length}text=new TextDecoder().decode(joined)
    } else {text=await response.text();if(text.length>32768)throw Error('oversize')}
    if (signal.aborted || credential!==await key()) return
    return normalizeAPI(JSON.parse(text),`api:${digest(credential)}`,clock())
  }
  async function poll(refresh=false) {
    const now=clock();if (closed || busy || (now<next && (!refresh || failures>0))) return
    busy=true;next=now+300000;controller=new AbortController();const signal=controller.signal
    let settled=false
    const work=read(signal).finally(()=>{settled=true})
    const timeout=setTimeout(()=>controller.abort(),timeoutMS);timeout.unref?.()
    try {
      const result=await Promise.race([work,new Promise((_,reject)=>signal.addEventListener('abort',()=>reject(Error('cancelled')),{once:true}))])
      if (closed || signal.aborted) return
      if (!result) throw Error('unavailable')
      forward(result);failures=0
    } catch {
      if (!closed) {failures=Math.min(3,failures+1);next=Math.max(next,clock()+Math.min(1200000,300000*2**failures));report('DeepSeek balance unavailable; retry deferred')}
    } finally {
      clearTimeout(timeout)
      // Native getBalance owns its HTTP cancellation. Hold single-flight until
      // it settles; late results after timeout/unload can never be forwarded.
      if(settled)busy=false
      else void work.catch(()=>{}).finally(()=>{busy=false})
    }
  }
  return {tick:poll,close(){closed=true;controller?.abort()}}
}
export function installQuota(ctx,options={}) {
  // Cordis effects dispose before reload; one plugin lifetime owns one timer.
  return ctx.effect(()=>{
    const collector=createQuotaCollector({ctx,...options})
    const stopPolling=startQuotaPolling({helper,tick:collector.tick})
    return ()=>{stopPolling();collector.close()}
  })
}

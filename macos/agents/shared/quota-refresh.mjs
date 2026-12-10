import { constants, watch } from 'node:fs'
import { open } from 'node:fs/promises'
import { dirname, isAbsolute, join } from 'node:path'

const filename = 'quota-refresh.json'

// Use the plugin's existing lifecycle. Watch the parent because the companion
// atomically replaces the notice; the normal timer catches missed watch events.
export function startQuotaPolling({helper, tick, intervalMS=30000, clock=()=>Date.now()}) {
  const directory=isAbsolute(helper)?dirname(helper):null
  const started=clock()
  let generation, latest=0, watcher, reading, closed=false
  const poll=refresh=>Promise.resolve().then(()=>{if(!closed)return tick(refresh)}).catch(()=>{})

  async function readNotice() {
    try {
      const file=await open(join(directory,filename),constants.O_RDONLY | constants.O_NONBLOCK | constants.O_NOFOLLOW)
      try {
        if (!(await file.stat()).isFile()) return
        const bytes=Buffer.alloc(513)
        const {bytesRead}=await file.read(bytes,0,bytes.length,0)
        if (bytesRead===0 || bytesRead===bytes.length) return
        const notice=JSON.parse(bytes.toString('utf8',0,bytesRead))
        const age=clock()-notice.requested_at_ms
        if (closed || notice.schema!==1 || !Number.isSafeInteger(notice.requested_at_ms) ||
            notice.requested_at_ms<started || age<0 || age>60000 ||
            typeof notice.generation!=='string' || !/^[0-9a-f-]{36}$/.test(notice.generation) ||
            notice.generation===generation || notice.requested_at_ms<latest) return
        generation=notice.generation
        latest=notice.requested_at_ms
        void poll(true)
      } finally { await file.close() }
    } catch {}
  }
  function check() {
    if (closed || !directory) return
    reading ??= readNotice().finally(()=>{reading=undefined})
    return reading
  }
  function connectWatcher() {
    if (closed || !directory || watcher) return
    try {
      const subscription=watch(directory,{persistent:false},(_,changed)=>{
        if (!changed || changed===filename) void check()
      })
      watcher=subscription
      subscription.on('error',()=>{
        subscription.close()
        if (watcher===subscription) watcher=undefined
      })
    } catch {}
  }
  connectWatcher()
  void poll(false)
  const timer=setInterval(async()=>{
    connectWatcher()
    await check()
    void poll(false)
  },intervalMS)
  timer.unref?.()
  return ()=>{
    closed=true
    clearInterval(timer)
    watcher?.close()
  }
}

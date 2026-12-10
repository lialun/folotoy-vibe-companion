import Foundation
import os

enum AgentQuotaTests {
    static func run(_ check:(Bool,String)->Void) {
        CodexQuotaProbeTests.run(check)
        let pollNow=Date(),lock=NSLock()
        var calls=0
        let automatic=AgentQuotaCenter(probe:{ _,cancellation in
            guard !cancellation.isCancelled else {throw QuotaProbeError.cancelled}
            lock.lock();calls+=1;let count=calls;lock.unlock()
            return AgentQuotaSample(id:"automatic-\(count)",agent:.codex,owner:"test-account",captured:Date(),items:[AgentQuotaMetric(label:"Weekly",remaining:47,minutes:10080)])
        })
        func waitFor(_ predicate:()->Bool) {
            let deadline=Date().addingTimeInterval(2)
            while !predicate() && Date()<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
        }
        let integration=AgentIntegration(agent:.codex,executable:URL(fileURLWithPath:"/synthetic-codex"),application:nil,installed:true)
        automatic.configure([integration])
        automatic.configure([integration])
        waitFor{automatic.samples[.codex]?.id=="automatic-1"}
        check(automatic.samples[.codex]?.id=="automatic-1","configuration alone produces the initial quota without any activity hook")
        lock.lock();let initialCalls=calls;lock.unlock()
        check(initialCalls==1,"repeated configuration does not duplicate the timer or initial query")
        automatic.tick(now:pollNow.addingTimeInterval(299))
        check(automatic.samples[.codex]?.id=="automatic-1","timer respects five-minute cooldown")
        automatic.tick(now:pollNow.addingTimeInterval(3600))
        waitFor{automatic.samples[.codex]?.id=="automatic-2"}
        check(automatic.samples[.codex]?.id=="automatic-2","quota continues updating without a conversation")
        automatic.suspend();automatic.tick(now:pollNow.addingTimeInterval(7200))
        lock.lock();let suspendedCalls=calls;lock.unlock()
        check(suspendedCalls==2,"sleep suspends automatic quota requests")
        automatic.configure([]);automatic.resume();automatic.tick(now:pollNow.addingTimeInterval(10800))
        lock.lock();let removedCalls=calls;lock.unlock()
        check(removedCalls==2 && automatic.samples.isEmpty,"uninstall clears source and stops polling")
        automatic.suspend()
        let agyCalls=OSAllocatedUnfairLock(initialState:0)
        let agy=AgentQuotaCenter(probeAntigravity:{ _ in
            let count=agyCalls.withLock { value in value+=1;return value }
            let row=AntigravityQuota.Row(id:"gemini",title:"Gemini",
                short:.init(fraction:Double(count)/10,reset:nil),weekly:nil,model:nil)
            return [.ide: .init(source:.ide,rows:[row],account:"test@example.com")]
        })
        let agyIntegration=AgentIntegration(agent:.antigravity,executable:nil,
            application:URL(fileURLWithPath:"/synthetic-antigravity.app"),installed:false)
        agy.configure([agyIntegration])
        agy.refreshForConnection()
        waitFor{agy.antigravitySnapshots[.ide] != nil}
        check(agyCalls.withLock{$0}==1,"Antigravity queries automatically on detection and coalesces an in-flight reconnect")
        agy.refreshForConnection()
        waitFor{agy.antigravitySnapshots[.ide]?.rows.first?.short?.fraction==0.2}
        check(agyCalls.withLock{$0}==2,"a fresh authenticated connection bypasses the Antigravity cooldown")
        let secondQuery=agy.antigravitySnapshots[.ide]!.updated
        agy.tick(now:secondQuery.addingTimeInterval(299))
        check(agyCalls.withLock{$0}==2,"Antigravity respects the five-minute interval")
        agy.tick(now:secondQuery.addingTimeInterval(301))
        waitFor{agy.antigravitySnapshots[.ide]?.rows.first?.short?.fraction==0.3}
        check(agyCalls.withLock{$0}==3,"Antigravity refreshes periodically without user interaction")
        agy.suspend()
        agy.refreshForConnection(now:Date().addingTimeInterval(400))
        agy.tick(now:Date().addingTimeInterval(401))
        check(agyCalls.withLock{$0}==3,"sleep prevents reconnect and timer probes")
        agy.configure([])
        check(agy.antigravitySnapshots.isEmpty,"removing the detected Antigravity sources discards their quota")
        let now=Date(timeIntervalSince1970:1790000000),owner="synthetic-owner"
        var schedule=QuotaPollSchedule()
        check(schedule.begin(now:now) && !schedule.begin(now:now),"one active quota poll reserves its interval")
        schedule.cancel()
        check(schedule.begin(now:now.addingTimeInterval(10)),"sleep-cancelled quota poll can retry promptly after wake")
        schedule.finish(success:true,now:now.addingTimeInterval(11));schedule.cancel()
        check(!schedule.begin(now:now.addingTimeInterval(100)) && schedule.next==now.addingTimeInterval(310),"sleep preserves a completed poll's five-minute interval")
        check(schedule.begin(now:now.addingTimeInterval(310)),"completed query becomes due on its original schedule")
        schedule.finish(success:false,now:now.addingTimeInterval(311));schedule.cancel()
        check(schedule.failures==1 && !schedule.begin(now:now.addingTimeInterval(500)),"sleep preserves genuine quota failure backoff")
        check(schedule.begin(now:now.addingTimeInterval(911)),"backoff eventually permits a query")
        schedule.cancel()
        check(schedule.failures==1 && schedule.begin(now:now.addingTimeInterval(912)),"cancelling a retry adds neither a new cooldown nor a false failure")
        schedule.finish(success:true,now:now.addingTimeInterval(913))
        check(schedule.failures==0,"successful recovery resets failure count")
        check(AgentQuotaTiming.due(now:now,next:.distantPast,busy:false),"configured source queries without conversation activity")
        check(!AgentQuotaTiming.due(now:now.addingTimeInterval(299),next:now.addingTimeInterval(300),busy:false),"repeated use cannot bypass five-minute query cooldown")
        check(AgentQuotaTiming.due(now:now.addingTimeInterval(3600),next:now.addingTimeInterval(300),busy:false),"configured source keeps polling after an hour without activity")
        check(!AgentQuotaTiming.due(now:now,next:.distantPast,busy:true),"concurrent source queries coalesce")
        check(AgentQuotaTiming.retry(1)==600 && AgentQuotaTiming.retry(2)==1200 && AgentQuotaTiming.retry(20)==1200,"silent retry backs off ten then twenty minutes")
        func result(_ used:Any=53,_ reset:Double=1790100000)->[String:Any] {
            ["rateLimitsByLimitId":["codex":["primary":["usedPercent":used,"windowDurationMins":10080,"resetsAt":reset],"secondary":NSNull()]]]
        }
        let one=AgentQuotaSample.codex(result(),owner:owner,at:now)!
        check(one.items.count==1 && one.items[0].remaining==47 && one.items[0].title=="每周","quota honors a lone weekly primary, not an invented 5h window")
        check(AgentQuotaSample.codex(result(true),owner:owner,at:now)==nil,"boolean quota rejected")
        check(AgentQuotaSample.codex(result(-1),owner:owner,at:now)==nil,"negative quota rejected")
        check(AgentQuotaSample.codex(result(0,now.timeIntervalSince1970),owner:owner,at:now)==nil,"reset window cannot be reused")
        check(AgentQuotaSample.codex(result(100),owner:owner,at:now)?.items[0].remaining==0,"real zero quota retained")
        let wire=one.wirePackets(at:now.addingTimeInterval(300)).first!
        check(wire["ttl_ms"] as? Int==630000 && wire["sample"] as? String==one.id,"reconnect packet retains original sample identity and remaining lifetime")
        check(one.wirePackets(at:now.addingTimeInterval(930)).isEmpty,"expired data omitted")
        check(AgentQuotaMetric(label:"5h",remaining:0.01).value=="剩余 <0.1%","positive fraction never appears as exhausted")
        var tiny=one;tiny.items[0].remaining=0.0001
        check((tiny.wirePackets(at:now).first?["items"] as? [[String:Any]])?.first?["remaining"] as? Int==1,"wire precision never turns a positive quota into zero")
        var many=one
        many.items=(0..<AgentQuotaSample.maxItems).map { i in
            AgentQuotaMetric(label:"Metric \(i)",remaining:Double(i),resetsAt:i==0 ? now.timeIntervalSince1970+2:nil)
        }
        for count in 5...AgentQuotaSample.maxItems {
            var sample=many;sample.items=Array(many.items.prefix(count))
            let packets=sample.wirePackets(at:now.addingTimeInterval(3))
            let rows=packets.flatMap{$0["items"] as? [[String:Any]] ?? []}
            check(rows.compactMap{$0["label"] as? String}==sample.items.map(\.label),"every quota item is serialized in stable order")
            check(packets.count==(count+3)/4 && packets.enumerated().allSatisfy { index,packet in
                packet["schema"] as? Int==2 && packet["offset"] as? Int==index*4 && packet["total"] as? Int==count
            },"segments identify the same logical sample even after a reset")
        }
        let claude:[String:Any]=["session_id":"synthetic-session","cost":["total_api_duration_ms":1000],
            "rate_limits":["five_hour":["used_percentage":25.5,"resets_at":now.timeIntervalSince1970+3600]]]
        let first=AgentQuotaSample.claude(claude,at:now)!,redraw=AgentQuotaSample.claude(claude,at:now.addingTimeInterval(30))!
        check(first.id==redraw.id && first.items[0].remaining==74.5,"Claude UI redraw retains a stable observation ID")
        check(AgentQuotaSample.claude(["session_id":"s"],at:now)==nil,"missing Claude quota stays unavailable")
        let center=AgentQuotaCenter();center.configure([AgentIntegration(agent:.claude,executable:nil,application:nil,installed:true)])
        center.accept(first,now:now)
        var newer=first;newer.id="new-observation";newer.captured=now.addingTimeInterval(1);newer.items[0].remaining=70
        center.accept(newer,now:newer.captured)
        check(center.samples[.claude]?.id==first.id,"frequent statusline observations coalesce within five minutes")
        center.tick(now:now.addingTimeInterval(300))
        check(center.samples[.claude]?.id==newer.id && center.samples[.claude]?.captured==newer.captured,"coalesced statusline uses its original capture time, not delivery time")
        center.suspend()
        center.tick(now:now.addingTimeInterval(2000))
        check(center.samples[.claude]?.id==newer.id,"sleep suspends quota timer work")
        center.resume(now:now.addingTimeInterval(2000))
        check(center.samples.isEmpty,"wake expires old quota observations without renewing their lifetime")
        center.suspend()
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-quota-tests-"+UUID().uuidString)
        try! FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:temp)}
        let backup=temp.appendingPathComponent("original.json")
        let original:[String:Any]=["statusLine":["type":"command","command":"my-status-line","padding":2],"keep":true]
        let installed=try! AgentQuotaHook.configure(original,install:true,backup:backup)
        let again=try! AgentQuotaHook.configure(installed,install:true,backup:backup)
        let restored=try! AgentQuotaHook.configure(again,install:false,backup:backup)
        check(NSDictionary(dictionary:restored).isEqual(to:original),"one-click Claude integration restores existing status-line configuration")
        let capture=AgentQuotaHook.captureTime(id:first.id,owner:owner,now:now,directory:temp)
        let repeatCapture=AgentQuotaHook.captureTime(id:first.id,owner:owner,now:now.addingTimeInterval(1000),directory:temp)
        check(capture==now && repeatCapture==now,"persisted status-line observation cannot renew after a desktop restart")
        let active=result();let data=try! JSONSerialization.data(withJSONObject:active)
        check(!String(decoding:data,as:UTF8.self).contains("token"),"quota fixtures contain no credentials")
    }
}

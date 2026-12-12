import Foundation

enum AgentBridgeTests {
    static func run(_ check:(Bool,String)->Void) {
        let now=Date(timeIntervalSince1970:1790000000)
        let prompt=AgentBridge.prompt(for:.both)
        check(prompt.contains("v5") && prompt.contains("空闲每 5 分钟查")
              && prompt.contains("requested_at_ms") && prompt.contains("Retry-After")
              && prompt.contains("被动更新"),"automatic and passive quota modes")
        for scope in AgentBridge.Scope.allCases {
            let text=AgentBridge.prompt(for:scope)
            check(text.contains(AgentInstaller.helper.lastPathComponent) && text.contains("[\"--check\"]"),"preflight in every prompt")
            check(text.contains("--notify") == (scope != .quotas) && text.contains("--quota") == (scope != .alerts),"prompt only contains requested operations")
            check(text.contains("bridge_version") && text.contains("--receipt") && text.contains("test_only"),"version and live acceptance are explicit")
            check(text.contains("client.startQuota") == (scope != .alerts),"quota setup only when requested")
        }
        let examples=AgentBridge.examples(now:now)
        let exampleEvent=examples["notify"] as! [String:Any],exampleQuota=examples["quota"] as! [String:Any]
        check((try? AgentBridge.notification(exampleEvent,now:now)) != nil,"fresh notification example parses")
        check((try? AgentBridge.quota(exampleQuota,now:now))?.items.count==2,"fresh percentage and balance examples parse")
        let notice=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-refresh-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:notice) }
        func readNotice()->[String:Any] {
            (try? JSONSerialization.jsonObject(with:Data(contentsOf:notice)) as? [String:Any]) ?? [:]
        }
        check(AgentBridge.requestQuotaRefresh(at:now,file:notice),"refresh notice can be written")
        let firstNotice=readNotice()
        check(Set(firstNotice.keys)==["schema","generation","requested_at_ms"]
              && firstNotice["requested_at_ms"] as? Int64==1790000000000,"refresh notice contains only the public signal")
        check(AgentBridge.requestQuotaRefresh(at:now.addingTimeInterval(1),file:notice)
              && readNotice()["generation"] as? String != firstNotice["generation"] as? String,
              "a new refresh replaces the previous notice")
        var alert:[String:Any]=["schema":1,"source":"my-company-agent","name":"Company Agent","event":"approval","session_id":"s","event_id":"request-1"]
        let event=try! AgentBridge.notification(alert,now:now)
        check(event.valid && event.agent.isCustom && event.displayTitle=="Company Agent" && event.kind == .approval,"custom callback keeps its own source and display name")
        check(event.id==(try? AgentBridge.notification(alert,now:now.addingTimeInterval(2)))?.id,"custom notification retries retain a device dedupe identity")
        alert["event_id"]="request-2";check(event.id != (try? AgentBridge.notification(alert,now:now))?.id,"distinct requests never share notification identity")
        alert["event"]="idle";check((try? AgentBridge.notification(alert,now:now))==nil,"custom idle is not completion")
        alert["event"]="completed";alert["is_subagent"]=true;check((try? AgentBridge.notification(alert,now:now))==nil,"custom child callback filtered")
        let rows:[[String:Any]]=[ ["label":"5h","remaining":32.5,"window_minutes":300,"resets_at":now.timeIntervalSince1970+3600], ["label":"Weekly","remaining":0,"window_minutes":10080], ["label":"Monthly","remaining":99,"window_minutes":43200]]
        var body:[String:Any]=["schema":1,"source":"company-agent","name":"My Agent","sample_id":"poll-1","observed_at":now.timeIntervalSince1970,"items":rows]
        let sample=try! AgentBridge.quota(body,now:now)
        check(sample.items.count==3 && sample.items[2].title=="每月" && sample.deviceName=="My Agent","generic quota carries three windows and real exhausted value")
        check((try? AgentBridge.quota(body,now:now.addingTimeInterval(930)))==nil,"public callback cannot revive a stale observation")
        check((try? AgentBridge.quota(body,now:now.addingTimeInterval(100)))?.captured==sample.captured,"generic replay preserves capture time")
        check((try? AgentBridge.quota(body,builtin:.opencode,now:now))?.agent == .opencode,"private OpenCode adapter uses its own builtin identity")
        check((try? AgentBridge.quota(body,builtin:.dsh,now:now))?.agent == .dsh,"private DSH adapter routes balance to the installed DeepSeek card")
        body["items"]=[["label":"Weekly","remaining":true]];check((try? AgentBridge.quota(body,now:now))==nil,"boolean is never a percentage")
        body["items"]=[["label":"Balance","amount":"12.50","currency":"USD"]];check((try? AgentBridge.quota(body,now:now))?.items[0].kind==2,"generic bridge supports independent currency balances")
        body["name"]="Agent\nInjected";check((try? AgentBridge.quota(body,now:now))==nil,"unsupported source name rejected")
        body["name"]="My Agent"
        func reject(_ key:String,_ value:Any,_ code:String,_ field:String) {
            var input=body;input[key]=value
            do { _=try AgentBridge.quota(input,now:now);check(false,"expected rejection for "+key) }
            catch let issue as AgentBridge.Issue {check(issue.code==code && issue.field==field,"diagnostic for "+field)}
            catch {check(false,"unexpected bridge error")}
        }
        reject("source","bad\n","invalid_source","source")
        reject("schema",true,"expected_1","schema")
        reject("observed_at",now.timeIntervalSince1970*1000,"expected_unix_seconds_not_future","observed_at")
        reject("observed_at",now.timeIntervalSince1970-930,"expired","observed_at")
        reject("items",[["label":"Weekly","remaining":0,"resets_at":now.timeIntervalSince1970]],"invalid_reset_seconds","items[0].resets_at")
        reject("items",[["label":"Balance","amount":"1.23","currency":"USD\n"]],"invalid_amount_or_currency","items[0]")
        reject("items",[["label":"Weekly","remaining":0,"currency":"USD"]],"mixed_metrics","items[0].remaining")
        reject("items",Array(repeating:rows[0],count:33),"expected_1_32_objects","items")
        let center=AgentQuotaCenter();center.configure([])
        var signals=0
        center.onRefreshRequest={ _ in signals+=1 }
        center.refreshForConnection()
        check(signals==1,"connection refresh includes external quota collectors even with no built-in provider")
        center.suspend();center.refreshForConnection()
        check(signals==1,"sleep does not request external quota collection")
        center.resume()
        center.accept(sample,now:now);check(center.samples[sample.agent]?.id==sample.id,"custom quotas require no builtin installation")
        center.accept(sample,now:now.addingTimeInterval(300));check(center.samples[sample.agent]?.captured==sample.captured,"center replay does not renew source lifetime")
        for i in 0..<12 {var next=sample;next=AgentQuotaSample(id:"sample-\(i)",agent:.custom("custom-\(i)"),owner:"opaque-owner",captured:now,items:next.items,name:"Agent \(i)");center.accept(next,now:now)}
        check(center.samples.count==7,"custom quota sources have a fixed memory bound")
        center.tick(now:now.addingTimeInterval(930));check(center.samples.isEmpty,"custom quota expiry clears all rows")
        check(AgentID.allCases.count==10 && (try? JSONDecoder().decode(AgentID.self,from:Data("\"codex\"".utf8))) == .codex,"builtin identity remains wire compatible")
    }

    static func externalClient(script:String,endpoint:URL,check:(Bool,String)->Void) {
        let home=FileManager.default.temporaryDirectory.appendingPathComponent("Vibe 'client' "+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:home)}
        let target=home.appendingPathComponent("Library/Application Support/io.github.vibecompanion.mac/agent-bridge")
        try! AgentInstaller.prepareCustomHelper(at:target)
        try! FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:target.path)
        try! AgentInstaller.prepareCustomHelper(at:target)
        check(FileManager.default.isExecutableFile(atPath:target.path),"repeat setup repairs missing executable permission")
        for scope in AgentBridge.Scope.allCases {
            let text=AgentBridge.prompt(for:scope)
            let start=text.range(of:"import { homedir }")!.lowerBound,end=text.range(of:"console.log('valid')")!.upperBound
            try! String(text[start..<end]).write(to:home.appendingPathComponent(scope.rawValue+".mjs"),atomically:true,encoding:.utf8)
        }
        let process=Process()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/env")
        process.arguments=["node",script]
        process.environment=["PATH":ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin",
                             "HOME":home.path,"VIBE_AGENT_ENDPOINT":endpoint.path]
        try! process.run()
        let deadline=Date().addingTimeInterval(30)
        while process.isRunning && Date()<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.005))}
        if process.isRunning {process.terminate();check(false,"client timeout");return}
        check(process.terminationStatus==0,"packaged helper and external Node client")
    }
}

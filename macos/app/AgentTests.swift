import Foundation
import Darwin

enum AgentTests {
    static func run() {
        func check(_ pass:@autoclosure()->Bool,_ name:String) { if !pass() { fatalError("Agent test: "+name) } }
        SubprocessCleanupTests.run { check($0,$1) }
        AgentNativeTests.run { check($0,$1) }
        AntigravityAlertTests.run { check($0,$1) }
        let ideQuota = Data("""
        {"response":{"groups":[{"displayName":"Gemini","buckets":[
          {"window":"5h","remainingFraction":0,"resetTime":"2030-01-02T03:04:05Z"},
          {"window":"weekly","remainingFraction":0.8,"disabled":true}
        ]}]}}
        """.utf8)
        let ideRows = try! AntigravityQuota.grouped(ideQuota)
        check(ideRows.first?.short?.fraction == 0 && ideRows.first?.short?.reset != nil,
              "IDE quota preserves a measured zero and its reset")
        check(ideRows.first?.weekly == nil, "disabled weekly quota is unavailable")
        let cliQuota = Data("""
        {"response":"Human-readable report","command":{"data":{"groups":[{"name":"Gemini","buckets":[
          {"window":"weekly","remaining_fraction":0.625,"reset_time":"2030-01-02T03:04:05.123Z"},
          {"window":"5h","remaining_fraction":1.2}
        ]}]}}}
        """.utf8)
        let cliRows = try! AntigravityQuota.grouped(cliQuota)
        check(cliRows.first?.weekly?.fraction == 0.625 && cliRows.first?.weekly?.reset != nil
              && cliRows.first?.short == nil, "CLI accepts its JSON format and rejects out-of-range values")
        let cliAccount = AntigravityQuota.accountFromCLI(Data("Signed in as Person@example.com (Google OAuth).".utf8))
        check(cliAccount == "Person@example.com", "CLI account is read from the login status")
        let ideAccount = AntigravityQuota.Snapshot(source: .ide, rows: ideRows, account: "person@example.com")
        let same = AntigravityQuota.display([.ide: ideAccount,
            .cli: .init(source: .cli, rows: cliRows, account: cliAccount)])
        check(same.count == 1 && same.first?.title == "Antigravity" && same.first?.sources == [.ide, .cli],
              "same signed-in account deduplicates across IDE and CLI")
        let different = AntigravityQuota.display([.ide: ideAccount,
            .cli: .init(source: .cli, rows: cliRows, account: "someone-else@example.com")])
        check(different.map(\.title) == ["Antigravity IDE", "Antigravity CLI"],
              "different accounts keep both quota snapshots")
        let unknown = AntigravityQuota.display([.ide: ideAccount,
            .cli: .init(source: .cli, rows: cliRows, account: nil)])
        check(unknown.count == 2, "an unverified identity is never merged")
        let reading = AntigravityQuota.Reading(fraction: 0.5, reset: Date().addingTimeInterval(3600))
        let deviceRows = [AntigravityQuota.Row(id: "gemini", title: "Gemini", short: reading, weekly: reading, model: nil)]
        let deviceIDE = AntigravityQuota.Snapshot(source: .ide, rows: deviceRows, account: "person@example.com")
        var deviceCLI = AntigravityQuota.Snapshot(source: .cli, rows: deviceRows, account: "Person@example.com")
        let sameDevice = AntigravityQuota.deviceSamples([.ide: deviceIDE, .cli: deviceCLI])
        check(sameDevice.count == 1 && sameDevice.first?.deviceName == "Antigravity"
              && sameDevice.first?.items.map(\.label) == ["Gemini 5h", "Gemini Weekly"],
              "one Passport page per confirmed Antigravity account with group labels")
        deviceCLI.account = "someone-else@example.com"
        let separateDevice = AntigravityQuota.deviceSamples([.ide: deviceIDE, .cli: deviceCLI])
        check(separateDevice.count == 2 && Set(separateDevice.map(\.agent)).count == 2,
              "different Antigravity accounts reach Passport as distinct quota cards")
        let modelQuota = Data("""
        {"userStatus":{"cascadeModelConfigData":{"clientModelConfigs":[
          {"label":"Gemini","quotaInfo":{"remainingFraction":0.5}},
          {"label":"Disabled","disabled":true,"quotaInfo":{"remainingFraction":1}}
        ]}}}
        """.utf8)
        let modelRows = try! AntigravityQuota.models(modelQuota)
        check(modelRows.count == 1 && modelRows.first?.model?.fraction == 0.5
              && modelRows.first?.short == nil && modelRows.first?.weekly == nil,
              "older IDE model quotas do not claim a specific quota window")
        let payload:[String:Any]=["session_id":"session","cwd":"/tmp/project","turn_id":"turn","tool_name":"Bash"]
        for agent in AgentID.allCases where agent != .antigravity && agent != .codex {
            let input=agent == .cursor ? payload.merging(["status":"completed","conversation_id":"session","generation_id":"turn"]){_,b in b}:payload
            let event=AgentEvent.parse(agent:agent,event:agent == .cursor ? "stop":agent == .gemini ? "AfterAgent" : "Stop",payload:input)
            check(event?.kind == .completed && event?.project=="project","completion mapping "+agent.rawValue)
            check(event!.id==event!.id.lowercased() && UUID(uuidString:event!.id) != nil,"new event UUIDs are canonical "+agent.rawValue)
            let data=try! JSONEncoder().encode(event!)
            check(!String(data:data,encoding:.utf8)!.contains("/tmp"),"no full directory in normalized event")
        }
        // Native lifecycle separation: never turn a child's terminal event into
        // a root completion, including when it carries a valid main session ID.
        for agent in AgentID.allCases {
            for name in ["SubagentStop","SubagentStart","subagentStop","TaskCompleted","TeammateIdle"] {
                check(AgentEvent.parse(agent:agent,event:name,payload:payload.merging(["agent_id":"child","subagent_type":"worker","status":"completed"]){_,b in b})==nil,"child lifecycle ignored "+agent.rawValue+" "+name)
            }
        }
        check(AgentEvent.parse(agent:.gemini,event:"AfterTool",payload:payload)==nil,"tool success is not turn completion")
        check(AgentEvent.parse(agent:.claude,event:"PreToolUse",payload:payload)==nil,"ordinary tool not a question")
        var question=payload;question["tool_name"]="request_user_input_async"
        check(AgentEvent.parse(agent:.codex,event:"PreToolUse",payload:question)?.kind == .input,"Codex local question hook")
        question["parent_session_id"]="parent"
        check(AgentEvent.parse(agent:.codex,event:"Stop",payload:question)==nil,"child completion filtered")
        check(AgentEvent.parse(agent:.claude,event:"Notification",payload:["notification_type":"auth_success"])==nil,"ignore authentication notices")
        check(AgentEvent.parse(agent:.gemini,event:"Notification",payload:["notification_type":"ToolPermission"])?.kind == .approval,"Gemini approval")
        check(AgentEvent.parse(agent:.zcode,payload:["hookEventName":"Stop","sessionId":"s"])?.kind == .completed,"ZCode camelCase")
        let ideStop: [String: Any] = ["hookEventName": "Stop", "terminationReason": "NO_TOOL_CALL",
            "fullyIdle": true, "conversationId": "ide-conversation", "lastUserInput": "private prompt"]
        let cliStop: [String: Any] = ["hook_event_name": "Stop", "termination_reason": "error",
            "fully_idle": true, "conversation_id": "cli-conversation", "error": "private error"]
        let ideEvent = AgentEvent.parse(agent: .antigravity, payload: ideStop)
        let cliEvent = AgentEvent.parse(agent: .antigravity, payload: cliStop)
        check(ideEvent?.kind == .completed && ideEvent?.session == "ide-conversation",
              "Antigravity IDE completion and conversation")
        check(cliEvent?.kind == .failed && cliEvent?.session == "cli-conversation",
              "Antigravity CLI failure and conversation")
        let cliWire = try! JSONSerialization.data(withJSONObject: cliEvent!.deviceBody)
        check(cliEvent?.deviceBody["agent"] as? String == AgentID.custom("antigravity").rawValue
              && String(decoding: cliWire, as: UTF8.self).contains("Antigravity")
              && !String(decoding: cliWire, as: UTF8.self).contains("private"), "Antigravity wire omits error details")
        for reason in ["USER_CANCELED", "TERMINAL_STEP_TYPE", "UNKNOWN"] {
            let event = AgentEvent.parse(agent: .antigravity, event: "Stop",
                                         payload: ["terminationReason": reason, "fullyIdle": true])
            check(event == nil, "Antigravity does not misclassify \(reason)")
        }
        check(AgentEvent.parse(agent: .antigravity, event: "Stop",
                               payload: ["terminationReason": "NO_TOOL_CALL", "fullyIdle": false]) == nil,
              "Antigravity still has ongoing work")
        let foreignHook: [String: Any] = ["other": ["Stop": [["type": "command", "command": "other"]]]]
        let agyHooks = try! AgentInstaller.merged(foreignHook, agent: .antigravity, install: true)
        let managedHook = agyHooks["vibe-companion-antigravity"] as? [String: Any]
        let stop = managedHook?["Stop"] as? [[String: Any]]
        check(stop?.count == 1 && stop?.first?["timeout"] as? Int == 2,
              "Antigravity uses one native flat Stop hook with a seconds timeout")
        check(NSDictionary(dictionary: agyHooks).isEqual(to: try! AgentInstaller.merged(agyHooks, agent: .antigravity, install: true)),
              "Antigravity installation is idempotent")
        check(NSDictionary(dictionary: foreignHook).isEqual(to: try! AgentInstaller.merged(agyHooks, agent: .antigravity, install: false)),
              "Antigravity uninstall preserves other named hooks")
        check((try? AgentInstaller.merged(["vibe-companion-antigravity": foreignHook["other"]!],
                                         agent: .antigravity, install: true)) == nil,
              "Antigravity preserves a foreign hook with the same name")
        check(AgentInstaller.events(.codex).count==3,"Codex installs only three alert callbacks")
        let legacyEvents=["SessionStart","UserPromptSubmit","PermissionRequest","Stop","PreToolUse","PostToolUse","Interrupt","SessionEnd"]
        let legacyHooks=Dictionary(uniqueKeysWithValues:legacyEvents.map { event in
            (event,[["hooks":[["type":"command","command":AgentInstaller.command(.codex,event)]]]])
        })
        let migrated=try! AgentInstaller.merged(["hooks":legacyHooks,"description":"Existing description"],agent:.codex,install:true)
        let migratedHooks=migrated["hooks"] as! [String:Any]
        check(Set(migratedHooks.keys)==Set(AgentInstaller.events(.codex)+AgentInstaller.quotaEvents(.codex)),"legacy lifecycle hooks removed during reinstall")
        check(migrated["description"] as? String=="Existing description","existing file description preserved")
        for event in AgentInstaller.events(.codex) {
            let groups=migratedHooks[event] as! [[String:Any]],handlers=groups[0]["hooks"] as! [[String:Any]]
            check(handlers[0]["statusMessage"] as? String==AgentInstaller.codexStatus(event),"Codex hook purpose is identifiable")
        }
        for id in [AgentID.codex,.claude,.qwen,.gemini,.zcode] {
            let old=id == .gemini ? ["SessionStart","BeforeAgent","AfterAgent","Notification","SessionEnd"] : id == .zcode ? ["SessionStart","UserPromptSubmit","PermissionRequest","Stop"] : legacyEvents
            let entries=Dictionary(uniqueKeysWithValues:old.map { event in (event,[["hooks":[["type":"command","command":AgentInstaller.command(id,event)]]]]) })
            let source:[String:Any]=id == .zcode ? ["hooks":["enabled":true,"events":entries]] : ["hooks":entries]
            let cleaned=try! AgentInstaller.merged(source,agent:id,install:true)["hooks"] as! [String:Any]
            let callbacks=id == .zcode ? cleaned["events"] as! [String:Any] : cleaned
            check(Set(callbacks.keys)==Set(AgentInstaller.events(id)+AgentInstaller.quotaEvents(id)),"old silent hooks removed for "+id.rawValue)
        }
        for event in ["SessionStart","UserPromptSubmit","BeforeAgent","PostToolUse","SessionEnd","Interrupt","started","resolved"] {
            check(AgentEvent.parse(agent:.codex,event:event,payload:payload)==nil,"ignore obsolete lifecycle callback "+event)
        }
        for agent in AgentID.allCases {
            check(AgentEvent.parse(agent:agent,event:"Notification",payload:["notification_type":"idle_prompt"])==nil,"idle is not a new question "+agent.rawValue)
        }
        check(AgentEvent.parse(agent:.claude,event:"Notification",payload:["notification_type":"permission_prompt"])==nil,"dedicated permission hook owns approval")
        check(AgentEvent.parse(agent:.claude,event:"Notification",payload:["notification_type":"elicitation_dialog"])?.kind == .input,"real MCP question retained")
        let center=AgentCenter(preview:true);center.enabled=true
        var delivered=0;center.deliver={_ in delivered+=1}
        check(AgentEvent.parse(agent:.codex,event:"Stop",payload:payload)==nil,"unverified Codex Stop stays silent")
        let immediate=AgentEvent.parse(agent:.claude,event:"Stop",payload:payload)!
        center.accept(immediate)
        check(delivered==1,"completion delivered synchronously without debounce")
        center.accept(immediate)
        check(delivered==1,"immediate delivery retains duplicate filtering")
        var stale=immediate;stale.created-=20;center.accept(stale)
        check(delivered==1,"expired events remain ignored")
        let epoch=Date().timeIntervalSince1970
        func notice(_ agent:AgentID,_ session:String,_ kind:AgentKind,_ request:String)->AgentEvent {
            AgentEvent(agent:agent,kind:kind,session:session,
                       key:AgentEvent.digest(agent.rawValue+session+kind.rawValue+request),project:"",created:epoch)
        }
        for agent in AgentID.allCases {
            let gate=AgentCenter(preview:true);gate.enabled=true
            var received:[AgentKind]=[];gate.deliver={received.append($0.kind)}
            let first=notice(agent,"one",.input,"question")
            let overlap=notice(agent,"one",.approval,"permission")
            gate.accept(first,now:epoch)
            check(received==[.input],"first event is immediate "+agent.rawValue)
            gate.accept(overlap,now:epoch+0.2)
            gate.accept(notice(agent,"one",.completed,"stop"),now:epoch+0.8)
            check(received==[.input],"cross-kind overlap suppressed "+agent.rawValue)
            gate.accept(notice(agent,"two",.approval,"other"),now:epoch+0.9)
            check(received.count==2,"different session is independent "+agent.rawValue)
            gate.accept(notice(agent,"one",.approval,"next"),now:epoch+1)
            check(received.count==3,"one-second boundary does not slide "+agent.rawValue)
            gate.accept(overlap,now:epoch+2.1)
            check(received.count==3,"discarded callback retries stay deduplicated "+agent.rawValue)
        }
        let independent=AgentCenter(preview:true);independent.enabled=true
        var independentCount=0;independent.deliver={_ in independentCount+=1}
        independent.accept(notice(.claude,"same",.input,"a"),now:epoch)
        independent.accept(notice(.codex,"same",.approval,"b"),now:epoch+0.1)
        check(independentCount==2,"different agents sharing a session string stay independent")
        independent.accept(notice(.claude,"unknown",.approval,"c"),now:epoch+0.2)
        independent.accept(notice(.claude,"unknown",.input,"d"),now:epoch+0.3)
        independent.accept(notice(.claude,"",.input,"e"),now:epoch+0.4)
        independent.accept(notice(.claude,"",.approval,"f"),now:epoch+0.5)
        check(independentCount==6,"unknown identities never collapse unrelated sessions")
        for id in [AgentID.codex,.claude,.zcode,.gemini,.qwen] {
            let foreign:[String:Any]=["type":"command","command":"my-other-hook"]
            let originals:[String:Any]=id == .zcode ? ["mcp":["keep":true],"hooks":["enabled":false,"events":["Stop":[["hooks":[foreign]]]]]] : ["mcp":["keep":true],"hooks":["Stop":[["hooks":[foreign]]]]]
            let first=try! AgentInstaller.merged(originals,agent:id,install:true)
            let configured=first["hooks"] as! [String:Any]
            let configuredEvents=id == .zcode ? configured["events"] as! [String:Any] : configured
            let handler=configuredEvents[id == .gemini ? "AfterAgent" : "Stop"] as! [[String:Any]]
            let last=handler.last!["hooks"] as! [[String:Any]]
            check((last[0]["timeout"] as? Int)==(id == .zcode ? nil : (id == .gemini || id == .qwen ? 2000 : 2)),"native timeout units "+id.rawValue)
            let second=try! AgentInstaller.merged(first,agent:id,install:true)
            check(NSDictionary(dictionary:first).isEqual(to:second),"idempotent install "+id.rawValue)
            let removed=try! AgentInstaller.merged(second,agent:id,install:false)
            check((removed["mcp"] as? [String:Bool])?["keep"]==true,"other config preserved")
            let h=removed["hooks"] as! [String:Any],events=id == .zcode ? h["events"] as! [String:Any] : h
            check((events["Stop"] as? [[String:Any]])?.count==1,"uninstall keeps foreign hooks")
            check(!String(data:try! JSONSerialization.data(withJSONObject:removed),encoding:.utf8)!.contains(AgentInstaller.marker),"owned hooks removed")
        }
        let toml="model = 'custom'\n[features]\nhooks = false\nother = true\n[projects.foo]\ntrust_level = 'trusted'"
        let enabled=try! AgentInstaller.enableCodex(toml)
        check(enabled.contains("hooks = true") && enabled.contains("other = true") && enabled.contains("trust_level = 'trusted'"),"TOML preserves unrelated keys")
        check(try! AgentInstaller.enableCodex(enabled)==enabled,"TOML idempotence")
        let malformed:[String:Any]=["hooks":["Stop":"broken"]]
        check((try? AgentInstaller.merged(malformed,agent:.claude,install:true))==nil,"reject malformed config before writes")
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-agent-config-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        try! AgentInstaller.privateWrite(Data("original".utf8),to:file,backup:false)
        check((try! FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? NSNumber)?.intValue==0o600,"endpoint/config private")
        let link=file.appendingPathExtension("link")
        try! FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
        try! AgentInstaller.privateWrite(Data("updated".utf8),to:link,backup:false)
        check((try? FileManager.default.destinationOfSymbolicLink(atPath:link.path)) != nil,"symlink preserved")
        check((try? String(contentsOf:file,encoding:.utf8))=="updated","symlink target updated")
        try! FileManager.default.removeItem(at:link)
        // Integration test: real ephemeral sockets, helper subprocess, endpoint replacement.
        var firstCount=0,secondCount=0
        let endpoint=file.appendingPathExtension("endpoint")
        let first=AgentReceiver(endpoint:endpoint),second=AgentReceiver(endpoint:endpoint)
        try! first.start{_ in firstCount+=1}
        let old=try! Data(contentsOf:endpoint)
        try! second.start{_ in secondCount+=1}
        let replacement=try! Data(contentsOf:endpoint)
        check(old != replacement,"port/token rotate on restart")
        let process=Process();process.executableURL=Bundle.main.executableURL
        process.arguments=[AgentInstaller.marker,"claude","Stop"]
        var environment=ProcessInfo.processInfo.environment;environment["VIBE_AGENT_ENDPOINT"]=endpoint.path;process.environment=environment
        let input=Pipe(),output=Pipe();process.standardInput=input;process.standardOutput=output
        try! process.run();input.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject:payload));try! input.fileHandleForWriting.close();process.waitUntilExit()
        check(process.terminationStatus==0,"hook process succeeds")
        check(String(data:output.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines)=="{}","hook output does not change Agent decision")
        let deadline=Date().addingTimeInterval(2)
        while secondCount==0 && Date()<deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
        check(secondCount==1 && firstCount==0,"helper rereads new endpoint after port change")
        var customEvents:[AgentEvent]=[],customQuotas:[AgentQuotaSample]=[]
        let publicEndpoint=file.appendingPathExtension("public-endpoint")
        let custom=AgentReceiver(endpoint:publicEndpoint)
        try! custom.start(quota:{customQuotas.append($0)}) {customEvents.append($0)}
        defer{try? FileManager.default.removeItem(at:publicEndpoint)}
        func invoke(_ args:[String],_ data:Data=Data(),endpoint:URL?=nil,status:Int32=0)->[String:Any] {
            let child=Process();child.executableURL=Bundle.main.executableURL;child.arguments=args
            var env=ProcessInfo.processInfo.environment;env["VIBE_AGENT_ENDPOINT"]=(endpoint ?? publicEndpoint).path;child.environment=env
            let input=Pipe(),output=Pipe();child.standardInput=input;child.standardOutput=output
            try! child.run();input.fileHandleForWriting.write(data);try! input.fileHandleForWriting.close()
            let deadline=Date().addingTimeInterval(3)
            while child.isRunning && Date()<deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.005)) }
            check(!child.isRunning,"bounded helper call")
            let reply=output.fileHandleForReading.readDataToEndOfFile()
            check(child.terminationStatus==status,"bridge exit status "+args.joined(separator:" "))
            check(!String(decoding:reply,as:UTF8.self).contains("private-fixture"),"diagnostics never echo input")
            return try! JSONSerialization.jsonObject(with:reply) as! [String:Any]
        }
        func publicCall(_ flag:String,_ body:[String:Any],extra:[String]=[]) {
            let reply=invoke([flag]+extra,try! JSONSerialization.data(withJSONObject:body))
            check(reply.isEmpty,"public helper remains fail open")
        }
        let alert:[String:Any]=["schema":1,"source":"test-company","name":"Company Agent","event":"approval","session_id":"s","event_id":"r1"]
        let quota:[String:Any]=["schema":1,"source":"test-company","name":"Company Agent","sample_id":"p1","observed_at":Date().timeIntervalSince1970,"items":[["label":"Weekly","remaining":42.5,"window_minutes":10080]]]
        check(invoke(["--check"])["status"] as? String=="reachable","live desktop replies to an authenticated probe")
        let staleEndpoint=file.appendingPathExtension("staleEndpoint")
        defer{try? FileManager.default.removeItem(at:staleEndpoint)}
        var wrong=try! JSONSerialization.jsonObject(with:Data(contentsOf:publicEndpoint)) as! [String:Any]
        wrong["token"]=String(repeating:"0",count:64)
        try! AgentInstaller.privateWrite(JSONSerialization.data(withJSONObject:wrong),to:staleEndpoint,backup:false)
        check(invoke(["--check"],endpoint:staleEndpoint,status:3)["code"] as? String=="companion_unreachable","stale credentials cannot pass a probe")
        for (flag,body) in [("--notify",alert),("--quota",quota)] {
            let data=try! JSONSerialization.data(withJSONObject:body)
            check(invoke([flag,"--check"],data)["status"] as? String=="valid","dry run validates the real payload")
            check(invoke([flag,"--check"],Data("private-fixture".utf8),status:2)["code"] as? String=="expected_json_object","malformed input")
            check(invoke([flag,"--check"],Data(repeating:32,count:flag=="--quota" ? 8193:4097),status:2)["code"] as? String=="input_too_large","size cap")
        }
        var invalid=quota
        invalid["items"]=[["label":"Weekly","remaining":"private-fixture"]]
        let problem=invoke(["--check","--quota"],try! JSONSerialization.data(withJSONObject:invalid),status:2)
        check(problem["field"] as? String=="items[0].remaining" && problem["code"] as? String=="number_0_100","actionable validation error")
        publicCall("--quota",invalid)
        publicCall("--notify",[:])
        RunLoop.current.run(until:Date().addingTimeInterval(0.05))
        check(customEvents.isEmpty && customQuotas.isEmpty,"probes, dry runs and malformed callbacks never publish")
        publicCall("--notify",alert)
        publicCall("--quota",quota)
        let publicDeadline=Date().addingTimeInterval(2)
        while (customEvents.isEmpty || customQuotas.isEmpty) && Date()<publicDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
        check(customEvents.first?.displayTitle=="Company Agent" && customEvents.first?.kind == .approval,"public notification helper IPC round trip")
        check(customQuotas.first?.items.first?.remaining==42.5 && customQuotas.first?.agent==customEvents.first?.agent,"public quota helper round trip shares opaque source identity")
        let longLabels=(0..<AgentQuotaSample.maxItems).map { String(repeating:"\\",count:22)+String(format:"%02d",$0) }
        publicCall("--quota",["schema":1,"source":"test-company","name":"Company Agent","sample_id":"many",
            "observed_at":Date().timeIntervalSince1970,"items":longLabels.map {
                ["label":$0,"amount":"123456789012.34","currency":"USD"] as [String:Any]
            }])
        let manyDeadline=Date().addingTimeInterval(2)
        while customQuotas.count<2 && Date()<manyDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
        check(customQuotas.last?.items.map(\.label)==longLabels,"the real public bridge retains all 32 quota metrics")
        publicCall("--vibe-quota-hook",["schema":1,"source":"dsh-deepseek","name":"DSH - DeepSeek","account":"opaque-account","sample_id":"dsh-p1","observed_at":Date().timeIntervalSince1970,"items":[["label":"Balance USD","amount":"12.50","currency":"USD"]]],extra:["dsh"])
        let dshDeadline=Date().addingTimeInterval(2)
        while !customQuotas.contains(where:{$0.agent == .dsh}) && Date()<dshDeadline {RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
        check(customQuotas.contains(where:{$0.agent == .dsh && $0.items.first?.amount=="12.50"}),"real DSH helper process forwards to builtin balance identity")
        let desktop=AgentCenter(preview:true),liveEndpoint=file.appendingPathExtension("receipts")
        let live=AgentReceiver(endpoint:liveEndpoint)
        try! live.start(center:desktop)
        desktop.enabled=false
        func receipt(_ flag:String,_ input:[String:Any],_ status:Int32=0)->String {
            let result=invoke([flag,"--receipt"],try! JSONSerialization.data(withJSONObject:input),endpoint:liveEndpoint,status:status)
            return (result["status"] ?? result["code"]) as? String ?? ""
        }
        let info=invoke(["--check"],endpoint:liveEndpoint)
        check(info["bridge_version"] as? Int==5,"check negotiates receipt support")
        let fixtures=info["examples"] as! [String:[String:Any]]
        for action in ["notify","quota"] {
            let body=fixtures[action]!
            check(invoke(["--"+action,"--check"],try! JSONSerialization.data(withJSONObject:body))["status"] as? String=="valid","fresh check example")
            check(receipt("--"+action,body,2)=="test_only","example cannot enter real desktop lists")
            publicCall("--"+action,body)
        }
        check(desktop.recent.isEmpty && desktop.quota.samples.isEmpty,"safe examples never reach the desktop")
        check(receipt("--notify",alert)=="alerts_disabled" && desktop.recent.count==1,"receipt distinguishes disabled alerts")
        desktop.enabled=true
        check(receipt("--notify",alert,4)=="duplicate","real desktop event dedupe")
        var another=alert;another["event_id"]="next"
        check(receipt("--notify",another,4)=="suppressed","same-session overlap")
        another["session_id"]="other"
        check(receipt("--notify",another)=="accepted" && desktop.recent.count==2,"new session accepted")
        another["private-fixture"]="private-fixture"
        check(receipt("--notify",another,2)=="unexpected_field","unexpected fields are rejected without echo")
        check(receipt("--quota",quota)=="accepted" && desktop.quota.samples.count==1,"desktop quota acceptance")
        check(receipt("--quota",quota,4)=="duplicate","duplicate sample receipt")
        var older=quota;older["sample_id"]="earlier";older["observed_at"]=Date().timeIntervalSince1970-60
        check(receipt("--quota",older,4)=="older","old observation rejected")
        check(invoke(["--quota","--receipt"],try! JSONSerialization.data(withJSONObject:quota),endpoint:staleEndpoint,status:3)["code"] as? String=="receipt_unknown","no acknowledgement is inconclusive")
        check(invoke(["--notify","--quota"],status:2)["code"] as? String=="invalid_arguments","ambiguous operation never dispatches")
        if let i=CommandLine.arguments.firstIndex(of:"--client-test") {
            AgentBridgeTests.externalClient(script:CommandLine.arguments[i+1],endpoint:liveEndpoint,check:{check($0,$1)})
            check(desktop.recent.contains{$0.displayTitle=="Example Agent"} &&
                  desktop.quota.samples[.custom("example-agent")]?.items.first?.remaining==0,"external client reaches real desktop state")
        }
        withExtendedLifetime((live,desktop)){}
        let profiles=tempDSHProfiles(file)
        defer{try? FileManager.default.removeItem(at:profiles)}
        check(!AgentInstaller.dshInstalled(profiles:profiles),"staging a DSH bundle alone is not installation")
        let profile=profiles.appendingPathComponent("desktop"),package=profile.appendingPathComponent("node_modules/vibe-companion-dsh")
        try! FileManager.default.createDirectory(at:package,withIntermediateDirectories:true)
        try! Data("{\"dsh\":{\"profile\":{\"bundles\":[\"vibe-companion-dsh\"]}}}".utf8).write(to:profile.appendingPathComponent("package.json"))
        try! Data("{\"name\":\"vibe-companion-dsh\",\"main\":\"index.js\",\"dsh\":{\"bundle\":{\"patch\":\"cordis.patch.yml\"}}}".utf8).write(to:package.appendingPathComponent("package.json"))
        try! Data().write(to:package.appendingPathComponent("index.js"))
        check(!AgentInstaller.dshInstalled(profiles:profiles),"missing DSH patch cannot authorize quota samples")
        try! Data().write(to:package.appendingPathComponent("cordis.patch.yml"))
        check(AgentInstaller.dshInstalled(profiles:profiles),"registered DSH desktop bundle with entry and patch is installed")
        withExtendedLifetime(custom){}
        withExtendedLifetime((first,second)){}
        var agyKind: AgentKind?
        let agyReceiver = AgentReceiver(endpoint: endpoint)
        try! agyReceiver.start { agyKind = $0.kind }
        let agy = Process()
        agy.executableURL = Bundle.main.executableURL
        agy.arguments = [AgentInstaller.marker, "antigravity", "Stop"]
        agy.environment = environment
        let agyInput = Pipe(), agyOutput = Pipe()
        agy.standardInput = agyInput
        agy.standardOutput = agyOutput
        try! agy.run()
        agyInput.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: cliStop))
        try! agyInput.fileHandleForWriting.close()
        agy.waitUntilExit()
        let agyReply = try! JSONSerialization.jsonObject(with: agyOutput.fileHandleForReading.readDataToEndOfFile()) as? [String: String]
        check(agy.terminationStatus == 0 && agyReply == ["decision": "stop"], "Antigravity helper permits normal stopping")
        let agyDeadline = Date().addingTimeInterval(2)
        while agyKind == nil && Date() < agyDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        check(agyKind == nil, "Antigravity helper suppresses errors without verifiable root transcript metadata")
        withExtendedLifetime(agyReceiver) {}
        print("Agent host tests: PASS (ten mappings, config merge/uninstall, real helpers, dynamic IPC port)")
    }
    private static func tempDSHProfiles(_ base:URL)->URL {base.appendingPathExtension("dsh-profiles")}
}

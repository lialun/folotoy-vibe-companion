import Foundation
import Darwin
import SQLite3
import CommonCrypto
import os

// Uses isolated homes, synthetic credentials, the packaged hook process and a
// real loopback HTTP fixture. Never logs in or reads the user's Agent accounts.
enum AgentNativeTests {
    static func run(_ check:@escaping (Bool,String)->Void) {
        let fm=FileManager.default,home=fm.temporaryDirectory.appendingPathComponent("vibe-native-tests-"+UUID().uuidString)
        try! fm.createDirectory(at:home,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]);defer{try? fm.removeItem(at:home)}
        let now=Date(timeIntervalSince1970:1893456000),reset="2030-01-02T00:00:00Z"
        func bytes(_ value:Any)->Data {try! JSONSerialization.data(withJSONObject:value,options:.sortedKeys)}
        func write(_ data:Data,_ path:URL) {try! AgentInstaller.privateWrite(data,to:path,backup:false)}
        func json(_ text:String)->Data {Data(text.utf8)}
        func wait(_ condition:()->Bool,seconds:TimeInterval=3) {let end=Date().addingTimeInterval(seconds);while !condition() && Date()<end {RunLoop.current.run(until:Date().addingTimeInterval(0.005))};check(condition(),"native asynchronous operation completed")}
        func asyncResult<T>(_ operation:@escaping() async throws->T)->Result<T,Error> {
            let result=OSAllocatedUnfairLock(initialState:Result<T,Error>?.none)
            let task=Task.detached {let r:Result<T,Error>;do{r = .success(try await operation())}catch{r = .failure(error)};result.withLock{$0=r}}
            wait{result.withLock{$0 != nil}};defer{task.cancel()};return result.withLock{$0!}
        }
        func failed<T>(_ result:Result<T,Error>,_ reason:NativeQuotaFailure.Reason?=nil)->Bool {
            guard case .failure(let e)=result else{return false};return reason==nil || (e as? NativeQuotaFailure)?.reason==reason
        }
        func throwsReason(_ reason:NativeQuotaFailure.Reason,_ operation:()throws->Void) {do{try operation();check(false,"expected native quota rejection")}catch{check((error as? NativeQuotaFailure)?.reason==reason,"native quota rejection reason")}}
        let helper=home.appendingPathComponent("space and 'quote'/agent-bridge")
        let foreign:[String:Any]=["command":"external-notifier","timeout":7]
        let original:[String:Any]=["version":1,"other":["preserve":true],"hooks":["stop":[foreign],"afterFileEdit":[foreign]]]
        let first=try! AgentNativeIntegration.cursorMerged(original,install:true,helper:helper)
        let second=try! AgentNativeIntegration.cursorMerged(first,install:true,helper:helper)
        check(NSDictionary(dictionary:first).isEqual(to:second),"Cursor config merge is idempotent")
        let stop=(first["hooks"] as! [String:Any])["stop"] as! [[String:Any]]
        check(stop.count==2 && stop[0]["timeout"] as? Int==7 && stop[1]["command"] as? String==AgentInstaller.quote(helper.path)+" --vibe-agent-hook cursor stop","Cursor preserves foreign hooks and quotes helper paths")
        check(AgentNativeIntegration.cursorInstalled(first,helper:helper),"Cursor reads actual native hook installation")
        let removed=try! AgentNativeIntegration.cursorMerged(first,install:false,helper:helper)
        check(!AgentNativeIntegration.cursorInstalled(removed,helper:helper) && NSDictionary(dictionary:removed).isEqual(to:original),"Cursor uninstall removes only our handler")
        check((try? AgentNativeIntegration.cursorMerged(["hooks":["stop":"broken"]],install:true))==nil,"Cursor malformed config remains untouched")
        check((try? AgentNativeIntegration.cursorMerged(["version":2],install:true))==nil,"Cursor unknown config schema remains untouched")
        check((try? AgentNativeIntegration.cursorMerged(["version":true],install:true))==nil,"Cursor schema bool is not version one")

        let bundle=home.appendingPathComponent("prepared"),managed=home.appendingPathComponent("plugins/managed/vibe-companion")
        try! AgentNativeIntegration.prepareKimi(at:bundle,helper:helper)
        check(!AgentNativeIntegration.kimiInstallation(home:home,helper:helper).installed,"Kimi prepared files alone never mean installed")
        try! AgentNativeIntegration.prepareKimi(at:managed,helper:helper)
        let registry=home.appendingPathComponent("plugins/installed.json")
        var entry:[String:Any]=["id":"vibe-companion","root":managed.path,"source":"local-path","enabled":true,"installedAt":"2030-01-01T00:00:00Z"]
        write(bytes(["version":1,"plugins":[entry]]),registry)
        let signature=AgentNativeIntegration.configurationSignature(files:[registry])
        check(signature==AgentNativeIntegration.configurationSignature(files:[registry]),"native configuration metadata checks are stable without changes")
        check(AgentNativeIntegration.kimiInstallation(home:home,helper:helper).installed,"Kimi validates enabled native registration and managed manifest")
        entry["enabled"]=false;write(bytes(["version":1,"plugins":[entry]]),registry)
        check(!AgentNativeIntegration.kimiInstallation(home:home,helper:helper).installed,"Kimi native disable stops installation status")
        check(signature != AgentNativeIntegration.configurationSignature(files:[registry]),"native registry changes trigger readiness re-detection")
        entry["enabled"]=true;entry["root"]=bundle.path;write(bytes(["version":1,"plugins":[entry]]),registry)
        check(!AgentNativeIntegration.kimiInstallation(home:home,helper:helper).installed,"Kimi rejects a registry outside native managed roots")
        entry["root"]=managed.path;write(bytes(["version":1,"plugins":[entry]]),registry)
        let manifest=AgentNativeIntegration.kimiManifest(helper:helper)
        check((manifest["hooks"] as! [[String:Any]]).map{$0["event"] as! String}==["Stop","PermissionRequest","StopFailure"],"Kimi subscribes only attention events")
        var damaged=manifest;damaged["hooks"]=[];write(bytes(damaged),managed.appendingPathComponent("kimi.plugin.json"))
        check(!AgentNativeIntegration.kimiInstallation(home:home,helper:helper).installed,"Kimi missing hooks are not installed")
        check(AgentInstallNotice(agent:.kimi).title.contains("准备"),"Kimi setup notice cannot claim installation before native activation")

        let cursorPayload:[String:Any]=["status":"completed","conversation_id":"conversation","generation_id":"turn-1","workspace_roots":["/private/project"],"prompt":"NEVER FORWARD THIS","response":"PRIVATE"]
        let completion=AgentEvent.parse(agent:.cursor,event:"stop",payload:cursorPayload)!
        check(completion.session=="conversation" && completion.kind == .completed,"Cursor native completion/session mapping")
        for status in ["aborted","cancelled","unknown",""] {var p=cursorPayload;p["status"]=status;check(AgentEvent.parse(agent:.cursor,event:"stop",payload:p)==nil,"Cursor cancellation and unknown status never mean completion")}
        var cursorError=cursorPayload;cursorError["status"]="error";check(AgentEvent.parse(agent:.cursor,event:"stop",payload:cursorError)?.kind == .failed,"Cursor reports native failure")
        check(AgentEvent.parse(agent:.cursor,event:"afterFileEdit",payload:cursorPayload)==nil,"Cursor file edits do not mean task completion")
        var child=cursorPayload;child["subagent_type"]="worker";check(AgentEvent.parse(agent:.cursor,event:"stop",payload:child)==nil,"Cursor subagent completion filtered")
        for event in [completion,AgentEvent.parse(agent:.kimi,event:"PermissionRequest",payload:["session_id":"kimi-one","turn_id":"turn-one"])!] {
            let encoded=try! JSONEncoder().encode(event)
            check(!String(data:encoded,encoding:.utf8)!.contains("PRIVATE") && !String(data:encoded,encoding:.utf8)!.contains("NEVER FORWARD"),"only Agent metadata crosses the bridge")
            check((event.deviceBody["agent"] as? String)?.hasPrefix("x-")==true && event.deviceBody["name"] as? String==event.agent.title,"new Agents reuse released firmware custom-name protocol")
        }
        check(AgentEvent.parse(agent:.kimi,event:"StopFailure",payload:[:])?.kind == .failed,"Kimi native error mapping")
        check(AgentEvent.parse(agent:.kimi,event:"Stop",payload:["finish_reason":"stop"])?.kind == .completed,"Kimi native completion mapping")
        check(AgentEvent.parse(agent:.kimi,event:"Stop",payload:["finish_reason":"length"])?.kind == .failed,"Kimi exhausted response is failure")
        for payload:[String:Any] in [["finish_reason":"cancelled"],["stop_hook_active":true],["is_subagent":true]] {check(AgentEvent.parse(agent:.kimi,event:"Stop",payload:payload)==nil,"Kimi cancellation/continuation/subagent suppressed")}

        let cursorBody=bytes(["billingCycleEnd":reset,"individualUsage":["plan":["totalPercentUsed":25,"autoPercentUsed":0,"apiPercentUsed":100]]])
        let cursor=try! AgentAccountQuota.parse(agent:.cursor,data:cursorBody,owner:"account",now:now)
        check(cursor.items.map(\.remaining)==[75,100,0],"Cursor preserves real zero and independent plan lanes")
        let team=try! AgentAccountQuota.parse(agent:.cursor,data:bytes(["teamUsage":["pooled":["used":20,"limit":40]]]),owner:"team",now:now)
        check(team.items.first?.label=="Team pool" && team.items.first?.remaining==50,"Cursor team pool fallback")
        check((try? AgentAccountQuota.parse(agent:.cursor,data:bytes(["individualUsage":["plan":["totalPercentUsed":true]]]),owner:"account",now:now))==nil,"Cursor booleans are not quota percentages")
        check((try? AgentAccountQuota.parse(agent:.cursor,data:json("{}"),owner:"account",now:now))==nil,"Cursor missing fields never imply full allowance")
        check((try? AgentAccountQuota.parse(agent:.cursor,data:bytes(["billingCycleEnd":"bad","individualUsage":["plan":["totalPercentUsed":0]]]),owner:"account",now:now))==nil,"Cursor malformed reset cannot create stale full quota")
        let kimiBody=bytes(["usages":["limit_5h":["used_ratio":0.25,"reset_time":reset],"limit_7d":["used_ratio":1,"reset_time":reset],"limit_month_total":["used_ratio":0.5,"reset_time":reset],"limit_month_code":["used_ratio":0.2,"reset_time":reset]]])
        let kimi=try! AgentAccountQuota.parse(agent:.kimi,data:kimiBody,owner:"account",now:now)
        check(kimi.items.map(\.remaining)==[75,0,50] && kimi.items.map(\.minutes)==[300,10080,43200],"Kimi keeps independent reported pools without double-counting monthly Code share")
        let contradictory=bytes(["usages":["limit_5h":["used_ratio":0,"reset_time":reset]],"limits":[["window":["duration":5,"timeUnit":"TIME_UNIT_HOUR"],"detail":["limit":"100","used":"100","resetTime":reset]]]])
        check(try! AgentAccountQuota.parse(agent:.kimi,data:contradictory,owner:"account",now:now).items.first?.remaining==0,"Kimi explicit exhausted counts override a contradictory zero ratio")
        check((try? AgentAccountQuota.parse(agent:.kimi,data:bytes(["usages":["limit_5h":["used_ratio":true]]]),owner:"a",now:now))==nil,"Kimi bool counters do not become 100 percent")
        check(try! AgentAccountQuota.parse(agent:.kimi,data:bytes(["usage":["limit":"1000","remaining":"250","resetTime":reset]]),owner:"a",now:now).items.first?.remaining==25,"Kimi legacy decimal-string counters")
        check(AgentAccountQuota.retryDelay("NaN",now:now)==0 && AgentAccountQuota.retryDelay("Infinity",now:now)==0,"malformed Retry-After cannot disable polling forever")
        check(AgentAccountQuota.retryDelay("120",now:now)==120 && AgentAccountQuota.retryDelay("Tue, 01 Jan 2030 00:01:00 GMT",now:now)==60,"Retry-After seconds and HTTP dates")

        let db=home.appendingPathComponent("cursor-state.vscdb")
        func setToken(_ token:String) {
            var database:OpaquePointer?;check(sqlite3_open(db.path,&database)==SQLITE_OK,"synthetic Cursor DB opens")
            defer{sqlite3_close(database)}
            check(sqlite3_exec(database,"CREATE TABLE IF NOT EXISTS ItemTable (key TEXT PRIMARY KEY,value TEXT)",nil,nil,nil)==SQLITE_OK,"synthetic Cursor schema")
            var statement:OpaquePointer?;check(sqlite3_prepare_v2(database,"INSERT OR REPLACE INTO ItemTable(key,value) VALUES ('cursorAuth/accessToken',?)",-1,&statement,nil)==SQLITE_OK,"synthetic Cursor insert")
            defer{sqlite3_finalize(statement)}
            let destructor=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
            _=token.withCString{sqlite3_bind_text(statement,1,$0,-1,destructor)};check(sqlite3_step(statement)==SQLITE_DONE,"synthetic Cursor credential written")
        }
        func jwt(_ subject:String,exp:Double)->String {let value=bytes(["sub":subject,"exp":exp]).base64EncodedString().replacingOccurrences(of:"=",with:"").replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_");return "header."+value+".signature"}
        let jwtA=jwt("user-a",exp:now.timeIntervalSince1970+3600),jwtB=jwt("user-b",exp:now.timeIntervalSince1970+3600)
        setToken(jwtA);var keychainCalls=0
        let credential=try! NativeQuotaCredentials.cursor(database:db,interactive:false,now:now,password:{_,_ in keychainCalls+=1;return nil})
        check(keychainCalls==0 && credential.headers["Cookie"]?.contains("WorkosCursorSessionToken=")==true,"plain Cursor auth never reads Keychain")
        func encrypt(_ value:String)->String {
            let raw=Data(value.utf8),key=NativeQuotaCredentials.deriveKey("synthetic safe storage"),iv=Data(repeating:0x20,count:16)
            var out=Data(count:raw.count+16),length=0;let capacity=out.count
            let status=out.withUnsafeMutableBytes{o in raw.withUnsafeBytes{v in key.withUnsafeBytes{k in iv.withUnsafeBytes{i in CCCrypt(CCOperation(kCCEncrypt),CCAlgorithm(kCCAlgorithmAES),CCOptions(kCCOptionPKCS7Padding),k.baseAddress,key.count,i.baseAddress,v.baseAddress,raw.count,o.baseAddress,capacity,&length)}}}}
            check(status==kCCSuccess,"synthetic encryption fixture");out.count=length
            return "cursor-safe-storage:v1:"+(Data("v10".utf8)+out).base64EncodedString()
        }
        let encrypted=encrypt(jwtA);setToken("cursor-safe-storage:v1:"+Data("v10bad".utf8).base64EncodedString())
        var malformedKeychain=0
        throwsReason(.invalid) {_=try NativeQuotaCredentials.cursor(database:db,interactive:true,now:now,password:{_,_ in malformedKeychain+=1;return "bad"})}
        check(malformedKeychain==0,"malformed encryption must not trigger Keychain UI")
        setToken(encrypted)
        var interactionFlags=[Bool]()
        let encryptedCredential=try! NativeQuotaCredentials.cursor(database:db,interactive:false,now:now,password:{_,allow in interactionFlags.append(allow);return "synthetic safe storage"})
        check(interactionFlags==[false] && encryptedCredential.owner==credential.owner,"current encrypted Cursor token resolves same account without background authorization")
        throwsReason(.authorization) {_=try NativeQuotaCredentials.cursor(database:db,interactive:false,now:now,password:{_,_ in throw NativeQuotaFailure(reason:.authorization)})}
        let accountChanged=asyncResult {try await AgentAccountQuota.read(agent:.cursor,credential:{_ in encryptedCredential},transport:{_ in setToken(jwtB);return cursorBody},now:now)}
        check(failed(accountChanged,.changed),"account replacement during HTTP drops the old response")
        setToken(jwtA)
        let credentialLink=home.appendingPathComponent("cursor-link.vscdb");try! fm.createSymbolicLink(at:credentialLink,withDestinationURL:db)
        throwsReason(.permissions) {_=try NativeQuotaCredentials.cursor(database:credentialLink,interactive:false,now:now)}
        let kimiFile=home.appendingPathComponent("credentials/kimi-code.json")
        write(bytes(["access_token":"synthetic-oauth","refresh_token":"DO NOT REFRESH","expires_at":now.timeIntervalSince1970+900]),kimiFile)
        let login=try! NativeQuotaCredentials.kimi(home:home,environment:[:],now:now)
        check(login.endpoint.host=="api.kimi.com" && login.headers["Authorization"]=="Bearer synthetic-oauth","Kimi reuses current China CLI login")
        let originalLogin=try! Data(contentsOf:kimiFile)
        let nativeRead=asyncResult {try await AgentAccountQuota.read(agent:.kimi,credential:{_ in login},transport:{r in
            check(r.httpBody==nil && r.httpMethod=="GET" && r.value(forHTTPHeaderField:"Authorization")=="Bearer synthetic-oauth","Kimi queries are read-only with the current access token")
            return kimiBody
        },now:now)}
        check((try? nativeRead.get()) != nil && (try! Data(contentsOf:kimiFile))==originalLogin,"Kimi query never refreshes or rewrites CLI credentials")
        check((try? NativeQuotaCredentials.kimi(home:home,environment:["KIMI_CODE_BASE_URL":"https://api.kimi.ai/coding/v1"],now:now))==nil,"CLI credential never crosses an endpoint/region override")
        check((try? NativeQuotaCredentials.kimi(home:home,environment:["KIMI_CODE_API_KEY":"key","KIMI_CODE_BASE_URL":"https://example.invalid"],now:now))==nil,"Kimi keys never go to arbitrary providers")
        let global=try! NativeQuotaCredentials.kimi(home:home,environment:["KIMI_CODE_API_KEY":"key","KIMI_CODE_BASE_URL":"https://api.kimi.ai/coding/v1"],now:now)
        check(global.endpoint.host=="api.kimi.ai","explicit Kimi Code key selects the official international endpoint")
        write(bytes(["access_token":"expired","expires_at":now.timeIntervalSince1970-1]),kimiFile)
        throwsReason(.expired) {_=try NativeQuotaCredentials.kimi(home:home,environment:[:],now:now)}
        try! fm.setAttributes([.posixPermissions:0o644],ofItemAtPath:kimiFile.path)
        throwsReason(.permissions) {_=try NativeQuotaCredentials.kimi(home:home,environment:[:],now:now)}

        if let index=CommandLine.arguments.firstIndex(of:"--native-wire-output"),CommandLine.arguments.count>index+1 {
            let directory=URL(fileURLWithPath:CommandLine.arguments[index+1]);try! fm.createDirectory(at:directory,withIntermediateDirectories:true)
            for (agent,sample) in [(AgentID.cursor,cursor),(.kimi,kimi)] {
                let event=AgentEvent(agent:agent,kind:agent == .cursor ? .completed:.approval,session:"native-wire",key:AgentEvent.digest(agent.rawValue),project:"")
                var body=event.deviceBody;body["id"]=event.id;body["ttl_ms"]=60000;body["expires"]=now.timeIntervalSince1970+60
                try! bytes(body).write(to:directory.appendingPathComponent(agent.rawValue+"-notification.json"))
                let packets=sample.wirePackets(at:now);check(packets.count==1,"native account fixtures stay within one quota segment")
                try! bytes(packets[0]).write(to:directory.appendingPathComponent(agent.rawValue+"-quota.json"))
            }
        }
        httpTests(check,asyncResult:asyncResult)
        schedulerTests(check,wait:wait)
        hookProcesses(check,home:home,wait:wait)
        print("Cursor/Kimi native adapters: config preservation, native plugin detection, event filtering, crypto, quota schemas, account fences, real HTTP and hook processes PASS")
    }

    private static func httpTests(_ check:(Bool,String)->Void,asyncResult: (@escaping () async throws->Data)->Result<Data,Error>) {
        let server=NativeQuotaTestHTTP();defer{server.stop()}
        func request(_ path:String)->URLRequest {var r=URLRequest(url:server.url(path));r.setValue("synthetic-secret",forHTTPHeaderField:"Authorization");return r}
        func failure(_ r:Result<Data,Error>,_ reason:NativeQuotaFailure.Reason)->Bool {if case .failure(let e)=r{return (e as? NativeQuotaFailure)?.reason==reason};return false}
        let success=asyncResult{try await AgentAccountQuota.fetch(request("/ok"))}
        check((try? success.get())==Data("{}".utf8),"real loopback HTTP success: \(success)")
        check(failure(asyncResult{try await AgentAccountQuota.fetch(request("/unauthorized"))},.login),"401 requires Agent login, not a fake zero")
        check(failure(asyncResult{try await AgentAccountQuota.fetch(request("/redirect"))},.unavailable) && server.hits("/capture")==0,"redirect cannot receive sensitive authorization")
        check(failure(asyncResult{try await AgentAccountQuota.fetch(request("/length"))},.oversize),"declared large bodies rejected before allocation")
        check(failure(asyncResult{try await AgentAccountQuota.fetch(request("/stream"))},.oversize),"unknown-length streamed body remains bounded")
        let rate=asyncResult{try await AgentAccountQuota.fetch(request("/rate"))}
        if case .failure(let e)=rate {check((e as? NativeQuotaFailure)?.retryAfter==3600,"HTTP rate-limit retry is retained")} else {check(false,"rate-limited reply cannot be a successful quota")}
        let cancelResult=OSAllocatedUnfairLock(initialState:Result<Data,Error>?.none),priorHits=server.hits("/slow")
        let cancellation=Task.detached {
            let r:Result<Data,Error>;do {r = .success(try await AgentAccountQuota.fetch(request("/slow")))}catch{r = .failure(error)}
            cancelResult.withLock{$0=r}
        }
        var deadline=Date().addingTimeInterval(2)
        while server.hits("/slow")==priorHits && Date()<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.005))}
        cancellation.cancel();deadline=Date().addingTimeInterval(2)
        while cancelResult.withLock({$0==nil}) && Date()<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.005))}
        check(cancelResult.withLock{r in if case .failure?=r {return true};return false},"cancelling an in-flight native HTTP request terminates network work")
        let began=Date();check((try? asyncResult{try await AgentAccountQuota.fetch(request("/slow"),timeout:0.15)}.get())==nil && Date().timeIntervalSince(began)<2,"real stalled HTTP has a total deadline")
    }
    private static func schedulerTests(_ check:(Bool,String)->Void,wait:(()->Bool,TimeInterval)->Void) {
        let calls=OSAllocatedUnfairLock(initialState:[(AgentID,Bool)]()),now=Date()
        let center=AgentQuotaCenter(probeNative:{agent,interactive in
            let n=calls.withLock{v in v.append((agent,interactive));return v.count}
            return AgentQuotaSample(id:"native-\(n)",agent:agent,owner:"test-account",captured:Date(),items:[AgentQuotaMetric(label:"Weekly",remaining:50,minutes:10080)])
        })
        let rows=AgentAccountQuota.agents.map{AgentIntegration(agent:$0,executable:URL(fileURLWithPath:"/synthetic/"+$0.rawValue),application:nil,installed:true)}
        center.configure(rows);center.configure(rows);wait({center.samples.count==2},3)
        check(calls.withLock{$0.count}==2,"one initial query per new source without a conversation")
        center.tick(now:now.addingTimeInterval(100));check(calls.withLock{$0.count}==2,"native polling retains five-minute cooldown")
        center.tick(now:now.addingTimeInterval(301));wait({calls.withLock{$0.count}==4 && center.samples.count==2},3)
        center.suspend();center.tick(now:now.addingTimeInterval(1000));check(calls.withLock{$0.count}==4,"sleep stops new native network work")
        center.configure([]);center.resume();check(center.samples.isEmpty,"uninstall clears native quotas")
        center.suspend()
        let flags=OSAllocatedUnfairLock(initialState:[Bool]())
        let permission=AgentQuotaCenter(probeNative:{agent,interactive in
            flags.withLock{$0.append(interactive)}
            if !interactive {throw NativeQuotaFailure(reason:.authorization)}
            return AgentQuotaSample(agent:agent,owner:"a",captured:Date(),items:[AgentQuotaMetric(label:"Plan",remaining:25)])
        })
        permission.configure([rows[0]]);wait({flags.withLock{$0.count}==1},3)
        RunLoop.current.run(until:Date().addingTimeInterval(0.02))
        permission.refreshForConnection();check(flags.withLock{$0.count}==1,"reconnect cannot bypass native error backoff")
        permission.refreshNative(.cursor,interactive:true);wait({permission.samples[.cursor] != nil},3)
        check(flags.withLock{$0}==[false,true],"only explicit manual refresh authorizes Keychain interaction")
        permission.suspend()
        let delayedCalls=OSAllocatedUnfairLock(initialState:0)
        let delayed=AgentQuotaCenter(probeNative:{agent,_ in
            let n=delayedCalls.withLock{v in v+=1;return v}
            if n==1 {try? await Task.sleep(nanoseconds:150_000_000)}
            return AgentQuotaSample(id:"generation-\(n)",agent:agent,owner:"owner-\(n)",captured:Date(),items:[AgentQuotaMetric(label:"Weekly",remaining:50)])
        })
        delayed.configure([rows[0]]);wait({delayedCalls.withLock{$0}==1},3)
        delayed.suspend();delayed.resume();wait({delayed.samples[.cursor]?.id=="generation-2"},3)
        RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        check(delayed.samples[.cursor]?.id=="generation-2","a cancelled old account result cannot overwrite post-wake data")
        delayed.configure([]);check(delayed.samples.isEmpty,"native removal clears final account data");delayed.suspend()
    }
    private static func hookProcesses(_ check:(Bool,String)->Void,home:URL,wait:(()->Bool,TimeInterval)->Void) {
        let endpoint=home.appendingPathComponent("native-endpoint.json"),receiver=AgentReceiver(endpoint:endpoint)
        var events=[AgentEvent]();try! receiver.start{events.append($0)}
        func invoke(_ agent:AgentID,_ event:String,_ payload:[String:Any])->String {
            let child=Process();child.executableURL=Bundle.main.executableURL;child.arguments=[AgentInstaller.marker,agent.rawValue,event]
            var env=ProcessInfo.processInfo.environment;env["VIBE_AGENT_ENDPOINT"]=endpoint.path
            env["CODEX_HOME"]=home.path;child.environment=env
            let input=Pipe(),output=Pipe();child.standardInput=input;child.standardOutput=output;child.standardError=FileHandle.nullDevice
            try! child.run();let owned=OwnedSubprocess(child);defer{owned.close()}
            try! input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:payload));try! input.fileHandleForWriting.close()
            let end=Date().addingTimeInterval(2);while child.isRunning && Date()<end {Thread.sleep(forTimeInterval:0.005)}
            check(!child.isRunning,"native hook helper finishes with bounded stdin")
            return String(data:output.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8) ?? ""
        }
        check(invoke(.cursor,"stop",["conversation_id":"cursor-native","generation_id":"g1","status":"completed","prompt":"PRIVATE"]).trimmingCharacters(in:.whitespacesAndNewlines)=="{}","Cursor hook stdout cannot change permission decisions")
        check(invoke(.kimi,"PermissionRequest",["session_id":"kimi-native","turn_id":"t1","tool_input":["secret":"PRIVATE"]]).trimmingCharacters(in:.whitespacesAndNewlines)=="{}","Kimi hook returns a neutral success")
        wait({events.count==2},3);check(Set(events.map(\.agent))==Set([AgentID.cursor,.kimi]),"real helper/IPC processes preserve builtin identities")
        _=invoke(.cursor,"stop",["status":"aborted"]);_ = invoke(.kimi,"Interrupt",["session_id":"kimi-native"])
        RunLoop.current.run(until:Date().addingTimeInterval(0.05));check(events.count==2,"real cancellation callbacks remain silent")
        let quotedHelper=home.appendingPathComponent("space and 'quote'/agent-bridge")
        try! FileManager.default.createDirectory(at:quotedHelper.deletingLastPathComponent(),withIntermediateDirectories:true)
        try! FileManager.default.createSymbolicLink(at:quotedHelper,withDestinationURL:Bundle.main.executableURL!)
        for agent in [AgentID.cursor,.kimi] {
            let command=AgentInstaller.quote(quotedHelper.path)+" "+AgentInstaller.marker+" "+agent.rawValue+" "+(agent == .cursor ? "stop":"StopFailure")
            let child=Process();child.executableURL=URL(fileURLWithPath:"/bin/sh");child.arguments=["-c",command]
            var env=ProcessInfo.processInfo.environment;env["VIBE_AGENT_ENDPOINT"]=endpoint.path;child.environment=env
            let input=Pipe(),out=Pipe();child.standardInput=input;child.standardOutput=out;child.standardError=FileHandle.nullDevice
            try! child.run();let owned=OwnedSubprocess(child)
            let payload:[String:Any]=agent == .cursor ? ["status":"completed","conversation_id":"quoted-cursor"]:["session_id":"quoted-kimi"]
            try! input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:payload));try! input.fileHandleForWriting.close()
            let end=Date().addingTimeInterval(2);while child.isRunning && Date()<end {Thread.sleep(forTimeInterval:0.005)}
            check(!child.isRunning,"configured native shell command is bounded")
            check(String(data:out.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines)=="{}","native shell stdout stays neutral")
            owned.close()
        }
        wait({events.count==4},3)
        check(events.last?.agent == .kimi && events.last?.kind == .failed,"quoted plugin helper path works through a real native shell")
        let session=UUID().uuidString.lowercased()
        let file=home.appendingPathComponent("sessions/2026/12/12/rollout-2026-12-12T12-00-00-\(session)_\(UUID().uuidString).jsonl")
        let request:[String:Any]=["session_id":session,"turn_id":"now","transcript_path":file.path,"permission_mode":"default"]
        func row(_ turn:String,_ reviewer:String,_ policy:String="on-request")->String {
            let body=["turn_id":turn,"approvals_reviewer":reviewer,"approval_policy":policy]
            let data=try! JSONSerialization.data(withJSONObject:["type":"turn_context","payload":body])
            return String(decoding:data,as:UTF8.self)+"\n"
        }
        func writeRows(_ rows:String) {
            try! AgentInstaller.privateWrite(Data(rows.utf8),to:file,backup:false)
        }
        func permission(_ extra:[String:Any]=[:]) {
            let result=invoke(.codex,"PermissionRequest",request.merging(extra){_,new in new})
            check(result.trimmingCharacters(in:.whitespacesAndNewlines)=="{}","Codex permission callback always abstains")
        }
        permission() // Unavailable metadata.
        writeRows(row("before","user")+row("now","auto_review"))
        permission()
        permission(["session_id":UUID().uuidString])
        writeRows(row("now","user","never"))
        permission()
        writeRows(row("now","user")+row("next","auto_review"))
        permission() // A delayed callback must not use an earlier user turn.
        writeRows(row("before","auto_review")+row("now","user")+String(repeating:"x",count:512*1024-12)+"\n")
        permission(["agent_id":"worker"])
        permission(["agent_type":"explorer"])
        permission(["approvals_reviewer":"guardian_subagent"])
        permission(["requires_user_input":false])
        permission(["turn_id":"unrelated"])
        permission(["session_id":UUID().uuidString])
        check(!CodexApproval.needsUser(request,home:home.appendingPathComponent("other")),"reject paths outside Codex home")
        RunLoop.current.run(until:Date().addingTimeInterval(0.08))
        check(events.count==4,"auto review, children and unverifiable requests never enter IPC")
        permission() // Context straddles a block boundary.
        wait({events.count==5},2)
        check(events.last?.kind == .approval && events.last?.session==session,"manual approval survives prior automatic requests")
        check(!String(decoding:try! JSONEncoder().encode(events.last!),as:UTF8.self).contains("jsonl"),"rollout path is private")
        writeRows(row("now","auto_review"))
        permission(["requires_user_input":true])
        _=invoke(.codex,"PreToolUse",request.merging(["tool_name":"request_user_input"]){_,new in new})
        func rollout(source:Any="vscode", thread:String="user", trigger:String?="composer",
                     id:String=session, turn:String="now", root:String="now") -> String {
            func line(_ type:String,_ body:[String:Any])->String {
                let data=try! JSONSerialization.data(withJSONObject:["type":type,"payload":body])
                return String(decoding:data,as:UTF8.self)+"\n"
            }
            var start:[String:Any]=["type":"task_started","turn_id":turn,"root_turn_id":root]
            if let trigger {
                start["turn_attribution"]=["turn_trigger":trigger,"turn_id":turn,"root_turn_id":root,"parent_turn_id":NSNull()] as [String:Any]
            }
            return line("session_meta",["id":id,"source":source,"thread_source":thread])
                + line("event_msg",start) + row(turn,"auto_review")
        }
        func eligible(_ extra:[String:Any]=[:])->Bool {
            CodexRollout.isUserCompletion(request.merging(extra){_,new in new},home:home)
        }
        for rows in [rollout(source:["subagent":["other":"guardian"]]), rollout(thread:"guardian_review"),
                     rollout(source:"exec"),rollout(thread:"unknown"),rollout(trigger:"goal"),
                     rollout(trigger:"future_background_task"),rollout(id:UUID().uuidString),
                     rollout(root:"parent"),rollout()+rollout(turn:"later",root:"later"),
                     row("now","user"),"corrupt\n"+rollout()] {
            writeRows(rows)
            check(!eligible(),"only a verified interactive root turn may complete")
        }
        writeRows(rollout(source:"cli",trigger:nil))
        check(eligible(),"interactive CLI without turn attribution")
        writeRows(rollout()+String(repeating:"x",count:600000)+"\n")
        check(eligible() && !eligible(["stop_hook_active":true]) && !eligible(["turn_id":"old"]),
              "resumed desktop session with long output, recursive and stale Stops")
        for extra:[String:Any] in [["transcript_path":NSNull(),"agent_type":NSNull(),"agent_id":NSNull()],
                                  ["agent_id":"child"],["stop_hook_active":true],["turn_id":"old"]] {
            let reply=invoke(.codex,"Stop",request.merging(extra){_,new in new})
            check(reply.trimmingCharacters(in:.whitespacesAndNewlines)=="{}","ignored Stop remains neutral")
        }
        wait({events.count>=7},2)
        check(events.count==7,"hidden and unverified Stops never enter alert IPC")
        _=invoke(.codex,"Stop",request)
        wait({events.count==8},2)
        check(events.suffix(3).map(\.kind)==[.approval,.input,.completed],"explicit human escalation, questions and completion survive auto mode")
        if let completion=events.last {
            let center=AgentCenter(preview:true);center.enabled=true
            let now=completion.created
            var retry=completion;retry.created+=30
            check(center.accept(completion,now:now) == .accepted && center.accept(retry,now:now+30) == .duplicate,
                  "late Stop retry cannot ring twice")
            let next=AgentEvent(agent:.codex,kind:.completed,session:session,key:AgentEvent.digest("next"),project:"",created:now+31)
            check(center.accept(next,now:now+31) == .accepted,"next turn on the same thread still rings")
        }
        withExtendedLifetime(receiver){}
    }
}

private final class NativeQuotaTestHTTP {
    private let fd:Int32,group=DispatchGroup(),state=OSAllocatedUnfairLock(initialState:(stopped:false,hits:[String:Int]()))
    private(set) var port:UInt16=0
    init() {
        fd=Darwin.socket(AF_INET,SOCK_STREAM,0);precondition(fd>=0)
        var a=sockaddr_in();a.sin_len=UInt8(MemoryLayout<sockaddr_in>.size);a.sin_family=sa_family_t(AF_INET);a.sin_addr.s_addr=inet_addr("127.0.0.1")
        precondition(withUnsafePointer(to:&a){$0.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))}}==0)
        var length=socklen_t(MemoryLayout<sockaddr_in>.size);precondition(withUnsafeMutablePointer(to:&a){$0.withMemoryRebound(to:sockaddr.self,capacity:1){getsockname(fd,$0,&length)}}==0)
        port=UInt16(bigEndian:a.sin_port);precondition(listen(fd,8)==0);_ = fcntl(fd,F_SETFL,O_NONBLOCK)
        group.enter();DispatchQueue.global(qos:.utility).async{[self] in defer{group.leave()}
            while !state.withLock({$0.stopped}) {
                var poller=pollfd(fd:fd,events:Int16(POLLIN),revents:0);guard poll(&poller,1,50)>0 else{continue}
                let client=accept(fd,nil,nil);if client<0{continue}
                serve(client);Darwin.close(client)
            }
        }
    }
    func url(_ path:String)->URL {URL(string:"http://127.0.0.1:\(port)\(path)")!}
    func hits(_ path:String)->Int {state.withLock{$0.hits[path] ?? 0}}
    func stop() {let was=state.withLock{v->Bool in let old=v.stopped;v.stopped=true;return old};if !was{_ = group.wait(timeout:.now()+3);Darwin.close(fd)}}
    private func serve(_ client:Int32) {
        let flags=fcntl(client,F_GETFL,0);_ = fcntl(client,F_SETFL,flags & ~O_NONBLOCK)
        var yes:Int32=1;setsockopt(client,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout<Int32>.size))
        var timeout=timeval(tv_sec:1,tv_usec:0);setsockopt(client,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
        var buffer=[UInt8](repeating:0,count:4096),request=Data()
        while request.count<16384 && request.range(of:Data("\r\n\r\n".utf8))==nil {
            let count=Darwin.recv(client,&buffer,buffer.count,0);guard count>0 else{return};request.append(contentsOf:buffer.prefix(count))
        }
        let line=String(decoding:request,as:UTF8.self);let path=line.split(separator:" ").dropFirst().first.map(String.init) ?? "/"
        state.withLock{$0.hits[path,default:0]+=1}
        if path=="/slow" {Thread.sleep(forTimeInterval:0.5)}
        let status=path=="/unauthorized" ? 401:path=="/redirect" ? 302:path=="/rate" ? 429:200
        var body=Data("{}".utf8),headers=""
        if path=="/redirect" {headers+="Location: http://127.0.0.1:\(port)/capture\r\n"}
        if path=="/rate" {headers+="Retry-After: 3600\r\n"}
        if path=="/length" {headers+="Content-Length: 9999999\r\n"}
        else if path=="/stream" {body=Data(repeating:65,count:131073)}
        else {headers+="Content-Length: \(body.count)\r\n"}
        var reply=Data("HTTP/1.1 \(status) Test\r\nContent-Type: application/json\r\nConnection: close\r\n\(headers)\r\n".utf8);reply.append(body)
        reply.withUnsafeBytes {raw in var offset=0;while offset<raw.count {let n=Darwin.send(client,raw.baseAddress!.advanced(by:offset),raw.count-offset,0);if n<=0{break};offset+=n}}
    }
}

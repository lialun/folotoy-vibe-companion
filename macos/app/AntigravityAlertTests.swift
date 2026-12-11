import Foundation
import Darwin

enum AntigravityAlertTests {
    static func run(_ check:@escaping(Bool,String)->Void) {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-antigravity-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let session=UUID().uuidString.lowercased()
        let file=dir.appendingPathComponent("\(session)/.system_generated/logs/transcript_full.jsonl")
        try! FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        let now=Date().timeIntervalSince1970
        func user(_ index:Int,_ time:TimeInterval)->[String:Any] {
            ["step_index":index,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":iso.string(from:Date(timeIntervalSince1970:time)),"content":"private unchanged prompt"]
        }
        func write(_ rows:[[String:Any]],complete:Bool=true) {
            var bytes=Data()
            for row in rows {bytes.append(try! JSONSerialization.data(withJSONObject:row));bytes.append(10)}
            if !complete {bytes.removeLast()}
            try! bytes.write(to:file)
        }
        func observation(at:TimeInterval=Date().timeIntervalSince1970,kind:AgentKind = .completed)->AntigravityStopObservation {
            AntigravityStopObservation(event:AgentEvent(agent:.antigravity,kind:kind,session:session,key:AgentEvent.digest("raw"),project:"project",created:at),transcript:file.path)
        }
        let first=user(0,now-10),second=user(10,now-1)
        write([first]);let original=AntigravityTranscript.read(observation(),roots:[dir])
        check(original != nil,"Antigravity explicit user step proves a root turn")
        write([first,second]);let next=AntigravityTranscript.read(observation(),roots:[dir])
        check(next != nil && next != original,"identical prompt text on a new user step is a new turn")
        write([first,["step_index":1,"source":"SYSTEM","type":"SYSTEM_MESSAGE","content":"child has finished"]])
        check(AntigravityTranscript.read(observation(),roots:[dir])==original,"child messages do not create a new user turn")
        write([["step_index":0,"source":"SYSTEM","type":"SYSTEM_MESSAGE","content":"[Message] sender=12345678-abcd-1234-abcd-123456789abc child prompt"],second])
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"child sender lineage wins even if later user steps exist")
        write([["step_index":0,"source":"SYSTEM","type":"SYSTEM_MESSAGE","content":"child prompt"]])
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"fully idle child without parent metadata is suppressed")
        write([first],complete:false)
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"partial transcript writes are deferred")
        write([first,user(20,now+60)])
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"old Stop cannot complete a later user turn")
        write([first])
        check(AntigravityTranscript.read(observation(),roots:[dir.appendingPathComponent("other")])==nil,"untrusted transcript location rejected")
        let link=file.deletingLastPathComponent().appendingPathComponent("transcript.jsonl")
        try! FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
        check(AntigravityTranscript.read(.init(event:observation().event,transcript:link.path),roots:[dir])==nil,"symlink transcripts rejected")
        try! FileManager.default.removeItem(at:link)
        try! Data(repeating:65,count:262145).write(to:file)
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"oversized JSONL record bounded")
        let handle=try! FileHandle(forWritingTo:file);try! handle.truncate(atOffset:17*1024*1024);try! handle.close()
        check(AntigravityTranscript.read(observation(),roots:[dir])==nil,"oversized transcript scan bounded")
        var payload:[String:Any]=["conversationId":session,"terminationReason":"NO_TOOL_CALL","fullyIdle":true,"transcriptPath":file.path]
        for marker in [["parentConversationId":"parent"],["parent_conversation_id":"parent"],["rootConversationId":"other"],["isSubagent":true]] as [[String:Any]] {
            check(AntigravityStopObservation.parse(payload.merging(marker){_,b in b},event:"Stop")==nil,"Antigravity explicit child identity filtered")
        }
        payload["terminationReason"]="ERROR";payload["fullyIdle"]=false
        check(AntigravityStopObservation.parse(payload,event:"Stop")==nil,"non-idle errors do not complete a root task")
        payload["fullyIdle"]=true
        check(AntigravityStopObservation.parse(payload,event:"Stop") != nil,"idle root error remains an alert candidate")
        let queue=DispatchQueue(label:"vibe.antigravity.tests"),gate=AntigravityAlerts(queue:DispatchQueue(label:"vibe.antigravity.gate"),roots:[dir])
        var delivered:[AgentEvent]=[]
        func pump(_ seconds:Double) {let end=Date().addingTimeInterval(seconds);while Date()<end{RunLoop.current.run(until:min(end,Date().addingTimeInterval(0.01)))}}
        write([first]);gate.enqueue(observation()){delivered.append($0)};pump(0.6)
        check(delivered.count==1,"root turn delivered after host flush window")
        // Recreate the Hook event after the old three-second dedupe window.
        pump(3.1);gate.enqueue(observation()){delivered.append($0)};pump(0.6)
        check(delivered.count==1,"same turn remains deduplicated after three seconds")
        write([first,second]);gate.enqueue(observation()){delivered.append($0)};pump(0.6)
        check(delivered.count==2 && delivered[0].key != delivered[1].key,"next genuine user turn alerts independently")
        let normalized=try! JSONEncoder().encode(delivered[0])
        check(!String(decoding:normalized,as:UTF8.self).contains("private") && !String(decoding:normalized,as:UTF8.self).contains(file.path),"normalized alerts contain neither transcript content nor path")
        try! FileManager.default.removeItem(at:file)
        gate.enqueue(observation()){delivered.append($0)}
        queue.asyncAfter(deadline:.now()+0.45) {write([first,user(30,now-0.5)])}
        pump(1.2);check(delivered.count==3,"late host transcript flush is retried off the socket queue")
        // End-to-end: actual helper forwards bounded metadata, receiver performs classification.
        let endpoint=dir.appendingPathComponent("endpoint.json")
        let receiver=AgentReceiver(endpoint:endpoint,antigravityRoots:[dir]);var ipc:[AgentEvent]=[]
        try! receiver.start{ipc.append($0)}
        func hook(_ rows:[[String:Any]],reason:String="NO_TOOL_CALL") {
            write(rows)
            let child=Process();child.executableURL=Bundle.main.executableURL;child.arguments=[AgentInstaller.marker,"antigravity","Stop"]
            var env=ProcessInfo.processInfo.environment;env["VIBE_AGENT_ENDPOINT"]=endpoint.path;child.environment=env
            let input=Pipe(),output=Pipe();child.standardInput=input;child.standardOutput=output
            try! child.run();input.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject:["conversationId":session,"fullyIdle":true,"terminationReason":reason,"transcriptPath":file.path,"lastUserInput":"private prompt","error":"private error"]));try! input.fileHandleForWriting.close();child.waitUntilExit()
            check(child.terminationStatus==0 && String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)==#"{"decision":"stop"}"#,"real Antigravity helper preserves Stop decision")
        }
        hook([first]);pump(0.6);check(ipc.count==1,"real helper and loopback receiver deliver root completion")
        hook([first],reason:"ERROR");pump(0.6);check(ipc.count==2 && ipc.last?.kind == .failed,"verified root error still reaches receiver")
        hook([["step_index":0,"source":"SYSTEM","type":"SYSTEM_MESSAGE","content":"child work"]]);pump(4)
        check(ipc.count==2,"real helper and receiver suppress child completion without parent fields")
        print("Antigravity alerts: bounded transcripts, root identity, late flush, per-turn deduplication and real helper IPC PASS")
    }
}

import Foundation
import Darwin

// Private loopback metadata. Paths never enter AgentEvent or the device protocol.
struct AntigravityStopObservation:Codable {
    let event:AgentEvent
    let transcript:String
    static func parse(_ payload:[String:Any],event:String)->Self? {
        guard let normalized=AgentEvent.parse(agent:.antigravity,event:event,payload:payload),
              let path=payload["transcriptPath"] as? String ?? payload["transcript_path"] as? String,
              path.hasPrefix("/"),path.utf8.count<=1600 else{return nil}
        return Self(event:normalized,transcript:path)
    }
}

// A bounded, streaming metadata reader. No transcript content is retained or logged.
// An explicit user step proves a user turn; a subagent's initial SYSTEM message
// is not a user turn. Do not guess from lastUserInput or fullyIdle alone.
enum AntigravityTranscript {
    struct Turn:Equatable {let identity:String;let time:TimeInterval?}
    static var roots:[URL] {
        ["antigravity","antigravity-ide","antigravity-cli"].map {
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/\($0)/brain")
        }
    }
    static func read(_ observation:AntigravityStopObservation,roots:[URL]=roots)->Turn? {
        let url=URL(fileURLWithPath:observation.transcript).standardizedFileURL
        guard UUID(uuidString:observation.event.session) != nil,
              ["transcript.jsonl","transcript_full.jsonl"].contains(url.lastPathComponent) else{return nil}
        let parent=url.deletingLastPathComponent()
        guard parent.lastPathComponent=="logs",parent.deletingLastPathComponent().lastPathComponent==".system_generated",
              parent.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent==observation.event.session else{return nil}
        let resolved=url.resolvingSymlinksInPath()
        guard roots.contains(where:{resolved.path.hasPrefix($0.resolvingSymlinksInPath().path+"/")}) else{return nil}
        let fd=Darwin.open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else{return nil};defer{Darwin.close(fd)}
        var status=stat()
        guard fstat(fd,&status)==0,(status.st_mode&S_IFMT)==S_IFREG,status.st_uid==getuid(),
              status.st_size>0,status.st_size<=16*1024*1024 else{return nil}
        var chunk=[UInt8](repeating:0,count:16384),line=Data(),total=0,turn:Turn?,first=true
        let deadline=ProcessInfo.processInfo.systemUptime+0.2
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        let plain=ISO8601DateFormatter()
        while ProcessInfo.processInfo.systemUptime<deadline {
            let n=Darwin.read(fd,&chunk,chunk.count)
            if n<0{return nil}
            if n==0{return line.isEmpty ? turn:nil} // Wait for a complete JSONL write.
            total+=n;if total>16*1024*1024{return nil}
            for byte in chunk.prefix(n) {
                if byte != 10 {line.append(byte);if line.count>262144{return nil};continue}
                defer{line.removeAll(keepingCapacity:true)}
                if line.isEmpty {continue}
                guard let row=try? JSONSerialization.jsonObject(with:line) as? [String:Any] else{return nil}
                let source=row["source"] as? String,type=row["type"] as? String
                if first {
                    first=false
                    if source=="SYSTEM",type=="SYSTEM_MESSAGE",
                       let content=row["content"] as? String,
                       content.range(of:#"(?i)\bsender\s*=\s*[0-9a-f]{8}-[0-9a-f-]{27,}"#,options:.regularExpression) != nil {return nil}
                }
                if source=="USER_EXPLICIT",type=="USER_INPUT",row["status"] as? String=="DONE",
                   let index=row["step_index"] as? Int,index>=0,
                   let date=row["created_at"] as? String,!date.isEmpty,date.count<=80,
                   let stamp=iso.date(from:date) ?? plain.date(from:date) {
                    // A delayed old Stop must not complete a newly submitted user turn.
                    if stamp.timeIntervalSince1970>observation.event.created+0.5{return nil}
                    turn=Turn(identity:AgentEvent.digest("\(index)|\(date)"),time:stamp.timeIntervalSince1970)
                }
            }
        }
        return nil
    }
}

// State lives on a dedicated serial utility queue; disk work never blocks the socket.
// At most 32 pending reads and 128 delivered turn keys; no per-event threads or persistent timers.
final class AntigravityAlerts {
    private let queue:DispatchQueue
    private let roots:[URL]
    private var pending:[String:(UUID,AntigravityStopObservation)]=[:]
    private var delivered:[String:TimeInterval]=[:]
    init(queue:DispatchQueue,roots:[URL]=AntigravityTranscript.roots) {self.queue=queue;self.roots=roots}
    func enqueue(_ observation:AntigravityStopObservation,deliver:@escaping(AgentEvent)->Void) {
        queue.async{ [weak self] in self?.accept(observation,deliver:deliver) }
    }
    private func accept(_ observation:AntigravityStopObservation,deliver:@escaping(AgentEvent)->Void) {
        guard observation.event.agent == .antigravity,observation.event.valid,
              abs(Date().timeIntervalSince1970-observation.event.created)<15 else{return}
        let session=observation.event.id
        guard pending[session]==nil,pending.count<32 else{return}
        let generation=UUID();pending[session]=(generation,observation)
        resolve(session,generation:generation,attempt:0,deliver:deliver)
    }
    private func resolve(_ session:String,generation:UUID,attempt:Int,deliver:@escaping(AgentEvent)->Void) {
        // Give the host time to flush its transcript after Stop, without sleeping
        // in its hook helper or the socket queue. Recheck a bounded number of times.
        let delays:[Double]=[0.3,0.5,1,2]
        queue.asyncAfter(deadline:.now()+delays[attempt]) { [weak self] in
            guard let self,let current=self.pending[session],current.0==generation else{return}
            let observation=current.1
            if let turn=AntigravityTranscript.read(observation,roots:self.roots) {
                self.pending.removeValue(forKey:session)
                let e=observation.event
                let key=AgentEvent.digest("antigravity|\(e.session)|\(turn.identity)|\(e.kind.rawValue)")
                let now=Date().timeIntervalSince1970
                self.delivered=self.delivered.filter{now-$0.value>=0 && now-$0.value<86400}
                guard self.delivered[key]==nil else{return}
                self.delivered[key]=now
                if self.delivered.count>128,let oldest=self.delivered.min(by:{$0.value<$1.value})?.key {self.delivered.removeValue(forKey:oldest)}
                let event=AgentEvent(id:AgentBridge.uuid(key),agent:e.agent,kind:e.kind,session:e.session,key:key,project:e.project,created:e.created)
                DispatchQueue.main.async{deliver(event)}
            } else if attempt+1<delays.count {self.resolve(session,generation:generation,attempt:attempt+1,deliver:deliver)}
            else {self.pending.removeValue(forKey:session)}
        }
    }
}

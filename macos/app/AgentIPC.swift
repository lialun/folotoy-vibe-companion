import Foundation
import Darwin

// A receipt describes desktop state only. Device delivery is asynchronous.
enum AgentReceipt:String {
    case accepted, duplicate, suppressed, older, capacity, rejected, deferred
    case alertsDisabled="alerts_disabled"
}

// Loopback-only, OS-assigned port, account-private endpoint file, rotated token.
// The same universal executable runs a tiny hook helper without starting AppKit.
final class AgentReceiver {
    static let quotaMessageLimit=8192
    private let work=DispatchQueue(label:"vibe.agent.ipc")
    private var source:DispatchSourceRead?
    private var nonce=""
    static var endpoint:URL {
        if let test=ProcessInfo.processInfo.environment["VIBE_AGENT_ENDPOINT"] { return URL(fileURLWithPath:test) }
        return PairingStore.directory.appendingPathComponent("agent-endpoint.json")
    }
    private let endpointFile:URL
    private let antigravityRoots:[URL]
    init(endpoint:URL=AgentReceiver.endpoint,antigravityRoots:[URL]=AntigravityTranscript.roots) { endpointFile=endpoint;self.antigravityRoots=antigravityRoots }
    func start(center:AgentCenter)throws {
        try listen(quota:{ [weak center] in center?.quota.accept($0) ?? .rejected },
                   activity:{ [weak center] in center?.quota.activity($0) },
                   event:{ [weak center] in center?.accept($0) ?? .rejected })
    }
    func start(quota:((AgentQuotaSample)->Void)?=nil,_ callback:@escaping(AgentEvent)->Void)throws {
        try listen(quota:{quota?($0);return .accepted},activity:{_ in},event:{callback($0);return .accepted})
    }
    private func listen(quota:@escaping(AgentQuotaSample)->AgentReceipt,activity:@escaping(AgentQuotaActivity)->Void,
                        event callback:@escaping(AgentEvent)->AgentReceipt)throws {
        let fd=Darwin.socket(AF_INET,SOCK_DGRAM,0)
        guard fd>=0 else { throw failure() }
        var address=sockaddr_in();address.sin_len=UInt8(MemoryLayout<sockaddr_in>.size);address.sin_family=sa_family_t(AF_INET);address.sin_addr.s_addr=inet_addr("127.0.0.1")
        let bound=withUnsafePointer(to:&address){$0.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))}}
        guard bound==0 else { Darwin.close(fd);throw failure() }
        var length=socklen_t(MemoryLayout<sockaddr_in>.size)
        guard withUnsafeMutablePointer(to:&address,{$0.withMemoryRebound(to:sockaddr.self,capacity:1){getsockname(fd,$0,&length)}})==0 else { Darwin.close(fd);throw failure() }
        _=fcntl(fd,F_SETFL,O_NONBLOCK)
        nonce=PairingStore.random()
        do {
            try AgentInstaller.privateWrite(try JSONSerialization.data(withJSONObject:["port":Int(UInt16(bigEndian:address.sin_port)),"token":nonce]),to:endpointFile,backup:false)
        } catch { Darwin.close(fd);throw error }
        let token=nonce
        let antigravity=AntigravityAlerts(queue:DispatchQueue(label:"vibe.agent.antigravity",qos:.utility),roots:antigravityRoots)
        let read=DispatchSource.makeReadSource(fileDescriptor:fd,queue:work)
        read.setEventHandler { [weak self] in
            var bytes=[UInt8](repeating:0,count:Self.quotaMessageLimit+1)
            for _ in 0..<32 {
                var peer=sockaddr_in(),length=socklen_t(MemoryLayout<sockaddr_in>.size)
                let count=withUnsafeMutablePointer(to:&peer) { pointer in
                    pointer.withMemoryRebound(to:sockaddr.self,capacity:1) {
                        Darwin.recvfrom(fd,&bytes,bytes.count,0,$0,&length)
                    }
                }
                if count<=0 { break }
                guard count<=Self.quotaMessageLimit,let body=try? JSONSerialization.jsonObject(with:Data(bytes.prefix(count))) as? [String:Any],
                      body["token"] as? String==token, count<=4096 || body["quota"] != nil || body["submission"] != nil else { continue }
                // Keep v4 probes compatible. Nest live submissions so an older receiver
                // cannot silently publish them without supporting a receipt.
                if let probe=body["probe"] as? String {
                    guard peer.sin_addr.s_addr==inet_addr("127.0.0.1"),UUID(uuidString:probe) != nil else {continue}
                    if let submission=body["submission"] as? [String:Any] {
                        let event:AgentEvent?=Self.decode(submission["event"])
                        let sample:AgentQuotaSample?=Self.decode(submission["quota"])
                        DispatchQueue.main.async { [weak self, peer] in
                            guard let self else{return}
                            let result:AgentReceipt
                            if let event,event.agent.isCustom {result=callback(event)}
                            else if let sample,sample.agent.isCustom {result=quota(sample)}
                            else {result = .rejected}
                            // Hold the receiver until the reply is written to its socket.
                            withExtendedLifetime(self) {Self.reply(probe+":"+result.rawValue,fd:fd,to:peer)}
                        }
                    } else {
                        Self.reply(body["receipts"] as? Bool==true ? probe+":ready":probe,fd:fd,to:peer)
                    }
                    continue
                }
                if let observation:AntigravityStopObservation=Self.decode(body["antigravity"]) {
                    antigravity.enqueue(observation) { _=callback($0) }
                }
                if let event:AgentEvent=Self.decode(body["event"]) { DispatchQueue.main.async { _=callback(event) } }
                if let sample:AgentQuotaSample=Self.decode(body["quota"]) { DispatchQueue.main.async { _=quota(sample) } }
                if let signal:AgentQuotaActivity=Self.decode(body["activity"]) { DispatchQueue.main.async { activity(signal) } }
            }
        }
        read.setCancelHandler{Darwin.close(fd)};source=read;read.resume()
    }
    private static func decode<T:Decodable>(_ object:Any?)->T? {
        guard let object=object as? [String:Any],let data=try? JSONSerialization.data(withJSONObject:object) else{return nil}
        return try? JSONDecoder().decode(T.self,from:data)
    }
    private static func reply(_ text:String,fd:Int32,to address:sockaddr_in) {
        let bytes=Array(text.utf8)
        _=withUnsafePointer(to:address) { pointer in
            pointer.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.sendto(fd,bytes,bytes.count,0,$0,socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }
    private func failure()->NSError { NSError(domain:"VibeAgent",code:Int(errno),userInfo:[NSLocalizedDescriptionKey:"本地通知端口无法启动"]) }
    deinit {
        source?.cancel()
        if let data=try? Data(contentsOf:endpointFile),let body=try? JSONSerialization.jsonObject(with:data) as? [String:Any],body["token"] as? String==nonce { try? FileManager.default.removeItem(at:endpointFile) }
    }
    static func forward(_ event:AgentEvent,endpoint:URL=endpoint)->Bool {
        guard let object=try? JSONSerialization.jsonObject(with:JSONEncoder().encode(event)) else{return false}
        return forwardMessage(["event":object],endpoint:endpoint)
    }
    static func forwardMessage(_ message:[String:Any],endpoint:URL=endpoint)->Bool {
        send(message,endpoint:endpoint,probe:nil) == .sent
    }
    enum Response:Equatable {
        case sent, ready, outdated, unavailable, processed(AgentReceipt)
    }
    static func request(_ submission:[String:Any]?=nil,endpoint:URL=endpoint)->Response {
        let probe=UUID().uuidString
        var body:[String:Any]=["probe":probe,"receipts":true]
        body["submission"]=submission
        return send(body,endpoint:endpoint,probe:probe)
    }
    private static func send(_ message:[String:Any],endpoint:URL,probe:String?)->Response {
        let limit=message["quota"] != nil || message["submission"] != nil ? quotaMessageLimit:4096
        guard let data=try? Data(contentsOf:endpoint),let body=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let port=body["port"] as? Int,(1...65535).contains(port),let token=body["token"] as? String,token.count==64,
              let packet=try? JSONSerialization.data(withJSONObject:message.merging(["token":token]){_,b in b}),packet.count<=limit else {return .unavailable}
        let fd=Darwin.socket(AF_INET,SOCK_DGRAM,0);guard fd>=0 else{return .unavailable};defer{Darwin.close(fd)}
        var address=sockaddr_in();address.sin_len=UInt8(MemoryLayout<sockaddr_in>.size);address.sin_family=sa_family_t(AF_INET)
        address.sin_addr.s_addr=inet_addr("127.0.0.1");address.sin_port=UInt16(port).bigEndian
        let connected=withUnsafePointer(to:&address) { pointer in
            pointer.withMemoryRebound(to:sockaddr.self,capacity:1) {Darwin.connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))}
        }
        guard connected==0,packet.withUnsafeBytes({ Darwin.send(fd,$0.baseAddress,$0.count,0) })==packet.count else{return .unavailable}
        guard let probe else{return .sent}
        var descriptor=pollfd(fd:fd,events:Int16(POLLIN),revents:0)
        guard poll(&descriptor,1,400)>0 else{return .unavailable}
        var bytes=[UInt8](repeating:0,count:96)
        let count=Darwin.recv(fd,&bytes,bytes.count,MSG_DONTWAIT)
        guard count>0 else{return .unavailable}
        let response=String(decoding:bytes.prefix(count),as:UTF8.self)
        if response==probe {return .outdated}
        guard response.hasPrefix(probe+":") else{return .unavailable}
        let status=String(response.dropFirst(probe.count+1))
        if status=="ready" {return .ready}
        return AgentReceipt(rawValue:status).map(Response.processed) ?? .unavailable
    }
    static func runHook(_ args:[String]) {
        let agent = args.first.flatMap(AgentID.init(rawValue:))
        // Antigravity Stop requires a decision string. "stop" permits normal termination.
        defer { print(agent == .antigravity ? #"{"decision":"stop"}"# : "{}") }
        guard let agent else { return }
        // Poll caps broken stdin producers; no hook can wait indefinitely for EOF.
        var data=Data(),buffer=[UInt8](repeating:0,count:8192)
        let deadline=Date().addingTimeInterval(0.8)
        while Date()<deadline && data.count<=262144 {
            var descriptor=pollfd(fd:STDIN_FILENO,events:Int16(POLLIN),revents:0)
            let ready=poll(&descriptor,1,50)
            if ready<0 { return };if ready==0 { continue }
            let count=Darwin.read(STDIN_FILENO,&buffer,buffer.count)
            if count==0 { break };if count<0 { return };data.append(contentsOf:buffer.prefix(count))
        }
        guard data.count<=262144,let payload=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return }
        let name=args.count>1 ? args[1] : ""
        if [.codex,.claude].contains(agent),["UserPromptSubmit","Stop","SessionEnd"].contains(name),let session=payload["session_id"] as? String {
            let signal=AgentQuotaActivity(agent:agent,session:AgentEvent.digest(session),active:name=="UserPromptSubmit")
            if let object=try? JSONSerialization.jsonObject(with:JSONEncoder().encode(signal)) {_=forwardMessage(["activity":object])}
        }
        if agent == .antigravity {
            if let observation=AntigravityStopObservation.parse(payload,event:name),
               let object=try? JSONSerialization.jsonObject(with:JSONEncoder().encode(observation)) {_=forwardMessage(["antigravity":object])}
            return
        }
        if let event=AgentEvent.parse(agent:agent,event:name,payload:payload) {_=forward(event)}
    }
}

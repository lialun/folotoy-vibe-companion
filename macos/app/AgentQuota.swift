import Foundation
import Combine
import CoreFoundation
import os

struct AgentQuotaMetric:Codable,Equatable {
    var label:String
    var kind:Int=1
    var remaining:Double=0
    var minutes:Int=0
    var resetsAt:TimeInterval?
    var amount:String="",currency:String=""
    var title:String {
        if minutes==43200 { return "每月" }
        if minutes==10080 { return "每周" }
        if minutes==1440 { return "每日" }
        if minutes>0 && minutes<1440 && minutes%60==0 { return "\(minutes/60) 小时" }
        return label
    }
    var value:String {
        if kind==2{return currency+" "+amount}
        if remaining>0 && remaining<0.1{return "剩余 <0.1%"}
        return "剩余 "+(remaining.rounded()==remaining ? String(format:"%.0f%%",remaining):String(format:"%.1f%%",remaining))
    }
    func valid(at now:Date)->Bool {
        guard AgentQuotaSample.ascii(label,24),kind==1 || kind==2 else { return false }
        if let reset=resetsAt { guard reset.isFinite,reset>now.timeIntervalSince1970,reset-now.timeIntervalSince1970<=366*86400 else{return false} }
        if kind==1 { return remaining.isFinite && (0...100).contains(remaining) && (0...527040).contains(minutes) }
        return amount.range(of:#"^[0-9]{1,12}(\.[0-9]{1,2})?\z"#,options:.regularExpression) != nil && currency.range(of:#"^[A-Z]{3}\z"#,options:.regularExpression) != nil
    }
}
struct AgentQuotaSample:Codable,Equatable,Identifiable {
    static let interval:TimeInterval=300, lifetime:TimeInterval=930
    static let maxItems=32, segmentSize=4
    var id=UUID().uuidString
    let agent:AgentID,owner:String
    var captured:Date
    var items:[AgentQuotaMetric]
    var name:String?
    static func ascii(_ value:String,_ max:Int)->Bool { !value.isEmpty && value.utf8.count<=max && value.utf8.allSatisfy{(32...126).contains($0)} }
    static func number(_ value:Any?)->Double? {
        guard let n=value as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),n.doubleValue.isFinite else {return nil};return n.doubleValue
    }
    var deviceName:String { if let name=name {return name};switch agent {case .claude:return "Claude Code";case .dsh:return "DSH";case .gemini:return "Gemini CLI";case .qwen:return "Qwen Code";default:return agent.title} }
    func live(at now:Date)->[AgentQuotaMetric] {
        guard now>=captured,now.timeIntervalSince(captured)<Self.lifetime else{return []}
        return items.filter{$0.valid(at:now)}
    }
    func valid(at now:Date)->Bool {
        Self.ascii(id,64) && Self.ascii(owner,64) && captured.timeIntervalSince1970.isFinite &&
        captured.timeIntervalSince(now)<=5 && now.timeIntervalSince(captured)<Self.lifetime &&
        Self.ascii(deviceName,32) && !items.isEmpty && items.count<=Self.maxItems && items.allSatisfy{$0.valid(at:captured)}
    }
    func wirePackets(at now:Date)->[[String:Any]] {
        guard items.count<=Self.maxItems,!live(at:now).isEmpty else{return []}
        // Segment boundaries and item offsets must stay stable across retries,
        // even if a window resets before the receiver has the complete sample.
        let rows=items
        let age=max(0,Int(now.timeIntervalSince(captured)*1000)),ttl=Int(Self.lifetime*1000)-age
        guard ttl>0 else{return []}
        let segmented=rows.count>Self.segmentSize
        let header:[String:Any]=["schema":segmented ? 2:1,"agent":agent.rawValue,"name":deviceName,"sample":id,"owner":owner,
                                "stamp":Int(captured.timeIntervalSince1970*1000),"age_ms":age,"ttl_ms":ttl]
        return stride(from:0,to:rows.count,by:Self.segmentSize).map { offset in
            var packet=header
            if segmented {
                packet["offset"]=offset
                packet["total"]=rows.count
            }
            packet["items"]=rows[offset..<min(offset+Self.segmentSize,rows.count)].map { row -> [String:Any] in
                var r:[String:Any]=["kind":row.kind,"label":row.label,"reset_ms":row.resetsAt.map{max(1,Int(($0-now.timeIntervalSince1970)*1000))} ?? 0]
                if row.kind==1 { r["remaining"]=max(row.remaining>0 ? 1:0,Int((row.remaining*100).rounded()));r["minutes"]=row.minutes }
                else {r["amount"]=row.amount;r["currency"]=row.currency}
                return r
            }
            return packet
        }
    }
    static func codex(_ result:[String:Any],owner:String,at now:Date=Date())->AgentQuotaSample? {
        let buckets=result["rateLimitsByLimitId"] as? [String:Any]
        guard let bucket=(buckets?["codex"] as? [String:Any]) ?? (result["rateLimits"] as? [String:Any]) else{return nil}
        var rows:[AgentQuotaMetric]=[]
        for key in ["primary","secondary"] {
            guard let w=bucket[key] as? [String:Any],let used=number(w["usedPercent"]),(0...100).contains(used),
                  let duration=number(w["windowDurationMins"]),duration.rounded()==duration,(1...527040).contains(duration),
                  let reset=number(w["resetsAt"]),reset>now.timeIntervalSince1970 else{continue}
            let label=duration==10080 ? "Weekly" : duration==1440 ? "Daily" : duration.truncatingRemainder(dividingBy:60)==0 ? "\(Int(duration)/60)h" : "\(Int(duration))m"
            let metric=AgentQuotaMetric(label:label,remaining:100-used,minutes:Int(duration),resetsAt:reset)
            if metric.valid(at:now) {rows.append(metric)}
        }
        guard !rows.isEmpty else{return nil}
        return AgentQuotaSample(agent:.codex,owner:owner,captured:now,items:rows)
    }
    static func claude(_ input:[String:Any],at now:Date=Date())->AgentQuotaSample? {
        guard let limits=input["rate_limits"] as? [String:Any],let session=input["session_id"] as? String,!session.isEmpty else{return nil}
        var rows:[AgentQuotaMetric]=[]
        for (key,minutes,label) in [("five_hour",300,"5h"),("seven_day",10080,"Weekly")] {
            guard let w=limits[key] as? [String:Any],let used=number(w["used_percentage"]),(0...100).contains(used),
                  let reset=number(w["resets_at"]),reset>now.timeIntervalSince1970 else{continue}
            let row=AgentQuotaMetric(label:label,remaining:100-used,minutes:minutes,resetsAt:reset)
            if row.valid(at:now){rows.append(row)}
        }
        guard !rows.isEmpty,let cost=input["cost"] as? [String:Any],let duration=number(cost["total_api_duration_ms"]),duration>0 else{return nil}
        // UI redraws reuse these counters: they are not fresh API observations.
        let provenance:[String:Any]=["session":session,"duration":duration,"limits":limits,
            "tokens":(input["context_window"] as? [String:Any])?["total_input_tokens"] ?? 0]
        guard let bytes=try? JSONSerialization.data(withJSONObject:provenance,options:.sortedKeys) else{return nil}
        let scope=ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path
        return AgentQuotaSample(id:AgentEvent.digest(bytes.base64EncodedString()),agent:.claude,
            owner:AgentEvent.digest(scope+"|"+session),captured:now,items:rows)
    }
}

enum AgentQuotaTiming {
    static func due(now:Date,next:Date,busy:Bool)->Bool {
        !busy && now>=next
    }
    static func retry(_ failures:Int)->TimeInterval {min(1200,300*pow(2,Double(max(1,min(3,failures)))))}
}

struct AgentQuotaActivity:Codable {
    let agent:AgentID,session:String,active:Bool
    var created=Date().timeIntervalSince1970
}

// Reserve a polling interval while a request is running. A cancelled request
// restores its previous deadline; completed polls and real failures retain it.
struct QuotaPollSchedule {
    private(set) var next=Date.distantPast,inFlight=false,failures=0
    private var previous=Date.distantPast
    mutating func begin(now:Date)->Bool {
        guard !inFlight,now>=next else {return false}
        previous=next;next=now.addingTimeInterval(AgentQuotaSample.interval);inFlight=true;return true
    }
    mutating func cancel() {
        guard inFlight else {return};next=previous;inFlight=false
    }
    mutating func requestNow() {
        // A request already in flight also supplies the reconnecting device.
        if !inFlight { next = .distantPast }
    }
    mutating func finish(success:Bool,now:Date) {
        guard inFlight else {return};inFlight=false
        if success {failures=0}
        else {failures=min(3,failures+1);next=now.addingTimeInterval(AgentQuotaTiming.retry(failures))}
    }
}

// Main-queue owner. No extra login, browser access or paid model calls.
// Cursor Keychain UI is allowed only for an explicit manual refresh.
final class AgentQuotaCenter {
    private let log=Logger(subsystem:"io.github.vibecompanion.mac",category:"agent-quota")
    private var timer:DispatchSourceTimer?
    private var installed:Set<AgentID>=[]
    private var next:[AgentID:Date]=[:]
    private var codexSchedule=QuotaPollSchedule()
    private var antigravitySchedule=QuotaPollSchedule()
    private var antigravityIntegration:AgentIntegration?
    private var antigravityTask:Task<Void,Never>?
    private var nativeRows:[AgentID:AgentIntegration]=[:]
    private var nativeSchedules:[AgentID:QuotaPollSchedule]=[:]
    private var nativeTasks:[AgentID:Task<Void,Never>]=[:]
    private var nativeGenerations:[AgentID:UUID]=[:]
    private var nativeRetryUntil:[AgentID:Date]=[:]
    private var nativeIssues:[AgentID:String]=[:]
    private let probeNative:(AgentID,Bool) async throws->AgentQuotaSample
    var onIntegrationCheck:(()->Void)?
    var isSuspended:Bool {stopped}
    var onNativeState:(([AgentID:String],Set<AgentID>)->Void)?
    private var pendingClaude:AgentQuotaSample?
    private(set) var samples:[AgentID:AgentQuotaSample]=[:]
    private var liveCounts:[AgentID:Int]=[:]
    private var codexExecutable:URL?
    private var stopped=false
    private var workCancellation=QuotaProbeCancellation()
    private let probe:(URL,QuotaProbeCancellation)throws->AgentQuotaSample
    private let probeAntigravity:(AgentIntegration) async -> [AntigravityQuota.Source: AntigravityQuota.Snapshot]
    var onChange:(([AgentQuotaSample])->Void)?
    var onAntigravityChange:(([AntigravityQuota.Source: AntigravityQuota.Snapshot])->Void)?
    var onRefreshRequest:((Date)->Void)?
    private(set) var antigravitySnapshots:[AntigravityQuota.Source: AntigravityQuota.Snapshot]=[:]
    init(probe:@escaping (URL,QuotaProbeCancellation)throws->AgentQuotaSample = {try CodexQuotaProbe.read(executable:$0,cancellation:$1)},
         probeAntigravity:@escaping (AgentIntegration) async -> [AntigravityQuota.Source: AntigravityQuota.Snapshot] = AntigravityQuota.query,
         probeNative:@escaping (AgentID,Bool) async throws->AgentQuotaSample = {try await AgentAccountQuota.read(agent:$0,interactive:$1)}) {
        self.probe=probe
        self.probeAntigravity=probeAntigravity
        self.probeNative=probeNative
    }
    func configure(_ rows:[AgentIntegration]) {
        installed=Set(rows.filter{$0.installed}.map{$0.agent})
        let native=Dictionary(uniqueKeysWithValues:rows.filter{AgentAccountQuota.agents.contains($0.agent) && $0.installed && $0.detected}.map{($0.agent,$0)})
        for agent in AgentAccountQuota.agents {
            let old=nativeRows[agent],new=native[agent]
            if old?.application != new?.application || old?.executable != new?.executable || (old==nil) != (new==nil) {
                nativeTasks[agent]?.cancel();nativeTasks[agent]=nil;nativeGenerations[agent]=UUID()
                nativeSchedules[agent]=nil;nativeRetryUntil[agent]=nil;nativeIssues[agent]=nil;samples[agent]=nil
            }
        }
        nativeRows=native;publishNativeState()
        let executable=rows.first{$0.agent == .codex && $0.installed}?.executable
        if executable != codexExecutable {
            workCancellation.cancel();workCancellation=QuotaProbeCancellation();codexSchedule=QuotaPollSchedule()
        }
        codexExecutable=executable
        let antigravity=rows.first { $0.agent == .antigravity && $0.detected }
        if antigravity?.application != antigravityIntegration?.application || antigravity?.executable != antigravityIntegration?.executable {
            antigravityTask?.cancel()
            antigravityTask=nil
            antigravitySchedule=QuotaPollSchedule()
            if let previous=antigravityIntegration {
                var retained=antigravitySnapshots
                if antigravity?.application != previous.application { retained[.ide]=nil }
                if antigravity?.executable != previous.executable { retained[.cli]=nil }
                publishAntigravity(retained)
            }
        }
        antigravityIntegration=antigravity
        samples=samples.filter{$0.key.isCustom || installed.contains($0.key)};if !installed.contains(.claude){pendingClaude=nil};publish()
        startTimer();tick()
    }
    func refreshForConnection(now:Date=Date()) {
        guard !stopped else{return}
        codexSchedule.requestNow()
        antigravitySchedule.requestNow()
        for agent in AgentAccountQuota.agents where (nativeSchedules[agent]?.failures ?? 0)==0 {nativeSchedules[agent,default:QuotaPollSchedule()].requestNow()}
        onRefreshRequest?(now)
        publish(now:now)
        tick(now:now)
    }
    private func startTimer() {
        guard !stopped,timer==nil else{return}
        let timer=DispatchSource.makeTimerSource(queue:.main);timer.schedule(deadline:.now(),repeating:10)
        timer.setEventHandler{[weak self] in self?.tick()};self.timer=timer;timer.resume()
    }
    func suspend() {
        stopped=true;timer?.cancel();timer=nil;workCancellation.cancel()
        codexSchedule.cancel()
        antigravityTask?.cancel();antigravityTask=nil;antigravitySchedule.cancel()
        for agent in AgentAccountQuota.agents {
            nativeTasks[agent]?.cancel();nativeTasks[agent]=nil;nativeGenerations[agent]=UUID()
            nativeSchedules[agent,default:QuotaPollSchedule()].cancel()
        }
        publishNativeState()
    }
    func resume(now:Date=Date()) {
        if stopped { workCancellation=QuotaProbeCancellation() }
        stopped=false;startTimer();tick(now:now)
    }
    func activity(_ activity:AgentQuotaActivity,now:Date=Date()) {
        guard installed.contains(activity.agent),abs(now.timeIntervalSince1970-activity.created)<15,activity.session.count==64 else{return}
        // Backward-compatible with older helpers; activity never gates polling.
        tick(now:now)
    }
    @discardableResult func accept(_ incoming:AgentQuotaSample,now:Date=Date())->AgentReceipt {
        guard (incoming.agent.isCustom || installed.contains(incoming.agent)),incoming.valid(at:now) else{return .rejected}
        guard samples[incoming.agent]?.id != incoming.id else{return .duplicate}
        if let current=samples[incoming.agent],current.captured>incoming.captured{return .older}
        if incoming.agent == .claude {
            if let current=samples[.claude],current.owner==incoming.owner,now<(next[.claude] ?? .distantPast) {
                if pendingClaude == nil || pendingClaude!.captured<=incoming.captured {pendingClaude=incoming}
                return .deferred
            }
            pendingClaude=nil;next[.claude]=now.addingTimeInterval(AgentQuotaSample.interval)
        }
        guard !incoming.agent.isCustom || !incoming.live(at:now).isEmpty else{return .rejected}
        samples[incoming.agent]=incoming;publish(now:now)
        return samples[incoming.agent]?.id==incoming.id ? .accepted:.capacity
    }
    private func publish(now:Date=Date()) {
        samples=samples.filter{!$0.value.live(at:now).isEmpty}
        // Keep the seven most recent sources; a callback cannot grow unbounded state.
        if samples.count>7 {samples=Dictionary(uniqueKeysWithValues:samples.values.sorted{$0.captured>$1.captured}.prefix(7).map{($0.agent,$0)})}
        liveCounts=samples.mapValues{$0.live(at:now).count}
        onChange?(samples.values.sorted{$0.agent.rawValue<$1.agent.rawValue})
    }
    func tick(now:Date=Date()) {
        guard !stopped else{return}
        onIntegrationCheck?()
        let liveAntigravity=antigravitySnapshots.filter { now.timeIntervalSince($0.value.updated)<AgentQuotaSample.lifetime }
        if liveAntigravity.count != antigravitySnapshots.count { publishAntigravity(liveAntigravity) }
        pollAntigravity(now:now)
        for agent in AgentAccountQuota.agents {pollNative(agent,interactive:false,now:now)}
        if samples.mapValues({$0.live(at:now).count}) != liveCounts {publish(now:now)}
        if let sample=pendingClaude,now>=(next[.claude] ?? .distantPast) {
            pendingClaude=nil;accept(sample,now:now)
        }
        guard installed.contains(.codex),let executable=codexExecutable,
              AgentQuotaTiming.due(now:now,next:codexSchedule.next,busy:codexSchedule.inFlight),
              codexSchedule.begin(now:now) else{return}
        let cancellation=workCancellation,probe=self.probe
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result=Result{try probe(executable,cancellation)}
            DispatchQueue.main.async {
                guard let self=self,self.workCancellation===cancellation else{return}
                guard !self.stopped else{return}
                guard self.installed.contains(.codex) else {self.codexSchedule.cancel();return}
                switch result {
                case .success(let sample):self.codexSchedule.finish(success:true,now:Date());self.accept(sample)
                case .failure:
                    self.codexSchedule.finish(success:false,now:Date())
                    self.log.notice("Codex quota unavailable; background retry deferred")
                }
            }
        }
    }
    func refreshNative(_ agent:AgentID,interactive:Bool=false,now:Date=Date()) {
        guard !stopped,nativeRows[agent] != nil else{return}
        if nativeTasks[agent] != nil {return}
        if !interactive && (nativeSchedules[agent]?.failures ?? 0)>0 {return}
        nativeSchedules[agent,default:QuotaPollSchedule()].requestNow()
        if interactive {nativeRetryUntil[agent]=nil}
        pollNative(agent,interactive:interactive,now:now)
    }
    private func publishNativeState() {
        onNativeState?(nativeIssues,Set(nativeSchedules.filter{$0.value.inFlight}.map{ $0.key }))
    }
    private func pollNative(_ agent:AgentID,interactive:Bool,now:Date) {
        guard nativeRows[agent] != nil,now>=(nativeRetryUntil[agent] ?? .distantPast),
              nativeSchedules[agent,default:QuotaPollSchedule()].begin(now:now) else{return}
        let generation=UUID();nativeGenerations[agent]=generation;let probe=probeNative
        nativeTasks[agent]=Task.detached(priority:.utility) { [weak self] in
            let result:Result<AgentQuotaSample,Error>
            do {result = .success(try await probe(agent,interactive))} catch {result = .failure(error)}
            guard !Task.isCancelled else{return}
            await MainActor.run { [weak self] in
                guard let self,!self.stopped,self.nativeRows[agent] != nil,self.nativeGenerations[agent]==generation else{return}
                self.nativeTasks[agent]=nil
                switch result {
                case .success(let sample):
                    guard sample.agent==agent else {
                        self.nativeSchedules[agent,default:QuotaPollSchedule()].finish(success:false,now:now)
                        self.nativeIssues[agent]=NativeQuotaFailure(reason:.invalid).localizedDescription
                        self.publishNativeState();return
                    }
                    self.nativeSchedules[agent,default:QuotaPollSchedule()].finish(success:true,now:now)
                    self.nativeIssues[agent]=nil;self.nativeRetryUntil[agent]=nil;self.accept(sample)
                case .failure(let error):
                    self.nativeSchedules[agent,default:QuotaPollSchedule()].finish(success:false,now:now)
                    let failure=error as? NativeQuotaFailure
                    self.nativeIssues[agent]=failure?.localizedDescription ?? NativeQuotaFailure(reason:.unavailable).localizedDescription
                    if let failure,[NativeQuotaFailure.Reason.changed,.login,.expired,.authorization,.permissions].contains(failure.reason) {self.samples[agent]=nil;self.publish()}
                    if failure?.reason == .changed {self.nativeSchedules[agent]=QuotaPollSchedule();self.nativeRetryUntil[agent]=now.addingTimeInterval(5)}
                    if let wait=failure?.retryAfter,wait>0 {self.nativeRetryUntil[agent]=now.addingTimeInterval(wait)}
                }
                self.publishNativeState()
            }
        }
        publishNativeState()
    }
    private func pollAntigravity(now:Date) {
        guard let row=antigravityIntegration,antigravitySchedule.begin(now:now) else{return}
        let probe=probeAntigravity
        antigravityTask=Task { @MainActor [weak self] in
            let snapshots=await probe(row)
            guard let self,!self.stopped,!Task.isCancelled else{return}
            self.antigravityTask=nil
            self.antigravitySchedule.finish(success:!snapshots.isEmpty,now:Date())
            if snapshots.isEmpty { self.log.notice("Antigravity quota unavailable; background retry deferred") }
            self.publishAntigravity(snapshots)
        }
    }
    private func publishAntigravity(_ snapshots:[AntigravityQuota.Source: AntigravityQuota.Snapshot]) {
        antigravitySnapshots=snapshots
        onAntigravityChange?(snapshots)
    }
    deinit {timer?.cancel();workCancellation.cancel();antigravityTask?.cancel();nativeTasks.values.forEach{$0.cancel()}}
}

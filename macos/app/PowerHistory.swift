import Foundation
import Darwin
import os

/// Uses Engine's existing clock. A busy recording defers one sample rather
/// than accumulating work; neither this policy nor the writer owns a timer.
struct PowerSampleSchedule {
    private(set) var next:TimeInterval?
    mutating func disconnected() {next=nil}
    mutating func observed(now:TimeInterval) {next=now+300}
    mutating func due(now:TimeInterval,connected:Bool,busy:Bool)->Bool {
        guard connected else {next=nil;return false}
        guard let next else {self.next=now+5;return false}
        guard !busy,now>=next else {return false}
        self.next=now+300;return true
    }
}

/// Only measurement fields are retained: protocol credentials, request IDs,
/// station URLs, speech and arbitrary future reply fields never reach disk.
enum PowerHistoryRecord {
    static func make(_ snapshot:PowerSnapshot,device:String,boot:Int?,transport:String)->[String:Any]? {
        guard device.count==12,device.allSatisfy({"0123456789abcdef".contains($0)}) else{return nil}
        var value:[String:Any]=["schema":1,"received":ISO8601DateFormatter().string(from:snapshot.received),
                               "device":device,"transport":transport]
        if let boot,boot>=0,boot<=Int(UInt32.max) {value["boot"]=boot}
        let numbers:[(String,Double?)]=[("uptime_ms",snapshot.uptimeMS),("elapsed_ms",snapshot.elapsedMS),
            ("blank_ms",snapshot.blankMS),("blank_sleep_ms",snapshot.blankSleepMS),("sleep_ms",snapshot.sleepMS),
            ("longest_ms",snapshot.longestMS),("voice_ms",snapshot.voiceMS),("last_voice_ms",snapshot.lastVoiceMS),
            ("radio_ms",snapshot.radioMS),("heap_free",snapshot.heap?.free),("heap_used",snapshot.heap?.used),
            ("heap_largest",snapshot.heap?.largest),("heap_minimum",snapshot.heap?.minimum)]
        for (key,number) in numbers {if let number {value[key]=number}}
        for (key,number) in [("sleeps",snapshot.sleeps),("rejects",snapshot.rejects),("battery",snapshot.battery),
                             ("millivolts",snapshot.millivolts),("voice_sessions",snapshot.voiceSessions)] {
            if let number {value[key]=number}
        }
        if let usb=snapshot.usb {value["usb_host"]=usb}
        if let wake=snapshot.keyWake {value["key_wake"]=wake}
        value["locks_status"]=snapshot.lockReportStatus
        value["locks"]=snapshot.locks.flatMap {group in group.locks.map {
            ["name":$0.name,"type":$0.type,"active":$0.active,"held_ms":$0.heldMS] as [String:Any]
        }}
        return value
    }
}

/// Account-private, bounded history. Blocking filesystem work stays off the
/// networking and main queues. Two 1 MiB files cover an overnight run without
/// device Flash writes or an unbounded in-memory backlog.
final class PowerHistoryStore {
    private let directory:URL,limit:Int
    private let queue=DispatchQueue(label:"vibe.power.history",qos:.utility)
    private let admission=NSLock()
    private var queued=0
    private let log=Logger(subsystem:"io.github.vibecompanion.mac",category:"power")
    init(directory:URL=PairingStore.directory.appendingPathComponent("PowerHistory",isDirectory:true),limit:Int=1_048_576) {
        self.directory=directory;self.limit=limit
    }
    func append(_ record:[String:Any],completion:((Bool)->Void)?=nil) {
        admission.lock()
        guard queued<8 else {admission.unlock();completion?(false);return}
        queued+=1;admission.unlock()
        queue.async {
            defer {self.admission.lock();self.queued-=1;self.admission.unlock()}
            do {
                var bytes=try JSONSerialization.data(withJSONObject:record,options:[.sortedKeys])
                bytes.append(10)
                guard bytes.count<=4096,bytes.count<=self.limit else {completion?(false);return}
                try self.write(bytes);completion?(true)
            } catch {
                self.log.error("Power history append failed; device operation continues")
                completion?(false)
            }
        }
    }
    private func write(_ bytes:Data)throws {
        let files=FileManager.default
        try files.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let current=directory.appendingPathComponent("current.jsonl"),previous=directory.appendingPathComponent("previous.jsonl")
        let size=(try? files.attributesOfItem(atPath:current.path)[.size] as? NSNumber)?.intValue ?? 0
        if size+bytes.count>limit {
            if files.fileExists(atPath:previous.path) {try files.removeItem(at:previous)}
            try files.moveItem(at:current,to:previous)
        }
        let fd=Darwin.open(current.path,O_WRONLY|O_APPEND|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0o600)
        guard fd>=0 else {throw POSIXError(.EIO)}
        defer {Darwin.close(fd)}
        guard fchmod(fd,0o600)==0 else {throw POSIXError(.EIO)}
        try bytes.withUnsafeBytes {buffer in
            var offset=0
            while offset<buffer.count {
                let count=Darwin.write(fd,buffer.baseAddress!.advanced(by:offset),buffer.count-offset)
                if count<0 && errno==EINTR {continue}
                guard count>0 else {throw POSIXError(.EIO)}
                offset+=count
            }
        }
        guard fsync(fd)==0 else {throw POSIXError(.EIO)}
    }
}

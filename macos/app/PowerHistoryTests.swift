import Foundation

enum PowerHistoryTests {
    static func run(_ check:(Bool,String)->Void) {
        var schedule=PowerSampleSchedule()
        check(!schedule.due(now:0,connected:false,busy:false),"offline sampling creates no work")
        check(!schedule.due(now:1,connected:true,busy:false),"connection has a settle period")
        check(!schedule.due(now:5.9,connected:true,busy:false),"sample waits for settle")
        check(!schedule.due(now:6,connected:true,busy:true),"voice defers sampling")
        check(schedule.due(now:10,connected:true,busy:false),"deferred sample runs after voice")
        check(!schedule.due(now:309,connected:true,busy:false),"no periodic one-second device queries")
        check(schedule.due(now:310,connected:true,busy:false),"five-minute sample cadence")
        schedule.observed(now:320)
        check(!schedule.due(now:610,connected:true,busy:false),"manual reading postpones automatic work")
        schedule.disconnected()
        check(!schedule.due(now:1000,connected:true,busy:false) && schedule.next==1005,"reconnect establishes a fresh settle deadline")
        check(schedule.due(now:1005,connected:true,busy:false),"resume can sample without an overnight timer backlog")

        let snapshot=PowerSnapshot(["uptime_ms":40000,"elapsed_ms":30000,"voice_ms":5400,
            "voice_sessions":2,"last_voice_ms":22000,"radio_ms":1800,"battery":89,"millivolts":4051,
            "token":"must-not-persist","speech":"must-not-persist","url":"https://private.invalid/",
            "locks":"voice CPU_FREQ_MAX active=0 held_ms=5500\n"],received:Date(timeIntervalSince1970:0))
        let record=PowerHistoryRecord.make(snapshot,device:"4c11ae2f6bac",boot:123,transport:"wifi")!
        check(record["voice_ms"] as? Double==5400 && record["last_voice_ms"] as? Double==22000,"device usage counters survive computer handover in history")
        check(record["boot"] as? Int==123 && record["uptime_ms"] as? Double==40000,"history distinguishes resets from a fresh boot")
        check(record["token"]==nil && record["speech"]==nil && record["url"]==nil,"history explicitly excludes credentials, speech and arbitrary reply fields")
        check(PowerHistoryRecord.make(snapshot,device:"../wrong",boot:0,transport:"wifi")==nil,"invalid device identity cannot enter history")
        let old=PowerSnapshot(["battery":40])
        let legacy=PowerHistoryRecord.make(old,device:"4c11ae2f6bac",boot:nil,transport:"bluetooth")!
        check(legacy["uptime_ms"]==nil && legacy["voice_ms"]==nil,"older firmware does not fabricate usage counters")
        check(snapshot.textReport.contains("voice_ms=5400 voice_sessions=2 last_voice_ms=22000 radio_ms=1800"),"copied diagnostic report retains exact new counters")

        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-power-history-"+UUID().uuidString,isDirectory:true)
        defer {try? FileManager.default.removeItem(at:directory)}
        let store=PowerHistoryStore(directory:directory,limit:512)
        func append(_ object:[String:Any])->Bool {
            let done=DispatchSemaphore(value:0);var result=false
            store.append(object) {result=$0;done.signal()}
            check(done.wait(timeout:.now()+3) == .success,"history append completes without main-queue work")
            return result
        }
        for i in 0..<30 {check(append(["sequence":i,"battery":89-i]),"rotating history writes a complete record")}
        let files=try! FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
        check(Set(files.map{$0.lastPathComponent})==["current.jsonl","previous.jsonl"],"history retains exactly two bounded files")
        var sequences:[Int]=[]
        for file in files {
            let data=try! Data(contentsOf:file)
            check(data.count<=512 && data.last==10,"rotation keeps complete newline-delimited records within budget")
            for line in String(decoding:data,as:UTF8.self).split(separator:"\n") {
                let object=try! JSONSerialization.jsonObject(with:Data(line.utf8)) as! [String:Int]
                sequences.append(object["sequence"]!)
            }
            let mode=(try! FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as! NSNumber).intValue
            check(mode & 0o777==0o600,"power history is account-private")
        }
        check(sequences.max()==29 && Set(sequences).count==sequences.count,"rotation preserves latest samples without duplication")
        check(!append(["oversize":String(repeating:"x",count:5000)]),"oversized history records cannot exceed the file budget")
    }
}

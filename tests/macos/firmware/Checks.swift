import Foundation

@main
enum Checks {
    static func main() async throws {
        var schedule = FirmwareSchedule()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        precondition(schedule.begin(now:start) == nil)
        schedule.connect()
        let first = schedule.begin(now:start)!
        schedule.connect() // Second transport, same authenticated connection.
        precondition(schedule.begin(now:start) == nil)
        precondition(schedule.begin(now:start,manual:19) == nil && schedule.finish(first)==19)
        precondition(schedule.begin(now:start.addingTimeInterval(43199)) == nil)
        let manual = schedule.begin(now:start.addingTimeInterval(43199),manual:7)!
        precondition(schedule.finish(manual)==7)
        let auto = schedule.begin(now:start.addingTimeInterval(43200))!
        precondition(schedule.finish(auto)==0 && schedule.finish(auto)==nil)
        let old = schedule.begin(now:start,manual:5)!
        schedule.reset()
        schedule.connect()
        let new = schedule.begin(now:start)!
        precondition(schedule.finish(old)==nil && schedule.finish(new)==0)

        let good = """
        {"ok":true,"play":{"projectId":2174,"slug":"vibe","firmware":{"available":true,"size":3481600,
        "sha256":"\(String(repeating:"a",count:64))","url":"/api/download/community/vibe","format":"esp-merged-0x0"}}}
        """
        let file = try FirmwareOffer.metadata(Data(good.utf8))
        precondition(file.size==0x352000)
        for field in ["2174","vibe","3481600","aaaa","esp-merged-0x0","/api/download"] {
            let bad = good.replacingOccurrences(of:field,with:"x")
            precondition((try? FirmwareOffer.metadata(Data(bad.utf8))) == nil)
        }
        var header = Data(repeating:0,count:256)
        header[0]=233;header[1]=6;header[12]=5
        header.replaceSubrange(32..<36,with:[0x32,0x54,0xcd,0xab])
        header.replaceSubrange(80..<99,with:"FoloToy-AI-Passport".utf8)
        header.replaceSubrange(48..<54,with:"1.10.0".utf8)
        precondition((try? FirmwareOffer.version(header))=="1.10.0")
        for pos in [0,1,12,32,48,80] {
            var bad = header;bad[pos]=255
            precondition((try? FirmwareOffer.version(bad))==nil)
        }
        if CommandLine.arguments.contains("--live") {
            let actual = try await FirmwareOffer.fetch()
            print("FoloToy 2174 version \(actual.version), \(actual.size) bytes, \(actual.sha256.prefix(12))")
        }
        print("Mac OTA: capability, reconnect, 12-hour cadence, manual checks, stale results and image headers PASS")
    }
}

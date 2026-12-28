#if FIRMWARE_RELAY_TESTS
import Foundation
import CryptoKit

/// A closed URL loading environment. No public server, installation or device.
private final class FixtureProtocol: URLProtocol {
    static let image: Data = {
        var data = Data(repeating: 0, count: FirmwarePull.imageSize)
        data[65536] = 0xe9
        data[65537] = 6
        data[65548] = 5
        data.replaceSubrange(65568..<65572, with: [0x32,0x54,0xcd,0xab])
        data.replaceSubrange(65584..<65590, with: "1.10.0".utf8)
        data.replaceSubrange(65616..<65635, with: "FoloToy-AI-Passport".utf8)
        data[0] = 5
        data[1024] = 6
        data[2048] = 7
        data[3072] = 8
        data[imageEnd] = 99
        return data
    }()
    static let imageEnd = FirmwarePull.imageSize - 1
    static let offer = FirmwareOffer(version: "1.10.0", sha256: SHA256.hash(data:image).map{String(format:"%02x",$0)}.joined(), size:image.count)
    static var mode = "fallback"
    static var ranges = [String]()
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.scheme=="https" && request.value(forHTTPHeaderField:"Authorization")==nil)
        let offer = Self.offer
        let requested = request.value(forHTTPHeaderField:"Range")
        var headers=[String:String](), status=200, data=Data()
        if url.absoluteString=="https://ai-passport.folotoy.cn/api/plays/vibe" {
            data=Data("""
            {"ok":true,"play":{"projectId":2174,"slug":"vibe","firmware":{"available":true,
            "size":\(offer.size),"sha256":"\(offer.sha256)","url":"/api/download/community/vibe","format":"esp-merged-0x0"}}}
            """.utf8)
        } else {
            let cdn = try! FirmwareOffer.imageURL(for:offer.sha256)
            precondition(url==cdn || url==FirmwareOffer.communityImage)
            Self.ranges.append(requested ?? "full")
            if url==cdn && Self.mode=="fallback" { status=404 }
            else if requested != nil {
                precondition(requested=="bytes=65536-65791")
                status=Self.mode=="notRange" ? 200:206
                data=Self.image.subdata(in:65536..<65792)
                headers["Content-Range"]="bytes 65536-65791/\(offer.size)"
            } else if Self.mode=="oversize" {
                headers["Content-Length"]=String(offer.size+1)
            } else if Self.mode=="short" {
                data=Data([1])
            } else {data=Self.image}
        }
        let response=HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:headers)!
        client!.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock=NSLock()
    private var value=0
    func next(){lock.lock();value+=1;lock.unlock()}
    var count:Int{lock.lock();defer{lock.unlock()};return value}
}

@main enum RelayTests {
    static func main() async throws {
        let offer=FixtureProtocol.offer
        precondition(offer.isNewer(than:"1.9.99") && !offer.isNewer(than:"1.10.0"))
        precondition(!offer.isNewer(than:"1.09.1") && !offer.isNewer(than:"1.0.0-beta"))
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[FixtureProtocol.self]
        let found=try await FirmwareOffer.fetch(configuration:config)
        precondition(found==offer && FixtureProtocol.ranges==["bytes=65536-65791","bytes=65536-65791"])
        let image=try await found.downloadImage(configuration:config)
        try found.verifyImage(image)
        precondition(FixtureProtocol.ranges.suffix(2)==["full","full"])
        for mode in ["notRange","oversize","short"] {
            FixtureProtocol.mode=mode
            do {
                if mode=="notRange" { _=try await FirmwareOffer.fetch(configuration:config) }
                else { _=try await offer.downloadImage(configuration:config) }
                preconditionFailure("invalid HTTP body accepted")
            } catch {}
        }
        var damaged=image
        damaged[0] ^= 1
        precondition((try? offer.verifyImage(damaged)) == nil)
        precondition(!FirmwareOffer(version:offer.version,sha256:offer.sha256,size:image.count-1).canRelay)
        let wrong=FirmwareOffer(version:"1.2.3",sha256:offer.sha256,size:image.count)
        precondition((try? wrong.verifyImage(image)) == nil)
        let session="0123456789abcdef"
        let pull:[String:Any]=["event":"firmware.pull","sha256":offer.sha256,"session":session,"offset":0,"mask":15,"attempt":0]
        let done:[String:Any]=["event":"firmware.done","session":session,"ok":true,"percent":100,"error":0]
        for (k,v) in [("session","0000000000000000"),("sha256","../../other"),("offset",1),("offset",image.count),("offset",-1),("mask",false),("mask",0),("mask",16),("attempt",0.1),("attempt",65536)] as [(String,Any)] {
            var invalid=pull;invalid[k]=v;precondition(FirmwarePull(invalid)==nil)
        }
        let q=DispatchQueue(label:"relay.fixture"), count=Counter()
        var now:TimeInterval=1,packets=[Data](),routes=[Bool](),blocked=true,ended=0
        let relay=FirmwareRelay(queue:q,loader:{ _ in count.next();return image },clock:{now})
        let send:FirmwareRelay.Send={data,ble in
            if blocked {return false}
            packets.append(data);routes.append(ble);return true
        }
        relay.onEnd={ended+=1}
        q.sync {
            var unknown=pull;unknown["sha256"]=String(repeating:"0",count:64)
            blocked=false
            precondition(!relay.handle(unknown,send:send))
            precondition(packets.count==1 && packets[0].count==14 && packets[0].last==3)
            packets=[];routes=[];blocked=true
            relay.offer(offer)
            precondition(count.count==0 && !relay.active)
            precondition(relay.handle(pull,send:send))
            precondition(!relay.handle(pull,send:send))
        }
        try await Task.sleep(nanoseconds:100_000_000)
        q.sync {precondition(packets.isEmpty);blocked=false}
        try await wait { q.sync{packets.count==4} }
        q.sync {
            precondition(count.count==1 && routes==[false,false,false,false])
            for i in 0..<4 {
                let p=packets[i]
                precondition(p.count==1037 && p.prefix(9)==Data([8,239,205,171,137,103,69,35,1]))
                precondition(p[9]==0 && p[10]==UInt8(i*4) && p[11]==0 && p[12]==0)
                precondition(p[13]==UInt8(i+5))
            }
            var retry=pull;retry["mask"]=4;retry["attempt"]=1
            precondition(relay.handle(retry,send:send) && packets.count==5 && routes.last==true)
            precondition(packets[2]==packets[4] && !relay.handle(retry,send:send))
            precondition(!relay.handle(pull,send:send))
            retry["attempt"]=2
            precondition(relay.handle(retry,send:send) && packets.count==6 && routes.last==false)
            retry["attempt"]=3
            precondition(relay.handle(retry,send:send) && packets.count==7 && routes.last==true)
            var next=pull;next["offset"]=4096;next["mask"]=2
            precondition(relay.handle(next,send:send) && packets.last?[10]==20 && routes.last==false)
            precondition(!relay.handle(retry,send:send))
            var skipped=next;skipped["offset"]=12288
            precondition(!relay.handle(skipped,send:send))
            var unrelated=next;unrelated["session"]="1111111111111111"
            precondition(!relay.handle(unrelated,send:send))
            var delayed=pull;delayed["offset"]=8192;delayed["attempt"]=7
            precondition(relay.handle(delayed,send:send))
            var progress=delayed;progress["mask"]=8;progress["attempt"]=1
            precondition(relay.handle(progress,send:send) && !relay.handle(delayed,send:send))
            precondition(relay.handle(done,send:send) && !relay.active && ended==1)
            precondition(!relay.handle(pull,send:send))
            relay.reset();relay.offer(offer)
            packets=[]
            var resume=pull;resume["offset"]=image.count-4096;resume["mask"]=8
            precondition(relay.handle(resume,send:send))
        }
        try await wait {q.sync{packets.count==1}}
        q.sync {
            precondition(packets[0].last==99)
            now+=21;relay.tick()
            precondition(!relay.active && ended==2)
            relay.reset();relay.offer(offer)
            precondition(relay.handle(pull,send:send))
            now+=89;relay.tick()
            precondition(relay.active)
            var retry=pull;retry["attempt"]=5
            precondition(relay.handle(retry,send:send))
            now+=1;relay.tick()
            precondition(!relay.active && ended==3 && !relay.handle(retry,send:send))
            relay.reset();relay.offer(offer)
            precondition(relay.handle(pull,send:send))
            var missing=pull;missing["attempt"]=1;missing["mask"]=14
            precondition(relay.handle(missing,send:send))
            now+=19;precondition(!relay.prepareCheck(manual:true))
            now+=1;precondition(relay.prepareCheck(manual:true) && !relay.active && ended==4)
            precondition(!relay.handle(missing,send:send))
        }
        let badImage=damaged
        for code:UInt8 in [1,2] {
            let failure=FirmwareRelay(queue:q,loader:{_ in if code==1 {throw URLError(.timedOut)};return badImage})
            q.sync {packets=[];failure.offer(offer);failure.handle(pull,send:send)}
            try await wait {q.sync{packets.count==1}}
            q.sync {precondition(packets[0].count==14 && packets[0].last==code);failure.reset()}
        }
        // Lose firmware.done after a terminal error. A new confirmation and
        // a manual recheck are independent recovery paths, neither needs a timeout.
        for recheck in [false,true] {
            let loads=Counter()
            let recovery=FirmwareRelay(queue:q,loader:{ _ in
                loads.next()
                if loads.count==1 {throw FirmwareRelayError.download}
                return image
            })
            let replacement="abcdef0123456789"
            var fresh=pull;fresh["session"]=replacement
            var oldRetry=pull;oldRetry["attempt"]=1
            var freshDone=done;freshDone["session"]=replacement
            q.sync {
                ended=0;packets=[];recovery.onEnd={ended+=1}
                recovery.offer(offer)
                precondition(recovery.handle(pull,send:send))
                precondition(!recovery.prepareCheck(manual:true))
                precondition(!recovery.handle(fresh,send:send))
            }
            try await wait {q.sync{packets.count==1}}
            q.sync {
                precondition(packets[0].count==14 && packets[0].last==1)
                precondition(!recovery.prepareCheck(manual:false))
                precondition(recovery.handle(oldRetry,send:send) && packets.count==2 && loads.count==1)
                for (key,value) in [("offset",4096),("mask",8),("sha256",String(repeating:"0",count:64))] as [(String,Any)] {
                    var invalid=fresh;invalid[key]=value
                    precondition(!recovery.handle(invalid,send:send) && recovery.active && ended==0)
                }
                if recheck {
                    precondition(recovery.prepareCheck(manual:true) && !recovery.active && ended==1)
                    recovery.offer(offer)
                    precondition(!recovery.handle(oldRetry,send:send))
                }
                packets=[]
                precondition(recovery.handle(fresh,send:send) && ended==1)
                precondition(!recovery.handle(done,send:send) && !recovery.handle(oldRetry,send:send))
            }
            try await wait {q.sync{packets.count==4}}
            q.sync {
                precondition(loads.count==2 && packets.allSatisfy{$0.count==1037 && $0[1]==0x89})
                precondition(!recovery.prepareCheck(manual:true) && recovery.active && ended==1)
                precondition(recovery.handle(freshDone,send:send) && !recovery.active && ended==2)
                precondition(!recovery.handle(pull,send:send) && !recovery.handle(fresh,send:send))
            }
        }
        let stale=FirmwareRelay(queue:q,loader:{_ in try? await Task.sleep(nanoseconds:50_000_000);return image})
        q.sync {packets=[];stale.offer(offer);stale.handle(pull,send:send);stale.reset()}
        try await Task.sleep(nanoseconds:100_000_000)
        q.sync {precondition(packets.isEmpty && !stale.active)}
        print("Firmware relay: consent, bounded HTTPS and 404 range fallback, SHA, mask, retries, backpressure, resume, teardown PASS")
    }
    static func wait(_ ready:()->Bool) async throws {
        for _ in 0..<200 {
            if ready() {return}
            try await Task.sleep(nanoseconds:10_000_000)
        }
        preconditionFailure("relay fixture timed out")
    }
}
#endif

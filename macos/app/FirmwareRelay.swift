import Foundation
import CoreFoundation
import CryptoKit

/// Wire type 8 is independent of both voice and the radio credit window.
/// One device pull grants at most four blocks. No transport can push a new offer.
struct FirmwarePull: Equatable {
    static let imageSize = 0x352000
    static let blockSize = 1024
    static let groupSize = 4 * blockSize

    let session: UInt64
    let sha256: String
    let offset: Int
    let mask: Int
    let attempt: Int

    static func sessionID(_ value: Any?) -> UInt64? {
        guard let text = value as? String, text.utf8.count == 16,
              text.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let id = UInt64(text, radix: 16), id != 0 else { return nil }
        return id
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let exact = Int(exactly: number.doubleValue), range.contains(exact) else { return nil }
        return exact
    }

    init?(_ body: [String:Any]) {
        guard body["event"] as? String == "firmware.pull",
              let session = Self.sessionID(body["session"]),
              let sha = body["sha256"] as? String, FirmwareOffer.validDigest(sha),
              let base = Self.integer(body["offset"], in: 0...(Self.imageSize-Self.groupSize)),
              base % Self.groupSize == 0,
              let mask = Self.integer(body["mask"], in: 1...15),
              let attempt = Self.integer(body["attempt"], in: 0...65535) else { return nil }
        self.session = session
        sha256 = sha
        offset = base
        self.mask = mask
        self.attempt = attempt
    }

    private func header(offset: Int) -> Data {
        var data = Data([8])
        for shift in stride(from: 0, to: 64, by: 8) { data.append(UInt8(truncatingIfNeeded: session >> shift)) }
        for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8(truncatingIfNeeded: offset >> shift)) }
        return data
    }

    func packet(image: Data, index: Int) -> Data {
        let position = offset + index * Self.blockSize
        var data = header(offset: position)
        let start = image.startIndex + position
        data.append(image[start..<(start + Self.blockSize)])
        return data
    }

    func error(_ status: FirmwareRelayError) -> Data {
        var data = header(offset: 0)
        data.append(status.rawValue)
        return data
    }
}

enum FirmwareRelayError: UInt8, Error {
    case download = 1, integrity = 2, unknownOffer = 3
}

extension FirmwareOffer {
    var canRelay: Bool {
        size == FirmwarePull.imageSize && Self.validDigest(sha256) && Self.versionNumber(version) != nil
    }

    /// Called only after firmware.pull. The peer supplies no host, path or download credentials.
    func downloadImage(configuration: URLSessionConfiguration = .ephemeral) async throws -> Data {
        guard canRelay else { throw FirmwareRelayError.unknownOffer }
        try Task.checkCancellation()
        let url = try Self.imageURL(for: sha256)
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 60
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue(AppMetadata.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        var (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 404 {
            try Task.checkCancellation()
            request.url = Self.communityImage
            (bytes, response) = try await session.bytes(for: request)
        }
        guard let http = response as? HTTPURLResponse, http.url == request.url, http.statusCode == 200
        else { throw FirmwareRelayError.download }
        guard (http.expectedContentLength < 0 || http.expectedContentLength == size),
              (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
        else { throw FirmwareRelayError.integrity }
        var data = Data()
        data.reserveCapacity(size)
        for try await byte in bytes {
            guard data.count < size else { throw FirmwareRelayError.integrity }
            if data.count % 16384 == 0 { try Task.checkCancellation() }
            data.append(byte)
        }
        guard data.count == size else { throw FirmwareRelayError.integrity }
        return data
    }

    func verifyImage(_ data: Data) throws {
        guard canRelay, data.count == size else { throw FirmwareRelayError.integrity }
        let start = data.startIndex + 0x10000
        guard (try? Self.version(data.subdata(in: start..<(start+256)))) == version,
              SHA256.hash(data: data).map({String(format:"%02x",$0)}).joined() == sha256
        else { throw FirmwareRelayError.integrity }
    }
}

/// All state belongs to Engine.work. Only the bounded HTTPS fetch and hash run
/// outside that queue. The board remains responsible for the image signature.
final class FirmwareRelay: @unchecked Sendable {
    typealias Loader = (FirmwareOffer) async throws -> Data
    typealias Send = (Data, Bool) -> Bool
    // Only queue-bound closures dereference the transfer. The loader holds
    // a weak identity for cancellation, never reads the mutable request.
    private final class Transfer: @unchecked Sendable {
        var request: FirmwarePull
        var pending: Int
        var send: Send
        let started: TimeInterval
        var groupStarted: TimeInterval
        var preferBLE = false
        var attempted = false
        var scheduled = false
        var result: Result<Data,FirmwareRelayError>?
        var failed: Bool {
            if case .failure? = result { return true }
            return false
        }
        init(_ request: FirmwarePull, now: TimeInterval, send: @escaping Send) {
            self.request = request
            pending = request.mask
            started = now
            groupStarted = now
            self.send = send
        }
        func expired(at now:TimeInterval) -> Bool {
            // Only the first block can include the HTTPS download. Once bit
            // zero clears, even the rest of window zero has a 20 s deadline.
            let awaitingFirst = request.offset == 0 && request.mask & 1 != 0
            return now-started >= 1800 || now-groupStarted >= (awaitingFirst ? 90 : 20)
        }
    }
    private let queue: DispatchQueue
    private let loader: Loader
    private let clock: () -> TimeInterval
    private var available: FirmwareOffer?
    private var task: Task<Void,Never>?
    private var transfer: Transfer?
    private var closed: [UInt64] = []
    var onEnd: (() -> Void)?
    var active: Bool { transfer != nil }

    init(queue: DispatchQueue, loader: @escaping Loader = { try await $0.downloadImage() },
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.queue = queue
        self.loader = loader
        self.clock = clock
    }

    deinit { task?.cancel() }

    func offer(_ offer: FirmwareOffer) {
        available = offer.canRelay ? offer : nil
    }

    // Keep an error available for retransmission if its first copy was lost.
    // A new explicit check can retire that failed session even if the board's
    // final acknowledgement never arrived. Never interrupt a live download.
    func prepareCheck(manual: Bool) -> Bool {
        if manual {tick()}
        guard let current = transfer else { return true }
        guard manual, current.failed else { return false }
        available = nil
        close(current.request.session)
        return true
    }

    private func close(_ session: UInt64) {
        if !closed.contains(session) {
            closed.append(session)
            if closed.count > 8 { closed.removeFirst() }
        }
        guard transfer?.request.session == session else { return }
        task?.cancel()
        task = nil
        transfer = nil
        onEnd?()
    }

    func reset() {
        available = nil
        if let current = transfer { close(current.request.session) }
        closed.removeAll()
    }

    func tick() {
        if let current = transfer, current.expired(at:clock()) {
            close(current.request.session)
        }
    }

    @discardableResult
    func handle(_ body: [String:Any], send: @escaping Send) -> Bool {
        tick()
        if body["event"] as? String == "firmware.done" {
            guard let id = FirmwarePull.sessionID(body["session"]) else { return false }
            let matched = transfer?.request.session == id
            close(id) // a fast done may precede the other carrier's last pull
            return matched
        }
        guard let pull = FirmwarePull(body), !closed.contains(pull.session) else { return false }
        if let old = transfer, old.request.session != pull.session {
            // A confirmed retry begins at the first window of the same offer.
            // Reject delayed windows and retain the old ID in the replay fence.
            guard old.failed, pull.offset == 0, pull.mask == 15,
                  pull.sha256 == old.request.sha256, pull.sha256 == available?.sha256 else { return false }
            close(old.request.session)
        }
        if let current = transfer {
            let previous = current.request
            guard previous.sha256 == pull.sha256 else { return false }
            let next = pull.offset == previous.offset + FirmwarePull.groupSize
            // After consuming a block the device starts the repair counter at
            // one again. A smaller missing set is progress even if the new
            // attempt is lower. Delayed copies can never reopen received bits.
            let progress = (pull.mask & previous.mask) == pull.mask && pull.mask != previous.mask
            guard next || (pull.offset == previous.offset &&
                (progress || (pull.mask == previous.mask && pull.attempt > previous.attempt))) else { return false }
            // A new group probes Wi-Fi first. A missing block is repaired
            // on the alternate route without pinning the whole image to BLE.
            if next { current.preferBLE = false }
            else if current.attempted { current.preferBLE.toggle() }
            if next || progress { current.groupStarted = clock() }
            current.attempted = false
            current.request = pull
            current.pending = pull.mask
            current.send = send
            pump(current)
            return true
        }
        guard let offer = available, offer.sha256 == pull.sha256 else {
            _ = send(pull.error(.unknownOffer),false)
            return false
        }
        let current = Transfer(pull,now:clock(),send:send)
        transfer = current
        let work = queue, fetch = loader
        task = Task.detached(priority:.utility) { [weak self,weak current] in
            let result:Result<Data,FirmwareRelayError>
            do {
                let image = try await fetch(offer)
                try Task.checkCancellation()
                try offer.verifyImage(image)
                result = .success(image)
            } catch {
                result = .failure((error as? FirmwareRelayError) ?? .download)
            }
            guard !Task.isCancelled else {return}
            work.async { [weak self,weak current] in
                guard let self,let current,self.transfer === current else {return}
                self.task = nil
                current.result = result
                self.pump(current)
            }
        }
        return true
    }

    private func pump(_ current:Transfer) {
        guard !current.scheduled, current.pending != 0, let result = current.result else {return}
        guard !current.expired(at:clock()) else {
            close(current.request.session)
            return
        }
        let index = current.pending.trailingZeroBitCount
        let packet:Data
        switch result {
        case .success(let image): packet = current.request.packet(image:image,index:index)
        case .failure(let error): packet = current.request.error(error)
        }
        current.attempted = true
        let admitted = current.send(packet,current.preferBLE)
        guard transfer === current else {return}
        if admitted {
            if case .failure = result { current.pending = 0; return }
            current.pending &= ~(1 << index)
        }
        guard current.pending != 0 else {return}
        // One block per turn. A congested carrier never spins or enqueues
        // another group. A newer pull replaces unsent work in this same slot.
        current.scheduled = true
        queue.asyncAfter(deadline:.now() + (admitted ? 0.003 : 0.025)) { [weak self,weak current] in
            guard let self,let current,self.transfer === current else {return}
            current.scheduled = false
            self.pump(current)
        }
    }
}

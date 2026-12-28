import Foundation

/// Only the selected, authenticated device receives these metadata fields.
/// The device compares against its own app descriptor, independent of the Mac version.
struct FirmwareOffer: Equatable {
    let version: String
    let sha256: String
    let size: Int

    // Match update_version() in the firmware, including rejecting leading zeros.
    static func versionNumber(_ version: String) -> Int? {
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        var number = 0
        for field in fields {
            guard (1...3).contains(field.utf8.count), let value = Int(field),
                  (0...999).contains(value), String(value) == field else { return nil }
            number = number * 1000 + value
        }
        return number
    }

    func isNewer(than current: String) -> Bool {
        guard let target = Self.versionNumber(version), let installed = Self.versionNumber(current) else { return false }
        return target > installed
    }

    static func validDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func imageURL(for digest: String) throws -> URL {
        guard validDigest(digest),
              let url = URL(string: "https://s.folotoy.cn/firmwares/sha256/\(digest).bin")
        else { throw URLError(.badURL) }
        return url
    }

    static let communityImage = URL(string:"https://ai-passport.folotoy.cn/api/download/community/vibe")!

    struct Listing: Decodable {
        struct Play: Decodable {
            struct Firmware: Decodable {
                let available: Bool
                let size: Int
                let sha256, url, format: String
            }
            let projectId: Int
            let slug: String
            let firmware: Firmware
        }
        let ok: Bool
        let play: Play
    }
    static func metadata(_ data: Data) throws -> Listing.Play.Firmware {
        let result = try JSONDecoder().decode(Listing.self, from: data)
        let file = result.play.firmware
        guard result.ok, result.play.projectId == 2174, result.play.slug == "vibe",
              file.available, file.format == "esp-merged-0x0", file.url == "/api/download/community/vibe",
              (65792...0x800000).contains(file.size), validDigest(file.sha256)
        else { throw URLError(.badServerResponse) }
        return file
    }

    static func version(_ data: Data) throws -> String {
        let h = [UInt8](data)
        guard h.count == 256, h[0] == 0xe9, (1...16).contains(h[1]), h[12] == 5, h[13] == 0,
              h[32..<36].elementsEqual([0x32,0x54,0xcd,0xab]),
              h[80..<112].starts(with: "FoloToy-AI-Passport\0".utf8),
              let end = h[48..<60].firstIndex(of: 0),
              let value = String(bytes: h[48..<end], encoding: .ascii),
              versionNumber(value) != nil else { throw URLError(.cannotParseResponse) }
        return value
    }

    final class DirectOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func start(_ completion: @escaping (FirmwareOffer?) -> Void) -> Task<Void,Never> {
        Task.detached(priority: .utility) {
            let offer = try? await fetch()
            if !Task.isCancelled { completion(offer) }
        }
    }

    static func fetch(configuration: URLSessionConfiguration = .ephemeral) async throws -> FirmwareOffer {
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        func read(_ url: URL, imageSize: Int? = nil) async throws -> Data {
            try Task.checkCancellation()
            var request = URLRequest(url: url)
            request.setValue(AppMetadata.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            if imageSize != nil { request.setValue("bytes=65536-65791", forHTTPHeaderField: "Range") }
            let (bytes,response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url == url else { throw URLError(.badServerResponse) }
            if let size = imageSize {
                if http.statusCode == 404 && url != Self.communityImage {
                    // A newly approved listing can precede its CDN object.
                    // The fixed community URL gets the very same Range request.
                    return try await read(Self.communityImage, imageSize: size)
                }
                guard http.statusCode == 206,
                      (http.value(forHTTPHeaderField:"Content-Encoding") ?? "identity").lowercased() == "identity",
                      http.value(forHTTPHeaderField: "Content-Range") == "bytes 65536-65791/\(size)"
                else { throw URLError(.badServerResponse) }
            } else if http.statusCode != 200 { throw URLError(.badServerResponse) }
            let limit = imageSize == nil ? 512 * 1024 : 256
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            return data
        }
        let file = try metadata(await read(URL(string: "https://ai-passport.folotoy.cn/api/plays/vibe")!))
        let url = try imageURL(for: file.sha256)
        let header = try await read(url, imageSize: file.size)
        return try FirmwareOffer(version: version(header), sha256: file.sha256, size: file.size)
    }
}

/// Confined to Engine.work. A second link and repeated hellos share one session.
/// A manual request can join an in-flight check. No extra polling timer.
struct FirmwareSchedule {
    private(set) var capable = false
    private(set) var next = Date.distantPast
    private(set) var generation: UInt64 = 0
    private(set) var checking = false
    private(set) var nonce: UInt32 = 0

    mutating func connect() { capable = true }
    mutating func reset() {
        generation &+= 1
        capable = false
        next = .distantPast
        checking = false
        nonce = 0
    }
    mutating func begin(now: Date, manual: UInt32 = 0) -> UInt64? {
        guard capable else { return nil }
        if manual != 0 { nonce = manual }
        guard !checking, manual != 0 || now >= next else { return nil }
        if now >= next { next = now.addingTimeInterval(12 * 3600) }
        checking = true
        generation &+= 1
        return generation
    }
    mutating func finish(_ expected: UInt64) -> UInt32? {
        guard checking, generation == expected else { return nil }
        checking = false
        defer { nonce = 0 }
        return nonce
    }
}

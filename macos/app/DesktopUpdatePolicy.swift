import Foundation

enum DesktopRoute: String, CaseIterable {
    case automatic, github, mirror
    var label: String {
        switch self {
        case .automatic: return "自动选择"
        case .github: return "仅 GitHub"
        case .mirror: return "仅 GH-Proxy"
        }
    }
    static let root = "https://github.com/lialun/folotoy-vibe-companion/releases/"
    static let feed = root + "latest/download/appcast.xml"
    static let proxy = "https://gh-proxy.org/"
    static func package(_ version: String) -> String {
        root + "download/v\(version)/VibeCompanion-\(version)-macOS.zip"
    }
    static func build(_ version: String) -> Int? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var value = 0
        for part in parts {
            guard let n = Int(part), (0...999).contains(n), String(n) == part else { return nil }
            value = value * 1000 + n
        }
        return value
    }
    static func eligible(current: String, currentBuild: String, version: String,
                         buildNumber: String, url: String?, signed: Bool) -> Bool {
        guard signed, let installed = build(current), let next = build(version),
              let local = Int(currentBuild), next > installed, next > local else { return false }
        return String(next) == buildNumber && url == package(version)
    }
}

// A new cycle always starts from the user's preferred source. A failed asset
// retries its exact signed release, never a different tag from a stale mirror.
struct DesktopAttempt {
    let route: DesktopRoute
    private(set) var retried = false
    var version: String?
    var mirror: Bool { route == .mirror || retried }
    var source: String { mirror ? "GH-Proxy" : "GitHub" }
    var feedURL: String { (mirror ? DesktopRoute.proxy : "") + DesktopRoute.feed }
    mutating func retry(networkFailure: Bool) -> Bool {
        guard route == .automatic, !retried, networkFailure else { return false }
        retried = true
        return true
    }
}

struct DesktopSchedule {
    static let interval: TimeInterval = 12 * 3600
    private(set) var next = Date.distantPast
    mutating func begin(at now: Date, manual: Bool, enabled: Bool, busy: Bool) -> Bool {
        guard !busy, manual || (enabled && now >= next) else { return false }
        next = now.addingTimeInterval(Self.interval)
        return true
    }
}

// One-shot UI state only. Settings, computer identity and pairings remain in
// their existing stores and are never copied into an update archive.
struct DesktopRestart: Codable {
    let version:String
    let paused:Bool
    let visible:Bool
    private static let key = "desktopRestart"
    func save(defaults:UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data,forKey:Self.key) }
    }
    static func consume(version:String?,defaults:UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey:key) else { return nil }
        defaults.removeObject(forKey:key)
        guard let intent = try? JSONDecoder().decode(Self.self,from:data),
              intent.version == version else { return nil }
        return intent
    }
}

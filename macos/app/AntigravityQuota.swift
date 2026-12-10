import AppKit
import Darwin
import Foundation

enum AntigravityQuota {
    enum Source: String, CaseIterable {
        case ide = "Antigravity IDE"
        case cli = "Antigravity CLI"

        var shortName: String { self == .ide ? "IDE" : "CLI" }
    }

    struct Reading: Equatable {
        let fraction: Double?
        let reset: Date?
    }

    struct Row: Identifiable, Equatable {
        let id: String
        let title: String
        let short: Reading?
        let weekly: Reading?
        let model: Reading?
    }

    struct Snapshot {
        let source: Source
        let rows: [Row]
        var account: String?
        let updated = Date()
    }

    struct Display: Identifiable {
        let id: String
        let title: String
        let sources: [Source]
        let snapshot: Snapshot
    }

    static func display(_ snapshots: [Source: Snapshot]) -> [Display] {
        let ordered = Source.allCases.compactMap { snapshots[$0] }
        var groups: [String: [Snapshot]] = [:]
        var keys: [String] = []
        for snapshot in ordered {
            let key = snapshot.account.map { "account:" + $0.lowercased() } ?? "source:" + snapshot.source.rawValue
            if groups[key] == nil { keys.append(key) }
            groups[key, default: []].append(snapshot)
        }
        return keys.compactMap { key in
            guard let entries = groups[key], let newest = entries.max(by: { $0.updated < $1.updated }) else { return nil }
            let title = keys.count == 1 ? "Antigravity" : newest.source.rawValue
            return Display(id: key, title: title, sources: entries.map(\.source), snapshot: newest)
        }
    }

    static func deviceSamples(_ snapshots: [Source: Snapshot], now: Date = Date()) -> [AgentQuotaSample] {
        display(snapshots).compactMap { section in
            let snapshot = section.snapshot
            let readings = snapshot.rows.flatMap { row -> [(String, Reading)] in
                if let model = row.model { return [(row.title, model)] }
                let title: String
                switch row.title.lowercased() {
                case "gemini models": title = "Gemini"
                case "claude and gpt models", "claude and gpt": title = "Claude + GPT"
                default: title = row.title
                }
                return [("5h", row.short), ("Weekly", row.weekly)].compactMap { suffix, reading in
                    let group = title.utf8.filter { (32...126).contains($0) }.prefix(23-suffix.utf8.count)
                    return reading.map { (String(decoding: group, as: UTF8.self)+" "+suffix, $0) }
                }
            }
            let items = readings.compactMap { label, reading -> AgentQuotaMetric? in
                guard let fraction = reading.fraction else { return nil }
                let safe = String(decoding: label.utf8.filter { (32...126).contains($0) }.prefix(24), as: UTF8.self)
                let reset = reading.reset.flatMap { $0 > now ? $0.timeIntervalSince1970 : nil }
                // Keep the group name on Passport, which otherwise substitutes the duration for the label.
                let metric = AgentQuotaMetric(label: safe, remaining: fraction * 100, resetsAt: reset)
                return metric.valid(at: now) ? metric : nil
            }
            guard !items.isEmpty, items.count<=AgentQuotaSample.maxItems else { return nil }
            let key = "vibe.antigravity.quota:" + section.id
            return AgentQuotaSample(agent: .custom(key), owner: AgentEvent.digest(key), captured: snapshot.updated,
                                    items: items, name: section.title)
        }
    }

    enum Failure: LocalizedError {
        case ideClosed, ideUnavailable, cliUnavailable, badResponse, accountChanged

        var errorDescription: String? {
            switch self {
            case .ideClosed: return "请先打开 Antigravity IDE 并登录，再刷新额度。"
            case .ideUnavailable: return "无法读取当前 IDE 的额度。请确认 Agent 已登录、面板可用，再重试。"
            case .cliUnavailable: return "无法读取 CLI 额度。请确认 agy 已登录且版本为 1.5.22 或更新。"
            case .badResponse: return "当前账号暂无可读取的额度数据。"
            case .accountChanged: return "查询期间切换了账号，请重新刷新额度。"
            }
        }
    }

    private static let bundleID = "com.google.antigravity-ide"
    private static let maxResponse = 1 << 20

    static var ideApp: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static var cli: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let bin = home.appendingPathComponent(".antigravity/antigravity/bin")
        let installed = bin.appendingPathComponent("agy")
        let runtime = bin.appendingPathComponent("agy-real")
        // Finder's PATH can select an older package-manager copy ahead of the official installer.
        if FileManager.default.isExecutableFile(atPath: installed.path) {
            // Some installations wrap the same runtime with shell-session configuration.
            return FileManager.default.isExecutableFile(atPath: runtime.path) ? runtime : installed
        }
        guard let cli = AgentInstaller.executable(["agy"]),
              cli.resolvingSymlinksInPath() != home.appendingPathComponent(".gemini/bin/agy").resolvingSymlinksInPath()
        else { return nil }
        return cli
    }

    static func fetchIDE() async throws -> Snapshot {
        let running = Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
        let home = FileManager.default.homeDirectoryForCurrentUser
        return try await fetchIDE(home: home, roots: running)
    }

    static func fetchIDE(home: URL, roots: Set<pid_t>) async throws -> Snapshot {
        guard !roots.isEmpty else { throw Failure.ideClosed }
        let hubs = ["antigravity-ide", "antigravity"].flatMap { directory in
            let folder = home.appendingPathComponent(".gemini/\(directory)/daemon")
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.lastPathComponent.hasPrefix("hub_") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .compactMap { try? Hub.read($0, roots: roots) }
        }
        guard !hubs.isEmpty else { throw Failure.ideUnavailable }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 5
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        for hub in hubs.prefix(3) {
            try Task.checkCancellation()
            let status = try? await hub.query("GetUserStatus", session: session)
            let before = status.flatMap(accountFromIDE)
            if let data = try? await hub.query("RetrieveUserQuotaSummary", session: session),
               let rows = try? grouped(data), !rows.isEmpty {
                let after = (try? await hub.query("GetUserStatus", session: session)).flatMap(accountFromIDE)
                return Snapshot(source: .ide, rows: rows, account: try confirmedAccount(before, after))
            }
            if let status, let rows = try? models(status), !rows.isEmpty {
                return Snapshot(source: .ide, rows: rows, account: before)
            }
        }
        throw Failure.ideUnavailable
    }

    static func fetchCLI(_ binary: URL) throws -> Snapshot {
        let before = (try? runCLI(binary, ["login", "--status"])).flatMap(accountFromCLI)
        let data = try runCLI(binary, ["usage", "--json"])
        let rows = try grouped(data)
        guard !rows.isEmpty else { throw Failure.badResponse }
        let after = (try? runCLI(binary, ["login", "--status"])).flatMap(accountFromCLI)
        return Snapshot(source: .cli, rows: rows, account: try confirmedAccount(before, after))
    }

    static func result(_ source: Source, installed: Bool, cli: URL? = nil) async -> Result<Snapshot, Failure>? {
        guard installed else { return nil }
        do {
            switch source {
            case .ide: return .success(try await fetchIDE())
            case .cli:
                guard let cli else { return .failure(.cliUnavailable) }
                let task=Task.detached(priority:.utility) { try fetchCLI(cli) }
                let snapshot=try await withTaskCancellationHandler(operation:{try await task.value},onCancel:{task.cancel()})
                return .success(snapshot)
            }
        } catch {
            return .failure((error as? Failure) ?? (source == .ide ? .ideUnavailable : .cliUnavailable))
        }
    }

    static func query(_ row:AgentIntegration) async -> [Source: Snapshot] {
        async let ide=result(.ide,installed:row.application != nil)
        async let cli=result(.cli,installed:row.executable != nil,cli:row.executable)
        var snapshots:[Source:Snapshot]=[:]
        if case .success(let snapshot)?=await ide { snapshots[.ide]=snapshot }
        if case .success(let snapshot)?=await cli { snapshots[.cli]=snapshot }
        return snapshots
    }

    static func accountFromCLI(_ data: Data) -> String? {
        let status = String(decoding: data, as: UTF8.self)
        let prefix = "Signed in as "
        for line in status.split(whereSeparator: \.isNewline) where line.hasPrefix(prefix) {
            let address = line.dropFirst(prefix.count).prefix { !$0.isWhitespace }
            if let account = accountAddress(String(address)) { return account }
        }
        return nil
    }

    private static func accountFromIDE(_ data: Data) -> String? {
        struct StatusDocument: Decodable {
            struct Status: Decodable { let email: String? }
            let userStatus: Status
        }
        let email = (try? JSONDecoder().decode(StatusDocument.self, from: data))?.userStatus.email
        return email.flatMap(accountAddress)
    }

    private static func accountAddress(_ value: String) -> String? {
        let atoms = value.split(separator: "@", omittingEmptySubsequences: false)
        guard value.utf8.count <= 254, !value.contains(where: \.isWhitespace),
              atoms.count == 2, atoms.allSatisfy({ !$0.isEmpty }), atoms[1].contains(".") else { return nil }
        return value
    }

    private static func confirmedAccount(_ before: String?, _ after: String?) throws -> String? {
        guard let before, let after else { return nil }
        guard before.caseInsensitiveCompare(after) == .orderedSame else { throw Failure.accountChanged }
        return after
    }

    static func runCLI(_ binary: URL, _ arguments: [String], timeout:TimeInterval=15) throws -> Data {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        process.environment = environment
        let output = Pipe()
        var owned:OwnedSubprocess?
        defer {
            owned?.close()
            try? output.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
        }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let fd = output.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw Failure.cliUnavailable }
        try process.run()
        owned=OwnedSubprocess(process)
        try? output.fileHandleForWriting.close()
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= maxResponse else { throw Failure.badResponse }
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 && !process.isRunning {
                guard process.terminationStatus == 0 else { throw Failure.cliUnavailable }
                return data
            } else if count < 0 && errno != EAGAIN && errno != EINTR {
                throw Failure.cliUnavailable
            } else {
                Thread.sleep(forTimeInterval: 0.025)
            }
        }
        throw Failure.cliUnavailable
    }

    static func grouped(_ data: Data) throws -> [Row] {
        let document = try JSONDecoder().decode(QuotaDocument.self, from: data)
        return document.groups.enumerated().compactMap { index, group in
            let short = group.buckets.first { $0.window == "5h" && $0.reading != nil }?.reading
            let weekly = group.buckets.first { $0.window == "weekly" && $0.reading != nil }?.reading
            guard let title = group.displayName ?? group.name, short != nil || weekly != nil else { return nil }
            return Row(id: "group-\(index)", title: title, short: short, weekly: weekly, model: nil)
        }
    }

    static func models(_ data: Data) throws -> [Row] {
        let document = try JSONDecoder().decode(ModelDocument.self, from: data)
        return document.userStatus.cascadeModelConfigData.clientModelConfigs.enumerated().compactMap { index, model in
            guard model.disabled != true, let quota = model.quotaInfo?.reading else { return nil }
            return Row(id: "model-\(index)", title: model.label, short: nil, weekly: nil, model: quota)
        }
    }

    private struct QuotaDocument: Decodable {
        struct Command: Decodable { let data: Groups }
        struct Groups: Decodable { let groups: [Group] }
        struct Group: Decodable {
            let displayName: String?
            let name: String?
            let buckets: [Bucket]
        }
        let groups: [Group]

        private enum CodingKeys: String, CodingKey { case response, command }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.command) {
                groups = try container.decode(Command.self, forKey: .command).data.groups
            } else {
                groups = try container.decode(Groups.self, forKey: .response).groups
            }
        }
    }

    private struct ModelDocument: Decodable {
        struct Status: Decodable { let cascadeModelConfigData: Config }
        struct Config: Decodable { let clientModelConfigs: [Model] }
        struct Model: Decodable {
            let label: String
            let disabled: Bool?
            let quotaInfo: Bucket?
        }
        let userStatus: Status
    }

    private struct Bucket: Decodable {
        let window: String?
        let disabled: Bool?
        let remainingFraction: Double?
        let remaining_fraction: Double?
        let resetTime: String?
        let reset_time: String?

        var reading: Reading? {
            guard disabled != true else { return nil }
            let fraction = (remainingFraction ?? remaining_fraction).flatMap { (0...1).contains($0) ? $0 : nil }
            let parsedReset: Date? = (resetTime ?? reset_time).flatMap { value -> Date? in
                let formatter = ISO8601DateFormatter()
                if let date = formatter.date(from: value) { return date }
                formatter.formatOptions.insert(.withFractionalSeconds)
                return formatter.date(from: value)
            }
            let reset = parsedReset.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
            guard fraction != nil || reset != nil else { return nil }
            return Reading(fraction: fraction, reset: reset)
        }
    }

    private struct Hub: Decodable {
        let pid: pid_t
        let httpPort: Int
        let csrfToken: String

        static func read(_ file: URL, roots: Set<pid_t>) throws -> Hub {
            let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw Failure.ideUnavailable }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_uid == getuid(),
                  info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
                  let data = try handle.read(upToCount: 16_385), data.count <= 16_384 else {
                throw Failure.ideUnavailable
            }
            let hub = try JSONDecoder().decode(Hub.self, from: data)
            guard (1...65_535).contains(hub.httpPort), !hub.csrfToken.isEmpty,
                  hub.csrfToken.utf8.count <= 1024, !hub.csrfToken.contains(where: \.isNewline),
                  belongsToIDE(hub.pid, roots: roots) else { throw Failure.ideUnavailable }
            return hub
        }

        private static func belongsToIDE(_ pid: pid_t, roots: Set<pid_t>) -> Bool {
            var current = pid
            for _ in 0..<12 {
                guard current > 1 else { break }
                var info = proc_bsdinfo()
                let size = Int32(MemoryLayout<proc_bsdinfo>.size)
                guard proc_pidinfo(current, PROC_PIDTBSDINFO, 0, &info, size) == size,
                      info.pbi_uid == getuid() else { break }
                if roots.contains(current) { return true }
                current = pid_t(info.pbi_ppid)
            }
            return false
        }

        func query(_ method: String, session: URLSession) async throws -> Data {
            let url = URL(string: "http://127.0.0.1:\(httpPort)/exa.language_server_pb.LanguageServerService/\(method)")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
            request.setValue(csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
            let (bytes, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.ideUnavailable }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maxResponse else { throw Failure.badResponse }
                data.append(byte)
            }
            return data
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

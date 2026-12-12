import Foundation
import Darwin

// PermissionRequest runs BEFORE Codex routes the request to a reviewer.
// Do this in the short-lived helper, before IPC, history, or deduplication.
// No approval decision, transcript path or turn content leaves this check.
enum CodexApproval {
    static func needsUser(_ hook: [String: Any],
                          home: URL = AgentInstaller.home("CODEX_HOME", ".codex")) -> Bool {
        // Prefer an explicit routing signal when supplied by the host.
        if let required = hook["requires_user_input"] as? Bool { return required }
        if let reviewer = hook["approvals_reviewer"] as? String { return reviewer == "user" }

        guard let session = hook["session_id"] as? String, UUID(uuidString: session) != nil,
              let turn = hook["turn_id"] as? String, !turn.isEmpty, turn.utf8.count <= 200,
              let path = hook["transcript_path"] as? String, path.hasPrefix("/"),
              !path.utf8.contains(0), path.utf8.count < MAXPATHLEN else { return false }

        let root = home.appendingPathComponent("sessions").resolvingSymlinksInPath().path + "/"
        let url = URL(fileURLWithPath: path).standardizedFileURL
        // A resumed thread may add a second UUID after the session ID.
        let file = url.deletingPathExtension().lastPathComponent
        let parts = file.split(separator: "_", omittingEmptySubsequences: false)
        guard url.pathExtension == "jsonl", file.hasPrefix("rollout-"),
              parts.first?.hasSuffix("-" + session) == true,
              parts.count == 1 || (parts.count == 2 && UUID(uuidString: String(parts[1])) != nil),
              url.resolvingSymlinksInPath().path.hasPrefix(root) else { return false }

        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFREG else { return false }
        return latestContext(fd, size: info.st_size, turn: turn)
    }

    // Scan backwards in bounded blocks. Long turns can append many MiB of tool
    // output. Only decode a complete turn_context row, never a message body.
    private static func latestContext(_ fd: Int32, size: off_t, turn: String) -> Bool {
        let deadline = DispatchTime.now() + .milliseconds(100)
        let marker = Data(#""turn_context""#.utf8)
        let newline = Data([10])
        let maxRow = 128 * 1024
        let lowerBound = max(0, size - 64 * 1024 * 1024)
        var end = size
        var suffix = Data()
        while end > lowerBound && DispatchTime.now() < deadline {
            let start = max(lowerBound, end - 512 * 1024)
            let count = Int(end - start)
            var block = Data(count: count)
            guard block.withUnsafeMutableBytes({ pread(fd, $0.baseAddress, count, start) }) == count else { return false }
            block.append(suffix)
            // Leave a partial first row for the previous block. Cap the overlap
            // even for a multi-megabyte tool result containing no newline.
            let first = start == 0 ? 0 : block.range(of: newline)?.upperBound ?? block.count
            var cursor = block.count
            while cursor > first, DispatchTime.now() < deadline,
                  let hit = block.range(of: marker, options: .backwards, in: first..<cursor) {
                let from = block.range(of: newline, options: .backwards, in: first..<hit.lowerBound)?.upperBound ?? first
                cursor = from
                guard hit.lowerBound - from < 256,
                      let to = block.range(of: newline, in: hit.upperBound..<min(block.count, from + maxRow))?.lowerBound,
                      let row = try? JSONSerialization.jsonObject(with: block[from..<to]) as? [String: Any],
                      row["type"] as? String == "turn_context",
                      let context = row["payload"] as? [String: Any] else { continue }
                // Never inherit another turn's reviewer or the global default.
                return context["turn_id"] as? String == turn &&
                       context["approvals_reviewer"] as? String == "user" &&
                       context["approval_policy"] as? String != "never"
            }
            suffix = block.prefix(min(first, maxRow))
            end = start
        }
        return false
    }
}

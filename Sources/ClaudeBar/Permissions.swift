import Foundation

struct PermissionRequest: Equatable {
    let id: String
    let tool: String
    let command: String
    let folder: String
    let ts: Double
}

/// Bridges the PreToolUse hook (which writes `<id>.req` and waits for
/// `<id>.dec`) to the app. The app reads pending requests and writes the
/// user's Allow/Deny decision.
enum Permissions {
    static let base = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/claudebar", isDirectory: true)
    static let dir = base.appendingPathComponent("pending", isDirectory: true)
    static let allowlist = base.appendingPathComponent("allowlist.txt")

    static func ensureDir() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// Add a command to ClaudeBar's always-allow list; the hook will then
    /// auto-approve it (exact match) without prompting again.
    static func allowAlways(_ command: String) {
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        var lines = (try? String(contentsOf: allowlist, encoding: .utf8))?
            .split(separator: "\n").map(String.init) ?? []
        guard !lines.contains(cmd) else { return }
        lines.append(cmd)
        try? (lines.joined(separator: "\n") + "\n")
            .write(to: allowlist, atomically: true, encoding: .utf8)
    }

    /// Pending requests, oldest first.
    static func pending() -> [PermissionRequest] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        var out: [PermissionRequest] = []
        for url in files where url.pathExtension == "req" {
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = o["id"] as? String else { continue }
            out.append(PermissionRequest(
                id: id,
                tool: (o["tool"] as? String) ?? "Bash",
                command: (o["command"] as? String) ?? "",
                folder: (o["folder"] as? String) ?? "",
                ts: (o["ts"] as? Double) ?? 0))
        }
        return out.sorted { $0.ts < $1.ts }
    }

    static func requestExists(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent(id + ".req").path)
    }

    /// Write the decision the waiting hook is polling for.
    static func decide(_ id: String, allow: Bool) {
        let dec = dir.appendingPathComponent(id + ".dec")
        let tmp = dir.appendingPathComponent(id + ".dec.tmp")
        try? (allow ? "allow" : "deny").write(to: tmp, atomically: true, encoding: .utf8)
        try? FileManager.default.moveItem(at: tmp, to: dec)
    }
}

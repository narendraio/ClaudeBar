import Foundation
import Darwin

struct Session: Identifiable {
    let pid: Int
    let folder: String
    let status: String   // "busy", "idle", or "" (unknown)
    let sessionId: String
    let contextTokens: Int      // tokens currently occupying the context window
    let contextWindow: Int      // model's context window size

    var id: Int { pid }
    var contextFraction: Double {
        contextWindow > 0 ? Double(contextTokens) / Double(contextWindow) : 0
    }
}

/// Discovers currently-running Claude Code sessions and how full each one's
/// context window is.
///
/// Claude Code writes `~/.claude/sessions/<PID>.json` for each live session
/// (cwd, status, sessionId). A session is "running" if that PID is still alive.
/// The matching transcript `~/.claude/projects/<enc-cwd>/<sessionId>.jsonl`
/// records token usage; the last assistant turn's prompt size
/// (input + cache_read + cache_creation) is what currently fills the context.
enum Sessions {
    /// Claude models expose a 200K-token context window.
    static let defaultContextWindow = 200_000

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let sessionsDir = home.appendingPathComponent(".claude/sessions", isDirectory: true)
    private static let projectsDir = home.appendingPathComponent(".claude/projects", isDirectory: true)

    static func running() -> [Session] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: sessionsDir, includingPropertiesForKeys: nil)) ?? []
        var out: [Session] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = obj["pid"] as? Int else { continue }
            guard kill(pid_t(pid), 0) == 0 else { continue }   // alive?

            let cwd = (obj["cwd"] as? String) ?? ""
            let folder = cwd.isEmpty ? "—" : (cwd as NSString).lastPathComponent
            let sid = (obj["sessionId"] as? String) ?? ""
            out.append(Session(
                pid: pid,
                folder: folder,
                status: (obj["status"] as? String) ?? "",
                sessionId: sid,
                contextTokens: contextTokens(sessionId: sid, cwd: cwd),
                contextWindow: defaultContextWindow))
        }
        return out.sorted {
            if ($0.status == "busy") != ($1.status == "busy") { return $0.status == "busy" }
            return $0.folder.localizedCaseInsensitiveCompare($1.folder) == .orderedAscending
        }
    }

    /// Find the PID of a live session by its session id.
    static func pid(forSession id: String) -> Int? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: sessionsDir, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (o["sessionId"] as? String) == id,
                  let pid = o["pid"] as? Int else { continue }
            return pid
        }
        return nil
    }

    /// Lightweight check (no transcript reads) for the status icon: is any
    /// live session currently working?
    static func anyBusy() -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: sessionsDir, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = o["pid"] as? Int,
                  (o["status"] as? String) == "busy",
                  kill(pid_t(pid), 0) == 0 else { continue }
            return true
        }
        return false
    }

    /// Prompt tokens of the last assistant turn = current context occupancy.
    private static func contextTokens(sessionId: String, cwd: String) -> Int {
        guard let url = transcriptURL(sessionId: sessionId, cwd: cwd),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        var last = 0
        text.enumerateLines { line, _ in
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { return }
            let input = usage["input_tokens"] as? Int ?? 0
            let cr = usage["cache_read_input_tokens"] as? Int ?? 0
            let cw = usage["cache_creation_input_tokens"] as? Int ?? 0
            let total = input + cr + cw
            if total > 0 { last = total }
        }
        return last
    }

    private static func transcriptURL(sessionId: String, cwd: String) -> URL? {
        // Fast path: Claude encodes the cwd by turning "/" into "-".
        let encoded = "-" + cwd.replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let direct = projectsDir.appendingPathComponent(encoded, isDirectory: true)
            .appendingPathComponent(sessionId + ".jsonl")
        if FileManager.default.fileExists(atPath: direct.path) { return direct }

        // Fallback: search project directories for the transcript.
        let target = sessionId + ".jsonl"
        let projects = (try? FileManager.default.contentsOfDirectory(
            at: projectsDir, includingPropertiesForKeys: nil)) ?? []
        for dir in projects {
            let candidate = dir.appendingPathComponent(target)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }
}

import Foundation

/// One subscription rate-limit window (mirrors Claude Code's `/usage`).
struct RateWindow {
    let usedPercent: Double   // 0…100
    let resetsAt: Date
}

/// Reads the Claude.ai subscription rate limits that the statusLine command
/// captures to `~/.claude/claudebar/ratelimits.json`. This is the same data
/// shown by `/usage`: a 5-hour "session" window and a 7-day "week" window.
enum RateLimits {
    private static let url = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/claudebar/ratelimits.json")

    /// (session = five_hour, week = seven_day). Either may be nil if absent.
    static func current() -> (session: RateWindow?, week: RateWindow?) {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return (nil, nil) }
        return (window(obj["five_hour"]), window(obj["seven_day"]))
    }

    private static func window(_ any: Any?) -> RateWindow? {
        guard let o = any as? [String: Any],
              let pct = (o["used_percentage"] as? NSNumber)?.doubleValue,
              let resets = (o["resets_at"] as? NSNumber)?.doubleValue
        else { return nil }
        return RateWindow(usedPercent: pct, resetsAt: Date(timeIntervalSince1970: resets))
    }
}

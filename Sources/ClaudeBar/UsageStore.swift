import Foundation
import Combine

/// One day's aggregated usage.
struct DayUsage: Identifiable {
    let date: Date
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0
    var cost = 0.0

    var id: Date { date }
    var totalTokens: Int { input + output + cacheCreation + cacheRead }
}

/// Per-model rollup.
struct ModelUsage: Identifiable {
    let model: String
    var totalTokens = 0
    var cost = 0.0
    var id: String { model }
}

/// Pricing in USD per 1,000,000 tokens.
private struct Price {
    let input: Double
    let output: Double
    let cacheWrite: Double
    let cacheRead: Double
}

private func price(for model: String) -> Price {
    let m = model.lowercased()
    if m.contains("opus")   { return Price(input: 15, output: 75,  cacheWrite: 18.75, cacheRead: 1.50) }
    if m.contains("sonnet") { return Price(input: 3,  output: 15,  cacheWrite: 3.75,  cacheRead: 0.30) }
    if m.contains("haiku")  { return Price(input: 0.80, output: 4, cacheWrite: 1.00,  cacheRead: 0.08) }
    // Unknown model: don't guess a cost.
    return Price(input: 0, output: 0, cacheWrite: 0, cacheRead: 0)
}

/// Reads Claude Code's JSONL transcripts and aggregates token usage.
final class UsageStore: ObservableObject {
    @Published var days: [DayUsage] = []
    @Published var models: [ModelUsage] = []
    @Published var totalTokens = 0
    @Published var totalCost = 0.0
    @Published var monthCost = 0.0
    @Published var todayCost = 0.0
    @Published var weekTokens = 0
    @Published var weekCost = 0.0
    @Published var lastUpdated: Date?
    @Published var loading = false

    /// Called on the main thread after each successful parse (for AppKit views).
    var onUpdate: (() -> Void)?

    /// Tokens recorded for the current local day.
    var todayTokens: Int { days.last?.totalTokens ?? 0 }

    /// Number of trailing days to chart.
    let window = 30

    private let projectsURL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects", isDirectory: true)

    func refresh() {
        DispatchQueue.main.async { self.loading = true }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.parse()
        }
    }

    private func parse() {
        let cal = Calendar.current
        var byDay: [Date: DayUsage] = [:]
        var byModel: [String: ModelUsage] = [:]
        var grandTokens = 0
        var grandCost = 0.0
        var seen = Set<String>()

        let files = (try? FileManager.default.subpathsOfDirectory(atPath: projectsURL.path)) ?? []
        for sub in files where sub.hasSuffix(".jsonl") {
            let url = projectsURL.appendingPathComponent(sub)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            text.enumerateLines { line, _ in
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let message = obj["message"] as? [String: Any],
                      let usage = message["usage"] as? [String: Any] else { return }

                // Dedupe identical log entries (message id + request id).
                let msgId = (message["id"] as? String) ?? ""
                let reqId = (obj["requestId"] as? String) ?? ""
                if !msgId.isEmpty || !reqId.isEmpty {
                    let key = msgId + "|" + reqId
                    if seen.contains(key) { return }
                    seen.insert(key)
                }

                let input  = usage["input_tokens"]  as? Int ?? 0
                let output = usage["output_tokens"] as? Int ?? 0
                let cw = usage["cache_creation_input_tokens"] as? Int ?? 0
                let cr = usage["cache_read_input_tokens"]     as? Int ?? 0
                if input == 0 && output == 0 && cw == 0 && cr == 0 { return }

                let model = (message["model"] as? String) ?? "unknown"
                let p = price(for: model)
                let cost = Double(input)/1e6*p.input + Double(output)/1e6*p.output
                         + Double(cw)/1e6*p.cacheWrite + Double(cr)/1e6*p.cacheRead

                guard let ts = obj["timestamp"] as? String,
                      let date = Self.parseDate(ts) else { return }
                let day = cal.startOfDay(for: date)

                var d = byDay[day] ?? DayUsage(date: day)
                d.input += input; d.output += output
                d.cacheCreation += cw; d.cacheRead += cr; d.cost += cost
                byDay[day] = d

                var mu = byModel[model] ?? ModelUsage(model: model)
                mu.totalTokens += input + output + cw + cr
                mu.cost += cost
                byModel[model] = mu

                grandTokens += input + output + cw + cr
                grandCost += cost
            }
        }

        // Build a continuous trailing window so the chart has no gaps.
        let today = cal.startOfDay(for: Date())
        var windowed: [DayUsage] = []
        for offset in stride(from: window - 1, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            windowed.append(byDay[day] ?? DayUsage(date: day))
        }

        let modelList = byModel.values.sorted { $0.totalTokens > $1.totalTokens }

        // Cost so far this calendar month.
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? today
        let monthlyCost = byDay.values.filter { $0.date >= monthStart }.reduce(0) { $0 + $1.cost }

        // Today's cost, and usage so far this week (the current week interval).
        let dayCost = byDay[today]?.cost ?? 0
        let weekStart = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? today
        let weekDays = byDay.values.filter { $0.date >= weekStart }
        let weeklyCost = weekDays.reduce(0) { $0 + $1.cost }
        let weeklyTokens = weekDays.reduce(0) { $0 + $1.totalTokens }

        DispatchQueue.main.async {
            self.days = windowed
            self.models = modelList
            self.totalTokens = grandTokens
            self.totalCost = grandCost
            self.monthCost = monthlyCost
            self.todayCost = dayCost
            self.weekTokens = weeklyTokens
            self.weekCost = weeklyCost
            self.lastUpdated = Date()
            self.loading = false
            self.onUpdate?()
        }
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    private static func parseDate(_ s: String) -> Date? {
        isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }
}

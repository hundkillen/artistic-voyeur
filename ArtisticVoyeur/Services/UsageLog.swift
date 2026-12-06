import Foundation
import Observation

/// Counts AI usage (calls, tokens, images) per provider and day, saved to usage.json.
/// Costs are estimates from prices you can set in Settings → Usage.
@MainActor
@Observable
final class UsageLog {
    static let shared = UsageLog()
    private static let fileName = "usage.json"

    struct Day: Codable, Hashable {
        var date: String          // yyyy-MM-dd
        var provider: String      // AIProviderKind raw value
        var calls = 0
        var inputTokens = 0
        var outputTokens = 0
        var images = 0
    }

    private(set) var days: [Day] {
        didSet { AppFiles.save(days, to: Self.fileName) }
    }

    private init() {
        days = AppFiles.load([Day].self, from: Self.fileName) ?? []
    }

    nonisolated private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    nonisolated static func dayKey(_ date: Date = Date()) -> String { formatter.string(from: date) }

    private func update(_ provider: AIProviderKind, _ change: (inout Day) -> Void) {
        let key = Self.dayKey()
        if let i = days.firstIndex(where: { $0.date == key && $0.provider == provider.rawValue }) {
            change(&days[i])
        } else {
            var day = Day(date: key, provider: provider.rawValue)
            change(&day)
            days.append(day)
        }
    }

    func recordText(provider: AIProviderKind, input: Int, output: Int) {
        update(provider) { $0.calls += 1; $0.inputTokens += input; $0.outputTokens += output }
    }

    func recordImage(provider: AIProviderKind, count: Int) {
        update(provider) { $0.calls += 1; $0.images += count }
    }

    /// Totals for days whose key starts with `prefix` ("2026-12" for a month, a full date for a day).
    func totals(prefix: String, provider: AIProviderKind) -> Day {
        days.filter { $0.date.hasPrefix(prefix) && $0.provider == provider.rawValue }.reduce(into: Day(date: prefix, provider: provider.rawValue)) {
            $0.calls += $1.calls; $0.inputTokens += $1.inputTokens; $0.outputTokens += $1.outputTokens; $0.images += $1.images
        }
    }

    func reset() { days = [] }

    /// Day keys of the given month prefix ("2026-12") that have usage, sorted.
    func dayKeys(in month: String) -> [String] {
        Array(Set(days.map(\.date).filter { $0.hasPrefix(month) })).sorted()
    }
}

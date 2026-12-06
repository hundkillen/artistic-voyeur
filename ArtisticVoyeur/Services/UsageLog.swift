import Foundation
import Observation
import os

/// What the current AI call is for ("Analysis", "Mod: B&W", "Organize"), and which run it belongs to.
/// Set by AnalysisController around each job; read by the providers when they log a call.
enum CallContext {
    @TaskLocal static var label: String = "Other"
    @TaskLocal static var runID: UUID?
}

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

    // MARK: Speed

    /// One AI request, timed: how long the provider took and how much went back and forth.
    struct Call: Codable, Hashable, Identifiable {
        var id = UUID()
        var date = Date()
        var label: String
        var provider: String
        var model: String
        var effort: String?
        /// Wait for the provider's reply, in seconds.
        var seconds: Double
        var uploadBytes: Int
        var instructionChars: Int
        var inputTokens: Int
        var outputTokens: Int
        /// Hidden reasoning tokens (OpenAI and xAI report them; part of the output tokens).
        var reasoningTokens: Int?
        /// Whole job from click to result, including work in the app (set when the job ends).
        var totalSeconds: Double?
        var runID: UUID?

        var providerKind: AIProviderKind? { AIProviderKind(rawValue: provider) }
    }

    private static let callsFile = "calls.json"
    static let logger = Logger(subsystem: "com.elias.ArtisticVoyeur", category: "timing")

    /// The latest 40 calls, newest first.
    private(set) var calls: [Call] = AppFiles.load([Call].self, from: UsageLog.callsFile) ?? [] {
        didSet { AppFiles.save(calls, to: Self.callsFile) }
    }

    func recordCall(_ call: Call) {
        calls.insert(call, at: 0)
        if calls.count > 40 { calls.removeLast(calls.count - 40) }
        Self.logger.info("""
            \(call.label, privacy: .public) · \(call.provider, privacy: .public) \(call.model, privacy: .public): \
            \(call.seconds, format: .fixed(precision: 1))s, upload \(call.uploadBytes / 1024)KB, \
            \(call.instructionChars) chars, in \(call.inputTokens) out \(call.outputTokens) reasoning \(call.reasoningTokens ?? -1)
            """)
    }

    /// Stamps the whole job's duration on the calls it made.
    func finishRun(_ runID: UUID, totalSeconds: Double) {
        for i in calls.indices where calls[i].runID == runID { calls[i].totalSeconds = totalSeconds }
        Self.logger.info("Run finished in \(totalSeconds, format: .fixed(precision: 1))s")
    }

    func clearCalls() { calls = [] }

    /// Day keys of the given month prefix ("2026-12") that have usage, sorted.
    func dayKeys(in month: String) -> [String] {
        Array(Set(days.map(\.date).filter { $0.hasPrefix(month) })).sorted()
    }
}

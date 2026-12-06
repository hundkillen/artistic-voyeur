import Charts
import SwiftUI

/// What the AI has cost: per day, month or all time, per provider, with editable prices.
struct UsageSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var log = UsageLog.shared
    @State private var period = Period.month
    @State private var confirmingReset = false

    enum Period: String, CaseIterable, Identifiable {
        case today, month, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .today: "Today"
            case .month: "This Month"
            case .all: "All Time"
            }
        }
        var prefix: String {
            switch self {
            case .today: UsageLog.dayKey()
            case .month: String(UsageLog.dayKey().prefix(7))
            case .all: ""
            }
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                let rows = AIProviderKind.allCases.map { ($0, log.totals(prefix: period.prefix, provider: $0)) }
                let total = rows.reduce(0) { $0 + settings.cost(of: $1.1, provider: $1.0) }
                HStack(alignment: .firstTextBaseline) {
                    Text(total, format: .currency(code: "USD").precision(.fractionLength(2...3)))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("estimated").foregroundStyle(.secondary)
                }
                ForEach(rows, id: \.0) { kind, day in
                    HStack {
                        Label(kind.displayName, systemImage: kind.symbol)
                        Spacer()
                        Text(summary(day))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(settings.cost(of: day, provider: kind), format: .currency(code: "USD").precision(.fractionLength(2...3)))
                            .monospacedDigit()
                            .frame(width: 80, alignment: .trailing)
                    }
                }
            } header: {
                Text("Cost")
            } footer: {
                Text("Counted from what each provider reports back (tokens and images). An estimate: your provider's bill is what counts. Grok/ChatGPT used through Open in Grok/ChatGPT is your subscription and isn't counted.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            if period == .month, !log.dayKeys(in: period.prefix).isEmpty {
                Section("This month by day") {
                    Chart {
                        ForEach(log.dayKeys(in: period.prefix), id: \.self) { key in
                            ForEach(AIProviderKind.allCases) { kind in
                                BarMark(
                                    x: .value("Day", String(key.suffix(2))),
                                    y: .value("USD", settings.cost(of: log.totals(prefix: key, provider: kind), provider: kind))
                                )
                                .foregroundStyle(by: .value("Provider", kind.displayName))
                            }
                        }
                    }
                    .chartYAxis { AxisMarks(format: .currency(code: "USD").precision(.fractionLength(2))) }
                    .frame(height: 160)
                }
            }

            Section {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        Text("")
                        ForEach(["Input $/1M", "Output $/1M", "Image $"], id: \.self) { title in
                            Text(title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                        }
                    }
                    ForEach(AIProviderKind.allCases) { kind in
                        GridRow {
                            Label(kind.displayName, systemImage: kind.symbol)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            priceField("\(kind.rawValue).input", label: "\(kind.displayName) input price")
                            priceField("\(kind.rawValue).output", label: "\(kind.displayName) output price")
                            if ImageGenerator.supported.contains(kind) {
                                priceField("\(kind.rawValue).image", label: "\(kind.displayName) image price")
                            } else {
                                Text("–").foregroundStyle(.tertiary).frame(width: 72, alignment: .trailing)
                            }
                        }
                    }
                }
            } header: {
                Text("Prices (USD)")
            } footer: {
                Text("Text: per 1 million tokens, in and out. Images: per image. Pre-filled from public price listings (Dec 2026); change them to match your plan.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section {
                if log.calls.isEmpty {
                    Text("Analyze an image or apply a mod and each AI request shows up here with its timing.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(log.calls.prefix(15)) { call in
                        SpeedRow(call: call)
                    }
                }
            } header: {
                HStack {
                    Text("Speed")
                    Spacer()
                    if !log.calls.isEmpty {
                        Button("Copy") { copySpeedReport() }
                            .buttonStyle(.borderless).font(.callout)
                    }
                }
            } footer: {
                Text("Wait is the time the provider took to answer. Total is the whole job, from click to result. Long waits usually come from long answers or hidden reasoning (shown as “thinking”).")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section {
                Button("Reset Usage…", role: .destructive) { confirmingReset = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all usage counts?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { log.reset() }
        } message: {
            Text("Prices are kept. This can't be undone.")
        }
    }

    private func copySpeedReport() {
        let lines = log.calls.map { call in
            [call.date.formatted(date: .omitted, time: .standard), call.label, "\(call.provider) \(call.model)" + (call.effort.map { " effort \($0)" } ?? ""),
             String(format: "wait %.1fs", call.seconds), call.totalSeconds.map { String(format: "total %.1fs", $0) } ?? "",
             "upload \(call.uploadBytes / 1024)KB", "\(call.instructionChars) chars",
             "in \(call.inputTokens)", "out \(call.outputTokens)", call.reasoningTokens.map { "thinking \($0)" } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    private func summary(_ day: UsageLog.Day) -> String {
        var parts = ["\(day.calls) calls"]
        let tokens = day.inputTokens + day.outputTokens
        if tokens > 0 { parts.append(tokens.formatted(.number.notation(.compactName)) + " tokens") }
        if day.images > 0 { parts.append("\(day.images) images") }
        return parts.joined(separator: " · ")
    }

    private func priceField(_ key: String, label: String) -> some View {
        @Bindable var settings = settings
        return TextField(label, value: Binding(
            get: { settings.price(key) },
            set: { settings.prices[key] = $0 }
        ), format: .number.precision(.fractionLength(0...3)), prompt: Text("–"))
        .labelsHidden()
        .frame(width: 72)
        .multilineTextAlignment(.trailing)
        .accessibilityLabel(label)
    }
}

/// One timed AI request in the Speed list.
private struct SpeedRow: View {
    let call: UsageLog.Call

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: call.providerKind?.symbol ?? "sparkles")
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.label).lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: "%.1f s", call.seconds))
                    .monospacedDigit()
                    .fontWeight(.medium)
                if let total = call.totalSeconds, total - call.seconds > 0.5 {
                    Text(String(format: "total %.1f s", total))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .help(call.date.formatted(date: .abbreviated, time: .standard))
    }

    private var details: String {
        var parts = [call.model + (call.effort.map { " (\($0))" } ?? "")]
        if call.uploadBytes > 50_000 { parts.append(ByteCountFormatter.string(fromByteCount: Int64(call.uploadBytes), countStyle: .file)) }
        parts.append("\(call.inputTokens.formatted(.number.notation(.compactName))) in")
        parts.append("\(call.outputTokens.formatted(.number.notation(.compactName))) out")
        if let reasoning = call.reasoningTokens, reasoning > 0 {
            parts.append("\(reasoning.formatted(.number.notation(.compactName))) thinking")
        }
        return parts.joined(separator: " · ")
    }
}

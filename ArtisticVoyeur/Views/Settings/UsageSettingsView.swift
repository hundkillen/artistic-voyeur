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
                ForEach(AIProviderKind.allCases) { kind in
                    LabeledContent(kind.displayName) {
                        HStack(spacing: 8) {
                            priceField("\(kind.rawValue).input", label: "in")
                            priceField("\(kind.rawValue).output", label: "out")
                            if ImageGenerator.supported.contains(kind) {
                                priceField("\(kind.rawValue).image", label: "image")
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

    private func summary(_ day: UsageLog.Day) -> String {
        var parts = ["\(day.calls) calls"]
        let tokens = day.inputTokens + day.outputTokens
        if tokens > 0 { parts.append(tokens.formatted(.number.notation(.compactName)) + " tokens") }
        if day.images > 0 { parts.append("\(day.images) images") }
        return parts.joined(separator: " · ")
    }

    private func priceField(_ key: String, label: String) -> some View {
        @Bindable var settings = settings
        return HStack(spacing: 3) {
            TextField(label, value: Binding(
                get: { settings.price(key) },
                set: { settings.prices[key] = $0 }
            ), format: .number.precision(.fractionLength(0...3)), prompt: Text("–"))
            .frame(width: 56)
            .multilineTextAlignment(.trailing)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

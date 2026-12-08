import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @State private var month: Date = .now.startOfMonth

    var body: some View {
        NavigationStack {
            MonthStats(month: month)
                .navigationTitle("統計")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        MonthSwitcher(month: $month)
                    }
                }
        }
    }
}

private struct CategorySlice: Identifiable {
    let category: SpendingCategory
    let total: Double
    let count: Int
    var id: SpendingCategory { category }
}

private struct DailyTotal: Identifiable {
    let day: Date
    let total: Double
    var id: Date { day }
}

private struct MonthStats: View {
    @Query private var entries: [LedgerEntry]
    @Query private var previousEntries: [LedgerEntry]
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()
    private let month: Date

    init(month: Date) {
        self.month = month
        let start = month.startOfMonth
        let end = month.endOfMonth
        let previousStart = Calendar.current.date(byAdding: .month, value: -1, to: start) ?? start
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end })
        _previousEntries = Query(filter: #Predicate<LedgerEntry> { $0.date >= previousStart && $0.date < start })
    }

    private static let currency = TransactionParser.defaultCurrency

    /// 統計只看預設幣別（台幣），外幣另外列出
    private func local(_ list: [LedgerEntry]) -> [LedgerEntry] {
        list.filter { $0.currency == Self.currency }
    }

    private var slices: [CategorySlice] {
        Dictionary(grouping: local(entries), by: \.category)
            .map { CategorySlice(category: $0.key, total: $0.value.reduce(0) { $0 + $1.signedAmount }, count: $0.value.count) }
            .filter { $0.total > 0 }
            .sorted { $0.total > $1.total }
    }

    private var daily: [DailyTotal] {
        Dictionary(grouping: local(entries)) { Calendar.current.startOfDay(for: $0.date) }
            .map { DailyTotal(day: $0.key, total: $0.value.reduce(0) { $0 + $1.signedAmount }) }
            .sorted { $0.day < $1.day }
    }

    private var cards: [(name: String, total: Double)] {
        let aliases = CardNames.decode(cardAliasData)
        return Dictionary(grouping: local(entries)) { $0.cardName.isEmpty ? "未標示卡片" : CardNames.display($0.cardName, aliases: aliases) }
            .map { (name: $0.key, total: $0.value.reduce(0) { $0 + $1.signedAmount }) }
            .sorted { $0.total > $1.total }
    }

    var body: some View {
        let total = slices.reduce(0) { $0 + $1.total }
        let previousTotal = local(previousEntries).reduce(0) { $0 + $1.signedAmount }

        List {
            if slices.isEmpty {
                ContentUnavailableView("沒有資料", systemImage: "chart.pie", description: Text("這個月還沒有台幣消費紀錄"))
            } else {
                Section {
                    donut(total: total)
                    comparison(total: total, previous: previousTotal)
                }

                Section("分類") {
                    ForEach(slices) { slice in
                        CategoryShareRow(slice: slice, share: slice.total / total)
                    }
                }

                Section("每日支出") {
                    Chart(daily) { item in
                        BarMark(
                            x: .value("日期", item.day, unit: .day),
                            y: .value("金額", item.total)
                        )
                        .foregroundStyle(Theme.brand.gradient)
                        .cornerRadius(3)
                        .accessibilityLabel(item.day.formatted(.dateTime.month().day()))
                        .accessibilityValue(item.total.money(Self.currency))
                    }
                    .chartXScale(domain: month.startOfMonth...month.endOfMonth)
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let v = value.as(Double.self) {
                                    Text(v.formatted(.number.notation(.compactName)))
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                    .padding(.vertical, Theme.Spacing.sm)
                }

                Section("各卡片") {
                    ForEach(cards, id: \.name) { card in
                        LabeledContent(card.name) {
                            Text(card.total.money(Self.currency)).monospacedDigit()
                        }
                    }
                }
            }

            let foreign = entries.totalsByCurrency().filter { $0.currency != Self.currency }
            if !foreign.isEmpty {
                Section("外幣消費（未計入上方統計）") {
                    ForEach(foreign) { t in
                        LabeledContent("\(t.currency)（\(t.count) 筆）") {
                            Text(t.total.money(t.currency)).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private func donut(total: Double) -> some View {
        Chart(slices) { slice in
            SectorMark(
                angle: .value("金額", slice.total),
                innerRadius: .ratio(0.64),
                angularInset: 1.5
            )
            .cornerRadius(4)
            .foregroundStyle(slice.category.color)
            .accessibilityLabel(slice.category.displayName)
            .accessibilityValue("\(slice.total.money(Self.currency))，佔 \((slice.total / total).formatted(.percent.precision(.fractionLength(0))))")
        }
        .frame(height: 220)
        .chartBackground { proxy in
            GeometryReader { geo in
                if let frame = proxy.plotFrame {
                    let rect = geo[frame]
                    VStack(spacing: 2) {
                        Text("本月合計")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(total.money(Self.currency))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                    .frame(width: rect.width * 0.55)
                    .position(x: rect.midX, y: rect.midY)
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    @ViewBuilder
    private func comparison(total: Double, previous: Double) -> some View {
        if previous > 0 {
            let change = (total - previous) / previous
            let isUp = change >= 0
            HStack {
                Text("比上個月")
                    .foregroundStyle(.secondary)
                Spacer()
                Label(
                    change.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())),
                    systemImage: isUp ? "arrow.up.right" : "arrow.down.right"
                )
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                // 花得比較多用警示色、比較少用綠色；同時有箭頭與正負號，不只靠顏色
                .foregroundStyle(isUp ? Theme.warning : Theme.positive)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("比上個月\(isUp ? "增加" : "減少")\(abs(change).formatted(.percent.precision(.fractionLength(0))))，上個月 \(previous.money(Self.currency))")
        }
    }
}

private struct CategoryShareRow: View {
    let slice: CategorySlice
    let share: Double

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            CategoryIcon(category: slice.category)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(slice.category.displayName)
                        .font(.body.weight(.medium))
                    Text("\(slice.count) 筆")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(slice.total.money(TransactionParser.defaultCurrency))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                }
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView(value: share)
                        .tint(slice.category.color)
                    Text(share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 36, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(slice.category.displayName)，\(slice.count) 筆，\(slice.total.money(TransactionParser.defaultCurrency))，佔 \(share.formatted(.percent.precision(.fractionLength(0))))")
    }
}

#Preview("淺色") {
    StatsView().modelContainer(PreviewData.container)
}

#Preview("深色") {
    StatsView().modelContainer(PreviewData.container).preferredColorScheme(.dark)
}

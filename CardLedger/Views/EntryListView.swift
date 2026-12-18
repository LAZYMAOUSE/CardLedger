import SwiftUI
import SwiftData

struct EntryListView: View {
    @State private var month: Date = .now.startOfMonth
    @State private var editing: LedgerEntry?
    @State private var showingAdd = false
    /// 切換月份時保留，方便看同一張卡每個月刷多少
    @State private var cardFilter: CardFilter = .all

    var body: some View {
        NavigationStack {
            MonthEntryList(month: month, cardFilter: $cardFilter) { editing = $0 }
                .navigationTitle("刷卡明細")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        MonthSwitcher(month: $month)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingAdd = true } label: {
                            Label("新增一筆", systemImage: "plus.circle.fill")
                                .labelStyle(.iconOnly)
                                .font(.title3)
                        }
                    }
                }
                .sheet(item: $editing) { entry in
                    EntryEditView(entry: entry)
                }
                .sheet(isPresented: $showingAdd) {
                    EntryEditView(entry: nil)
                }
        }
    }
}

struct MonthSwitcher: View {
    @Binding var month: Date

    private var isCurrentMonth: Bool { month >= Date.now.startOfMonth }

    var body: some View {
        HStack(spacing: 0) {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left")
                    .frame(width: Theme.minTapTarget, height: Theme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("上個月")

            Text(month, format: .dateTime.year().month(.abbreviated))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)

            Button { shift(1) } label: {
                Image(systemName: "chevron.right")
                    .frame(width: Theme.minTapTarget, height: Theme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .disabled(isCurrentMonth)
            .accessibilityLabel("下個月")
        }
        .sensoryFeedback(.selection, trigger: month)
    }

    private func shift(_ value: Int) {
        withAnimation(.snappy) {
            month = Calendar.current.date(byAdding: .month, value: value, to: month)?.startOfMonth ?? month
        }
    }
}

private struct MonthEntryList: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [LedgerEntry]
    @State private var showOnlyReview = false
    @Binding var cardFilter: CardFilter
    /// 卡名改了要重畫
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()
    let onSelect: (LedgerEntry) -> Void

    init(month: Date, cardFilter: Binding<CardFilter>, onSelect: @escaping (LedgerEntry) -> Void) {
        let start = month.startOfMonth
        let end = month.endOfMonth
        _entries = Query(
            filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end },
            sort: \LedgerEntry.date,
            order: .reverse
        )
        _cardFilter = cardFilter
        self.onSelect = onSelect
    }

    /// 套用卡片篩選後的紀錄
    private var cardEntries: [LedgerEntry] {
        cardFilter == .all ? entries : entries.filter { cardFilter.matches($0.cardName) }
    }

    private var visible: [LedgerEntry] {
        showOnlyReview ? cardEntries.filter(\.needsReview) : cardEntries
    }

    private var groupedByDay: [(day: Date, items: [LedgerEntry])] {
        Dictionary(grouping: visible) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        let aliases = CardNames.decode(cardAliasData)
        let options = CardFilter.options(for: entries, aliases: aliases)
        let filterTitle = cardFilter.title(aliases: aliases, options: options)
        let reviewCount = cardEntries.filter(\.needsReview).count

        List {
            Section {
                MonthSummaryCard(entries: cardEntries,
                                 title: cardFilter == .all ? "本月刷卡" : filterTitle)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if !options.isEmpty || cardFilter != .all {
                Section {
                    CardFilterMenu(filter: $cardFilter, options: options, title: filterTitle)
                }
            }

            if reviewCount > 0 || showOnlyReview {
                Section {
                    Button {
                        withAnimation(.snappy) { showOnlyReview.toggle() }
                    } label: {
                        HStack {
                            Label(showOnlyReview ? "顯示全部紀錄" : "\(reviewCount) 筆待補商家",
                                  systemImage: showOnlyReview ? "list.bullet" : "exclamationmark.triangle.fill")
                                .foregroundStyle(Theme.warning)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityHint(showOnlyReview ? "" : "只顯示需要補上商家的紀錄")
                }
            }

            ForEach(groupedByDay, id: \.day) { group in
                Section {
                    ForEach(group.items) { entry in
                        Button { onSelect(entry) } label: { EntryRow(entry: entry) }
                            .tint(.primary)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    delete(entry)
                                } label: {
                                    Label("刪除", systemImage: "trash")
                                }
                            }
                    }
                } header: {
                    HStack {
                        Text(group.day, format: .dateTime.month().day().weekday(.abbreviated))
                        Spacer()
                        Text(dayTotal(group.items))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("這個月還沒有紀錄", systemImage: "creditcard")
                } description: {
                    Text("到「設定 → 設定捷徑自動記帳」完成設定後，刷卡時就會自動記帳；也可以按右上角＋手動新增。")
                }
            } else if cardEntries.isEmpty {
                ContentUnavailableView {
                    Label("這張卡這個月沒有紀錄", systemImage: "creditcard")
                } description: {
                    Text("點上方的卡片選單可以換一張卡，或選「全部卡片」。")
                }
            }
        }
        .onChange(of: reviewCount) { _, newValue in
            if newValue == 0 { showOnlyReview = false }
        }
    }

    private func delete(_ entry: LedgerEntry) {
        withAnimation {
            context.delete(entry)
            try? context.save()
        }
    }

    private func dayTotal(_ items: [LedgerEntry]) -> String {
        items.totalsByCurrency().map { $0.total.money($0.currency) }.joined(separator: "  ")
    }
}

/// 明細頁的卡片篩選選單，每張卡附本月金額
private struct CardFilterMenu: View {
    @Binding var filter: CardFilter
    let options: [CardOption]
    let title: String

    var body: some View {
        Menu {
            Picker("卡片", selection: $filter.animation(.snappy)) {
                Text("全部卡片").tag(CardFilter.all)
                ForEach(options) { option in
                    Text("\(option.title)　\(option.total.money(TransactionParser.defaultCurrency))")
                        .tag(option.filter)
                }
                // 換月份後所選的卡可能沒有紀錄，仍要留在選單裡
                if filter != .all, !options.contains(where: { $0.filter == filter }) {
                    Text(title).tag(filter)
                }
            }
        } label: {
            HStack {
                Label("卡片", systemImage: "creditcard")
                    .foregroundStyle(Color.primary)
                Spacer()
                Text(title)
                    .foregroundStyle(filter == .all ? Color.secondary : Theme.brand)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("依卡片篩選，目前：\(title)")
        .sensoryFeedback(.selection, trigger: filter)
    }
}

private struct MonthSummaryCard: View {
    let entries: [LedgerEntry]
    var title = "本月刷卡"

    var body: some View {
        let totals = entries.totalsByCurrency()
        let mainTotal = totals.first { $0.currency == TransactionParser.defaultCurrency }?.total ?? 0
        let others = totals.filter { $0.currency != TransactionParser.defaultCurrency }

        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(title, systemImage: "creditcard.fill")
                .lineLimit(1)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))

            Text(mainTotal.money(TransactionParser.defaultCurrency))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: mainTotal))
                .minimumScaleFactor(0.6)
                .lineLimit(1)

            HStack(spacing: Theme.Spacing.md) {
                Text("\(entries.count) 筆")
                ForEach(others) { total in
                    Text("＋\(total.total.money(total.currency))")
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.lg)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .padding(.vertical, Theme.Spacing.xs)
        .animation(.snappy, value: mainTotal)
        .accessibilityElement(children: .combine)
    }
}

struct EntryRow: View {
    let entry: LedgerEntry
    /// 卡名改了要重畫
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            CategoryIcon(category: entry.category)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(entry.displayMerchant)
                        .font(.body.weight(.medium))
                        .foregroundStyle(entry.merchant.isEmpty ? Color.secondary : Color.primary)
                        .lineLimit(1)
                    if entry.needsReview {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.warning)
                            .accessibilityHidden(true)
                    }
                }
                // 分類名稱用文字呈現，不只靠圖示顏色
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Spacing.sm)

            Text((entry.isRefund ? "+" : "") + entry.amount.money(entry.currency))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(entry.isRefund ? Theme.positive : Color.primary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("點兩下編輯")
    }

    private var subtitle: String {
        var parts = [entry.category.displayName, entry.date.formatted(.dateTime.hour().minute())]
        if !entry.cardName.isEmpty { parts.append(CardNames.display(entry.cardName, aliases: CardNames.decode(cardAliasData))) }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [
            entry.displayMerchant,
            (entry.isRefund ? "退款 " : "") + entry.amount.money(entry.currency),
            entry.category.displayName,
            entry.date.formatted(date: .omitted, time: .shortened),
        ]
        if !entry.cardName.isEmpty { parts.append(CardNames.display(entry.cardName, aliases: CardNames.decode(cardAliasData))) }
        if entry.needsReview { parts.append("待補商家") }
        return parts.joined(separator: "，")
    }
}

#Preview("淺色") {
    EntryListView()
        .modelContainer(PreviewData.container)
}

#Preview("深色・大字") {
    EntryListView()
        .modelContainer(PreviewData.container)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility2)
}

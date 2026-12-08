import SwiftUI
import SwiftData

/// 新增或編輯一筆紀錄
struct EntryEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let entry: LedgerEntry?

    @State private var amount: Double?
    @State private var currency: String
    @State private var merchant: String
    @State private var category: SpendingCategory
    @State private var cardName: String
    @State private var date: Date
    @State private var note: String
    @State private var isRefund: Bool
    @State private var rawText: String
    @State private var source: EntrySource
    @State private var categoryTouched = false
    @State private var pasteMessage: String?
    @State private var confirmDelete = false
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()

    private static let currencies = ["TWD", "USD", "JPY", "EUR", "GBP", "HKD", "CNY", "KRW", "SGD", "AUD", "CAD", "THB"]

    init(entry: LedgerEntry?) {
        self.entry = entry
        _amount = State(initialValue: entry?.amount)
        _currency = State(initialValue: entry?.currency ?? TransactionParser.defaultCurrency)
        _merchant = State(initialValue: entry?.merchant ?? "")
        _category = State(initialValue: entry?.category ?? .other)
        _cardName = State(initialValue: entry?.cardName ?? "")
        _date = State(initialValue: entry?.date ?? .now)
        _note = State(initialValue: entry?.note ?? "")
        _isRefund = State(initialValue: entry?.isRefund ?? false)
        _rawText = State(initialValue: entry?.rawText ?? "")
        _source = State(initialValue: entry?.source ?? .manual)
        // 編輯既有紀錄時，改商家名稱不要自動覆蓋原本的分類
        _categoryTouched = State(initialValue: entry != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if entry == nil {
                    Section {
                        PasteButton(payloadType: String.self) { strings in
                            guard let text = strings.first else { return }
                            Task { @MainActor in fill(from: text) }
                        }
                        .labelStyle(.titleAndIcon)
                        if let pasteMessage {
                            Text(pasteMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("複製銀行 App 或通知裡的刷卡文字後按「貼上」，會自動填入下方欄位。")
                    }
                }

                Section("金額") {
                    HStack {
                        Picker("幣別", selection: $currency) {
                            ForEach(Self.currencies, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        TextField("0", value: $amount, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("金額")
                    }
                    Toggle("這是退款", isOn: $isRefund)
                }

                Section("內容") {
                    LabeledContent("商家") {
                        TextField("例如：統一超商", text: $merchant)
                            .multilineTextAlignment(.trailing)
                    }
                        .onChange(of: merchant) { _, newValue in
                            // 還沒手動選分類時，跟著商家自動分類
                            if !categoryTouched {
                                category = CategoryClassifier.classify(merchant: newValue)
                            }
                        }
                    Picker("分類", selection: Binding(
                        get: { category },
                        set: { category = $0; categoryTouched = true }
                    )) {
                        ForEach(SpendingCategory.allCases) { c in
                            Label(c.displayName, systemImage: c.symbol).tag(c)
                        }
                    }
                    LabeledContent("卡片") {
                        TextField("例如：國泰世華 •1234", text: $cardName)
                            .multilineTextAlignment(.trailing)
                    }
                    let shownCard = CardNames.display(cardName, aliases: CardNames.decode(cardAliasData))
                    if shownCard != cardName {
                        LabeledContent("顯示卡名", value: shownCard)
                            .foregroundStyle(.secondary)
                    }
                    DatePicker("時間", selection: $date)
                    TextField("備註", text: $note, axis: .vertical)
                }

                if !rawText.isEmpty {
                    Section("原始訊息") {
                        Text(rawText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                if entry != nil {
                    Section {
                        LabeledContent("來源", value: source.displayName)
                        if let number = entry?.invoiceNumber, !number.isEmpty {
                            LabeledContent("雲端發票", value: number)
                                .monospaced()
                        }
                        Button("刪除這筆", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .sensoryFeedback(.success, trigger: pasteMessage)
            .navigationTitle(entry == nil ? "新增一筆" : "編輯")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                        .disabled((amount ?? 0) <= 0)
                }
            }
            .confirmationDialog("確定刪除這筆紀錄？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    if let entry { context.delete(entry) }
                    try? context.save()
                    dismiss()
                }
            }
        }
    }

    private func fill(from text: String) {
        guard let parsed = TransactionParser.parse(text) else {
            pasteMessage = "看不出是刷卡訊息，請手動輸入"
            return
        }
        amount = parsed.amount
        currency = parsed.currency
        isRefund = parsed.isRefund
        if let m = parsed.merchant { merchant = m }
        if !parsed.cardName.isEmpty { cardName = parsed.cardName }
        if let d = parsed.date { date = d }
        rawText = parsed.rawText
        source = .notification
        pasteMessage = "已從剪貼簿填入，請確認後儲存"
    }

    private func save() {
        guard let amount, amount > 0 else { return }
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        if let entry {
            if entry.category != category, !trimmedMerchant.isEmpty {
                CategoryClassifier.learn(merchant: trimmedMerchant, category: category)
            }
            entry.amount = amount
            entry.currency = currency
            entry.merchant = trimmedMerchant
            entry.category = category
            entry.cardName = cardName
            entry.date = date
            entry.note = note
            entry.isRefund = isRefund
            entry.needsReview = trimmedMerchant.isEmpty
        } else {
            if categoryTouched, !trimmedMerchant.isEmpty {
                CategoryClassifier.learn(merchant: trimmedMerchant, category: category)
            }
            context.insert(LedgerEntry(
                amount: amount,
                currency: currency,
                merchant: trimmedMerchant,
                category: category,
                cardName: cardName,
                date: date,
                note: note,
                source: source,
                rawText: rawText,
                isRefund: isRefund,
                needsReview: trimmedMerchant.isEmpty
            ))
        }
        try? context.save()
        dismiss()
    }
}

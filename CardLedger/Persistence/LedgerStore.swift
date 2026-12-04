import Foundation
import SwiftData

/// App 與捷徑動作共用的資料存取層（同一個 ModelContainer，捷徑寫入後畫面會即時更新）
@MainActor
final class LedgerStore {
    static let shared = LedgerStore()

    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    /// Apple Pay 與銀行簡訊常常同一筆交易各來一次，這個時間範圍內同金額視為重複
    static let duplicateWindow: TimeInterval = 15 * 60

    enum AddResult {
        case inserted(LedgerEntry)
        case merged(LedgerEntry)

        var entry: LedgerEntry {
            switch self {
            case .inserted(let e), .merged(let e): e
            }
        }
    }

    init(inMemory: Bool = false) {
        do {
            let config = ModelConfiguration(isStoredInMemoryOnly: inMemory)
            container = try ModelContainer(for: LedgerEntry.self, configurations: config)
        } catch {
            fatalError("無法建立資料庫：\(error)")
        }
    }

    /// 新增一筆自動擷取的交易；若 15 分鐘內已有同金額同幣別的紀錄，會合併資訊而不是重複新增。
    @discardableResult
    func addCaptured(
        amount: Double,
        currency: String,
        merchant: String?,
        cardName: String?,
        date: Date,
        note: String? = nil,
        category: SpendingCategory? = nil,
        source: EntrySource,
        rawText: String = "",
        isRefund: Bool = false
    ) throws -> AddResult {
        let merchant = merchant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cardName = cardName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let existing = try findDuplicate(amount: amount, currency: currency, date: date, isRefund: isRefund) {
            if existing.merchant.isEmpty, !merchant.isEmpty {
                existing.merchant = merchant
                if existing.category == .other {
                    existing.category = category ?? CategoryClassifier.classify(merchant: merchant)
                }
            }
            if existing.cardName.isEmpty, !cardName.isEmpty {
                existing.cardName = cardName
            } else if !cardName.isEmpty, !existing.cardName.contains(cardName) {
                // 例如 Apple Pay 給「國泰 CUBE 卡」、簡訊給「國泰世華 •1234」→ 兩者都留
                existing.cardName += "／" + cardName
            }
            if !rawText.isEmpty {
                existing.rawText = existing.rawText.isEmpty ? rawText : existing.rawText + "\n---\n" + rawText
            }
            if let note, !note.isEmpty, existing.note.isEmpty { existing.note = note }
            existing.needsReview = existing.merchant.isEmpty
            try context.save()
            return .merged(existing)
        }

        let entry = LedgerEntry(
            amount: amount,
            currency: currency,
            merchant: merchant,
            category: category ?? CategoryClassifier.classify(merchant: merchant),
            cardName: cardName,
            date: date,
            note: note ?? "",
            source: source,
            rawText: rawText,
            isRefund: isRefund,
            needsReview: merchant.isEmpty
        )
        context.insert(entry)
        try context.save()
        return .inserted(entry)
    }

    func findDuplicate(amount: Double, currency: String, date: Date, isRefund: Bool) throws -> LedgerEntry? {
        let lower = date.addingTimeInterval(-Self.duplicateWindow)
        let upper = date.addingTimeInterval(Self.duplicateWindow)
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.date >= lower && $0.date <= upper }
        )
        return try context.fetch(descriptor).first {
            $0.currency == currency && $0.isRefund == isRefund && abs($0.amount - amount) < 0.005
        }
    }

    func entries(from start: Date, to end: Date) throws -> [LedgerEntry] {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    func deleteAll() throws {
        try context.delete(model: LedgerEntry.self)
        try context.save()
    }
}

// MARK: - 統計工具

struct CurrencyTotal: Identifiable {
    let currency: String
    let total: Double
    let count: Int
    var id: String { currency }
}

extension Array where Element == LedgerEntry {
    /// 依幣別加總（退款為負），台幣排最前面
    func totalsByCurrency() -> [CurrencyTotal] {
        Dictionary(grouping: self, by: \.currency)
            .map { CurrencyTotal(currency: $0.key, total: $0.value.reduce(0) { $0 + $1.signedAmount }, count: $0.value.count) }
            .sorted { lhs, rhs in
                if lhs.currency == TransactionParser.defaultCurrency { return true }
                if rhs.currency == TransactionParser.defaultCurrency { return false }
                return lhs.currency < rhs.currency
            }
    }
}

extension Double {
    func money(_ currency: String) -> String {
        formatted(.currency(code: currency).precision(.fractionLength(0...2)).locale(Locale(identifier: "zh_TW")))
    }
}

extension Date {
    var startOfMonth: Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: self)) ?? self
    }

    var endOfMonth: Date {
        Calendar.current.date(byAdding: .month, value: 1, to: startOfMonth) ?? self
    }
}

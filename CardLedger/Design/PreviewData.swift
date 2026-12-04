import Foundation
import SwiftData

/// Xcode Preview 用的假資料（只存在記憶體，不會寫入手機）
@MainActor
enum PreviewData {
    static let container: ModelContainer = {
        let store = LedgerStore(inMemory: true)
        let now = Date.now
        let samples: [(Double, String, SpendingCategory, String, TimeInterval, EntrySource, Bool)] = [
            (85, "統一超商", .food, "國泰世華 •1234", -1_800, .notification, false),
            (1_280, "UBER EATS", .food, "台新 •1111", -20_000, .notification, false),
            (520, "全聯福利中心", .groceries, "永豐 •4444", -90_000, .sms, false),
            (1_990, "MOMO購物網", .shopping, "台北富邦 •3333", -180_000, .notification, false),
            (390, "Netflix", .entertainment, "玉山 •2222", -260_000, .applePay, false),
            (300, "", .other, "中國信託 •5678", -300_000, .notification, false),
            (150, "星巴克", .food, "國泰世華 •1234", -350_000, .applePay, true),
            (1_490, "台灣高鐵", .transport, "國泰世華 •1234", -420_000, .notification, false),
        ]
        for (amount, merchant, category, card, offset, source, refund) in samples {
            store.context.insert(LedgerEntry(
                amount: amount,
                merchant: merchant,
                category: category,
                cardName: card,
                date: now.addingTimeInterval(offset),
                source: source,
                isRefund: refund,
                needsReview: merchant.isEmpty
            ))
        }
        store.context.insert(LedgerEntry(amount: 12.99, currency: "USD", merchant: "AMAZON", category: .shopping,
                                         cardName: "聯邦 •5555", date: now.addingTimeInterval(-500_000), source: .sms))
        try? store.context.save()
        return store.container
    }()
}

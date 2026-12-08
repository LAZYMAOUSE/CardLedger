import Foundation
import SwiftData

/// 一筆記帳紀錄（刷卡消費或退款）
@Model
final class LedgerEntry {
    var id: UUID
    /// 金額，一律存正數；是否為退款由 `isRefund` 決定
    var amount: Double
    /// ISO 4217 幣別代碼，例如 TWD、USD、JPY
    var currency: String
    var merchant: String
    var categoryRaw: String
    /// 卡片名稱，例如「國泰世華 •1234」或 Apple Pay 卡片名稱
    var cardName: String
    var date: Date
    var note: String
    var sourceRaw: String
    /// 原始簡訊／通知內容，方便事後核對
    var rawText: String
    var isRefund: Bool
    /// 自動解析時缺少商家等資訊，需要使用者確認
    var needsReview: Bool
    var createdAt: Date
    /// 配對到的雲端發票號碼（空字串＝尚未配對）
    var invoiceNumber: String = ""

    init(
        amount: Double,
        currency: String = "TWD",
        merchant: String,
        category: SpendingCategory,
        cardName: String = "",
        date: Date = .now,
        note: String = "",
        source: EntrySource = .manual,
        rawText: String = "",
        isRefund: Bool = false,
        needsReview: Bool = false
    ) {
        self.id = UUID()
        self.amount = abs(amount)
        self.currency = currency
        self.merchant = merchant
        self.categoryRaw = category.rawValue
        self.cardName = cardName
        self.date = date
        self.note = note
        self.sourceRaw = source.rawValue
        self.rawText = rawText
        self.isRefund = isRefund
        self.needsReview = needsReview
        self.createdAt = .now
    }

    var category: SpendingCategory {
        get { SpendingCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var source: EntrySource {
        get { EntrySource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    /// 支出為正、退款為負，用於加總
    var signedAmount: Double { isRefund ? -amount : amount }

    var displayMerchant: String { merchant.isEmpty ? "未知商家" : merchant }
}

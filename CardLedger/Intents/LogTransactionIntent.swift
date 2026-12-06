import AppIntents
import Foundation

/// 捷徑動作「記一筆刷卡」：直接傳入金額、商家、卡片（適合 Apple Pay「交易」自動化）
struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "記一筆刷卡"
    static let description = IntentDescription(
        "把一筆刷卡消費記到帳本。適合搭配「錢包交易」自動化，直接把商家、金額、卡片傳進來。",
        categoryName: "記帳"
    )
    /// 在背景執行，不會跳出 App
    static let openAppWhenRun = false

    @Parameter(title: "金額", description: "可接受 350、NT$350、$1,280.00、USD 12.99 等格式")
    var amount: String

    @Parameter(title: "商家")
    var merchant: String?

    @Parameter(title: "卡片")
    var card: String?

    @Parameter(title: "分類", description: "不填會依商家自動分類")
    var category: SpendingCategory?

    @Parameter(title: "備註")
    var note: String?

    @Parameter(title: "日期", description: "不填則為現在")
    var date: Date?

    @Parameter(title: "來源", default: .applePay)
    var source: EntrySource

    @Parameter(title: "是退款", default: false)
    var isRefund: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("記錄 \(\.$amount) 在 \(\.$merchant)") {
            \.$card
            \.$category
            \.$note
            \.$date
            \.$source
            \.$isRefund
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let input = "金額：\(amount)｜商家：\(merchant ?? "（空）")｜卡片：\(card ?? "（空）")"
        guard let parsedAmount = TransactionParser.parseAmount(amount, allowBareNumber: true) else {
            CaptureLog.add(action: "記一筆刷卡", input: input, result: "無法辨識金額", recorded: false)
            throw LedgerIntentError.invalidAmount(amount)
        }

        let result = try LedgerStore.shared.addCaptured(
            amount: parsedAmount.amount,
            currency: parsedAmount.currency,
            merchant: merchant,
            cardName: card,
            date: date ?? .now,
            note: note,
            category: category,
            source: source,
            rawText: "",
            isRefund: isRefund
        )
        let message = result.summary
        CaptureLog.add(action: "記一筆刷卡", input: input, result: message, recorded: true)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

enum LedgerIntentError: Error, CustomLocalizedStringResourceConvertible {
    case invalidAmount(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalidAmount(let text):
            "無法辨識金額「\(text)」"
        }
    }
}

extension LedgerStore.AddResult {
    var summary: String {
        let e = entry
        let sign = e.isRefund ? "退款 " : ""
        switch self {
        case .inserted:
            return "已記帳：\(e.displayMerchant) \(sign)\(e.amount.money(e.currency))（\(e.category.displayName)）"
        case .merged:
            return "已合併重複交易：\(e.displayMerchant) \(sign)\(e.amount.money(e.currency))"
        }
    }
}

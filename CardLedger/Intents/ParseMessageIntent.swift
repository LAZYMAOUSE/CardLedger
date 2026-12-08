import AppIntents
import Foundation

/// 捷徑動作「解析刷卡訊息」：傳入整則銀行簡訊／通知文字，自動擷取金額、商家、卡號、時間後記帳
struct ParseMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "解析刷卡訊息並記帳"
    static let description = IntentDescription(
        "傳入銀行刷卡簡訊或通知的文字，自動辨識金額、商家、卡號末四碼與時間並記帳。不是刷卡訊息（驗證碼、繳款通知等）會自動略過。",
        categoryName: "記帳"
    )
    static let openAppWhenRun = false

    @Parameter(title: "訊息內容", inputConnectionBehavior: .connectToPreviousIntentResult)
    var text: String

    @Parameter(title: "來源", default: .sms)
    var source: EntrySource

    static var parameterSummary: some ParameterSummary {
        Summary("解析 \(\.$text) 並記帳") {
            \.$source
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let parsed = TransactionParser.parse(text) else {
            let message = "不是刷卡消費訊息，已略過"
            CaptureLog.add(action: "解析刷卡訊息", input: text, result: message, recorded: false)
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }
        if TransactionParser.isCardVerificationCharge(parsed) {
            let message = "綁卡驗證交易（\(parsed.amount.money(parsed.currency))），已略過"
            CaptureLog.add(action: "解析刷卡訊息", input: text, result: message, recorded: false)
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }

        let result = try LedgerStore.shared.addCaptured(
            amount: parsed.amount,
            currency: parsed.currency,
            merchant: parsed.merchant,
            cardName: parsed.cardName,
            date: parsed.date ?? .now,
            source: source,
            rawText: parsed.rawText,
            isRefund: parsed.isRefund
        )
        var message = result.summary
        if result.entry.needsReview {
            message += "。沒辨識到商家，請到 App 補上"
        }
        CaptureLog.add(action: "解析刷卡訊息", input: text, result: message, recorded: true)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// 捷徑動作「記下刷卡通知」：搭配「收到 App 的通知時」自動化，傳入通知的 App、標題、內文
struct LogNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "記下刷卡通知"
    static let description = IntentDescription(
        "搭配「當我收到來自 App 的通知時」自動化：傳入通知的 App、標題與內文，自動辨識刷卡金額、商家、卡片並記帳。非刷卡通知會自動略過。",
        categoryName: "記帳"
    )
    static let openAppWhenRun = false

    @Parameter(title: "App")
    var appName: String?

    @Parameter(title: "標題")
    var notificationTitle: String?

    @Parameter(title: "內文")
    var body: String

    static var parameterSummary: some ParameterSummary {
        Summary("記下 \(\.$appName) 的通知 \(\.$notificationTitle)，內容 \(\.$body)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let input = "App：\(appName ?? "（空）")｜標題：\(notificationTitle ?? "（空）")｜內文：\(body)"
        guard let parsed = TransactionParser.parseNotification(appName: appName, title: notificationTitle, body: body) else {
            let message = "不是刷卡消費通知，已略過"
            CaptureLog.add(action: "記下刷卡通知", input: input, result: message, recorded: false)
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }
        if TransactionParser.isCardVerificationCharge(parsed) {
            let message = "綁卡驗證交易（\(parsed.amount.money(parsed.currency))），已略過"
            CaptureLog.add(action: "記下刷卡通知", input: input, result: message, recorded: false)
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }

        let app = appName ?? ""
        let source: EntrySource =
            TransactionParser.isWalletApp(app) ? .applePay :
            TransactionParser.isMessagesApp(app) ? .sms : .notification

        let result = try LedgerStore.shared.addCaptured(
            amount: parsed.amount,
            currency: parsed.currency,
            merchant: parsed.merchant,
            cardName: parsed.cardName,
            date: parsed.date ?? .now,
            source: source,
            rawText: parsed.rawText,
            isRefund: parsed.isRefund
        )
        var message = result.summary
        if result.entry.needsReview {
            message += "。沒辨識到商家，請到 App 補上"
        }
        CaptureLog.add(action: "記下刷卡通知", input: input, result: message, recorded: true)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// 捷徑動作「本月刷卡總額」
struct MonthlySummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "本月刷卡總額"
    static let description = IntentDescription("查詢本月目前已刷多少錢。", categoryName: "記帳")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let now = Date.now
        let entries = try LedgerStore.shared.entries(from: now.startOfMonth, to: now.endOfMonth)
        let totals = entries.totalsByCurrency()

        let message: String
        if totals.isEmpty {
            message = "本月還沒有任何刷卡紀錄"
        } else {
            let parts = totals.map { $0.total.money($0.currency) }.joined(separator: "、")
            message = "本月共 \(entries.count) 筆，合計 \(parts)"
        }
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// 捷徑動作「同步雲端發票」：抓載具發票並對上刷卡紀錄
struct SyncInvoicesIntent: AppIntent {
    static let title: LocalizedStringResource = "同步雲端發票"
    static let description = IntentDescription(
        "從財政部電子發票平台抓本月與上個月的載具發票，對上刷卡紀錄後把商家換成發票店名、品項寫進備註。需先在 App 設定雲端發票。",
        categoryName: "記帳"
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let message: String
        do {
            message = try await InvoiceSync.shared.sync().message
        } catch {
            message = "同步失敗：\(error.localizedDescription)"
        }
        CaptureLog.add(action: "同步雲端發票", input: "", result: message, recorded: false)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

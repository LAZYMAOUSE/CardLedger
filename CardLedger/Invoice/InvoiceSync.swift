import Foundation
import SwiftData
import Observation

/// 抓載具發票 → 配對刷卡紀錄 → 寫回店名、品項、分類
@MainActor
@Observable
final class InvoiceSync {
    static let shared = InvoiceSync()

    struct Summary {
        var invoices = 0
        var matched = 0
        var unmatched: [CarrierInvoice] = []

        var message: String {
            if invoices == 0 { return "載具內沒有發票" }
            return "共 \(invoices) 張發票，新配對 \(matched) 筆" + (unmatched.isEmpty ? "" : "，\(unmatched.count) 張未對到刷卡紀錄")
        }
    }

    private(set) var isRunning = false
    private(set) var lastSummary: Summary?
    private(set) var lastError: String?

    static let lastSyncKey = "einvoice.lastSync"
    static let lastMessageKey = "einvoice.lastMessage"

    var lastSyncDate: Date? { UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date }
    var lastMessage: String? { UserDefaults.standard.string(forKey: Self.lastMessageKey) }

    /// App 回到前景時呼叫：設定完整且距上次同步超過 6 小時才跑
    func syncIfNeeded() async {
        guard EInvoiceCredentials.load().isComplete else { return }
        if let last = lastSyncDate, Date.now.timeIntervalSince(last) < 6 * 3600 { return }
        _ = try? await sync()
    }

    /// 同步本月與上個月
    @discardableResult
    func sync(months: Int = 2, store: LedgerStore = .shared) async throws -> Summary {
        guard !isRunning else { throw SyncError.busy }
        let credentials = EInvoiceCredentials.load()
        guard credentials.isComplete else { throw SyncError.notConfigured }
        isRunning = true
        lastError = nil
        defer { isRunning = false }

        do {
            let client = EInvoiceClient(credentials: credentials)
            var invoices: [CarrierInvoice] = []
            for offset in 0..<months {
                let month = Calendar.current.date(byAdding: .month, value: -offset, to: .now) ?? .now
                invoices += try await client.invoices(in: month)
            }

            let earliest = (invoices.map(\.date).min() ?? .now).addingTimeInterval(-InvoiceMatcher.laterTolerance)
            let entries = try store.entries(from: earliest, to: Date.now.addingTimeInterval(InvoiceMatcher.earlierTolerance))
            // 已經配過的發票號碼要從整個帳本找，避免舊紀錄被重配
            let linkedDescriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.invoiceNumber != "" })
            let linked = Set(try store.context.fetch(linkedDescriptor).map(\.invoiceNumber))

            let candidates = entries.map {
                InvoiceMatcher.Candidate(id: $0.id, amount: $0.amount, currency: $0.currency, date: $0.date,
                                         isRefund: $0.isRefund, invoiceNumber: $0.invoiceNumber)
            }
            let fresh = invoices.filter { !linked.contains($0.number) }
            let matches = InvoiceMatcher.match(invoices: fresh, entries: candidates)
            let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

            for m in matches {
                guard let entry = byID[m.entryID] else { continue }
                // 品項查不到不影響配對
                let items = (try? await client.items(of: m.invoice)) ?? []
                let u = InvoiceMatcher.update(merchant: entry.merchant, note: entry.note, category: entry.category,
                                              invoice: m.invoice, items: items)
                entry.merchant = u.merchant
                entry.note = u.note
                entry.category = u.category
                entry.invoiceNumber = m.invoice.number
                entry.needsReview = u.merchant.isEmpty
            }
            try store.context.save()

            let matchedNumbers = Set(matches.map(\.invoice.number))
            let summary = Summary(
                invoices: invoices.count,
                matched: matches.count,
                unmatched: fresh.filter { !$0.isVoided && !matchedNumbers.contains($0.number) }.sorted { $0.date > $1.date }
            )
            lastSummary = summary
            UserDefaults.standard.set(Date.now, forKey: Self.lastSyncKey)
            UserDefaults.standard.set(summary.message, forKey: Self.lastMessageKey)
            return summary
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    enum SyncError: LocalizedError {
        case notConfigured, busy
        var errorDescription: String? {
            switch self {
            case .notConfigured: "還沒設定雲端發票（AppID、手機條碼、驗證碼）"
            case .busy: "正在同步中"
            }
        }
    }
}

import Foundation

/// 把雲端發票配對到刷卡紀錄：金額相同、時間接近，時間差最小的優先，一張發票只配一筆
enum InvoiceMatcher {
    /// 發票可能比刷卡早一點（通知延遲）或晚幾天（網購出貨後才開立）
    static let earlierTolerance: TimeInterval = 24 * 3600
    static let laterTolerance: TimeInterval = 4 * 24 * 3600

    struct Candidate {
        let id: UUID
        let amount: Double
        let currency: String
        let date: Date
        let isRefund: Bool
        let invoiceNumber: String
    }

    struct Match: Equatable {
        let entryID: UUID
        let invoice: CarrierInvoice
    }

    static func match(invoices: [CarrierInvoice], entries: [Candidate]) -> [Match] {
        let linked = Set(entries.map(\.invoiceNumber).filter { !$0.isEmpty })
        let open = entries.filter { $0.invoiceNumber.isEmpty && !$0.isRefund && $0.currency == "TWD" }
        let pending = invoices.filter { !$0.isVoided && !linked.contains($0.number) && $0.currency == "TWD" }

        var pairs: [(entry: Candidate, invoice: CarrierInvoice, gap: TimeInterval)] = []
        for inv in pending {
            for e in open where abs(e.amount - inv.amount) < 0.5 {
                let gap = inv.date.timeIntervalSince(e.date)
                guard gap >= -earlierTolerance, gap <= laterTolerance else { continue }
                pairs.append((e, inv, abs(gap)))
            }
        }
        pairs.sort { $0.gap < $1.gap }

        var usedEntries = Set<UUID>()
        var usedInvoices = Set<String>()
        var result: [Match] = []
        for p in pairs where !usedEntries.contains(p.entry.id) && !usedInvoices.contains(p.invoice.number) {
            usedEntries.insert(p.entry.id)
            usedInvoices.insert(p.invoice.number)
            result.append(Match(entryID: p.entry.id, invoice: p.invoice))
        }
        return result
    }

    /// 配對成功後要寫回的內容
    struct Update: Equatable {
        var merchant: String
        var note: String
        var category: SpendingCategory
    }

    static func update(
        merchant: String,
        note: String,
        category: SpendingCategory,
        invoice: CarrierInvoice,
        items: [InvoiceItem],
        defaults: UserDefaults = .standard
    ) -> Update {
        let seller = InvoiceResponse.shortSellerName(invoice.sellerName)
        let newMerchant = seller.isEmpty ? merchant : seller

        var newNote = note
        if !items.isEmpty {
            let line = "發票品項：" + items.map(\.label).joined(separator: "、")
            if !newNote.contains(line) {
                newNote = newNote.isEmpty ? line : newNote + "\n" + line
            }
        }

        // 分類沒被手動改過（＝跟原商家自動判斷的一樣，或是「其他」）才重新分類
        var newCategory = category
        let auto = category == .other || category == CategoryClassifier.classify(merchant: merchant, defaults: defaults)
        if auto {
            let byName = CategoryClassifier.classify(merchant: newMerchant, defaults: defaults)
            let byItems = CategoryClassifier.classify(merchant: items.map(\.name).joined(separator: " "), defaults: defaults)
            if byName != .other {
                newCategory = byName
            } else if byItems != .other {
                newCategory = byItems
            }
        }
        return Update(merchant: newMerchant, note: newNote, category: newCategory)
    }
}

import Foundation

/// 明細頁的卡片篩選：依卡號末四碼分組
enum CardFilter: Hashable {
    case all
    /// 某張卡（卡號末四碼）
    case card(String)
    /// 沒有卡號的紀錄，例如只有 Apple Pay 卡名或手動新增
    case noNumber

    /// 這筆的卡片文字是否符合；合併過的「A／B」任一段符合就算
    func matches(_ cardName: String) -> Bool {
        switch self {
        case .all: return true
        case .card(let l4): return CardNames.last4s(in: cardName).contains(l4)
        case .noNumber: return CardNames.last4s(in: cardName).isEmpty
        }
    }

    /// 篩選鈕上顯示的名稱
    func title(aliases: [CardAlias], options: [CardOption]) -> String {
        if let option = options.first(where: { $0.filter == self }) { return option.title }
        switch self {
        case .all: return "全部卡片"
        case .noNumber: return "未標示卡號"
        case .card(let l4):
            if let alias = aliases.first(where: { $0.last4 == l4 }) { return "\(alias.name) •\(l4)" }
            return "•\(l4)"
        }
    }
}

/// 篩選選單裡的一張卡，附這段期間的消費金額
struct CardOption: Identifiable, Hashable {
    let filter: CardFilter
    let title: String
    /// 預設幣別（台幣）的合計，退款為負
    let total: Double
    let count: Int
    var id: CardFilter { filter }
}

/// 可以拿來依卡片加總的紀錄（LedgerEntry 與測試用資料都適用）
protocol CardSpending {
    var cardName: String { get }
    var currency: String { get }
    var signedAmount: Double { get }
}

extension LedgerEntry: CardSpending {}

extension CardFilter {
    /// 依這段期間的紀錄列出每張卡與金額，金額大的在前；沒有卡號的放最後
    static func options<T: CardSpending>(
        for items: [T],
        aliases: [CardAlias],
        currency: String = TransactionParser.defaultCurrency
    ) -> [CardOption] {
        var labels: [String: String] = [:]
        var totals: [String: Double] = [:]
        var counts: [String: Int] = [:]
        var noNumberTotal = 0.0
        var noNumberCount = 0

        for item in items {
            let amount = item.currency == currency ? item.signedAmount : 0
            let parts = item.cardName.components(separatedBy: "／")
            var seen = Set<String>()
            for part in parts {
                guard let l4 = CardNames.last4(in: part), seen.insert(l4).inserted else { continue }
                if labels[l4] == nil { labels[l4] = part.trimmingCharacters(in: .whitespaces) }
                totals[l4, default: 0] += amount
                counts[l4, default: 0] += 1
            }
            if seen.isEmpty {
                noNumberTotal += amount
                noNumberCount += 1
            }
        }

        var options = totals.keys.map { l4 -> CardOption in
            let title: String
            if let alias = aliases.first(where: { $0.last4 == l4 }) {
                title = "\(alias.name) •\(l4)"
            } else {
                title = labels[l4].flatMap { $0.isEmpty ? nil : $0 } ?? "•\(l4)"
            }
            return CardOption(filter: .card(l4), title: title, total: totals[l4] ?? 0, count: counts[l4] ?? 0)
        }
        .sorted { lhs, rhs in
            if lhs.total != rhs.total { return lhs.total > rhs.total }
            return lhs.title < rhs.title
        }

        if noNumberCount > 0 {
            options.append(CardOption(filter: .noNumber, title: "未標示卡號", total: noNumberTotal, count: noNumberCount))
        }
        return options
    }
}

extension CardNames {
    /// 卡片文字裡所有的末四碼（合併過的「A／B」會各自取出，不重複）
    static func last4s(in cardName: String) -> [String] {
        var result: [String] = []
        for part in cardName.components(separatedBy: "／") {
            if let l4 = last4(in: part), !result.contains(l4) { result.append(l4) }
        }
        return result
    }
}

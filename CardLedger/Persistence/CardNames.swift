import Foundation

/// 卡號末四碼 → 自訂卡名（例如 8407 →「永豐大戶卡」）
struct CardAlias: Codable, Identifiable, Hashable {
    var id = UUID()
    var last4: String
    var name: String
}

enum CardNames {
    /// 給 @AppStorage 觀察用，卡名改了畫面會自動更新
    static let storageKey = "cardAliases"

    static func all(defaults: UserDefaults = .standard) -> [CardAlias] {
        decode(defaults.data(forKey: storageKey) ?? Data())
    }

    /// 從 @AppStorage 的資料解出卡名清單。畫面要直接讀 @AppStorage 的值，改名後才會即時重畫
    static func decode(_ data: Data) -> [CardAlias] {
        guard !data.isEmpty,
              let list = try? JSONDecoder().decode([CardAlias].self, from: data) else { return [] }
        return list.sorted { $0.last4 < $1.last4 }
    }

    static func save(_ list: [CardAlias], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// 新增或修改；同一個末四碼只會有一個卡名
    static func set(last4: String, name: String, defaults: UserDefaults = .standard) {
        var list = all(defaults: defaults).filter { $0.last4 != last4 }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            list.append(CardAlias(last4: last4, name: trimmed))
        }
        save(list, defaults: defaults)
    }

    static func remove(last4: String, defaults: UserDefaults = .standard) {
        save(all(defaults: defaults).filter { $0.last4 != last4 }, defaults: defaults)
    }

    /// 從「永豐 •8407」這類卡片文字取出末四碼
    static func last4(in cardName: String) -> String? {
        guard let m = cardName.firstMatch(of: "(?<![0-9])([0-9]{4})(?![0-9])") else { return nil }
        return m[1]
    }

    /// 把卡片文字換成自訂卡名；合併過的「A／B」會分別替換、重複的只留一個
    static func display(_ cardName: String, defaults: UserDefaults = .standard) -> String {
        display(cardName, aliases: all(defaults: defaults))
    }

    static func display(_ cardName: String, aliases: [CardAlias]) -> String {
        guard !aliases.isEmpty, !cardName.isEmpty else { return cardName }
        var seen = Set<String>()
        let parts = cardName.components(separatedBy: "／").map { part -> String in
            if let l4 = last4(in: part), let alias = aliases.first(where: { $0.last4 == l4 }) {
                return alias.name
            }
            return part
        }
        return parts.filter { seen.insert($0).inserted }.joined(separator: "／")
    }
}

extension LedgerEntry {
    /// 顯示用卡名（套用自訂卡名）
    var displayCardName: String { CardNames.display(cardName) }
}

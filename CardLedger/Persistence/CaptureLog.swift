import Foundation

/// 記錄每次捷徑動作被呼叫的情況（最近 50 筆），用來確認自動化有沒有觸發
struct CaptureLogItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var date: Date
    var action: String
    var input: String
    var result: String
    var recorded: Bool
}

enum CaptureLog {
    private static let key = "captureLog"
    private static let limit = 50

    static func add(action: String, input: String, result: String, recorded: Bool, defaults: UserDefaults = .standard) {
        var list = items(defaults: defaults)
        let trimmed = input.count > 300 ? String(input.prefix(300)) + "…" : input
        list.insert(CaptureLogItem(date: .now, action: action, input: trimmed, result: result, recorded: recorded), at: 0)
        if list.count > limit { list.removeLast(list.count - limit) }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }

    static func items(defaults: UserDefaults = .standard) -> [CaptureLogItem] {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([CaptureLogItem].self, from: data) else { return [] }
        return list
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

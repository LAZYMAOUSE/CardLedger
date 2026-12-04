import Foundation

/// 依商家名稱自動分類。先查使用者手動改過的對應（會記住），再用內建關鍵字。
enum CategoryClassifier {

    private static let learnedKey = "learnedMerchantCategories"

    private static let keywordRules: [(SpendingCategory, [String])] = [
        (.groceries, ["全聯", "家樂福", "CARREFOUR", "好市多", "COSTCO", "美廉社", "大潤發", "愛買", "頂好", "WELCOME",
                      "屈臣氏", "康是美", "寶雅", "POYA", "小北百貨", "IKEA", "特力屋", "無印良品", "MUJI"]),
        (.food, ["統一超商", "7-ELEVEN", "7-11", "全家", "FAMILYMART", "萊爾富", "HI-LIFE", "OK超商",
                 "星巴克", "STARBUCKS", "路易莎", "LOUISA", "麥當勞", "MCDONALD", "肯德基", "KFC", "摩斯", "MOS",
                 "UBER EATS", "UBEREATS", "FOODPANDA", "漢堡王", "必勝客", "達美樂", "鼎泰豐", "八方雲集",
                 "餐廳", "咖啡", "COFFEE", "CAFE", "小吃", "火鍋", "拉麵", "早餐", "飲料", "清心", "50嵐", "可不可", "茶湯會"]),
        (.transport, ["高鐵", "台鐵", "臺鐵", "捷運", "悠遊卡", "EASYCARD", "一卡通", "IPASS", "UBER", "LINE TAXI", "計程車",
                      "台灣大車隊", "中油", "CPC", "台塑石油", "全國加油", "加油站", "停車", "PARKING", "遠通電收",
                      "IRENT", "GOSHARE", "WEMO", "YOUBIKE"]),
        (.entertainment, ["NETFLIX", "SPOTIFY", "DISNEY", "YOUTUBE", "APPLE.COM", "APPLE SERVICES", "ITUNES", "GOOGLE PLAY",
                          "STEAM", "PLAYSTATION", "NINTENDO", "KKBOX", "威秀", "VIESHOW", "國賓影城", "秀泰", "KTV", "錢櫃", "好樂迪",
                          "CHATGPT", "OPENAI", "CLAUDE", "ANTHROPIC"]),
        (.bills, ["台電", "台灣電力", "自來水", "瓦斯", "欣欣天然氣", "中華電信", "台灣大哥大", "遠傳", "亞太電信", "台灣之星",
                  "管理費", "保險", "國壽", "富邦人壽", "南山", "稅", "健保", "停車費"]),
        (.health, ["醫院", "診所", "藥局", "藥妝", "牙醫", "眼科", "健身", "WORLD GYM", "健身工廠"]),
        (.travel, ["航空", "AIRLINE", "AIRWAYS", "長榮", "EVA AIR", "華航", "CHINA AIRLINES", "星宇", "STARLUX", "虎航", "TIGERAIR",
                   "BOOKING", "AGODA", "AIRBNB", "HOTELS.COM", "EXPEDIA", "TRIP.COM", "KLOOK", "KKDAY", "飯店", "酒店", "HOTEL", "旅行社", "雄獅", "易遊網"]),
        (.education, ["書局", "誠品", "金石堂", "博客來", "UDEMY", "COURSERA", "HAHOW", "補習", "學費"]),
        (.shopping, ["MOMO", "蝦皮", "SHOPEE", "PCHOME", "AMAZON", "淘寶", "TAOBAO", "UNIQLO", "ZARA", "H&M",
                     "新光三越", "SOGO", "遠東百貨", "微風", "百貨", "APPLE STORE", "燦坤", "全國電子", "順發", "NIKE", "ADIDAS", "樂天市場"]),
    ]

    static func classify(merchant: String, defaults: UserDefaults = .standard) -> SpendingCategory {
        let key = normalizedKey(merchant)
        guard !key.isEmpty else { return .other }

        if let learned = learnedRules(defaults: defaults)[key], let category = SpendingCategory(rawValue: learned) {
            return category
        }
        let upper = merchant.uppercased()
        for (category, keywords) in keywordRules where keywords.contains(where: { upper.contains($0.uppercased()) }) {
            return category
        }
        return .other
    }

    /// 使用者手動改分類時呼叫，下次同一商家就會自動套用
    static func learn(merchant: String, category: SpendingCategory, defaults: UserDefaults = .standard) {
        let key = normalizedKey(merchant)
        guard !key.isEmpty else { return }
        var rules = learnedRules(defaults: defaults)
        rules[key] = category.rawValue
        defaults.set(rules, forKey: learnedKey)
    }

    static func learnedRules(defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: learnedKey) as? [String: String] ?? [:]
    }

    static func resetLearned(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: learnedKey)
    }

    private static func normalizedKey(_ merchant: String) -> String {
        merchant.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

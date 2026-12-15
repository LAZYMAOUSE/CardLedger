import Foundation

/// 從刷卡簡訊／通知文字解析出來的結果
struct ParsedTransaction: Equatable {
    var amount: Double
    var currency: String
    var merchant: String?
    var cardLast4: String?
    var bank: String?
    var date: Date?
    var isRefund: Bool
    var rawText: String

    /// 例如「國泰世華 •1234」
    var cardName: String {
        switch (bank, cardLast4) {
        case let (bank?, last4?): "\(bank) •\(last4)"
        case let (bank?, nil): bank
        case let (nil, last4?): "•\(last4)"
        case (nil, nil): ""
        }
    }
}

/// 台灣常見信用卡刷卡簡訊的解析器。
///
/// 不針對單一銀行寫死格式，而是用「金額／卡號末四碼／日期／商家」幾組通用規則逐一比對，
/// 因此大多數銀行的簡訊都能辨識；辨識不到商家時會回傳 `merchant == nil`，交由使用者補上。
enum TransactionParser {

    static let defaultCurrency = "TWD"

    // MARK: - 公開 API

    /// 解析整則簡訊／通知。不是刷卡消費的訊息（OTP 驗證碼、繳款通知、交易失敗…）會回傳 nil。
    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> ParsedTransaction? {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return nil }
        if shouldIgnore(normalized) { return nil }
        guard let parsedAmount = parseAmount(normalized) else { return nil }

        return ParsedTransaction(
            amount: parsedAmount.amount,
            currency: parsedAmount.currency,
            merchant: parseMerchant(normalized),
            cardLast4: parseCardLast4(normalized),
            bank: parseBank(normalized),
            date: parseDate(normalized, now: now, calendar: calendar),
            isRefund: matches(normalized, refundPattern),
            rawText: text
        )
    }

    /// 解析「收到 App 的通知時」自動化傳入的通知（App 名稱、標題、內文）。
    /// - 銀行以 App 名稱為準（例如「大戶 DAWHO」→ 永豐、「Richart Life」→ 台新）
    /// - Apple 錢包的通知標題就是商家名稱
    static func parseNotification(appName: String?, title: String?, body: String?,
                                  now: Date = .now, calendar: Calendar = .current) -> ParsedTransaction? {
        let title = normalize(title ?? "")
        let body = normalize(body ?? "")
        let combined = [title, body].filter { !$0.isEmpty }.joined(separator: "\n")
        let app = normalize(appName ?? "")

        // 銀行 App 的推播很多是登入提醒、公告；除了錢包以外，至少要有交易相關字眼
        if !isWalletApp(app),
           !matches(combined, "消費|刷卡|簽帳|授權|扣款|支付|付款|交易|Apple\\s*Pay|" + refundPattern) {
            return nil
        }
        guard var parsed = parse(combined, now: now, calendar: calendar) else { return nil }

        if let bank = parseBank(app) { parsed.bank = bank }
        if isWalletApp(app), !title.isEmpty, parseAmount(title) == nil, let merchant = cleanMerchant(title) {
            parsed.merchant = merchant
        }
        return parsed
    }

    /// 綁卡驗證交易（例如綁定信用卡時扣的台幣 1 元），之後會自動取消，不記帳
    static func isCardVerificationCharge(_ t: ParsedTransaction) -> Bool {
        !t.isRefund && t.currency == "TWD" && t.amount <= 1
    }

    static func isWalletApp(_ name: String) -> Bool {
        ["Wallet", "錢包"].contains { name.caseInsensitiveCompare($0) == .orderedSame }
    }

    static func isMessagesApp(_ name: String) -> Bool {
        ["Messages", "訊息"].contains { name.caseInsensitiveCompare($0) == .orderedSame }
    }

    /// 解析金額字串，例如「NT$1,280」「$350.00」「USD 12.99」「85元」。
    /// - Parameter allowBareNumber: 允許純數字（給捷徑直接傳入金額時使用）
    static func parseAmount(_ text: String, allowBareNumber: Bool = false) -> (amount: Double, currency: String)? {
        let s = normalize(text)

        // 1. 明確標示新台幣
        if let m = s.firstMatch(of: "(?:NT\\$|NTD|TWD|新臺幣|新台幣|臺幣|台幣)\\s*[:：]?\\s*" + number),
           let value = toNumber(m[1]) {
            return (value, "TWD")
        }
        // 2. 外幣（前置幣別，例如 USD 12.99、JP¥1,500）
        if let m = s.firstMatch(of: "(" + foreignTokenPattern + ")\\s*[:：]?\\s*" + number),
           let token = m[1], let value = toNumber(m[2]), let code = currencyCode(for: token) {
            return (value, code)
        }
        // 3. 外幣（後置中文幣別，例如 12.99美元、1,500日圓）
        if let m = s.firstMatch(of: number + "\\s*(" + foreignChinesePattern + ")"),
           let value = toNumber(m[1]), let token = m[2], let code = currencyCode(for: token) {
            return (value, code)
        }
        // 4. 只有 $ 符號 → 視為台幣
        if let m = s.firstMatch(of: "\\$\\s*" + number), let value = toNumber(m[1]) {
            return (value, defaultCurrency)
        }
        // 5. 「金額：350」
        if let m = s.firstMatch(of: "(?:消費金額|交易金額|金額|消費額)\\s*[:：]?\\s*" + number),
           let value = toNumber(m[1]) {
            return (value, defaultCurrency)
        }
        // 6. 「85元」
        if let m = s.firstMatch(of: number + "\\s*元"), let value = toNumber(m[1]) {
            return (value, defaultCurrency)
        }
        // 7. 純數字
        if allowBareNumber, let m = s.firstMatch(of: number), let value = toNumber(m[1]) {
            return (value, defaultCurrency)
        }
        return nil
    }

    // MARK: - 規則

    private static let number = "([0-9][0-9,]*(?:\\.[0-9]+)?)"

    private static let ignorePatterns = [
        "驗證碼|認證碼|動態密碼|一次性密碼|OTP",
        "交易失敗|未成功|授權失敗|拒絕交易|交易遭拒|額度不足",
        // 交易確認（3D 驗證）提醒：還沒完成交易，之後會另外收到刷卡通知
        "是否為本人|限\\s*[0-9]+\\s*分鐘(?:內)?有效",
        // 月結、累積達標這類摘要通知（不是單筆刷卡）
        "上個?月.{0,20}(?:消費|累[積計]|達標)|已達標|累[積計](?:已|消費|金額)",
    ]

    private static let refundPattern = "退款|退貨|退刷|刷退|取消交易|交易取消|沖正|退費|已退回"

    /// (別名, ISO 代碼)，較長的別名放前面
    private static let currencyAliases: [(String, String)] = [
        ("US$", "USD"), ("USD", "USD"), ("美元", "USD"), ("美金", "USD"),
        ("JP¥", "JPY"), ("JPY", "JPY"), ("日圓", "JPY"), ("日幣", "JPY"), ("日元", "JPY"), ("¥", "JPY"),
        ("EUR", "EUR"), ("€", "EUR"), ("歐元", "EUR"),
        ("GBP", "GBP"), ("£", "GBP"), ("英鎊", "GBP"),
        ("HK$", "HKD"), ("HKD", "HKD"), ("港幣", "HKD"),
        ("CNY", "CNY"), ("RMB", "CNY"), ("人民幣", "CNY"),
        ("KRW", "KRW"), ("韓元", "KRW"), ("韓幣", "KRW"),
        ("SGD", "SGD"), ("新加坡幣", "SGD"),
        ("AUD", "AUD"), ("澳幣", "AUD"),
        ("CAD", "CAD"), ("加幣", "CAD"),
        ("THB", "THB"), ("泰銖", "THB"),
    ]

    private static let foreignTokenPattern = currencyAliases
        .map { NSRegularExpression.escapedPattern(for: $0.0) }
        .joined(separator: "|")

    private static let foreignChinesePattern = currencyAliases
        .map { $0.0 }
        .filter { $0.unicodeScalars.allSatisfy { $0.value > 0x2E80 } }
        .joined(separator: "|")

    private static func currencyCode(for token: String) -> String? {
        currencyAliases.first { $0.0.caseInsensitiveCompare(token) == .orderedSame }?.1
    }

    /// (關鍵字, 顯示名稱)，較長的關鍵字放前面
    private static let banks: [(String, String)] = [
        ("國泰世華", "國泰世華"), ("中國信託", "中國信託"), ("中信", "中國信託"),
        ("台北富邦", "台北富邦"), ("富邦", "台北富邦"),
        ("台新", "台新"), ("玉山", "玉山"), ("永豐", "永豐"), ("聯邦", "聯邦"),
        ("第一銀行", "第一銀行"), ("一銀", "第一銀行"), ("兆豐", "兆豐"),
        ("合作金庫", "合作金庫"), ("合庫", "合作金庫"), ("華南", "華南"),
        ("彰化銀行", "彰化銀行"), ("彰銀", "彰化銀行"),
        ("臺灣銀行", "臺灣銀行"), ("台灣銀行", "臺灣銀行"), ("土地銀行", "土地銀行"),
        ("上海商銀", "上海商銀"), ("星展", "星展"), ("滙豐", "滙豐"), ("匯豐", "滙豐"),
        ("渣打", "渣打"), ("新光", "新光"), ("遠東商銀", "遠東商銀"), ("遠銀", "遠東商銀"),
        ("凱基", "凱基"), ("元大", "元大"), ("樂天", "樂天"), ("王道", "王道"),
        ("將來銀行", "將來銀行"), ("LINE Bank", "LINE Bank"), ("連線銀行", "LINE Bank"),
        ("陽信", "陽信"), ("安泰", "安泰"), ("日盛", "日盛"), ("花旗", "花旗"),
        // 銀行 App 名稱（通知自動化會帶入 App 名稱）
        ("CUBE", "國泰世華"), ("HSBC", "滙豐"), ("DAWHO", "永豐"), ("大戶", "永豐"),
        ("Richart", "台新"), ("Card+", "星展"), ("DBS", "星展"), ("e.Sun", "玉山"),
    ]

    /// 行銷推播（例如「刷卡滿3,000送300元」）
    private static let marketingPattern =
        "即日起|活動期間|抽獎|再抽|抽中|登錄|贈|市價約|帳單分期|分期成功|指定任務|總費用年百分率|優惠碼|折扣碼|限時|最高(?:享|回饋)|滿\\s*[0-9,]+\\s*元?\\s*(?:即)?(?:送|折|享|回饋|現折)"

    /// 帳戶轉帳／入帳類通知（不是刷卡消費）
    private static let accountPattern = "轉帳|轉入|轉出|匯款|匯入|存入|提款|薪轉|入帳"

    private static let cardSpendPattern = "消費|刷卡|簽帳"

    /// 繳信用卡帳單、自動扣繳之類的通知
    private static let billPaymentPattern = "繳款|繳費|繳納|還款|扣繳|卡費|帳單"

    /// 真正的交易通知通常會有時間或卡號末四碼
    private static func hasTransactionDetail(_ s: String) -> Bool {
        matches(s, "(?<![0-9])[0-9]{1,2}:[0-9]{2}(?![0-9])") || parseCardLast4(s) != nil
    }

    private static func shouldIgnore(_ s: String) -> Bool {
        if ignorePatterns.contains(where: { matches(s, $0) }) { return true }
        // 繳卡費、繳款入帳通知（不是消費）
        if matches(s, billPaymentPattern), !matches(s, cardSpendPattern) { return true }
        if matches(s, marketingPattern), !hasTransactionDetail(s) { return true }
        if matches(s, accountPattern), !matches(s, cardSpendPattern), !matches(s, refundPattern) { return true }
        return false
    }

    static func parseCardLast4(_ s: String) -> String? {
        let patterns = [
            "(?:卡號末四碼|末四碼|末4碼|末四位|末4位|後四碼|後4碼|尾數|尾號|尾碼|末碼)\\s*[:：]?\\s*(?:為|是)?\\s*([0-9]{4})",
            "[*xX]{2,}\\s*-?\\s*([0-9]{4})",
        ]
        for p in patterns {
            if let m = s.firstMatch(of: p), let v = m[1] { return v }
        }
        return nil
    }

    static func parseBank(_ s: String) -> String? {
        banks.first { s.localizedCaseInsensitiveContains($0.0) }?.1
    }

    static func parseMerchant(_ s: String) -> String? {
        let stopper = "[^,，。;；\\n]"
        let action = "\\s*(?:以|使用)?\\s*(?:信用卡|簽帳卡|金融卡|Apple\\s*Pay)?\\s*(?:刷卡)?\\s*(?:消費|交易|扣款|付款|支付)"
        let patterns = [
            // 特店：星巴克
            "(?:特約商店|特店名稱|特店|商店名稱|商店|商家名稱|商家|店家名稱|店家|消費地點|交易商店|商戶)\\s*[:：]\\s*(\(stopper)+)",
            // 在統一超商消費
            "在\\s*(\(stopper)+?)" + action,
            // 於全家便利商店刷卡消費 / 於12/04 20:15 MOMO購物網 消費
            "於\\s*(\(stopper)+?)" + action,
            // Wallet／部分銀行 App 通知：NT$85.00 於 統一超商
            "[0-9]\\s*元?\\s*(?:於|在|@)\\s*(\(stopper)+)",
            // 消費NT$300(全聯福利中心)
            "(?:(?:NT\\$|NTD|TWD|\\$)\\s*[0-9][0-9,.]*|[0-9][0-9,.]*\\s*元)\\s*\\(([^)]+)\\)",
        ]
        for p in patterns {
            if let m = s.firstMatch(of: p), let raw = m[1], let cleaned = cleanMerchant(raw) {
                return cleaned
            }
        }
        return nil
    }

    static func cleanMerchant(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadingNoise = [
            "^(?:(?:20[0-9]{2}|1[0-9]{2})\\s*[/\\-.年]\\s*)?[0-9]{1,2}\\s*[/\\-.月]\\s*[0-9]{1,2}\\s*日?\\s*",
            "^[0-9]{1,2}:[0-9]{2}(?::[0-9]{2})?\\s*",
            "^(?:在|於|以|使用)\\s*",
        ]
        var changed = true
        while changed {
            changed = false
            for p in leadingNoise {
                let next = s.replacingFirstMatch(of: p, with: "")
                if next != s { s = next; changed = true }
            }
        }
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "\"'「」『』【】[]-:")))

        guard !s.isEmpty, s.count <= 40 else { return nil }
        let forbidden = ["信用卡", "消費", "末四碼", "末4碼", "交易", "金額"]
        if forbidden.contains(where: { s.contains($0) }) { return nil }
        // 只剩數字或符號就不是商家
        if s.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.union(.punctuationCharacters).union(.symbols).union(.whitespaces).contains($0) }) {
            return nil
        }
        return s
    }

    static func parseDate(_ s: String, now: Date, calendar: Calendar) -> Date? {
        let currentYear = calendar.component(.year, from: now)

        func build(year: Int?, month: Int, day: Int, hour: Int?, minute: Int?) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            var comps = DateComponents(year: year ?? currentYear, month: month, day: day)
            let hasTime = hour != nil
            if let hour, let minute, (0...23).contains(hour), (0...59).contains(minute) {
                comps.hour = hour
                comps.minute = minute
            } else {
                comps.hour = 12
            }
            guard var date = calendar.date(from: comps) else { return nil }
            // 沒寫年份且日期落在未來 → 是去年的交易（例如 1 月初收到 12/31 的簡訊）
            if year == nil, date > now.addingTimeInterval(86_400),
               let lastYear = calendar.date(byAdding: .year, value: -1, to: date) {
                date = lastYear
            }
            // 只有日期、而且就是今天 → 用現在時間，方便和 Apple Pay 紀錄比對去重
            if !hasTime, calendar.isDate(date, inSameDayAs: now) { return now }
            return date
        }

        let time = "(?:\\s*([0-9]{1,2}):([0-9]{2}))?"
        // 2024/12/04 14:23、2024年12月4日
        if let m = s.firstMatch(of: "(20[0-9]{2})\\s*[/\\-.年]\\s*([0-9]{1,2})\\s*[/\\-.月]\\s*([0-9]{1,2})\\s*日?" + time) {
            return build(year: m[1].flatMap { Int($0) }, month: Int(m[2] ?? "") ?? 0, day: Int(m[3] ?? "") ?? 0,
                         hour: m[4].flatMap { Int($0) }, minute: m[5].flatMap { Int($0) })
        }
        // 民國 113/12/04
        if let m = s.firstMatch(of: "(?<![0-9])(1[0-9]{2})/([0-9]{1,2})/([0-9]{1,2})" + time) {
            return build(year: m[1].flatMap { Int($0) }.map { $0 + 1911 }, month: Int(m[2] ?? "") ?? 0, day: Int(m[3] ?? "") ?? 0,
                         hour: m[4].flatMap { Int($0) }, minute: m[5].flatMap { Int($0) })
        }
        // 12/04 14:23、12月4日
        if let m = s.firstMatch(of: "(?<![0-9/])([0-9]{1,2})\\s*[/月]\\s*([0-9]{1,2})\\s*日?(?![0-9/])" + time) {
            return build(year: nil, month: Int(m[1] ?? "") ?? 0, day: Int(m[2] ?? "") ?? 0,
                         hour: m[3].flatMap { Int($0) }, minute: m[4].flatMap { Int($0) })
        }
        // 只有時間 14:23 → 今天
        if let m = s.firstMatch(of: "(?<![0-9])([0-9]{1,2}):([0-9]{2})(?![0-9])"),
           let hour = Int(m[1] ?? ""), let minute = Int(m[2] ?? ""),
           (0...23).contains(hour), (0...59).contains(minute) {
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)
        }
        return nil
    }

    // MARK: - 工具

    /// 全形英數符號轉半形、全形空白轉半形
    static func normalize(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF01...0xFF5E:
                scalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0x3000:
                scalars.append(" ")
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func toNumber(_ s: String?) -> Double? {
        guard let s, let v = Double(s.replacingOccurrences(of: ",", with: "")), v > 0 else { return nil }
        return v
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.firstMatch(of: pattern) != nil
    }
}

// MARK: - Regex helpers

private enum RegexCache {
    static var storage: [String: NSRegularExpression] = [:]
    static let lock = NSLock()

    static func regex(_ pattern: String) -> NSRegularExpression? {
        lock.lock(); defer { lock.unlock() }
        if let cached = storage[pattern] { return cached }
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            assertionFailure("Invalid regex: \(pattern)")
            return nil
        }
        storage[pattern] = r
        return r
    }
}

extension String {
    /// 回傳第一個符合的結果；index 0 為整段，之後為各擷取群組（沒擷取到為 nil）
    func firstMatch(of pattern: String) -> [String?]? {
        guard let regex = RegexCache.regex(pattern) else { return nil }
        let ns = self as NSString
        guard let m = regex.firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    func replacingFirstMatch(of pattern: String, with template: String) -> String {
        guard let regex = RegexCache.regex(pattern) else { return self }
        let ns = self as NSString
        guard let m = regex.firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return self }
        return ns.replacingCharacters(in: m.range, with: template)
    }
}

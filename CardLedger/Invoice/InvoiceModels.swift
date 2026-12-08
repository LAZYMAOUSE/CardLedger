import Foundation

/// 載具內的一張雲端發票（表頭）
struct CarrierInvoice: Hashable {
    var number: String
    var sellerName: String
    var amount: Double
    var date: Date
    var currency: String
    var status: String

    /// 作廢、折讓的發票不拿來配對
    var isVoided: Bool { status.contains("作廢") }
}

/// 發票品項明細
struct InvoiceItem: Hashable {
    var name: String
    var quantity: Double
    var unitPrice: Double
    var amount: Double

    /// 「拿鐵 x2」
    var label: String {
        let q = quantity == quantity.rounded() ? String(Int(quantity)) : String(quantity)
        return quantity > 1 ? "\(name) x\(q)" : name
    }
}

/// 財政部 API 回應解析（欄位多半是字串，也容忍數字）
enum InvoiceResponse {
    static let taipei = TimeZone(identifier: "Asia/Taipei")!

    struct APIError: LocalizedError {
        let code: String
        let message: String
        var errorDescription: String? {
            switch code {
            case "919", "953": "手機條碼或驗證碼錯誤"
            case "998": "AppID 無效（停權或尚未申請通過）"
            case "954": "簽名錯誤，請確認 API Key"
            case "952": "請求已過期，請確認手機時間正確"
            case "429", "950": "查詢太頻繁，請稍後再試"
            default: "財政部回應 \(code)：\(message)"
            }
        }
    }

    static func object(_ data: Data) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(code: "900", message: "回應格式錯誤")
        }
        return obj
    }

    static func string(_ v: Any?) -> String {
        switch v {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: ""
        }
    }

    static func number(_ v: Any?) -> Double {
        Double(string(v).replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    /// 檢查 code，回傳是否為「筆數超過上限，要翻下一頁」(996)
    @discardableResult
    static func check(_ obj: [String: Any]) throws -> Bool {
        let code = string(obj["code"])
        if code == "200" { return false }
        if code == "996" { return true }
        throw APIError(code: code, message: string(obj["msg"]))
    }

    /// 載具發票表頭查詢 (carrierInvChk) 的 details
    static func headers(_ obj: [String: Any]) -> [CarrierInvoice] {
        let details = obj["details"] as? [[String: Any]] ?? []
        return details.compactMap { d in
            let invNum = string(d["invNum"])
            guard !invNum.isEmpty else { return nil }
            let currency = string(d["currency"])
            return CarrierInvoice(
                number: invNum,
                sellerName: string(d["sellerName"]),
                amount: number(d["amount"]),
                date: headerDate(d["invDate"], time: string(d["invoiceTime"])) ?? .now,
                currency: currency.isEmpty ? "TWD" : currency,
                status: string(d["invStatus"])
            )
        }
    }

    /// 表頭的 invDate 是物件 {year, month, date, time(毫秒), ...}，再加上 invoiceTime "HH:mm:ss"
    static func headerDate(_ raw: Any?, time: String) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = taipei
        var comps: DateComponents
        if let d = raw as? [String: Any], let ms = Double(string(d["time"])), ms > 0 {
            comps = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: ms / 1000))
        } else if let d = raw as? [String: Any], let y = Int(string(d["year"])), let m = Int(string(d["month"])),
                  let day = Int(string(d["date"])) {
            // 沒有 time 時退而求其次：year 是民國年、month 為 1 起算
            comps = DateComponents(year: y < 1000 ? y + 1911 : y, month: m, day: day)
        } else if let s = raw as? String {
            return detailDate(s, time: time)
        } else {
            return nil
        }
        let hms = time.split(separator: ":").compactMap { Int($0) }
        if hms.count >= 2 {
            comps.hour = hms[0]
            comps.minute = hms[1]
            comps.second = hms.count > 2 ? hms[2] : 0
        }
        return cal.date(from: comps)
    }

    /// 明細的 invDate 是 "yyyyMMdd" 字串
    static func detailDate(_ s: String, time: String) -> Date? {
        let digits = s.filter(\.isNumber)
        guard digits.count == 8 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = taipei
        f.dateFormat = time.isEmpty ? "yyyyMMdd" : "yyyyMMdd HH:mm:ss"
        return f.date(from: time.isEmpty ? digits : "\(digits) \(time)")
    }

    /// 載具發票明細查詢 (carrierInvDetail) 的品項
    static func items(_ obj: [String: Any]) -> [InvoiceItem] {
        let raw: [[String: Any]]
        if let arr = obj["details"] as? [[String: Any]] {
            raw = arr
        } else if let one = obj["details"] as? [String: Any] {
            raw = [one]
        } else {
            raw = []
        }
        return raw.compactMap { d in
            let name = string(d["description"]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return InvoiceItem(name: name, quantity: number(d["quantity"]),
                               unitPrice: number(d["unitPrice"]), amount: number(d["amount"]))
        }
    }

    /// 「統一超商股份有限公司」→「統一超商」
    static func shortSellerName(_ name: String) -> String {
        var s = name.trimmingCharacters(in: .whitespaces)
        for suffix in ["股份有限公司", "有限公司", "企業社", "商行"] where s.hasSuffix(suffix) && s.count > suffix.count + 1 {
            s.removeLast(suffix.count)
            break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

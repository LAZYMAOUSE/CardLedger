import Foundation
import CryptoKit
import Security

/// 雲端發票設定：AppID、手機條碼存在 UserDefaults；驗證碼、API Key 存在鑰匙圈
struct EInvoiceCredentials: Equatable {
    var appID: String
    var apiKey: String
    var barcode: String
    var verifyCode: String

    static let appIDKey = "einvoice.appID"
    static let barcodeKey = "einvoice.barcode"
    static let uuidKey = "einvoice.uuid"

    var isComplete: Bool {
        !appID.isEmpty && Self.isValidBarcode(barcode) && !verifyCode.isEmpty
    }

    /// 手機條碼：「/」加 7 碼（數字、大寫英文、. + -）
    static func isValidBarcode(_ s: String) -> Bool {
        s.range(of: "^/[0-9A-Z.+\\-]{7}$", options: .regularExpression) != nil
    }

    static func load(defaults: UserDefaults = .standard) -> EInvoiceCredentials {
        EInvoiceCredentials(
            appID: defaults.string(forKey: appIDKey) ?? "",
            apiKey: Keychain.get("einvoice.apiKey") ?? "",
            barcode: defaults.string(forKey: barcodeKey) ?? "",
            verifyCode: Keychain.get("einvoice.verifyCode") ?? ""
        )
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(appID.trimmingCharacters(in: .whitespaces), forKey: Self.appIDKey)
        defaults.set(barcode.trimmingCharacters(in: .whitespaces).uppercased(), forKey: Self.barcodeKey)
        Keychain.set(apiKey.trimmingCharacters(in: .whitespaces), for: "einvoice.apiKey")
        Keychain.set(verifyCode, for: "einvoice.verifyCode")
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: appIDKey)
        defaults.removeObject(forKey: barcodeKey)
        Keychain.set("", for: "einvoice.apiKey")
        Keychain.set("", for: "einvoice.verifyCode")
    }

    /// 財政部要求的「行動工具 Unique ID」，每支裝置固定一組
    static func deviceUUID(defaults: UserDefaults = .standard) -> String {
        if let id = defaults.string(forKey: uuidKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: uuidKey)
        return id
    }
}

enum Keychain {
    private static let service = "CardLedger"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 空字串＝刪除
    static func set(_ value: String, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// 財政部電子發票應用 API（規格 Ver 2.0）：載具發票表頭查詢、載具發票明細查詢
struct EInvoiceClient {
    var credentials: EInvoiceCredentials
    var uuid: String = EInvoiceCredentials.deviceUUID()
    var session: URLSession = .shared

    static let host = URL(string: "https://api.einvoice.nat.gov.tw")!
    static let path = "/PB2CAPIVAN/invServ/InvServ"

    /// 查詢某個月份載具內的所有發票（自動翻頁）
    func invoices(in month: Date) async throws -> [CarrierInvoice] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = InvoiceResponse.taipei
        let start = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: start)!

        var all: [CarrierInvoice] = []
        var page = 1
        while page <= 20 {
            let obj = try await post([
                "version": "0.6",
                "cardType": "3J0002",
                "cardNo": credentials.barcode,
                "expTimeStamp": "2147483647",
                "action": "carrierInvChk",
                "timeStamp": Self.timeStamp(),
                "startDate": Self.dayString(start),
                "endDate": Self.dayString(end),
                "onlyWinningInv": "N",
                "uuid": uuid,
                "appID": credentials.appID,
                "cardEncrypt": credentials.verifyCode,
                "page": String(page),
            ])
            let hasMore = try InvoiceResponse.check(obj)
            all += InvoiceResponse.headers(obj)
            guard hasMore else { break }
            page += 1
        }
        return all
    }

    /// 查詢一張發票的品項
    func items(of invoice: CarrierInvoice) async throws -> [InvoiceItem] {
        let obj = try await post([
            "version": "0.5",
            "cardType": "3J0002",
            "cardNo": credentials.barcode,
            "expTimeStamp": "2147483647",
            "action": "carrierInvDetail",
            "timeStamp": Self.timeStamp(),
            "invNum": invoice.number,
            "invDate": Self.dayString(invoice.date),
            "uuid": uuid,
            "appID": credentials.appID,
            "cardEncrypt": credentials.verifyCode,
        ])
        try InvoiceResponse.check(obj)
        return InvoiceResponse.items(obj)
    }

    private func post(_ params: [String: String]) async throws -> [String: Any] {
        var params = params
        if !credentials.apiKey.isEmpty {
            params["signature"] = Self.signature(params, apiKey: credentials.apiKey)
        }
        var request = URLRequest(url: Self.host.appendingPathComponent(Self.path))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formBody(params).utf8)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 429 {
            throw InvoiceResponse.APIError(code: "429", message: "")
        }
        return try InvoiceResponse.object(data)
    }

    // MARK: - 參數工具

    /// 時間戳記建議為現在 +10～180 秒
    static func timeStamp(now: Date = .now) -> String {
        String(Int(now.timeIntervalSince1970) + 30)
    }

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = InvoiceResponse.taipei
        f.dateFormat = "yyyy/MM/dd"
        return f.string(from: date)
    }

    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func formBody(_ params: [String: String]) -> String {
        params.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? $0.value)" }
            .joined(separator: "&")
    }

    /// 簽名：參數依名稱 ASCII 升冪、以 URL 編碼前的值組成 k=v&…，HMAC-SHA256(APIKey) 後 Base64
    static func signature(_ params: [String: String], apiKey: String) -> String {
        let message = params.filter { $0.key != "signature" }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "&")
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(apiKey.utf8)))
        return Data(mac).base64EncodedString()
    }
}

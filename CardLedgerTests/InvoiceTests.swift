import XCTest
@testable import CardLedger

final class InvoiceTests: XCTestCase {
    private var taipei: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        taipei.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func invoice(_ number: String, _ amount: Double, _ date: Date, seller: String = "統一超商股份有限公司",
                         status: String = "已確認") -> CarrierInvoice {
        CarrierInvoice(number: number, sellerName: seller, amount: amount, date: date, currency: "TWD", status: status)
    }

    private func entry(_ amount: Double, _ date: Date, invoice: String = "", refund: Bool = false) -> InvoiceMatcher.Candidate {
        InvoiceMatcher.Candidate(id: UUID(), amount: amount, currency: "TWD", date: date, isRefund: refund, invoiceNumber: invoice)
    }

    // MARK: - 回應解析

    func testParseHeaders() throws {
        let json = """
        {"v":"0.6","code":"200","msg":"執行成功","onlyWinningInv":"N","details":[
          {"rowNum":"1","invNum":"AB12345678","cardType":"3J0002","cardNo":"/AB56P5Q","sellerName":"統一超商股份有限公司",
           "invStatus":"已確認","invDonatable":"true","amount":"85","invPeriod":"11206","sellerBan":"22555003",
           "invoiceTime":"14:23:05","currency":"",
           "invDate":{"year":"123","month":"5","date":"9","day":"5","hours":"0","minutes":"0","seconds":"0",
                      "time":"1686240000000","timezoneOffset":"-480"}},
          {"rowNum":"2","invNum":"CD87654321","sellerName":"全聯實業股份有限公司","invStatus":"已作廢","amount":120,
           "invoiceTime":"09:00:00","invDate":{"time":1686240000000}}
        ]}
        """
        let obj = try InvoiceResponse.object(Data(json.utf8))
        XCTAssertFalse(try InvoiceResponse.check(obj))
        let list = InvoiceResponse.headers(obj)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].number, "AB12345678")
        XCTAssertEqual(list[0].amount, 85)
        XCTAssertEqual(list[0].currency, "TWD")
        XCTAssertEqual(list[0].date, date(2023, 6, 9, 14, 23).addingTimeInterval(5))
        XCTAssertFalse(list[0].isVoided)
        XCTAssertEqual(list[1].amount, 120)
        XCTAssertTrue(list[1].isVoided)
    }

    func testPagingAndErrors() throws {
        XCTAssertTrue(try InvoiceResponse.check(["code": "996", "msg": "超過上限"]))
        XCTAssertThrowsError(try InvoiceResponse.check(["code": "919", "msg": "驗證碼錯誤"])) { error in
            XCTAssertEqual(error.localizedDescription, "手機條碼或驗證碼錯誤")
        }
        XCTAssertThrowsError(try InvoiceResponse.check(["code": 998, "msg": "x"]))
    }

    func testParseDetailItems() throws {
        let json = """
        {"v":"0.5","code":"200","msg":"執行成功","invNum":"AB12345678","invDate":"20230609","sellerName":"統一超商",
         "amount":"85","details":[
           {"rowNum":"1","description":"拿鐵","quantity":"1","unitPrice":"55","amount":"55"},
           {"rowNum":"2","description":"御飯糰","quantity":"2.000","unitPrice":"15","amount":"30.00"}]}
        """
        let items = InvoiceResponse.items(try InvoiceResponse.object(Data(json.utf8)))
        XCTAssertEqual(items.map(\.label), ["拿鐵", "御飯糰 x2"])
        XCTAssertEqual(items[1].amount, 30)
        XCTAssertEqual(InvoiceResponse.detailDate("20230609", time: "14:23:05"), date(2023, 6, 9, 14, 23).addingTimeInterval(5))
    }

    func testShortSellerName() {
        XCTAssertEqual(InvoiceResponse.shortSellerName("統一超商股份有限公司"), "統一超商")
        XCTAssertEqual(InvoiceResponse.shortSellerName("好吃小吃有限公司"), "好吃小吃")
        XCTAssertEqual(InvoiceResponse.shortSellerName("全家便利商店"), "全家便利商店")
    }

    // MARK: - 請求參數

    func testSignatureAndForm() {
        let params = ["version": "0.6", "action": "carrierInvChk", "cardNo": "/AB56P5Q",
                      "timeStamp": "1344102065", "appID": "EINV0000000000"]
        XCTAssertEqual(EInvoiceClient.signature(params, apiKey: "secret"), "SX2WYm22eA5WpZ7u4oy37LOsO+dIKqA/faRgT9EAfBE=")
        XCTAssertEqual(EInvoiceClient.formBody(["cardNo": "/A+B.C-1", "action": "x"]), "action=x&cardNo=%2FA%2BB.C-1")
        XCTAssertTrue(EInvoiceCredentials.isValidBarcode("/AB56P5Q"))
        XCTAssertTrue(EInvoiceCredentials.isValidBarcode("/A.+-123"))
        XCTAssertFalse(EInvoiceCredentials.isValidBarcode("AB56P5Q"))
        XCTAssertFalse(EInvoiceCredentials.isValidBarcode("/ab56p5q"))
    }

    // MARK: - 配對

    func testMatchPicksClosestTime() {
        let morning = entry(85, date(2026, 12, 8, 8, 0))
        let evening = entry(85, date(2026, 12, 8, 19, 0))
        let other = entry(120, date(2026, 12, 8, 8, 5))
        let inv = invoice("AB00000001", 85, date(2026, 12, 8, 18, 58))
        let matches = InvoiceMatcher.match(invoices: [inv], entries: [morning, evening, other])
        XCTAssertEqual(matches, [InvoiceMatcher.Match(entryID: evening.id, invoice: inv)])
    }

    func testMatchEachSideOnce() {
        let a = entry(65, date(2026, 12, 8, 8, 0))
        let b = entry(65, date(2026, 12, 8, 12, 0))
        let i1 = invoice("AB00000001", 65, date(2026, 12, 8, 8, 1))
        let i2 = invoice("AB00000002", 65, date(2026, 12, 8, 12, 2))
        let matches = InvoiceMatcher.match(invoices: [i2, i1], entries: [a, b])
        XCTAssertEqual(Set(matches.map { "\($0.entryID)-\($0.invoice.number)" }),
                       ["\(a.id)-AB00000001", "\(b.id)-AB00000002"])
    }

    func testMatchSkipsLinkedRefundVoidedAndFar() {
        let linked = entry(300, date(2026, 12, 8), invoice: "AB00000009")
        let refund = entry(300, date(2026, 12, 8), refund: true)
        let tooEarly = entry(300, date(2026, 12, 1))
        XCTAssertTrue(InvoiceMatcher.match(invoices: [invoice("AB00000001", 300, date(2026, 12, 8))],
                                           entries: [linked, refund, tooEarly]).isEmpty)
        let open = entry(300, date(2026, 12, 8))
        XCTAssertTrue(InvoiceMatcher.match(invoices: [invoice("AB00000002", 300, date(2026, 12, 8), status: "已作廢")],
                                           entries: [open]).isEmpty)
        XCTAssertTrue(InvoiceMatcher.match(invoices: [invoice("AB00000009", 300, date(2026, 12, 8))],
                                           entries: [linked, open]).isEmpty)
        // 網購：發票晚 3 天開立仍可配對
        XCTAssertEqual(InvoiceMatcher.match(invoices: [invoice("AB00000003", 300, date(2026, 12, 11))],
                                            entries: [open]).count, 1)
    }

    func testUpdateUsesSellerItemsAndCategory() {
        let defaults = UserDefaults(suiteName: "InvoiceTests")!
        defaults.removePersistentDomain(forName: "InvoiceTests")
        let inv = invoice("AB00000001", 85, date(2026, 12, 8), seller: "統一超商股份有限公司")
        let items = [InvoiceItem(name: "拿鐵", quantity: 1, unitPrice: 55, amount: 55),
                     InvoiceItem(name: "御飯糰", quantity: 2, unitPrice: 15, amount: 30)]
        let u = InvoiceMatcher.update(merchant: "PRESICO", note: "", category: .other, invoice: inv, items: items, defaults: defaults)
        XCTAssertEqual(u.merchant, "統一超商")
        XCTAssertEqual(u.note, "發票品項：拿鐵、御飯糰 x2")
        XCTAssertEqual(u.category, .food)

        // 使用者手動改過的分類不覆蓋
        let kept = InvoiceMatcher.update(merchant: "PRESICO", note: "公司聚餐", category: .health, invoice: inv, items: items, defaults: defaults)
        XCTAssertEqual(kept.category, .health)
        XCTAssertEqual(kept.note, "公司聚餐\n發票品項：拿鐵、御飯糰 x2")
    }
}

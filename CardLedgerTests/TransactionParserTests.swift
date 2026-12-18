import XCTest
@testable import CardLedger

final class TransactionParserTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private lazy var now = date(2026, 12, 4, 18, 0)

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func parse(_ text: String) -> ParsedTransaction? {
        TransactionParser.parse(text, now: now, calendar: calendar)
    }

    func testCathay() throws {
        let p = try XCTUnwrap(parse("國泰世華銀行消費通知：您的信用卡末四碼1234於12/04 14:23在統一超商消費新臺幣85元。"))
        XCTAssertEqual(p.amount, 85)
        XCTAssertEqual(p.currency, "TWD")
        XCTAssertEqual(p.merchant, "統一超商")
        XCTAssertEqual(p.cardLast4, "1234")
        XCTAssertEqual(p.bank, "國泰世華")
        XCTAssertEqual(p.cardName, "國泰世華 •1234")
        XCTAssertEqual(p.date, date(2026, 12, 4, 14, 23))
        XCTAssertFalse(p.isRefund)
    }

    func testCTBC() throws {
        let p = try XCTUnwrap(parse("中國信託：您末四碼5678信用卡12/04 13:45於全家便利商店刷卡消費NT$120，詳情請洽客服"))
        XCTAssertEqual(p.amount, 120)
        XCTAssertEqual(p.merchant, "全家便利商店")
        XCTAssertEqual(p.bank, "中國信託")
        XCTAssertEqual(p.date, date(2026, 12, 4, 13, 45))
    }

    func testTaishinWithMerchantLabel() throws {
        let p = try XCTUnwrap(parse("【台新銀行】您的信用卡末4碼1111於2026/12/03 12:30消費新台幣1,280元，商店：UBER EATS"))
        XCTAssertEqual(p.amount, 1280)
        XCTAssertEqual(p.merchant, "UBER EATS")
        XCTAssertEqual(p.date, date(2026, 12, 3, 12, 30))
    }

    func testDateWithoutTimeTodayUsesNow() throws {
        let p = try XCTUnwrap(parse("玉山銀行刷卡通知：卡號末四碼2222，12/04 消費金額NT$350，特店：星巴克-信義店"))
        XCTAssertEqual(p.merchant, "星巴克-信義店")
        XCTAssertEqual(p.date, now)
    }

    func testMerchantAfterDateTime() throws {
        let p = try XCTUnwrap(parse("富邦信用卡末四碼3333於12/04 20:15 MOMO購物網 消費金額NT$1,990"))
        XCTAssertEqual(p.amount, 1990)
        XCTAssertEqual(p.merchant, "MOMO購物網")
        XCTAssertEqual(p.bank, "台北富邦")
    }

    func testMerchantStartingWithDigit() throws {
        let p = try XCTUnwrap(parse("您以Apple Pay於7-ELEVEN消費NT$45"))
        XCTAssertEqual(p.merchant, "7-ELEVEN")
    }

    func testMerchantInParentheses() throws {
        let p = try XCTUnwrap(parse("永豐銀行：您的卡片末四碼4444於12/03消費NT$300(全聯福利中心)"))
        XCTAssertEqual(p.merchant, "全聯福利中心")
    }

    func testFullWidthAndForeignCurrency() throws {
        let p = try XCTUnwrap(parse("聯邦銀行：您的信用卡＊＊5555於１２／０２在ＡＭＡＺＯＮ消費ＵＳＤ１２．９９"))
        XCTAssertEqual(p.amount, 12.99, accuracy: 0.001)
        XCTAssertEqual(p.currency, "USD")
        XCTAssertEqual(p.merchant, "AMAZON")
        XCTAssertEqual(p.cardLast4, "5555")
    }

    func testChineseForeignCurrency() throws {
        XCTAssertEqual(parse("您的信用卡於12/01消費日幣1,500元，商家：LAWSON")?.currency, "JPY")
        XCTAssertEqual(parse("您的信用卡12/01於NETFLIX.COM消費1,500日圓")?.currency, "JPY")
    }

    func testRefund() throws {
        let p = try XCTUnwrap(parse("兆豐銀行：您於12/04消費NT$500，已退款"))
        XCTAssertTrue(p.isRefund)
        XCTAssertNil(p.merchant)
    }

    func testIgnoredMessages() {
        XCTAssertNil(parse("您於蝦皮購物之交易NT$599驗證碼為123456，請勿告知他人"))
        XCTAssertNil(parse("感謝您的繳款，本行已於12/03收到您繳款NT$12,000"))
        XCTAssertNil(parse("您末四碼1234之卡片於12/04交易失敗，額度不足"))
        XCTAssertNil(parse("今天天氣很好"))
    }

    func testFutureDateMeansLastYear() throws {
        let p = try XCTUnwrap(parse("第一銀行：您的信用卡12/31 23:50於HOTELS.COM消費NT$4,200"))
        XCTAssertEqual(p.date, date(2025, 12, 31, 23, 50))
    }

    func testROCYear() throws {
        let p = try XCTUnwrap(parse("民國115/12/02 中信卡末四碼9999 消費$88 店家:路易莎咖啡"))
        XCTAssertEqual(p.merchant, "路易莎咖啡")
        XCTAssertEqual(calendar.component(.year, from: p.date!), 2026)
    }

    func testAmountOnly() {
        XCTAssertEqual(TransactionParser.parseAmount("NT$350.00", allowBareNumber: true)?.amount, 350)
        XCTAssertEqual(TransactionParser.parseAmount("$1,234.5", allowBareNumber: true)?.amount, 1234.5)
        XCTAssertEqual(TransactionParser.parseAmount("350", allowBareNumber: true)?.amount, 350)
        XCTAssertEqual(TransactionParser.parseAmount("US$9.99", allowBareNumber: true)?.currency, "USD")
        XCTAssertNil(TransactionParser.parseAmount("abc", allowBareNumber: true))
    }

    // MARK: - App 通知

    private func notif(_ app: String, _ title: String, _ body: String) -> ParsedTransaction? {
        TransactionParser.parseNotification(appName: app, title: title, body: body, now: now, calendar: calendar)
    }

    func testBankAppNotificationUsesAppNameForBank() throws {
        let p = try XCTUnwrap(notif("Richart Life", "刷卡消費通知", "您的信用卡於12/04 14:23在全家便利商店消費NT$65"))
        XCTAssertEqual(p.amount, 65)
        XCTAssertEqual(p.merchant, "全家便利商店")
        XCTAssertEqual(p.bank, "台新")

        let d = try XCTUnwrap(notif("大戶 DAWHO", "交易通知", "NT$1,200 於 IKEA新莊店"))
        XCTAssertEqual(d.merchant, "IKEA新莊店")
        XCTAssertEqual(d.bank, "永豐")
    }

    func testWalletTitleIsMerchant() throws {
        let p = try XCTUnwrap(notif("錢包", "星巴克", "使用 國泰世華 CUBE 卡支付 NT$150.00"))
        XCTAssertEqual(p.amount, 150)
        XCTAssertEqual(p.merchant, "星巴克")
        XCTAssertEqual(p.bank, "國泰世華")
        XCTAssertEqual(notif("Wallet", "全家便利商店", "NT$85.00")?.merchant, "全家便利商店")
    }

    func testCardSpendWithBalanceIsKept() throws {
        let p = try XCTUnwrap(notif("CUBE", "消費通知", "您的CUBE卡末四碼1234於12/04 14:23在全聯消費NT$520，可用餘額NT$49,480"))
        XCTAssertEqual(p.amount, 520)
        XCTAssertEqual(p.merchant, "全聯")
    }

    func testNonSpendingNotificationsAreIgnored() {
        XCTAssertNil(notif("LINE Bank", "登入通知", "您的帳號已於新裝置登入"))
        XCTAssertNil(notif("玉山 Wallet", "優惠活動", "刷卡滿3,000送300元"))
        XCTAssertNil(notif("中國信託", "限時優惠", "即日起刷卡最高享10%回饋，單筆滿NT$1,000現折100"))
        XCTAssertNil(notif("LINE Bank", "入帳通知", "您的帳戶薪轉入帳NT$45,000"))
        XCTAssertNil(notif("CUBE", "轉帳成功", "您已轉帳NT$2,000至xxx帳戶"))
        XCTAssertNil(notif("星展 Card+", "", "您已於DBS Card+完成信用卡繳費,金額NT$8,279,扣款帳號末五碼49466,感謝您的愛用"))
        XCTAssertNil(notif("中國信託", "自動扣繳通知", "您的信用卡帳款NT$12,000已於12/05自動扣繳成功"))
        XCTAssertNil(notif("永豐大咖", "", "親愛的運動卡友,您上個月SPORT卡運動累積已達標且一般消費5646元,為自己的汗水鼓鼓掌!! 提醒您記得設定永豐帳戶自動扣繳信用卡帳款,即可享有一般消費最高2%豐點回饋"))
        XCTAssertNil(notif("Richart Life", "", "每個月帳單一來就心跳加速?學費、保費、生活開銷接連報到,壓力真的不小。試試【帳單分期】幫自己喘口氣 分期成功且金額達NT$25,000贈摩斯雞塊序號1組(市價約NT$65),完成指定任務再抽iPhone18 Pro 謹慎理財信用至上,帳單消費分期各期利率及總費用年百分率為6.25%-15%"))
    }

    func testSinoPacConfirmationIgnoredAndMerchantLabel() throws {
        XCTAssertNil(notif("永豐大咖", "", "【交易確認通知】永豐銀行提醒慎防詐騙,請確認是否為本人欲支付金額新臺幣 TWD 199,信用卡號末四碼8407(限5分鐘有效)。"))
        let p = try XCTUnwrap(notif("永豐大咖", "", "永豐貴賓您好,末四碼8407感謝12/07 16:55刷卡台幣199元,商店名稱:SHOPEE,實際商店名稱請以信用卡帳單列示為準。謹慎理財信用至上循環利率5~15%"))
        XCTAssertEqual(p.amount, 199)
        XCTAssertEqual(p.merchant, "SHOPEE")
        XCTAssertEqual(p.cardLast4, "8407")
    }

    func testCardBindingVerification() throws {
        XCTAssertNil(notif("永豐大咖", "", "【交易確認通知】永豐銀行提醒慎防詐騙,您的「綁定信用卡驗證」卡號末四碼8407,請確認是否為本人欲支付金額新臺幣 TWD 1 (限5分鐘有效)。"))
        let p = try XCTUnwrap(notif("永豐大咖", "", "永豐貴賓您好,末四碼8407感謝12/07 16:55刷卡台幣1元,商店名稱:SHOPEE,實際商店名稱請以信用卡帳單列示為準。"))
        XCTAssertTrue(TransactionParser.isCardVerificationCharge(p))
        let normal = try XCTUnwrap(notif("永豐大咖", "", "永豐貴賓您好,末四碼8407感謝12/07 16:55刷卡台幣199元,商店名稱:SHOPEE"))
        XCTAssertFalse(TransactionParser.isCardVerificationCharge(normal))
    }

    func testRealDBSNotification() throws {
        let p = try XCTUnwrap(notif("星展 Card+", "", "【星展信用卡刷卡交易】約 NT$130 元\n信用卡號末四碼 9223 於 12月07日 01:00 在 GOOGLE*COOKIERUN CRUM交易。"))
        XCTAssertEqual(p.amount, 130)
        XCTAssertEqual(p.merchant, "GOOGLE*COOKIERUN CRUM")
        XCTAssertEqual(p.cardLast4, "9223")
        XCTAssertEqual(p.bank, "星展")
    }

    func testRefundNotification() throws {
        let p = try XCTUnwrap(notif("Richart Life", "退款通知", "您的信用卡NT$300退款已入帳"))
        XCTAssertTrue(p.isRefund)
    }

    func testCategory() {
        let defaults = UserDefaults(suiteName: "test-\(UUID())")!
        XCTAssertEqual(CategoryClassifier.classify(merchant: "UBER EATS", defaults: defaults), .food)
        XCTAssertEqual(CategoryClassifier.classify(merchant: "Uber", defaults: defaults), .transport)
        XCTAssertEqual(CategoryClassifier.classify(merchant: "NETFLIX.COM", defaults: defaults), .entertainment)
        XCTAssertEqual(CategoryClassifier.classify(merchant: "全聯福利中心", defaults: defaults), .groceries)
        CategoryClassifier.learn(merchant: "阿嬤的店", category: .food, defaults: defaults)
        XCTAssertEqual(CategoryClassifier.classify(merchant: "阿嬤的店", defaults: defaults), .food)
    }
}

@MainActor
final class LedgerStoreTests: XCTestCase {

    func testApplePayAndSMSAreMerged() throws {
        let store = LedgerStore(inMemory: true)
        let t = Date.now

        let first = try store.addCaptured(amount: 85, currency: "TWD", merchant: "7-Eleven", cardName: "國泰 CUBE 卡",
                                          date: t, source: .applePay)
        guard case .inserted = first else { return XCTFail("第一筆應該新增") }

        let second = try store.addCaptured(amount: 85, currency: "TWD", merchant: "統一超商", cardName: "國泰世華 •1234",
                                           date: t.addingTimeInterval(120), source: .sms, rawText: "簡訊")
        guard case .merged(let merged) = second else { return XCTFail("第二筆應該合併") }
        XCTAssertEqual(merged.merchant, "7-Eleven")
        XCTAssertTrue(merged.cardName.contains("•1234"))

        let all = try store.entries(from: t.addingTimeInterval(-3600), to: t.addingTimeInterval(3600))
        XCTAssertEqual(all.count, 1)
    }

    func testDifferentAmountsAreNotMerged() throws {
        let store = LedgerStore(inMemory: true)
        let t = Date.now
        try store.addCaptured(amount: 85, currency: "TWD", merchant: "A", cardName: nil, date: t, source: .sms)
        try store.addCaptured(amount: 86, currency: "TWD", merchant: "B", cardName: nil, date: t, source: .sms)
        try store.addCaptured(amount: 85, currency: "TWD", merchant: "C", cardName: nil, date: t.addingTimeInterval(3600), source: .sms)
        let all = try store.entries(from: t.addingTimeInterval(-7200), to: t.addingTimeInterval(7200))
        XCTAssertEqual(all.count, 3)
    }
}

final class CardNamesTests: XCTestCase {
    func testDisplayUsesAliasByLast4() {
        let defaults = UserDefaults(suiteName: "CardNamesTests")!
        defaults.removePersistentDomain(forName: "CardNamesTests")
        XCTAssertEqual(CardNames.display("永豐 •8407", defaults: defaults), "永豐 •8407")

        CardNames.set(last4: "8407", name: "大戶卡", defaults: defaults)
        XCTAssertEqual(CardNames.display("永豐 •8407", defaults: defaults), "大戶卡")
        XCTAssertEqual(CardNames.display("CUBE 卡／永豐 •8407", defaults: defaults), "CUBE 卡／大戶卡")
        XCTAssertEqual(CardNames.display("國泰世華 •1234", defaults: defaults), "國泰世華 •1234")

        CardNames.set(last4: "8407", name: "", defaults: defaults)
        XCTAssertEqual(CardNames.display("永豐 •8407", defaults: defaults), "永豐 •8407")
    }
}

final class CardFilterTests: XCTestCase {
    private struct Item: CardSpending {
        let cardName: String
        let currency: String
        let signedAmount: Double
        init(_ cardName: String, _ amount: Double, _ currency: String = "TWD") {
            self.cardName = cardName
            self.currency = currency
            self.signedAmount = amount
        }
    }

    func testLast4sSplitsMergedCardNames() {
        XCTAssertEqual(CardNames.last4s(in: "國泰 CUBE 卡／國泰世華 •1234"), ["1234"])
        XCTAssertEqual(CardNames.last4s(in: "永豐 •8407／國泰世華 •1234"), ["8407", "1234"])
        XCTAssertEqual(CardNames.last4s(in: "Apple Pay 卡"), [])
    }

    func testMatches() {
        XCTAssertTrue(CardFilter.all.matches(""))
        XCTAssertTrue(CardFilter.card("1234").matches("國泰 CUBE 卡／國泰世華 •1234"))
        XCTAssertFalse(CardFilter.card("1234").matches("永豐 •8407"))
        XCTAssertTrue(CardFilter.noNumber.matches(""))
        XCTAssertTrue(CardFilter.noNumber.matches("國泰 CUBE 卡"))
        XCTAssertFalse(CardFilter.noNumber.matches("永豐 •8407"))
    }

    func testOptionsTotalPerCard() {
        let items = [
            Item("永豐 •8407", 100),
            Item("永豐 •8407", 250),
            Item("永豐 •8407", -50),            // 退款
            Item("國泰 CUBE 卡／國泰世華 •1234", 85),
            Item("國泰世華 •1234", 30, "USD"),  // 外幣不算進台幣合計，但算筆數
            Item("", 40),
        ]
        let aliases = [CardAlias(last4: "8407", name: "大戶卡")]
        let options = CardFilter.options(for: items, aliases: aliases)

        XCTAssertEqual(options.map(\.filter), [.card("8407"), .card("1234"), .noNumber])
        XCTAssertEqual(options[0].title, "大戶卡 •8407")
        XCTAssertEqual(options[0].total, 300)
        XCTAssertEqual(options[0].count, 3)
        XCTAssertEqual(options[1].title, "國泰世華 •1234")
        XCTAssertEqual(options[1].total, 85)
        XCTAssertEqual(options[1].count, 2)
        XCTAssertEqual(options[2].total, 40)
    }

    func testTitleForCardWithoutEntries() {
        let aliases = [CardAlias(last4: "8407", name: "大戶卡")]
        XCTAssertEqual(CardFilter.card("8407").title(aliases: aliases, options: []), "大戶卡 •8407")
        XCTAssertEqual(CardFilter.card("5555").title(aliases: aliases, options: []), "•5555")
        XCTAssertEqual(CardFilter.all.title(aliases: aliases, options: []), "全部卡片")
    }
}

# 刷卡記帳 CardLedger

一個原生 iOS（SwiftUI + SwiftData + App Intents）記帳 App，透過 **iOS 捷徑自動化** 擷取刷卡資訊並自動記帳：

- **銀行 App 推播通知** → 用「通知」自動化，一次涵蓋所有銀行 App（也可加入訊息、錢包）
- **銀行刷卡簡訊** → 自動解析金額、商家、卡號末四碼、時間
- **Apple Pay 交易** → 直接取得商家、金額、卡片
- **重複交易合併**：同一筆消費若 Apple Pay 與簡訊都觸發，15 分鐘內同金額會自動合併
- **自動分類**：內建台灣常見商家關鍵字（超商、外送、高鐵、momo、蝦皮、Netflix…），手動改過一次就會記住
- 自動略過 **OTP 驗證碼、繳款通知、交易失敗、行銷優惠推播、轉帳入帳通知**；辨識 **退款**、**外幣**、**全形文字**、**民國年**
- 月份明細、分類圓餅圖、每日支出、各卡片統計、CSV 匯出（Excel 可直接開）
- 資料只存在手機本機，不上傳任何伺服器

## 系統需求

| 項目 | 需求 |
|---|---|
| 編譯 | Mac + Xcode 15 以上 |
| 手機 | iOS 17 以上（Apple Pay「交易」自動化需要 iOS 17） |
| 帳號 | 免費 Apple ID 即可安裝到自己手機（每 7 天要重新從 Xcode 安裝一次）；付費開發者帳號（每年 US$99）則一年有效 |

## 沒有 Mac？用 Windows 安裝

GitHub Actions 會在雲端 Mac 上自動編譯、跑測試，並在 [Releases](../../releases) 提供 `CardLedger-unsigned.ipa`。

1. 從 Releases 下載最新的 `CardLedger-unsigned.ipa`
2. 在 Windows 安裝 [iTunes](https://www.apple.com/tw/itunes/)（非 Microsoft Store 版）與 [Sideloadly](https://sideloadly.io/)
3. iPhone 用線接上電腦，打開 Sideloadly，把 IPA 拖進去，填入你的 Apple ID，按 Start
4. iPhone「設定 → 一般 → VPN 與裝置管理」信任你的 Apple ID；「設定 → 隱私權與安全性 → 開發者模式」打開
5. 免費 Apple ID 安裝的 App 每 7 天要用 Sideloadly 重新安裝一次（資料會保留）

## 建置步驟

### 方法 A：用 XcodeGen（推薦）

```bash
brew install xcodegen
cd CardLedger
xcodegen generate
open CardLedger.xcodeproj
```

### 方法 B：手動建立 Xcode 專案

1. Xcode → File → New → Project → iOS App，Product Name 填 `CardLedger`，Interface 選 SwiftUI，Storage 選 **None**
2. Minimum Deployment 設為 iOS 17.0
3. 刪掉 Xcode 自動產生的 `ContentView.swift` 與 `CardLedgerApp.swift`
4. 把本資料夾的 `CardLedger/` 底下所有子資料夾拖進專案（勾選 Copy items if needed）
5. （選用）新增 Unit Testing Bundle target，把 `CardLedgerTests/` 加進去

### 安裝到 iPhone

1. iPhone 用線接上 Mac，在 iPhone「設定 → 隱私權與安全性 → 開發者模式」打開
2. Xcode 選 CardLedger target →「Signing & Capabilities」→ Team 選你的 Apple ID
3. 若出現 Bundle ID 衝突，把 `com.example.cardledger` 改成你自己的，例如 `com.你的名字.cardledger`
4. 上方裝置選你的 iPhone，按 ▶︎ 執行
5. 第一次用免費帳號安裝：iPhone「設定 → 一般 → VPN 與裝置管理」信任你的開發者憑證
6. **安裝後打開 App 一次**，捷徑 App 才會出現「刷卡記帳」的動作

## 設定捷徑自動化

App 內「設定 → 設定捷徑自動記帳」也有同樣的圖文說明。

### ① 銀行刷卡簡訊

1. 打開「捷徑」App →「自動化」→ 右上角 ＋
2. 選「**訊息**」
   - 「訊息包含」填 `消費`（或你的銀行簡訊固定會出現的字，例如 `刷卡`）
   - 「寄件者」可指定銀行的簡訊號碼，避免誤判
3. 選「**立即執行**」，關閉「執行時通知」
4. 新增動作 → 搜尋「刷卡記帳」→ 選「**解析刷卡訊息並記帳**」
5. 點「訊息內容」→ 選變數「**捷徑輸入**」→ 再點一下改成「**內容**」

### ② Apple Pay 交易

1. 「自動化」→ ＋ → 選「**交易**」（錢包）
2. 勾選要追蹤的卡片、類別全選，選「立即執行」
3. 新增動作「**記一筆刷卡**」
4. 參數對應：
   - 金額 → 捷徑輸入 的「金額」
   - 商家 → 捷徑輸入 的「商家」
   - 卡片 → 捷徑輸入 的「卡片或票卡」（名稱依 iOS 版本可能略有不同）

> Apple Pay 刷卡通常也會收到銀行簡訊，兩邊都設定沒關係，App 會自動合併成一筆。

### ③ 銀行 App 推播通知（推薦，一個自動化涵蓋全部）

新版 iOS 的捷徑有「**通知**」觸發條件（當我收到來自 App 的通知時），可以拿到通知的 App、標題、內文：

1. 「自動化」→ ＋ → 選「**通知**」
2. App 選你的銀行 App，例如 CUBE（國泰世華）、玉山 Wallet、中國信託、Richart Life（台新）、大戶 DAWHO（永豐）、星展 Card+、HSBC Card+、LINE Bank；也可以加入「**訊息**」與「**錢包**」
3. 選「立即執行」
4. 新增動作「**記下刷卡通知**」，參數對應：
   - App → 捷徑輸入 的「App」
   - 標題 → 捷徑輸入 的「標題」
   - 內文 → 捷徑輸入 的「內文」

說明：
- 銀行名稱以 App 名稱為準，例如「大戶 DAWHO」會記成永豐、「Richart Life」會記成台新
- 「錢包」通知的標題就是商家名稱，會自動當成商家
- 行銷推播、登入提醒等不含金額的通知會自動略過
- 已經在這裡加入「訊息」和「錢包」的話，① 和 ② 可以不用另外設定；就算重複設定，同一筆也會自動合併

### ④ 手動補記

- 在 App 按 ＋ →「貼上」，會自動解析剪貼簿的文字並填入欄位
- 或建立捷徑「取得剪貼簿 → 解析刷卡訊息並記帳」，放主畫面或設定「背面輕點」

## 捷徑動作一覽

| 動作 | 用途 | 參數 |
|---|---|---|
| 記下刷卡通知 | 搭配「通知」自動化（銀行 App、訊息、錢包） | App、標題、內文 |
| 解析刷卡訊息並記帳 | 傳入整則簡訊／通知文字 | 訊息內容、來源 |
| 記一筆刷卡 | 直接傳入欄位（Apple Pay） | 金額（必填，接受 `350`、`NT$350`、`USD 12.99`）、商家、卡片、分類、備註、日期、來源、是否退款 |
| 本月刷卡總額 | 查詢本月合計（也可以問 Siri「刷卡記帳本月刷了多少」） | — |

每個動作都會回傳一段文字結果（例如「已記帳：統一超商 $85（餐飲）」），可以接在後面的捷徑動作使用（例如顯示通知）。

## 專案結構

```
CardLedger/
├── project.yml                     XcodeGen 設定
├── CardLedger/
│   ├── App/CardLedgerApp.swift     App 進入點、TabView
│   ├── Design/                     設計 token（配色、間距、圓角）、Preview 假資料
│   ├── Models/                     SwiftData 資料模型、分類／來源列舉
│   ├── Parsing/
│   │   ├── TransactionParser.swift 刷卡簡訊解析（金額、商家、卡號、日期）
│   │   └── CategoryClassifier.swift 商家自動分類 + 學習
│   ├── Persistence/LedgerStore.swift 資料存取、重複交易合併
│   ├── Intents/                    捷徑動作（App Intents）
│   └── Views/                      明細、統計、設定、編輯畫面
└── CardLedgerTests/                解析器與去重的單元測試
```

## 簡訊辨識不到怎麼辦？

1. App →「設定 → 測試簡訊解析」，貼上你的簡訊看結果
2. 商家辨識不到時仍會記帳，但會標示 ⚠️，點進去補上即可
3. 若某家銀行格式完全解析不到，可以在 `TransactionParser.swift` 的 `parseMerchant` 加一條規則，並在 `TransactionParserTests.swift` 加一個測試案例

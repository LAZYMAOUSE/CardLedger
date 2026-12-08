import SwiftUI
import SwiftData
import AppIntents
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \LedgerEntry.date, order: .reverse) private var allEntries: [LedgerEntry]
    @State private var confirmDeleteAll = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ShortcutGuideView()
                    } label: {
                        Label("設定捷徑自動記帳", systemImage: "bolt.fill")
                    }
                    OpenShortcutsButton()
                } header: {
                    Text("捷徑")
                }

                Section("工具") {
                    NavigationLink {
                        InvoiceSettingsView()
                    } label: {
                        Label("雲端發票", systemImage: "doc.text.magnifyingglass")
                    }
                    NavigationLink {
                        CardNamesView()
                    } label: {
                        Label("卡片名稱", systemImage: "creditcard")
                    }
                    NavigationLink {
                        CaptureLogView()
                    } label: {
                        Label("捷徑執行紀錄", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        ParserPlaygroundView()
                    } label: {
                        Label("測試簡訊解析", systemImage: "text.viewfinder")
                    }
                }

                Section {
                    ShareLink(
                        item: CSVExport(entries: allEntries),
                        preview: SharePreview("刷卡記帳.csv", image: Image(systemName: "tablecells"))
                    ) {
                        Label("匯出 CSV（\(allEntries.count) 筆）", systemImage: "square.and.arrow.up")
                    }
                    .disabled(allEntries.isEmpty)

                    Button("重設已學習的商家分類") {
                        CategoryClassifier.resetLearned()
                    }
                    Button("刪除全部紀錄", role: .destructive) {
                        confirmDeleteAll = true
                    }
                } header: {
                    Text("資料")
                } footer: {
                    Text("記帳資料只存在這支 iPhone 上，不會上傳到任何伺服器；雲端發票只會向財政部平台查詢。")
                }
            }
            .navigationTitle("設定")
            .confirmationDialog("刪除全部 \(allEntries.count) 筆紀錄？此動作無法復原。",
                                isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("全部刪除", role: .destructive) {
                    try? context.delete(model: LedgerEntry.self)
                    try? context.save()
                }
            }
        }
    }
}

// MARK: - CSV 匯出

struct CSVExport: Transferable {
    let entries: [LedgerEntry]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { export in
            await export.makeData()
        }
        .suggestedFileName("刷卡記帳.csv")
    }

    @MainActor
    func makeData() -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime]

        var lines = ["日期,商家,分類,金額,幣別,類型,卡片,來源,備註"]
        for e in entries {
            let fields = [
                formatter.string(from: e.date),
                e.merchant,
                e.category.displayName,
                String(e.signedAmount),
                e.currency,
                e.isRefund ? "退款" : "消費",
                e.displayCardName,
                e.source.displayName,
                e.note,
            ]
            lines.append(fields.map(Self.escape).joined(separator: ","))
        }
        // 加 BOM 讓 Excel 正確顯示中文
        return Data("\u{FEFF}".utf8) + Data(lines.joined(separator: "\n").utf8)
    }

    private static func escape(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}

// MARK: - 捷徑執行紀錄

struct CaptureLogView: View {
    @State private var items: [CaptureLogItem] = CaptureLog.items()

    var body: some View {
        List {
            if items.isEmpty {
                ContentUnavailableView(
                    "還沒有執行紀錄",
                    systemImage: "bolt.slash",
                    description: Text("捷徑自動化每次呼叫本 App 都會記在這裡。收到刷卡通知後這裡仍是空的，代表自動化沒有觸發，請檢查「捷徑」App 的自動化設定。")
                )
            } else {
                Section {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            HStack {
                                Label(item.action, systemImage: item.recorded ? "checkmark.circle.fill" : "minus.circle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(item.recorded ? Theme.positive : Color.secondary)
                                Spacer()
                                Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(item.result)
                                .font(.subheadline)
                            Text(item.input)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                } footer: {
                    Text("只保留最近 50 筆。")
                }
            }
        }
        .navigationTitle("捷徑執行紀錄")
        .refreshable { items = CaptureLog.items() }
        .onAppear { items = CaptureLog.items() }
        .toolbar {
            if !items.isEmpty {
                Button("清除") {
                    CaptureLog.clear()
                    items = []
                }
            }
        }
    }
}

// MARK: - 解析測試

struct ParserPlaygroundView: View {
    @State private var text = "國泰世華銀行消費通知：您的信用卡末四碼1234於12/04 14:23在統一超商消費新臺幣85元。"

    var body: some View {
        let parsed = TransactionParser.parse(text)
        Form {
            Section("貼上簡訊／通知文字") {
                TextEditor(text: $text)
                    .frame(minHeight: 120)
            }
            Section("解析結果") {
                if let parsed {
                    LabeledContent("金額", value: parsed.amount.money(parsed.currency))
                    LabeledContent("商家", value: parsed.merchant ?? "（未辨識）")
                    LabeledContent("自動分類", value: CategoryClassifier.classify(merchant: parsed.merchant ?? "").displayName)
                    LabeledContent("卡片", value: parsed.cardName.isEmpty ? "（未辨識）" : parsed.cardName)
                    LabeledContent("時間", value: parsed.date?.formatted(date: .abbreviated, time: .shortened) ?? "（未辨識，使用收到時間）")
                    LabeledContent("類型", value: parsed.isRefund ? "退款" : "消費")
                } else {
                    Text("不是刷卡消費訊息（或無法辨識金額），捷徑會自動略過。")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("測試簡訊解析")
    }
}

// MARK: - 捷徑設定教學

struct ShortcutGuideView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("只要設定一次，之後刷卡收到銀行通知就會自動記帳。")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("iOS 不允許 App 自動建立自動化，請照下面步驟在「捷徑」App 手動新增，約 1 分鐘。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Theme.Spacing.xs)
                OpenShortcutsButton()
            }

            Section {
                GuideStep(number: 1, text: "打開「捷徑」App → 下方「自動化」→ 右上角＋")
                GuideStep(number: 2, text: "選「通知」，App 勾選你的銀行 App，例如 CUBE、玉山 Wallet、中國信託、Richart Life、大戶 DAWHO、星展 Card+、HSBC Card+、LINE Bank；也可以加入「訊息」與「錢包」")
                GuideStep(number: 3, text: "選「立即執行」→ 下一步")
                GuideStep(number: 4, text: "搜尋「刷卡記帳」→ 選「記下刷卡通知」")
                GuideStep(number: 5, text: "點動作裡的 App、標題、內文，分別選「捷徑輸入」的 App、標題、內文 → 完成")
            } header: {
                Text("① 銀行 App 推播通知（推薦）")
            } footer: {
                Text("一個自動化就能涵蓋所有銀行 App。行銷、登入提醒等非刷卡通知會自動略過；同一筆消費重複觸發也會自動合併。")
            }

            Section {
                GuideStep(number: 1, text: "「自動化」→＋ → 選「訊息」，「訊息包含」填入「消費」（或你的銀行簡訊固定會出現的字，例如「刷卡」）")
                GuideStep(number: 2, text: "選「立即執行」→ 下一步")
                GuideStep(number: 3, text: "搜尋「刷卡記帳」→ 選「解析刷卡訊息並記帳」")
                GuideStep(number: 4, text: "把「訊息內容」設成「捷徑輸入」→「內容」")
            } header: {
                Text("② 銀行刷卡簡訊")
            } footer: {
                Text("若 ① 已勾選「訊息」，這個可以不用設定。驗證碼（OTP）、繳款通知、交易失敗的簡訊會自動略過。")
            }

            Section {
                GuideStep(number: 1, text: "「自動化」→＋ → 選「交易」（錢包），勾選要追蹤的卡片，選「立即執行」")
                GuideStep(number: 2, text: "搜尋「刷卡記帳」→ 選「記一筆刷卡」")
                GuideStep(number: 3, text: "金額 →「捷徑輸入」的「金額」；商家 →「商家」；卡片 →「卡片或票卡」")
            } header: {
                Text("③ Apple Pay 交易")
            } footer: {
                Text("Apple Pay 與銀行通知都觸發時，15 分鐘內同金額會自動合併成一筆。")
            }

            Section {
                GuideStep(number: 1, text: "複製交易文字，在本 App 按＋ →「貼上」自動填入")
                GuideStep(number: 2, text: "或建立捷徑「取得剪貼簿 → 解析刷卡訊息並記帳」，放主畫面或設定背面輕點")
            } header: {
                Text("④ 手動補記")
            }

            Section {
                OpenShortcutsButton()
            } footer: {
                Text("在「捷徑」App 的「App」分頁點「刷卡記帳」，可以看到本 App 提供的所有動作。")
            }
        }
        .navigationTitle("設定捷徑自動記帳")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 直接打開「捷徑」App
struct OpenShortcutsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL(string: "shortcuts://") { openURL(url) }
        } label: {
            Label("打開捷徑 App", systemImage: "arrow.up.forward.app")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.minTapTarget)
        }
        .buttonStyle(.borderedProminent)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

private struct GuideStep: View {
    let number: Int
    let text: String
    @ScaledMetric(relativeTo: .caption) private var badge: CGFloat = 22

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.md) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: badge, height: badge)
                .background(Theme.heroGradient, in: Circle())
                .accessibilityLabel("步驟 \(number)")
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

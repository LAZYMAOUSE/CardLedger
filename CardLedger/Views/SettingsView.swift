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
                    ShortcutsLink()
                        .shortcutsLinkStyle(.automaticOutline)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } header: {
                    Text("捷徑")
                }

                Section("工具") {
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
                    Text("所有資料只存在這支 iPhone 上，不會上傳到任何伺服器。")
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
                e.cardName,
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
                GuideStep(number: 1, text: "打開「捷徑」App →「自動化」→ 右上角＋")
                GuideStep(number: 2, text: "選「訊息」，「訊息包含」填入「消費」（或你的銀行簡訊固定會出現的字，例如「刷卡」），寄件者可指定銀行號碼")
                GuideStep(number: 3, text: "選「立即執行」，並關閉「執行時通知」")
                GuideStep(number: 4, text: "新增動作：搜尋「刷卡記帳」→ 選「解析刷卡訊息並記帳」")
                GuideStep(number: 5, text: "把「訊息內容」設成變數「捷徑輸入」→「內容」")
            } header: {
                Text("① 銀行刷卡簡訊")
            } footer: {
                Text("驗證碼（OTP）、繳款通知、交易失敗的簡訊會自動略過，不會被記帳。")
            }

            Section {
                GuideStep(number: 1, text: "「自動化」→＋ → 選「交易」（錢包）")
                GuideStep(number: 2, text: "勾選要追蹤的卡片，類別全選，選「立即執行」")
                GuideStep(number: 3, text: "新增動作「記一筆刷卡」")
                GuideStep(number: 4, text: "金額 → 變數「捷徑輸入」的「金額」；商家 →「商家」；卡片 →「卡片或票卡」")
            } header: {
                Text("② Apple Pay 交易")
            } footer: {
                Text("同一筆消費若 Apple Pay 與銀行簡訊都觸發，15 分鐘內同金額會自動合併，不會重複記帳。")
            }

            Section {
                GuideStep(number: 1, text: "「自動化」→＋ → 選「通知」（當我收到來自 App 的通知時）")
                GuideStep(number: 2, text: "App 選你的銀行 App，例如 CUBE、玉山 Wallet、中國信託、Richart Life、大戶 DAWHO、星展 Card+、HSBC Card+、LINE Bank；也可以加入「訊息」與「錢包」")
                GuideStep(number: 3, text: "選「立即執行」")
                GuideStep(number: 4, text: "新增動作「記下刷卡通知」，App →「捷徑輸入」的 App、標題 →「標題」、內文 →「內文」")
            } header: {
                Text("③ 銀行 App 推播通知（推薦）")
            } footer: {
                Text("一個自動化就能涵蓋所有銀行 App。若已加入「訊息」和「錢包」，就不需要再設定 ① 和 ②；就算重複設定，同一筆也會自動合併。非刷卡通知（行銷、登入提醒）會自動略過。")
            }

            Section {
                GuideStep(number: 1, text: "複製交易文字，在本 App 按＋ →「貼上」自動填入")
                GuideStep(number: 2, text: "或建立捷徑「取得剪貼簿 → 解析刷卡訊息並記帳」，放主畫面或設定背面輕點")
            } header: {
                Text("④ 手動補記")
            }

            Section {
                ShortcutsLink()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("捷徑設定")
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

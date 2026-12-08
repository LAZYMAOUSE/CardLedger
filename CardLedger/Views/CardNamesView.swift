import SwiftUI
import SwiftData

/// 設定 → 卡片名稱：把卡號末四碼改成好認的卡名
struct CardNamesView: View {
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()
    @State private var editing: CardEditTarget?

    /// 帳本裡出現過、有末四碼的卡片（新的在前）
    private struct SeenCard: Identifiable {
        let last4: String
        let label: String
        let count: Int
        var id: String { last4 }
    }

    private var seenCards: [SeenCard] {
        var order: [String] = []
        var labels: [String: String] = [:]
        var counts: [String: Int] = [:]
        for e in entries {
            for part in e.cardName.components(separatedBy: "／") {
                guard let l4 = CardNames.last4(in: part) else { continue }
                if labels[l4] == nil {
                    order.append(l4)
                    labels[l4] = part.trimmingCharacters(in: .whitespaces)
                }
                counts[l4, default: 0] += 1
            }
        }
        return order.map { SeenCard(last4: $0, label: labels[$0] ?? "", count: counts[$0] ?? 0) }
    }

    var body: some View {
        let aliases = CardNames.decode(cardAliasData)
        let seen = seenCards
        let seenSet = Set(seen.map(\.last4))
        let manualOnly = aliases.filter { !seenSet.contains($0.last4) }

        List {
            Section {
                if seen.isEmpty && manualOnly.isEmpty {
                    Text("還沒有帶卡號的紀錄。可以按右上角＋先新增卡號。")
                        .foregroundStyle(.secondary)
                }
                ForEach(seen) { card in
                    row(last4: card.last4,
                        alias: aliases.first { $0.last4 == card.last4 }?.name,
                        detail: "\(card.label) · \(card.count) 筆")
                }
                ForEach(manualOnly) { alias in
                    row(last4: alias.last4, alias: alias.name, detail: "手動新增，尚無紀錄")
                }
            } footer: {
                Text("點卡片即可改名。明細、統計與匯出的 CSV 都會顯示新卡名，之後自動記帳的同一張卡也會套用。")
            }
        }
        .navigationTitle("卡片名稱")
        .toolbar {
            Button {
                editing = CardEditTarget(last4: "", name: "", isNew: true)
            } label: {
                Label("新增卡號", systemImage: "plus")
            }
        }
        .sheet(item: $editing) { target in
            CardNameEditor(target: target)
        }
    }

    private func row(last4: String, alias: String?, detail: String) -> some View {
        Button {
            editing = CardEditTarget(last4: last4, name: alias ?? "", isNew: false)
        } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "creditcard.fill")
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(alias ?? "末四碼 \(last4)")
                        .font(.body.weight(.medium))
                    Text(alias == nil ? detail : "•\(last4) · \(detail)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(alias == nil ? "命名" : "修改")
                    .font(.subheadline)
                    .foregroundStyle(Theme.brand)
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .swipeActions {
            if alias != nil {
                Button("移除卡名", role: .destructive) {
                    CardNames.remove(last4: last4)
                    cardAliasData = UserDefaults.standard.data(forKey: CardNames.storageKey) ?? Data()
                }
            }
        }
    }
}

struct CardEditTarget: Identifiable {
    let last4: String
    let name: String
    let isNew: Bool
    var id: String { isNew ? "new" : last4 }
}

private struct CardNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CardNames.storageKey) private var cardAliasData = Data()
    let target: CardEditTarget
    @State private var last4: String
    @State private var name: String

    init(target: CardEditTarget) {
        self.target = target
        _last4 = State(initialValue: target.last4)
        _name = State(initialValue: target.name)
    }

    private var validLast4: Bool {
        last4.count == 4 && last4.allSatisfy(\.isNumber)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if target.isNew {
                        LabeledContent("卡號末四碼") {
                            TextField("例如：8407", text: $last4)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .onChange(of: last4) { _, v in
                                    let digits = v.filter(\.isNumber)
                                    if digits != v || digits.count > 4 { last4 = String(digits.prefix(4)) }
                                }
                        }
                    } else {
                        LabeledContent("卡號末四碼", value: last4)
                    }
                    LabeledContent("卡名") {
                        TextField("例如：永豐大戶卡", text: $name)
                            .multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text("卡名留空並儲存，會恢復顯示原本的卡號。")
                }
            }
            .navigationTitle(target.isNew ? "新增卡號" : "卡片名稱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        CardNames.set(last4: last4, name: name)
                        cardAliasData = UserDefaults.standard.data(forKey: CardNames.storageKey) ?? Data()
                        dismiss()
                    }
                    .disabled(!validLast4 || (target.isNew && name.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview {
    NavigationStack { CardNamesView() }
        .modelContainer(PreviewData.container)
}

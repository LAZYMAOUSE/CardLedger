import SwiftUI

/// 設定 → 雲端發票：填 AppID、手機條碼、驗證碼，同步後自動對上刷卡紀錄
struct InvoiceSettingsView: View {
    @Environment(\.openURL) private var openURL
    @State private var form = EInvoiceCredentials.load()
    @State private var saved = EInvoiceCredentials.load()
    @State private var sync = InvoiceSync.shared
    @State private var showVerifyCode = false
    @State private var confirmClear = false

    private var dirty: Bool { form != saved }
    private var barcodeOK: Bool { form.barcode.isEmpty || EInvoiceCredentials.isValidBarcode(form.barcode.uppercased()) }

    var body: some View {
        Form {
            Section {
                LabeledContent("手機條碼") {
                    TextField("/ABC1234", text: $form.barcode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .monospaced()
                }
                LabeledContent("驗證碼") {
                    HStack {
                        Group {
                            if showVerifyCode {
                                TextField("手機條碼驗證碼", text: $form.verifyCode)
                            } else {
                                SecureField("手機條碼驗證碼", text: $form.verifyCode)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        Button {
                            showVerifyCode.toggle()
                        } label: {
                            Image(systemName: showVerifyCode ? "eye.slash" : "eye")
                                .frame(minWidth: Theme.minTapTarget, minHeight: Theme.minTapTarget)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(showVerifyCode ? "隱藏驗證碼" : "顯示驗證碼")
                    }
                }
                if !barcodeOK {
                    Text("手機條碼格式是「/」加 7 碼英數字")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                }
            } header: {
                Text("載具")
            } footer: {
                Text("驗證碼存在 iPhone 鑰匙圈，只會傳給財政部電子發票平台。")
            }

            Section {
                LabeledContent("AppID") {
                    TextField("財政部核發的 AppID", text: $form.appID)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .monospaced()
                }
                LabeledContent("API Key") {
                    SecureField("選填", text: $form.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }
                Button {
                    if let url = URL(string: "https://www.einvoice.nat.gov.tw/") { openURL(url) }
                } label: {
                    Label("到電子發票平台申請 AppID", systemImage: "arrow.up.forward.square")
                }
            } header: {
                Text("財政部 API")
            } footer: {
                Text("登入電子發票整合服務平台 →「電子發票 API 申請」，審核通過後會核發 AppID 與 API Key。")
            }

            Section {
                Button {
                    form.barcode = form.barcode.trimmingCharacters(in: .whitespaces).uppercased()
                    form.save()
                    saved = EInvoiceCredentials.load()
                    form = saved
                    Task { try? await sync.sync() }
                } label: {
                    HStack {
                        Label(dirty ? "儲存並同步" : "立即同步", systemImage: "arrow.triangle.2.circlepath")
                            .font(.body.weight(.semibold))
                        Spacer()
                        if sync.isRunning { ProgressView() }
                    }
                    .frame(minHeight: Theme.minTapTarget)
                }
                .disabled(sync.isRunning || !barcodeOK || !EInvoiceCredentials(
                    appID: form.appID, apiKey: form.apiKey,
                    barcode: form.barcode.uppercased(), verifyCode: form.verifyCode).isComplete)

                if let error = sync.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                        .font(.subheadline)
                } else if let message = sync.lastSummary?.message ?? sync.lastMessage {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message)
                        if let date = sync.lastSyncDate {
                            Text("上次同步：\(date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                }
            } header: {
                Text("同步")
            } footer: {
                Text("會查本月與上個月的載具發票，用「金額相同、時間最接近」對上刷卡紀錄，然後把商家換成發票店名、品項寫進備註並重新分類。App 每次打開超過 6 小時會自動同步，也可以在捷徑用「同步雲端發票」。")
            }

            if let unmatched = sync.lastSummary?.unmatched, !unmatched.isEmpty {
                Section {
                    ForEach(unmatched, id: \.number) { inv in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(InvoiceResponse.shortSellerName(inv.sellerName))
                                    .lineLimit(1)
                                Text("\(inv.date.formatted(date: .abbreviated, time: .shortened)) · \(inv.number)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(inv.amount.money(inv.currency))
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("未對到刷卡紀錄的發票")
                } footer: {
                    Text("可能是現金、其他支付方式，或刷卡通知沒有記到。")
                }
            }

            if !saved.appID.isEmpty || !saved.barcode.isEmpty {
                Section {
                    Button("清除雲端發票設定", role: .destructive) { confirmClear = true }
                }
            }
        }
        .navigationTitle("雲端發票")
        .confirmationDialog("清除 AppID、手機條碼與驗證碼？已配對的紀錄不受影響。",
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                EInvoiceCredentials.clear()
                saved = EInvoiceCredentials.load()
                form = saved
            }
        }
    }
}

#Preview {
    NavigationStack { InvoiceSettingsView() }
}

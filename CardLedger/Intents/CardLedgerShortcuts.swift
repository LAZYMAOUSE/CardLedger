import AppIntents

/// 安裝 App 後自動出現在「捷徑」App 與 Siri 中的動作
struct CardLedgerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogNotificationIntent(),
            phrases: ["用\(.applicationName)記下刷卡通知"],
            shortTitle: "記下刷卡通知",
            systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: ParseMessageIntent(),
            phrases: ["用\(.applicationName)解析刷卡訊息"],
            shortTitle: "解析刷卡訊息",
            systemImageName: "text.viewfinder"
        )
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: ["用\(.applicationName)記一筆", "在\(.applicationName)記帳"],
            shortTitle: "記一筆刷卡",
            systemImageName: "creditcard"
        )
        AppShortcut(
            intent: SyncInvoicesIntent(),
            phrases: ["用\(.applicationName)同步雲端發票"],
            shortTitle: "同步雲端發票",
            systemImageName: "doc.text.magnifyingglass"
        )
        AppShortcut(
            intent: MonthlySummaryIntent(),
            phrases: ["\(.applicationName)本月刷了多少", "\(.applicationName)這個月花多少"],
            shortTitle: "本月刷卡總額",
            systemImageName: "chart.pie"
        )
    }

    static let shortcutTileColor: ShortcutTileColor = .navy
}

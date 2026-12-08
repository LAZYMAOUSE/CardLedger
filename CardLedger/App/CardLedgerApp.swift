import SwiftUI
import SwiftData

@main
struct CardLedgerApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(LedgerStore.shared.container)
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            EntryListView()
                .tabItem { Label("明細", systemImage: "list.bullet.rectangle") }
            StatsView()
                .tabItem { Label("統計", systemImage: "chart.pie.fill") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape.fill") }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await InvoiceSync.shared.syncIfNeeded() }
            }
        }
    }
}

#Preview("淺色") {
    RootView()
        .modelContainer(PreviewData.container)
}

#Preview("深色") {
    RootView()
        .modelContainer(PreviewData.container)
        .preferredColorScheme(.dark)
}

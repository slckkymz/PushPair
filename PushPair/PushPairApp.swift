import SwiftUI

@main
struct PushPairApp: App {
    @State private var app = AppModel()
    @AppStorage("sidebarHidden") private var isSidebarHidden = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(app)
                .tint(Theme.brandFill)
                .frame(minWidth: 980, minHeight: 600)
                #if DEBUG
                .task { SnapshotRunner.runIfRequested(app: app) }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Repo Ekle veya Klonla…") { app.isAddingRepository = true }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .sidebar) {
                Button(isSidebarHidden ? "Kenar Çubuğunu Göster" : "Kenar Çubuğunu Gizle") { isSidebarHidden.toggle() }
                    .keyboardShortcut("s", modifiers: [.control, .command])
            }
            #if DEBUG
            ErrorSampleCommands(app: app)
            #endif
        }

        Settings {
            AccountsView()
                .environment(app)
                .tint(Theme.brandFill)
        }
    }
}

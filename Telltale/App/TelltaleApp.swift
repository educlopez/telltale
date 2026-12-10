import SwiftUI

@main
struct TelltaleApp: App {
    @State private var store = AgentStore()
    @State private var updater = Updater()

    init() {
        NotificationRouter.shared.install()
        #if DEBUG
        // Screenshots in either appearance without changing the Mac's: `--demo --dark` or `--demo --light`.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--dark") { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
        if arguments.contains("--light") { NSApplication.shared.appearance = NSAppearance(named: .aqua) }
        #endif
    }

    var body: some Scene {
        Window("Telltale", id: "main") {
            MainWindow(store: store)
                .appAccent()
                .task {
                    // As the host of the unit tests, the app stays idle: no polling, no activity log written.
                    guard !AgentStore.isHostingTests else { return }
                    store.startPolling()
                    if store.wantsAnyNotification && !store.isDemo { await store.requestNotificationPermission() }
                }
        }
        .defaultSize(width: 1060, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewRoutineCommand(store: store)
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updater)
            }
            CommandGroup(replacing: .help) {
                Link("Telltale on GitHub", destination: URL(string: "https://github.com/educlopez/telltale")!)
                Link("About launchd", destination: URL(string: "https://www.launchd.info")!)
            }
        }

        MenuBarExtra {
            MenuBarView(store: store, updater: updater)
                .appAccent()
                .task { if !AgentStore.isHostingTests { store.startPolling() } }
        } label: {
            MenuBarLabel(attention: store.attentionCount, browserWarning: store.showsBrowserWarning)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store, updater: updater)
                .appAccent()
        }
    }
}

/// File > New Routine…: opens the main window if it is closed, then the sheet.
private struct NewRoutineCommand: View {
    let store: AgentStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("New Routine…") {
            openWindow(id: "main")
            store.isCreatingRoutine = true
        }
        .keyboardShortcut("n")
    }
}

/// The menu bar icon: wind, the thing a telltale shows; a warning when one of your routines needs attention,
/// or a display warning when a headless browser was left running.
private struct MenuBarLabel: View {
    let attention: Int
    let browserWarning: Bool

    private var symbol: String {
        if attention > 0 { return "exclamationmark.triangle.fill" }
        return browserWarning ? "display.trianglebadge.exclamationmark" : "wind"
    }

    private var accessibilityText: String {
        if attention > 0 { return "Telltale: \(attention) routines need attention" }
        return browserWarning ? "Telltale: a headless browser is still running" : "Telltale"
    }

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.hierarchical)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(accessibilityText)
    }
}

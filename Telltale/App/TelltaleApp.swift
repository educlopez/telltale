import SwiftUI

@main
struct TelltaleApp: App {
    @State private var store = AgentStore()
    @State private var updater = Updater()

    var body: some Scene {
        Window("Telltale", id: "main") {
            MainWindow(store: store)
                .task {
                    store.startPolling()
                    if store.notifyOnFailure && !store.isDemo { await store.requestNotificationPermission() }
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
                .task { store.startPolling() }
        } label: {
            MenuBarLabel(attention: store.attentionCount)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store, updater: updater)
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

/// The menu bar icon: wind, the thing a telltale shows; a warning when one of your routines needs attention.
private struct MenuBarLabel: View {
    let attention: Int

    var body: some View {
        Image(systemName: attention > 0 ? "exclamationmark.triangle.fill" : "wind")
            .symbolRenderingMode(.hierarchical)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(attention > 0 ? "Telltale: \(attention) routines need attention" : "Telltale")
    }
}

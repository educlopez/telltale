import SwiftUI

struct MainWindow: View {
    @Bindable var store: AgentStore
    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            if store.isTodaySelected {
                TodayView(store: store)
            } else if let item = store.selectedItem {
                AgentDetailView(store: store, item: item)
                    .id(item.id)
            } else {
                ContentUnavailableView("No Routine Selected", systemImage: "sun.horizon", description: Text("Choose a routine in the sidebar."))
            }
        }
        .alert("Couldn’t Complete the Action", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    private var sidebar: some View {
        List(selection: $store.selection) {
            if query.isEmpty {
                Label("Today", systemImage: "sun.horizon.fill")
                    .symbolRenderingMode(.multicolor)
                    .badge(store.attentionCount)
                    .tag(AgentStore.todayID)
            }
            ForEach(store.groups(matching: query), id: \.origin) { group in
                Section(group.origin.title) {
                    ForEach(group.items) { item in
                        AgentRow(item: item, isBusy: store.busy.contains(item.id))
                            .tag(item.id)
                            .contextMenu { AgentContextMenu(store: store, item: item) }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Search")
        .overlay {
            if store.items.isEmpty && store.lastRefresh != nil {
                ContentUnavailableView("No Routines", systemImage: "sun.horizon", description: Text("Nothing in ~/Library/LaunchAgents yet."))
            } else if !query.isEmpty && store.groups(matching: query).isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .safeAreaInset(edge: .bottom) { sidebarFooter }
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, value: store.lastRefresh)
                }
                .keyboardShortcut("r")
                .help("Check every routine now")
            }
        }
        .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 380)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Show App Routines", isOn: $store.showThirdParty.animation(.smooth))
                .toggleStyle(.checkbox)
                .help("Also show the routines that apps and Homebrew install")
            if let last = store.lastRefresh {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text("Checked \(last.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// The same actions as the toolbar, on a right click in the sidebar or the menu bar.
struct AgentContextMenu: View {
    let store: AgentStore
    let item: AgentItem

    var body: some View {
        if item.status.isRunning {
            Button("Stop", systemImage: "stop.fill") { Task { await store.stop(item) } }
        } else {
            Button("Run Now", systemImage: "play.fill") { Task { await store.runNow(item) } }
                .disabled(item.health == .off)
        }
        Button(item.health == .off ? "Turn On" : "Turn Off", systemImage: "power") {
            Task { await store.setEnabled(item.health == .off, item) }
        }
        Divider()
        Button("Show Plist in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([item.definition.plistURL])
        }
        Button("Copy Label", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.definition.label, forType: .string)
        }
    }
}

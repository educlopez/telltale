import SwiftUI

struct MainWindow: View {
    @Bindable var store: AgentStore
    @State private var query = ""
    @State private var showsSidebar = true
    @AppStorage(WindowStyle.key) private var windowStyle: WindowStyle = .glass
    @AppStorage(AppearanceChoice.key) private var appearance: AppearanceChoice = .auto
    @AppStorage(ScrollBarStyle.key) private var scrollBars: ScrollBarStyle = .thin
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        content
            .task {
                // A click on a notification selects what it is about and brings this window forward,
                // reopening it if it was closed.
                NotificationRouter.shared.setHandler { [store, openWindow] target in
                    store.selection = target
                    openWindow(id: "main")
                    NSApp.activate()
                }
                #if DEBUG
                // Screenshots of Settings: `--demo --settings interface`.
                if ProcessInfo.processInfo.arguments.contains("--settings") { openSettings() }
                #endif
            }
    }

    private var content: some View {
        presentations(layout)
        .frame(minWidth: 860, minHeight: 560)
        // Glass: one translucent surface under the sidebar and around the pane, which floats on it.
        .containerBackground(for: .window) {
            if windowStyle == .glass { WindowBackdrop() } else { Rectangle().fill(.windowBackground) }
        }
        .background { ScrollerStyler(style: scrollBars, revision: store.selection) }
        .onChange(of: appearance, initial: true) { _, choice in choice.apply() }
    }

    /// Glass: the sidebar sits straight on the window's blurred backdrop and the content floats beside it
    /// as a pane, with nothing between them. Classic: the system split view.
    @ViewBuilder
    private var layout: some View {
        if windowStyle == .glass {
            HStack(spacing: 0) {
                if showsSidebar {
                    glassSidebar
                        .frame(width: 290)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .pane()
                    .padding(.trailing, 10)
                    .padding(.bottom, 10)
                    .padding(.leading, showsSidebar ? 0 : 10)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        withAnimation(.smooth) { showsSidebar.toggle() }
                    } label: {
                        Label(showsSidebar ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left")
                    }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .help(showsSidebar ? "Hide the sidebar" : "Show the sidebar")
                }
                ToolbarItemGroup(placement: .navigation) { sidebarActions }
            }
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            NavigationSplitView {
                sidebarList
                    .searchable(text: $query, placement: .sidebar, prompt: "Search")
                    // A bar, not an inset, so the list fades under it as it scrolls.
                    .safeAreaBar(edge: .bottom) { sidebarFooter }
                    .toolbar { ToolbarItemGroup { sidebarActions } }
                    .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 380)
            } detail: {
                detail
            }
        }
    }

    private var glassSidebar: some View {
        VStack(spacing: 0) {
            SidebarSearchField(text: $query)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            GlassSidebar(store: store, query: query) { sidebarFooter }
        }
    }

    @ViewBuilder
    private var sidebarActions: some View {
        Button { store.isCreatingRoutine = true } label: {
            Label("New Routine…", systemImage: "plus")
        }
        .help("Create a routine that runs a script, an app or a command")
        Button {
            Task { await store.refreshAll() }
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
                .symbolEffect(.rotate, value: store.lastRefresh)
        }
        .keyboardShortcut("r")
        .help("Check every routine now")
    }

    @ViewBuilder
    private var detail: some View {
            if store.isTodaySelected {
                TodayView(store: store)
            } else if store.selection == AgentStore.runningNowID {
                RunningNowView(store: store)
            } else if store.selection == AgentStore.loginItemsID {
                LoginItemsView(store: store)
            } else if store.selection == AgentStore.activityID {
                ActivityView(store: store)
            } else if store.selection == AgentStore.worktreesID {
                WorktreesView(store: store)
            } else if store.selection == AgentStore.shellID {
                ShellStartupView(store: store)
            } else if let tool = store.selectedAgentTool {
                AgentToolView(tool: tool)
                    .id(tool.id)
            } else if store.selection?.hasPrefix(SectionID.agentPrefix) == true {
                AgentToolPlaceholder(isScanning: !store.footprintScanned)
            } else if let item = store.selectedItem {
                AgentDetailView(store: store, item: item)
                    .id(item.id)
            } else if let job = store.selectedCronJob {
                CronDetailView(job: job, store: store)
                    .id(job.id)
            } else if let routine = store.selectedSystemRoutine {
                SystemRoutineView(routine: routine, store: store)
                    .id(routine.id)
            } else {
                ContentUnavailableView("No Routine Selected", systemImage: "sun.horizon", description: Text("Choose a routine in the sidebar."))
            }
    }

    /// Alerts, dialogs and sheets, split from `content` so the type checker handles them in parts.
    private func presentations(_ base: some View) -> some View {
        dialogs(base)
            .sheet(isPresented: $store.isCreatingRoutine) { newRoutineSheet }
            .sheet(isPresented: aiSheetShown) {
                if let request = store.aiRequest {
                    AIResultSheet(store: store, request: request)
                }
            }
    }

    private var aiSheetShown: Binding<Bool> {
        Binding(get: { store.aiRequest != nil }, set: { if !$0 { store.dismissAIRequest() } })
    }

    private func dialogs(_ base: some View) -> some View {
        base
        .alert("Couldn’t Complete the Action", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .confirmationDialog(
            "Delete “\(store.pendingDeletion?.definition.displayName ?? "")”?",
            isPresented: Binding(get: { store.pendingDeletion != nil }, set: { if !$0 { store.pendingDeletion = nil } }),
            presenting: store.pendingDeletion
        ) { item in
            Button("Move to Trash", role: .destructive) { Task { await store.deleteRoutine(item) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Telltale stops the routine and moves its plist to the Trash. The script it runs and its logs stay where they are.")
        }
    }

    private var newRoutineSheet: some View {
        NewRoutineSheet(
            takenLabels: store.takenLabels, logDirectory: store.logDirectory, agentsDirectory: store.plists.directory,
            providerTitle: store.aiAvailable ? store.aiProviderTitle : nil,
            describe: describeRoutine
        ) { draft in
            Task { await store.createRoutine(draft) }
        }
    }

    /// Typed on its own: an async throwing closure inside a ternary is too much for some compilers.
    private var describeRoutine: ((String) async throws -> RoutineSuggestion)? {
        guard store.aiAvailable else { return nil }
        let store = store
        return { text in try await store.suggestRoutine(from: text) }
    }

    private var sidebarList: some View {
        List(selection: $store.selection) {
            if query.isEmpty {
                Label { Text("Today") } icon: { SectionIcon(art: .today, size: 22) }
                    .badge(store.attentionCount)
                    .tag(AgentStore.todayID)
                Label {
                    Text("Running Now")
                } icon: {
                    RunningNowSidebarIcon()
                }
                .badge(store.runningBadgeCount)
                    .tag(AgentStore.runningNowID)
                    .help(store.unhiddenRunning.headline)
                Label { Text("Activity") } icon: { SectionIcon(art: .activity, size: 22) }
                    .badge(store.activityToday.count)
                    .tag(AgentStore.activityID)
                    .help("What changed on this Mac")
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
            let cron = store.cronJobs(matching: query)
            if !cron.isEmpty {
                Section("Cron") {
                    ForEach(cron) { job in
                        CronRow(job: job).tag(job.id)
                    }
                }
            }
            let tools = agentTools(matching: query)
            if !tools.isEmpty || (query.isEmpty && store.footprintScanned) {
                Section("Agents") {
                    ForEach(tools) { tool in
                        AgentToolRow(tool: tool)
                            .tag(SectionID.agentTool(tool.id))
                            .contextMenu {
                                Button("Reveal in Finder", systemImage: "folder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tool.home)])
                                }
                            }
                    }
                    if query.isEmpty {
                        SidebarTile(title: "Worktrees", subtitle: worktreeSubtitle, art: .worktrees)
                            .badge(store.leftOverWorktrees.count)
                            .tag(AgentStore.worktreesID)
                        SidebarTile(title: "Shell Startup", subtitle: "Lines tools added to ~/.zshrc", art: .shell)
                            .tag(AgentStore.shellID)
                    }
                }
            }
            if query.isEmpty {
                Section("Login Items") {
                    HStack(spacing: 10) {
                        SectionIcon(art: .loginItems, size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Login & Background")
                            Text("Apps that open at login")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(AgentStore.loginItemsID)
                }
            }
            let system = store.systemRoutines(matching: query)
            if !system.isEmpty {
                Section("System") {
                    ForEach(system) { routine in
                        SystemRoutineRow(routine: routine)
                            .tag(routine.id)
                            .contextMenu {
                                Button("Show Plist in Finder", systemImage: "folder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([routine.definition.plistURL])
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if store.items.isEmpty && store.lastRefresh != nil {
                ContentUnavailableView("No Routines", systemImage: "sun.horizon", description: Text("Nothing in ~/Library/LaunchAgents yet."))
            } else if !query.isEmpty && store.groups(matching: query).isEmpty && store.cronJobs(matching: query).isEmpty && store.systemRoutines(matching: query).isEmpty && agentTools(matching: query).isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    private func agentTools(matching query: String) -> [AgentTool] {
        store.agentTools.filter { tool in
            query.isEmpty || tool.name.localizedCaseInsensitiveContains(query) || tool.items.contains { $0.name.localizedCaseInsensitiveContains(query) }
        }
    }

    private var worktreeSubtitle: String {
        let reclaimable = store.reclaimableKilobytes
        if reclaimable > 0 { return "\(WorktreeFormat.size(reclaimable)) reclaimable" }
        let count = store.worktrees.count
        return count == 0 ? "Git worktrees in your code folders" : (count == 1 ? "1 worktree" : "\(count) worktrees")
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
    /// The confirmation lives in the main window, so the menu bar leaves Delete out.
    var allowsDelete = true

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
        if allowsDelete && store.canDelete(item) {
            Divider()
            Button("Delete Routine…", systemImage: "trash", role: .destructive) {
                store.selection = item.id
                store.pendingDeletion = item
            }
        }
    }
}

/// A sidebar row for a section: a tile, a title and a one-line description.
struct SidebarTile: View {
    let title: String
    let subtitle: String
    let art: SectionArt

    var body: some View {
        HStack(spacing: 10) {
            SectionIcon(art: art, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.interpolate)
            }
        }
        .padding(.vertical, 3)
    }
}

/// The search field at the top of the glass sidebar.
struct SidebarSearchField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(.primary.opacity(isFocused ? 0.09 : 0.06), in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
        .background {
            // Command-F reaches the field from anywhere in the window.
            Button("Find") { isFocused = true }
                .keyboardShortcut("f")
                .hidden()
        }
    }
}

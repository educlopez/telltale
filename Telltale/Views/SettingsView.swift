import ServiceManagement
import SwiftUI

/// The pages of Settings, listed in its sidebar.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, interface, notifications, agents, ai, about

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .interface: "Interface"
        case .notifications: "Notifications"
        case .agents: "Agents"
        case .ai: "AI"
        case .about: "About"
        }
    }

    var art: SectionArt {
        switch self {
        case .general: .general
        case .interface: .interface
        case .notifications: .notifications
        case .agents: .agents
        case .ai: .ai
        case .about: .about
        }
    }
}

struct SettingsView: View {
    @Bindable var store: AgentStore
    @Bindable var updater: Updater
    @State private var page: SettingsPage? = SettingsView.initialPage
    @AppStorage(ScrollBarStyle.key) private var scrollBars: ScrollBarStyle = .thin

    private static var initialPage: SettingsPage {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--settings"), index + 1 < arguments.count,
           let page = SettingsPage(rawValue: arguments[index + 1]) { return page }
        #endif
        return .general
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                status
                    .selectionDisabled()
                    .listRowSeparator(.hidden)
                Section { rows(.general, .interface) }
                Section { rows(.notifications, .agents, .ai) }
                Section { rows(.about) }
            }
            .navigationSplitViewColumnWidth(230)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .navigationTitle(page?.title ?? "Settings")
        }
        .frame(width: 780, height: 600)
        .background { ScrollerStyler(style: scrollBars, revision: page) }
    }

    @ViewBuilder
    private func rows(_ pages: SettingsPage...) -> some View {
        ForEach(pages) { page in
            Label { Text(page.title) } icon: { SectionIcon(art: page.art, size: 22) }
                .tag(page)
        }
    }

    /// The app and how it is doing, at the top of the sidebar.
    private var status: some View {
        HStack(spacing: 10) {
            AppIconImage()
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("Telltale").font(.headline)
                Text(statusLine)
                    .font(.subheadline)
                    .foregroundStyle(store.attentionCount > 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.interpolate)
            }
        }
        .padding(.vertical, 6)
    }

    private var statusLine: String {
        if store.attentionCount > 0 {
            return store.attentionCount == 1 ? "1 needs attention" : "\(store.attentionCount) need attention"
        }
        let count = store.myItems.count
        return count == 1 ? "Watching 1 routine" : "Watching \(count) routines"
    }

    @ViewBuilder
    private var detail: some View {
        switch page ?? .general {
        case .general: GeneralSettings(store: store, updater: updater)
        case .interface: InterfaceSettings(store: store)
        case .notifications: NotificationSettings(store: store)
        case .agents: AgentsSettings(store: store)
        case .ai: AISettings(store: store)
        case .about: AboutSettings()
        }
    }
}

private struct GeneralSettings: View {
    @Bindable var store: AgentStore
    @Bindable var updater: Updater
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            } footer: {
                Text("Telltale lives in the menu bar and checks your routines every 30 seconds.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Show jobs running longer than", selection: $store.longJobMinutes) {
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                    Text("4 hours").tag(240)
                }
            } header: {
                Text("Running Now")
            }
            Section {
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                LabeledContent("Updates") {
                    CheckForUpdatesButton(updater: updater)
                }
            }
            Section {
                LabeledContent("Schedule backups") {
                    Button("Show in Finder") {
                        let url = URL.applicationSupportDirectory.appending(path: "Telltale/Backups")
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    }
                }
            } footer: {
                Text("Before Telltale changes a schedule, it saves a copy of the plist here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AgentsSettings: View {
    @Bindable var store: AgentStore

    var body: some View {
        Form {
            Section {
                ForEach(store.codeFolders, id: \.self) { folder in
                    HStack {
                        Label(WorktreeFormat.path(folder), systemImage: "folder")
                        Spacer()
                        Button {
                            store.codeFolders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(WorktreeFormat.path(folder))")
                        .help("Stop looking in this folder")
                    }
                }
                Button("Add Folder…") { addFolder() }
            } header: {
                Text("Code Folders")
            } footer: {
                Text("Telltale looks for git worktrees in these folders, up to four levels deep. It skips node_modules, Library and hidden folders.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        guard panel.runModal() == .OK, let url = panel.url, !store.codeFolders.contains(url.path) else { return }
        store.codeFolders.append(url.path)
        Task { await store.refreshWorktrees() }
    }
}

/// AI through a coding-agent CLI the user already has. Off until turned on.
private struct AISettings: View {
    @Bindable var store: AgentStore

    private var detected: [DetectedCLI] { store.aiCLIs ?? [] }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $store.aiEnabled) {
                    Text("Use AI through a command-line tool")
                    Text("Explain routines, diagnose failures, draft new routines and suggest what to clean up.")
                }
                .disabled(detected.isEmpty && !store.aiEnabled)
                Picker("Provider", selection: $store.aiProvider) {
                    if store.aiProvider == nil {
                        Text("None").tag(AIProvider?.none)
                    }
                    ForEach(detected) { cli in
                        Text(cli.displayName).tag(Optional(cli.provider))
                    }
                }
                .disabled(!store.aiEnabled || detected.isEmpty)
            } footer: {
                Text(privacyNote)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                ForEach(AIProvider.allCases) { provider in
                    LabeledContent {
                        if let cli = detected.first(where: { $0.provider == provider }) {
                            Text(cli.version.map { "\($0) · \(WorktreeFormat.path(cli.path))" } ?? WorktreeFormat.path(cli.path))
                                .font(.callout.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(cli.path)
                        } else if store.aiCLIs == nil {
                            Text("Not checked").foregroundStyle(.secondary)
                        } else {
                            Label("Not found", systemImage: "minus.circle")
                                .foregroundStyle(.secondary)
                        }
                    } label: {
                        Label {
                            Text(provider.title)
                        } icon: {
                            if let brand = provider.brand { BrandTile(brand: brand, size: 20) }
                        }
                    }
                }
                HStack {
                    if store.isDetectingAI {
                        ProgressView().controlSize(.small)
                        Text("Looking…").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check Again") { Task { await store.detectAI() } }
                        .disabled(store.isDetectingAI)
                }
            } header: {
                Text("Command-Line Tools")
            } footer: {
                Text("Telltale has no model of its own. It runs a tool you installed, in an empty folder, with its tools and your settings for it turned off.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { if store.aiCLIs == nil { await store.detectAI() } }
    }

    private var privacyNote: String {
        let provider = store.aiProvider
        let tool = provider?.title ?? "the tool you pick"
        let company = provider.map { " (\($0.company))" } ?? ""
        return "Nothing is sent until you ask. Explain and Diagnose send the routine’s plist, its last \(AIPrompt.logLines) log lines and its exit code to \(tool), which sends them to its provider\(company). Values that look like secrets are hidden first. The AI never changes anything: you review every answer."
    }
}

private struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        VStack(spacing: 10) {
            AppIconImage()
                .frame(width: 96, height: 96)
            Text("Telltale").font(.title2.weight(.semibold))
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("See and manage the routines on your Mac, and what your coding agents set up.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("github.com/educlopez/telltale", destination: URL(string: "https://github.com/educlopez/telltale")!)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

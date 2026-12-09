import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AgentStore
    @Bindable var updater: Updater

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettings(store: store, updater: updater)
            }
            Tab("Agents", systemImage: "cpu") {
                AgentsSettings(store: store)
            }
            Tab("AI", systemImage: "sparkles") {
                AISettings(store: store)
            }
            Tab("About", systemImage: "info.circle") {
                AboutSettings()
            }
        }
        .scenePadding()
        .frame(width: 480)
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
                Toggle("Notify me when a routine fails", isOn: $store.notifyOnFailure)
                    .onChange(of: store.notifyOnFailure) { _, enabled in
                        if enabled { Task { await store.requestNotificationPermission() } }
                    }
                Toggle("Show routines installed by apps", isOn: $store.showThirdParty)
                Toggle(isOn: $store.showSystem) {
                    Text("Show system routines")
                    Text("Agents and daemons in /Library, shown read-only.")
                }
            }
            Section {
                Picker("Show jobs running longer than", selection: $store.longJobMinutes) {
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                    Text("4 hours").tag(240)
                }
                Toggle(isOn: $store.warnAboutBrowsers) {
                    Text("Warn about headless browsers in the menu bar")
                    Text("When one has been up for 30 minutes or keeps the display awake.")
                }
                Toggle("Notify me about headless browsers", isOn: $store.notifyAboutBrowsers)
                    .onChange(of: store.notifyAboutBrowsers) { _, enabled in
                        if enabled { Task { await store.requestNotificationPermission() } }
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
        .fixedSize(horizontal: false, vertical: true)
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
            Section {
                Toggle("Notify me about new hooks", isOn: $store.notifyNewHooks)
                Toggle("Notify me about new routines", isOn: $store.notifyNewLaunchAgents)
                Toggle("Notify me about new MCP servers", isOn: $store.notifyNewMCPServers)
            } header: {
                Text("Activity")
            } footer: {
                Text("When an agent or an installer adds one, Telltale tells you on its next check.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onChange(of: store.notifyNewHooks || store.notifyNewLaunchAgents || store.notifyNewMCPServers) { _, enabled in
                if enabled { Task { await store.requestNotificationPermission() } }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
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
                    LabeledContent(provider.title) {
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
        .fixedSize(horizontal: false, vertical: true)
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
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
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

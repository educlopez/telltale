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
            Text("See and manage the launchd routines on your Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("github.com/educlopez/telltale", destination: URL(string: "https://github.com/educlopez/telltale")!)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

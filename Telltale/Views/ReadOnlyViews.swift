import SwiftUI

// MARK: Cron

extension CronJob {
    /// What the job does when its name says so; otherwise a terminal on grey.
    var glyph: RoutineGlyph {
        RoutineGlyph.match(label: "cron.job.\(displayName)", target: program) ?? RoutineGlyph(symbol: "terminal.fill", hue: .gray)
    }
}

struct CronIcon: View {
    let job: CronJob
    var size: CGFloat = 28

    var body: some View {
        if let brand = job.brand {
            BrandTile(brand: brand, size: size)
        } else {
            NeutralTile(symbol: job.glyph.symbol, size: size)
        }
    }
}

struct CronRow: View {
    let job: CronJob

    var body: some View {
        HStack(spacing: 10) {
            CronIcon(job: job)
            VStack(alignment: .leading, spacing: 1) {
                Text(job.displayName).lineLimit(1)
                Text(ScheduleDescription.describe(job.schedule))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

/// A crontab line, read-only: what it runs, when, and the next runs.
struct CronDetailView: View {
    let job: CronJob
    var store: AgentStore?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    CronIcon(job: job, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(job.displayName)
                            .font(.title2.weight(.semibold))
                        Text("Line \(job.line) of your crontab")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ReadOnlyBadge(title: "Cron")
                }
                .padding(.vertical, 6)
            }
            Section("Schedule") {
                LabeledContent("Runs") {
                    Text(ScheduleDescription.describe(job.schedule))
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Expression") {
                    Text(job.expression)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
                let upcoming = job.schedule.nextRuns()
                if !upcoming.isEmpty {
                    LabeledContent("Next") {
                        VStack(alignment: .trailing, spacing: 2) {
                            ForEach(upcoming, id: \.self) { date in
                                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour(.defaultDigits(amPM: .abbreviated)).minute()))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
            Section {
                Text(job.command)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } header: {
                Text("Command")
            } footer: {
                Text("Telltale shows cron jobs but doesn’t change them. Edit them with crontab -e.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(job.displayName)
        .navigationSubtitle(ScheduleDescription.describe(job.schedule))
        .toolbar {
            if let store, store.aiAvailable {
                ToolbarItem {
                    ExplainButton(store: store) { store.explain(job) }
                }
            }
        }
    }
}

/// A grey capsule for things Telltale shows but does not manage.
struct ReadOnlyBadge: View {
    let title: LocalizedStringKey

    var body: some View {
        Label(title, systemImage: "lock.fill")
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)
    }
}

// MARK: System routines

extension SystemRoutine {
    var health: AgentHealth? {
        guard let status else { return nil }
        return AgentItem(definition: definition, status: status, isDisabled: false).health
    }

    var subtitle: String {
        guard kind == .agent, let health else { return kind == .daemon ? "Daemon" : "Agent" }
        return "Agent · \(health.title)"
    }
}

struct SystemRoutineRow: View {
    let routine: SystemRoutine

    var body: some View {
        HStack(spacing: 10) {
            AgentIcon(definition: routine.definition)
            VStack(alignment: .leading, spacing: 1) {
                Text(routine.definition.displayName).lineLimit(1)
                Text(routine.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

/// An agent or daemon from /Library, read-only.
struct SystemRoutineView: View {
    let routine: SystemRoutine
    var store: AgentStore?
    private var definition: AgentDefinition { routine.definition }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    AgentIcon(definition: definition, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(definition.displayName)
                            .font(.title2.weight(.semibold))
                        Text(definition.label)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    if let health = routine.health {
                        StatusBadge(health: health)
                    } else {
                        ReadOnlyBadge(title: "Daemon")
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                LabeledContent("Kind") {
                    Text(routine.kind == .agent ? "Agent for every user" : "Daemon, runs as root")
                }
                if let status = routine.status {
                    LabeledContent("Last Result") {
                        if let code = status.lastExitCode {
                            Text(code == 0 ? "Success" : "Exit code \(code)")
                                .foregroundStyle(code == 0 ? Color.primary : Color.red)
                        } else {
                            Text(status.isRunning ? "Running now" : status.isLoaded ? "Hasn’t finished a run yet" : "Not loaded")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let runs = status.runs {
                        LabeledContent("Runs Since Login") { Text(runs, format: .number).monospacedDigit() }
                    }
                }
            } header: {
                Text("Status")
            } footer: {
                if routine.kind == .daemon {
                    Text("Daemons run outside your session. Telltale shows their plist only.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Schedule") {
                LabeledContent("Runs") {
                    Text(ScheduleDescription.describe(definition.triggers))
                        .multilineTextAlignment(.trailing)
                }
            }
            Section {
                PathRow(title: "Runs", path: definition.target)
                PathRow(title: "Property List", path: definition.plistURL.path)
                ForEach(definition.logPaths, id: \.self) { path in
                    PathRow(title: path == definition.stderrPath && path != definition.stdoutPath ? "Error Log" : "Output Log", path: path)
                }
            } header: {
                Text("Program")
            } footer: {
                Text("System routines belong to the apps that installed them. Telltale doesn’t change them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(definition.displayName)
        .navigationSubtitle(routine.kind == .agent ? "System Agent" : "System Daemon")
        .toolbar {
            if let store, store.aiAvailable {
                ToolbarItem {
                    ExplainButton(store: store) { store.explain(routine) }
                }
            }
        }
    }
}

// MARK: Login items

/// Login and background items, as System Settings lists them. Read-only, and read only when asked.
struct LoginItemsView: View {
    let store: AgentStore

    var body: some View {
        Group {
            if let items = store.backgroundItems {
                list(items)
            } else if let error = store.backgroundItemsError {
                ContentUnavailableView {
                    Label("Couldn’t Read Login Items", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    settingsButton
                    Button("Try Again") { Task { await store.loadBackgroundItems() } }
                }
            } else if store.isLoadingBackgroundItems {
                ProgressView("Waiting for macOS to share the list…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Login Items", systemImage: "person.badge.clock")
                } description: {
                    Text("See the apps that open at login and the items allowed to run in the background. Telltale reads the same list System Settings shows, with sfltool. macOS asks for your administrator password to share it. Telltale doesn’t change anything.")
                } actions: {
                    Button("Show Login Items…") { Task { await store.loadBackgroundItems() } }
                        .buttonStyle(.borderedProminent)
                    settingsButton
                }
            }
        }
        .navigationTitle("Login Items")
        .toolbar {
            if store.backgroundItems != nil {
                ToolbarItem {
                    Button { Task { await store.loadBackgroundItems() } } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    .help("Read the list again")
                }
            }
        }
    }

    private var settingsButton: some View {
        Button("Open Login Items Settings…") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
        }
    }

    private func list(_ items: [BackgroundItem]) -> some View {
        let openAtLogin = items.filter(\.opensAtLogin).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        let background = items.filter { $0.kind != .app }.sorted { ($0.parentName ?? $0.displayName).localizedStandardCompare($1.parentName ?? $1.displayName) == .orderedAscending }
        return Form {
            Section {
                if openAtLogin.isEmpty {
                    Text("No apps open at login.").foregroundStyle(.secondary)
                }
                ForEach(openAtLogin) { BackgroundItemRow(item: $0, showsState: false) }
            } header: {
                Text("Open at Login")
            }
            Section {
                if background.isEmpty {
                    Text("Nothing is allowed in the background.").foregroundStyle(.secondary)
                }
                ForEach(background) { BackgroundItemRow(item: $0, showsState: true) }
            } header: {
                Text("Allowed in the Background")
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Read with sfltool dumpbtm. To change these, use System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    settingsButton
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct BackgroundItemRow: View {
    let item: BackgroundItem
    let showsState: Bool

    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayName).lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.path ?? "")
            }
            Spacer()
            if showsState {
                Label {
                    Text(item.isEnabled ? "Allowed" : "Not Allowed").foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: item.isEnabled ? "checkmark.circle.fill" : "minus.circle.fill")
                        .foregroundStyle(item.isEnabled ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                }
            }
        }
        .font(.callout)
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts: [String] = [item.kind.title]
        if let parent = item.parentName, parent != item.displayName { parts.append(parent) }
        if let path = item.path { parts.append((path as NSString).abbreviatingWithTildeInPath) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var icon: some View {
        // A helper that is gone falls back to the icon of the app that installed it.
        if let path = [item.iconPath, item.parentPath].compactMap(\.self).first(where: { FileManager.default.fileExists(atPath: $0) }) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
        } else {
            GlyphTile(symbol: item.kind == .daemon ? "gearshape.2.fill" : "gearshape.fill", tint: .gray, size: 28)
        }
    }
}

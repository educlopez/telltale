import SwiftUI

/// One routine, laid out like a System Settings pane: a header, then grouped sections.
struct AgentDetailView: View {
    let store: AgentStore
    let item: AgentItem
    @State private var editingSchedule = false

    private var definition: AgentDefinition { item.definition }
    private var isBusy: Bool { store.busy.contains(item.id) }
    private var isEditable: Bool { definition.origin == .script }

    var body: some View {
        Form {
            Section {
                header
            }
            if case .broken(let reason) = item.health {
                brokenSection(reason)
            }
            statusSection
            if store.aiAvailable && item.health.needsAttention {
                diagnoseSection
            }
            HistorySection(records: store.history(for: item))
            scheduleSection
            programSection
            Section {
                LogPane(item: item)
            } header: {
                Text("Log")
            }
            if store.canDelete(item) {
                Section {
                    HStack {
                        Text("Stops the routine and moves its plist to the Trash.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Delete Routine…", role: .destructive) { store.pendingDeletion = item }
                            .disabled(isBusy)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) {
            // A wash of the routine's own colour behind the header, fading into the window.
            ZStack(alignment: .top) {
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(colors: [definition.tint.opacity(0.16), definition.tint.opacity(0.04), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 280)
            }
            .ignoresSafeArea()
        }
        .navigationTitle(definition.displayName)
        .navigationSubtitle(ScheduleDescription.describe(definition.triggers))
        .toolbar { actions }
        .sheet(isPresented: $editingSchedule) {
            ScheduleEditor(item: item) { triggers in
                Task { await store.saveSchedule(triggers, for: item) }
            }
        }
        .animation(.smooth, value: item)
    }

    // MARK: Sections

    private var header: some View {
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
            StatusBadge(health: item.health)
        }
        .padding(.vertical, 6)
    }

    private func brokenSection(_ reason: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("launchd can’t start this routine")
                        .font(.headline)
                    Text(reason)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("Reinstall the app or script that owns it, or fix the path in its plist.")
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.bounce, options: .nonRepeating)
            }
        }
    }

    private var diagnoseSection: some View {
        Section {
            HStack {
                Text("Ask \(store.aiProviderTitle) for the likely cause and a fix. It sends the plist, the exit code and the last \(AIPrompt.logLines) log lines, with secrets hidden.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Diagnose…") { store.diagnose(item) }
                    .disabled(store.aiRequest?.state == .running)
            }
        }
    }

    private var statusSection: some View {
        Section("Status") {
            LabeledContent("Last Result") {
                if let code = item.status.lastExitCode {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(code == 0 ? "Success" : "Exit code \(code)")
                            .foregroundStyle(code == 0 ? Color.primary : Color.red)
                        if code != 0 {
                            Text(ExitCodeExplanation.explain(code))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } else if let signal = item.status.lastSignal {
                    Text("Killed by \(signal)").foregroundStyle(.red)
                } else {
                    Text(item.status.isRunning ? "Running now" : item.status.isLoaded ? "Hasn’t finished a run yet" : "Not loaded")
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent("Last Activity") {
                TimelineView(.everyMinute) { _ in
                    if let last = item.lastActivity {
                        Text(last.formatted(.relative(presentation: .named)))
                            .help(last.formatted(date: .complete, time: .standard))
                    } else {
                        Text("Never").foregroundStyle(.secondary)
                    }
                }
            }
            if let runs = item.status.runs {
                LabeledContent("Runs Since Login") {
                    Text(runs, format: .number)
                        .contentTransition(.numericText(value: Double(runs)))
                        .monospacedDigit()
                }
            }
        }
    }

    private var scheduleSection: some View {
        Section {
            LabeledContent("Runs") {
                Text(ScheduleDescription.describe(definition.triggers))
                    .multilineTextAlignment(.trailing)
            }
            let upcoming = item.health == .off ? [] : definition.triggers.nextRuns()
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
        } header: {
            HStack {
                Text("Schedule")
                Spacer()
                Button("Edit Schedule…") { editingSchedule = true }
                    .buttonStyle(.link)
                    .disabled(!isEditable || isBusy)
                    .help(isEditable ? "Change when this routine runs" : "Routines that apps install are managed by the app")
            }
        }
    }

    private var programSection: some View {
        Section("Program") {
            PathRow(title: "Runs", path: definition.target)
            PathRow(title: "Property List", path: definition.plistURL.path)
            ForEach(definition.logPaths, id: \.self) { path in
                PathRow(title: path == definition.stderrPath && path != definition.stdoutPath ? "Error Log" : "Output Log", path: path)
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarItemGroup {
            if item.status.isRunning {
                Button { Task { await store.stop(item) } } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .help("Stop the running routine")
            } else {
                Button { Task { await store.runNow(item) } } label: {
                    Label("Run Now", systemImage: "play.fill")
                        .symbolEffect(.bounce, value: item.status.runs)
                }
                .disabled(item.health == .off || isBusy)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .help("Run this routine now, outside its schedule")
            }
            Button { editingSchedule = true } label: {
                Label("Edit Schedule", systemImage: "calendar.badge.clock")
            }
            .disabled(!isEditable || isBusy)
            .keyboardShortcut("e")
            .help("Change when this routine runs")
        }
        if store.aiAvailable {
            ToolbarItem {
                ExplainButton(store: store) { store.explain(item) }
            }
        }
        ToolbarItem {
            Toggle(isOn: Binding(
                get: { item.health != .off },
                set: { enabled in Task { await store.setEnabled(enabled, item) } }
            )) {
                Label(item.health == .off ? "Turn On" : "Turn Off", systemImage: "power")
            }
            .disabled(isBusy || definition.disabledInPlist)
            .help(item.health == .off ? "Turn this routine on" : "Turn this routine off. It stays off after a restart.")
        }
    }
}

/// A path with a button that reveals it in Finder, truncated in the middle like Finder does.
struct PathRow: View {
    let title: String
    let path: String

    private var exists: Bool { FileManager.default.fileExists(atPath: path) }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .font(.callout.monospaced())
                    .foregroundStyle(exists ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(path)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } label: {
                    Image(systemName: "arrow.forward.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(!exists)
                .accessibilityLabel("Show \(title) in Finder")
                .help(exists ? "Show in Finder" : "This file doesn’t exist")
            }
        }
    }
}

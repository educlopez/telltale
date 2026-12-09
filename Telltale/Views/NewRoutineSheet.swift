import SwiftUI
import UniformTypeIdentifiers

/// Creates a routine: a name, what to run, when to run it. Writes the plist and loads it on Create.
struct NewRoutineSheet: View {
    let takenLabels: Set<String>
    let logDirectory: URL
    let agentsDirectory: URL
    /// The AI provider's name, when Settings > AI is on.
    let providerTitle: String?
    /// Turns a description into fields for review. Nil hides the Describe It section.
    let describe: ((String) async throws -> RoutineSuggestion)?
    let onCreate: (RoutineDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    enum Source: String, CaseIterable, Identifiable {
        case file, command
        var id: Self { self }
        var title: String { self == .file ? "Script or App" : "Command" }
    }

    @State private var name: String
    @State private var label: String
    @State private var labelEdited = false
    @State private var source: Source
    @State private var filePath: String
    @State private var command: String
    @State private var schedule: ScheduleDraft
    @State private var importing = false
    @State private var description = ""
    @State private var describeTask: Task<Void, Never>?
    @State private var describeError: String?
    @State private var filledByAI = false

    init(
        takenLabels: Set<String>, logDirectory: URL, agentsDirectory: URL,
        name: String = "", source: Source = .file, filePath: String = "", command: String = "",
        triggers: Triggers = Triggers(calendar: [CalendarSlot(minute: 0, hour: 9)]),
        providerTitle: String? = nil,
        describe: ((String) async throws -> RoutineSuggestion)? = nil,
        onCreate: @escaping (RoutineDraft) -> Void
    ) {
        self.takenLabels = takenLabels
        self.logDirectory = logDirectory
        self.agentsDirectory = agentsDirectory
        self.providerTitle = providerTitle
        self.describe = describe
        self.onCreate = onCreate
        _name = State(initialValue: name)
        _label = State(initialValue: name.isEmpty ? "" : RoutineLabel.suggested(for: name))
        _source = State(initialValue: source)
        _filePath = State(initialValue: filePath)
        _command = State(initialValue: command)
        _schedule = State(initialValue: ScheduleDraft(triggers: triggers))
    }

    private var draft: RoutineDraft {
        RoutineDraft(
            name: name.trimmingCharacters(in: .whitespaces),
            label: label.trimmingCharacters(in: .whitespaces),
            action: source == .file ? .file(filePath) : .command(command),
            triggers: schedule.triggers
        )
    }

    private var labelProblem: String? {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty || labelEdited else { return nil }
        return RoutineLabel.problem(with: draft.label, taken: takenLabels)
    }

    private var canCreate: Bool {
        !draft.name.isEmpty && RoutineLabel.problem(with: draft.label, taken: takenLabels) == nil && draft.actionProblem == nil && schedule.isValid
    }

    /// A stand-in definition so the icon and colour follow what the routine does as you type.
    private var preview: AgentDefinition {
        let arguments = draft.programArguments()
        return AgentDefinition(label: draft.label.isEmpty ? "com.user.new-routine" : draft.label, plistURL: URL(fileURLWithPath: "/dev/null"),
                               program: arguments.first ?? "", arguments: arguments, triggers: draft.triggers)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AgentIcon(definition: preview, size: 40)
                    .animation(.smooth, value: preview.symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text("New Routine").font(.headline)
                    Text(draft.name.isEmpty ? "Runs a script, an app or a command on a schedule." : draft.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding([.horizontal, .top], 20)

            Form {
                if describe != nil {
                    describeSection
                }
                nameSection
                runSection
                ScheduleFields(draft: $schedule, header: "When to Run", loadToggleTitle: "Also run at load", loadToggleDetail: "Runs once as soon as you create it, then at every login.")
            }
            .formStyle(.grouped)
            .animation(.smooth, value: schedule)
            .animation(.smooth, value: source)

            HStack {
                Label("Logs go to \((logDirectory.path as NSString).abbreviatingWithTildeInPath).", systemImage: "doc.text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create Routine") {
                    onCreate(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
            }
            .padding(20)
        }
        .frame(width: 560, height: 720)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { filePath = url.path }
        }
        .onDisappear { describeTask?.cancel() }
        .onChange(of: name) { _, newName in
            if !labelEdited { label = newName.trimmingCharacters(in: .whitespaces).isEmpty ? "" : RoutineLabel.suggested(for: newName) }
        }
    }

    // MARK: Sections

    private var isDescribing: Bool { describeTask != nil }

    private var describeSection: some View {
        Section {
            TextField("Describe it", text: $description, prompt: Text("Every weekday at 7:30, copy my Pictures folder to the backup disk"), axis: .vertical)
                .lineLimit(1...3)
                .disabled(isDescribing)
                .onSubmit(fillIn)
            HStack(spacing: 8) {
                if isDescribing {
                    ProgressView().controlSize(.small)
                    Text("Asking \(providerTitle ?? "AI")…").foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { describeTask?.cancel() }
                } else {
                    Spacer()
                    Button("Fill In Fields") { fillIn() }
                        .disabled(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        } header: {
            Text("Describe It")
        } footer: {
            Group {
                if let describeError {
                    Label(describeError, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                } else if filledByAI {
                    Label("Filled in by \(providerTitle ?? "AI"). Check every field before you create the routine.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(providerTitle ?? "AI") fills in the fields below for you to review. Only what you type here is sent.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .contentTransition(.interpolate)
        }
    }

    private func fillIn() {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let describe, !text.isEmpty, !isDescribing else { return }
        describeError = nil
        describeTask = Task {
            defer { describeTask = nil }
            do {
                apply(try await describe(text))
            } catch is CancellationError {
            } catch AIError.cancelled {
            } catch {
                describeError = error.localizedDescription
            }
        }
    }

    /// Fills the fields; nothing is created until the user presses Create Routine.
    private func apply(_ suggestion: RoutineSuggestion) {
        withAnimation(.smooth) {
            name = suggestion.name
            label = suggestion.label
            labelEdited = suggestion.label != RoutineLabel.suggested(for: suggestion.name)
            switch suggestion.action {
            case .command(let text):
                source = .command
                command = text
            case .file(let path):
                source = .file
                filePath = path
            }
            schedule = ScheduleDraft(triggers: suggestion.triggers)
            filledByAI = true
        }
    }

    private var nameSection: some View {
        Section {
            TextField("Name", text: $name, prompt: Text("Back Up Photos"))
            LabeledContent("Label") {
                TextField("Label", text: Binding(
                    get: { label },
                    set: { newLabel in
                        label = newLabel
                        labelEdited = newLabel != RoutineLabel.suggested(for: name)
                    }
                ), prompt: Text(RoutineLabel.suggested(for: "Back Up Photos")))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .font(.callout.monospaced())
            }
        } footer: {
            Group {
                if let labelProblem {
                    Label(labelProblem, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                } else if !draft.label.isEmpty {
                    Text("Saved as \((draft.plistURL(in: agentsDirectory).path as NSString).abbreviatingWithTildeInPath)")
                        .foregroundStyle(.secondary)
                } else {
                    Text("The label is how launchd knows the routine. Telltale makes one from the name.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .contentTransition(.interpolate)
        }
    }

    private var runSection: some View {
        Section {
            Picker("Run", selection: $source) {
                ForEach(Source.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch source {
            case .file:
                LabeledContent("File") {
                    HStack(spacing: 8) {
                        if filePath.isEmpty {
                            Text("None").foregroundStyle(.secondary)
                        } else {
                            Text((filePath as NSString).abbreviatingWithTildeInPath)
                                .font(.callout.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(filePath)
                        }
                        Button("Choose…") { importing = true }
                    }
                }
            case .command:
                LabeledContent("Command") {
                    TextField("Command", text: $command, prompt: Text("~/bin/backup.sh --quiet"), axis: .vertical)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .font(.callout.monospaced())
                        .lineLimit(1...4)
                }
            }
        } header: {
            Text("What to Run")
        } footer: {
            Group {
                if let problem = draft.actionProblem, source == .file ? !filePath.isEmpty : !command.isEmpty {
                    Label(problem, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                } else if source == .file {
                    Text("Scripts that aren’t executable run with zsh. Apps open, and launchd waits for them to quit.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Runs with /bin/zsh -lc, so your login shell’s PATH applies.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
    }
}

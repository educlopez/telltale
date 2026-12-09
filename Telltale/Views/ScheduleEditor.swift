import SwiftUI

/// One editable rule: a time on a set of weekdays. Becomes one launchd slot per weekday.
nonisolated struct ScheduleRule: Identifiable, Equatable, Sendable {
    var id = UUID()
    /// launchd weekdays (0 = Sunday). Empty means every day.
    var days: Set<Int> = []
    var hour = 9
    var minute = 0
}

nonisolated enum ScheduleMode: String, CaseIterable, Identifiable, Sendable {
    case calendar, interval, loginOnly
    var id: Self { self }
    var title: String {
        switch self {
        case .calendar: "At Set Times"
        case .interval: "Repeatedly"
        case .loginOnly: "At Login"
        }
    }
}

/// The editable state behind the schedule controls, shared by Edit Schedule and New Routine.
nonisolated struct ScheduleDraft: Equatable, Sendable {
    var mode: ScheduleMode
    var rules: [ScheduleRule]
    var intervalValue: Int
    var intervalUnit: Int
    var runAtLoad: Bool
    /// The schedule uses days of the month, which the editor cannot show.
    let isAdvanced: Bool

    init(triggers: Triggers) {
        let parsed = ScheduleRules.rules(from: triggers.calendar)
        isAdvanced = parsed == nil
        rules = (parsed?.isEmpty == false ? parsed : nil) ?? [ScheduleRule()]
        runAtLoad = triggers.runAtLoad
        let seconds = triggers.interval ?? 3600
        let unit = seconds % 3600 == 0 ? 3600 : 60
        intervalUnit = unit
        intervalValue = max(1, seconds / unit)
        mode = !triggers.calendar.isEmpty ? .calendar : triggers.interval != nil ? .interval : triggers.runAtLoad ? .loginOnly : .calendar
    }

    var triggers: Triggers {
        switch mode {
        case .calendar: Triggers(calendar: ScheduleRules.slots(from: rules), runAtLoad: runAtLoad)
        case .interval: Triggers(interval: intervalValue * intervalUnit, runAtLoad: runAtLoad)
        case .loginOnly: Triggers(runAtLoad: true)
        }
    }

    var isValid: Bool { !(mode == .calendar && rules.isEmpty) && intervalValue > 0 }
}

nonisolated enum ScheduleRules {
    /// Groups slots by time, so "Monday–Friday 8:00" edits as one rule.
    static func rules(from slots: [CalendarSlot]) -> [ScheduleRule]? {
        guard slots.allSatisfy({ $0.hour != nil && $0.day == nil && $0.month == nil }) else { return nil }
        var byTime: [Int: Set<Int>] = [:]
        var everyDay = Set<Int>()
        for slot in slots {
            let key = slot.hour! * 60 + (slot.minute ?? 0)
            if let weekday = slot.weekday { byTime[key, default: []].insert(weekday) } else { everyDay.insert(key) }
        }
        let daily = everyDay.map { ScheduleRule(days: [], hour: $0 / 60, minute: $0 % 60) }
        let weekly = byTime.filter { !everyDay.contains($0.key) }.map { ScheduleRule(days: $0.value, hour: $0.key / 60, minute: $0.key % 60) }
        return (daily + weekly).sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }

    static func slots(from rules: [ScheduleRule]) -> [CalendarSlot] {
        rules.flatMap { rule in
            rule.days.isEmpty || rule.days.count == 7
                ? [CalendarSlot(minute: rule.minute, hour: rule.hour)]
                : rule.days.sorted().map { CalendarSlot(minute: rule.minute, hour: rule.hour, weekday: $0) }
        }
        .uniqued()
    }
}

struct ScheduleEditor: View {
    let item: AgentItem
    let onSave: (Triggers) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ScheduleDraft

    init(item: AgentItem, onSave: @escaping (Triggers) -> Void) {
        self.item = item
        self.onSave = onSave
        _draft = State(initialValue: ScheduleDraft(triggers: item.definition.triggers))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AgentIcon(definition: item.definition, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit Schedule").font(.headline)
                    Text(item.definition.displayName).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding([.horizontal, .top], 20)

            Form {
                ScheduleFields(draft: $draft)
            }
            .formStyle(.grouped)
            .animation(.smooth, value: draft)

            HStack {
                Label("The current plist is backed up before saving.", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(draft.triggers)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.triggers == item.definition.triggers || !draft.isValid)
            }
            .padding(20)
        }
        .frame(width: 520, height: 560)
    }
}

/// The schedule sections of a form: the mode picker, its controls, the login toggle and a preview of the next runs.
struct ScheduleFields: View {
    @Binding var draft: ScheduleDraft
    var header: LocalizedStringKey?
    var loadToggleTitle: LocalizedStringKey = "Also run at login"
    var loadToggleDetail: LocalizedStringKey?

    var body: some View {
        Section {
            Picker("Run", selection: $draft.mode.animation(.smooth)) {
                ForEach(ScheduleMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            if let header { Text(header) }
        }

        switch draft.mode {
        case .calendar: calendarSection
        case .interval: intervalSection
        case .loginOnly:
            Section {
                Text("Runs once each time you log in.")
                    .foregroundStyle(.secondary)
            }
        }

        if draft.mode != .loginOnly {
            Section {
                Toggle(isOn: $draft.runAtLoad) {
                    Text(loadToggleTitle)
                    if let loadToggleDetail { Text(loadToggleDetail) }
                }
            }
        }

        Section("Preview") {
            Text(ScheduleDescription.describe(draft.triggers))
                .contentTransition(.interpolate)
            let next = draft.triggers.nextRuns(count: 3)
            if !next.isEmpty {
                ForEach(next, id: \.self) { date in
                    Text(date.formatted(.dateTime.weekday(.wide).month().day().hour(.defaultDigits(amPM: .abbreviated)).minute()))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    private var calendarSection: some View {
        Section {
            if draft.isAdvanced {
                Label("This schedule uses days of the month. Saving replaces it with the times below.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            ForEach($draft.rules) { $rule in
                RuleRow(rule: $rule, canDelete: draft.rules.count > 1) {
                    withAnimation(.smooth) { draft.rules.removeAll { $0.id == rule.id } }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Button("Add Time", systemImage: "plus") {
                withAnimation(.smooth) {
                    draft.rules.append(ScheduleRule(days: draft.rules.last?.days ?? [], hour: min(23, (draft.rules.last?.hour ?? 8) + 1)))
                }
            }
            .buttonStyle(.borderless)
        }
    }

    private var intervalSection: some View {
        Section {
            LabeledContent("Every") {
                HStack(spacing: 8) {
                    TextField("Every", value: $draft.intervalValue, format: .number)
                        .labelsHidden()
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Stepper("Every", value: $draft.intervalValue, in: 1...999)
                        .labelsHidden()
                    Picker("Unit", selection: $draft.intervalUnit) {
                        Text(draft.intervalValue == 1 ? "minute" : "minutes").tag(60)
                        Text(draft.intervalValue == 1 ? "hour" : "hours").tag(3600)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        } footer: {
            Text("launchd counts the interval from when the routine loads, not from a fixed time.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// A time plus the days it applies to, in the style of the Clock app's alarm days.
private struct RuleRow: View {
    @Binding var rule: ScheduleRule
    let canDelete: Bool
    let onDelete: () -> Void

    /// Starts on the locale's first weekday, like Calendar does.
    private var order: [Int] {
        let first = Calendar.current.firstWeekday - 1
        return (0..<7).map { (first + $0) % 7 }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(from: DateComponents(hour: rule.hour, minute: rule.minute)) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            rule.hour = parts.hour ?? 0
            rule.minute = parts.minute ?? 0
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.stepperField)
            HStack(spacing: 5) {
                ForEach(order, id: \.self) { day in
                    DayToggle(
                        initial: ScheduleDescription.weekdayInitials[day],
                        name: ScheduleDescription.weekdayNames[day],
                        isOn: rule.days.isEmpty || rule.days.contains(day)
                    ) { toggle(day) }
                }
            }
            Spacer(minLength: 0)
            if canDelete {
                Button("Remove", systemImage: "minus.circle.fill", action: onDelete)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove this time")
            }
        }
    }

    private func toggle(_ day: Int) {
        var days = rule.days.isEmpty ? Set(0...6) : rule.days
        if days.contains(day) { days.remove(day) } else { days.insert(day) }
        guard !days.isEmpty else { return }
        withAnimation(.snappy(duration: 0.2)) {
            rule.days = days.count == 7 ? [] : days
        }
    }
}

/// A round day button: filled with the accent colour when the day is on.
private struct DayToggle: View {
    let initial: String
    let name: String
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(initial)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background {
                    Circle().fill(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary))
                }
                .overlay {
                    Circle().strokeBorder(.primary.opacity(hovering && !isOn ? 0.15 : 0), lineWidth: 1)
                }
                .scaleEffect(isOn ? 1 : 0.94)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(name)
    }
}

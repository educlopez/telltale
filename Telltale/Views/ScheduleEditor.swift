import SwiftUI

/// One editable rule: a time on a set of weekdays. Becomes one launchd slot per weekday.
nonisolated struct ScheduleRule: Identifiable, Equatable, Sendable {
    var id = UUID()
    /// launchd weekdays (0 = Sunday). Empty means every day.
    var days: Set<Int> = []
    var hour = 9
    var minute = 0
}

enum ScheduleMode: String, CaseIterable, Identifiable {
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

    @State private var mode: ScheduleMode
    @State private var rules: [ScheduleRule]
    @State private var intervalValue: Int
    @State private var intervalUnit: Int
    @State private var runAtLoad: Bool
    private let isAdvanced: Bool

    init(item: AgentItem, onSave: @escaping (Triggers) -> Void) {
        self.item = item
        self.onSave = onSave
        let triggers = item.definition.triggers
        let parsed = ScheduleRules.rules(from: triggers.calendar)
        isAdvanced = parsed == nil
        _rules = State(initialValue: (parsed?.isEmpty == false ? parsed : nil) ?? [ScheduleRule()])
        _runAtLoad = State(initialValue: triggers.runAtLoad)
        let seconds = triggers.interval ?? 3600
        let unit = seconds % 3600 == 0 ? 3600 : 60
        _intervalUnit = State(initialValue: unit)
        _intervalValue = State(initialValue: max(1, seconds / unit))
        _mode = State(initialValue: !triggers.calendar.isEmpty ? .calendar : triggers.interval != nil ? .interval : triggers.runAtLoad ? .loginOnly : .calendar)
    }

    private var draft: Triggers {
        switch mode {
        case .calendar: Triggers(calendar: ScheduleRules.slots(from: rules), runAtLoad: runAtLoad)
        case .interval: Triggers(interval: intervalValue * intervalUnit, runAtLoad: runAtLoad)
        case .loginOnly: Triggers(runAtLoad: true)
        }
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
                Section {
                    Picker("Run", selection: $mode.animation(.smooth)) {
                        ForEach(ScheduleMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                switch mode {
                case .calendar: calendarSection
                case .interval: intervalSection
                case .loginOnly:
                    Section {
                        Text("Runs once each time you log in.")
                            .foregroundStyle(.secondary)
                    }
                }

                if mode != .loginOnly {
                    Section {
                        Toggle("Also run at login", isOn: $runAtLoad)
                    }
                }

                Section("Preview") {
                    Text(ScheduleDescription.describe(draft))
                        .contentTransition(.interpolate)
                    let next = draft.nextRuns(count: 3)
                    if !next.isEmpty {
                        ForEach(next, id: \.self) { date in
                            Text(date.formatted(.dateTime.weekday(.wide).month().day().hour(.defaultDigits(amPM: .abbreviated)).minute()))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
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
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft == item.definition.triggers || (mode == .calendar && rules.isEmpty))
            }
            .padding(20)
        }
        .frame(width: 520, height: 560)
    }

    private var calendarSection: some View {
        Section {
            if isAdvanced {
                Label("This schedule uses days of the month. Saving replaces it with the times below.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            ForEach($rules) { $rule in
                RuleRow(rule: $rule, canDelete: rules.count > 1) {
                    withAnimation(.smooth) { rules.removeAll { $0.id == rule.id } }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Button("Add Time", systemImage: "plus") {
                withAnimation(.smooth) {
                    rules.append(ScheduleRule(days: rules.last?.days ?? [], hour: min(23, (rules.last?.hour ?? 8) + 1)))
                }
            }
            .buttonStyle(.borderless)
        }
    }

    private var intervalSection: some View {
        Section {
            LabeledContent("Every") {
                HStack(spacing: 8) {
                    TextField("Every", value: $intervalValue, format: .number)
                        .labelsHidden()
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Stepper("Every", value: $intervalValue, in: 1...999)
                        .labelsHidden()
                    Picker("Unit", selection: $intervalUnit) {
                        Text(intervalValue == 1 ? "minute" : "minutes").tag(60)
                        Text(intervalValue == 1 ? "hour" : "hours").tag(3600)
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

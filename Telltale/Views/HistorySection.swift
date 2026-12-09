import SwiftUI

/// The runs Telltale has recorded for a routine: a strip of the last 14 days, then the latest runs.
struct HistorySection: View {
    let records: [RunRecord]
    var limit = 5

    private var recent: [RunRecord] { Array(records.suffix(limit).reversed()) }

    var body: some View {
        Section {
            TimelineView(.everyMinute) { context in
                DayStrip(days: RunHistory.days(records, now: context.date))
            }
            if recent.isEmpty {
                Text("No runs recorded yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recent) { record in
                    RunRow(record: record)
                }
            }
        } header: {
            Text("History")
        } footer: {
            Text("launchd keeps no history. Telltale records each run it sees while it’s open, and reads recent runs from the system log.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Fourteen days, oldest on the left: a symbol per day, so success and failure never rely on colour.
struct DayStrip: View {
    let days: [DaySummary]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 5) {
                    symbol(for: day)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(height: 16)
                    Text(day.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Calendar.current.isDateInToday(day.day) ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                }
                .frame(maxWidth: .infinity)
                .help(help(for: day))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(help(for: day))
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func symbol(for day: DaySummary) -> some View {
        switch day.result {
        case .none:
            Image(systemName: "circle")
                .foregroundStyle(.quaternary)
                .imageScale(.small)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failure:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }

    private func help(for day: DaySummary) -> String {
        let date = day.day.formatted(.dateTime.weekday(.wide).month().day())
        switch day.result {
        case .none: return "\(date): no runs"
        case .success: return "\(date): \(day.runs == 1 ? "1 run" : "\(day.runs) runs"), all succeeded"
        case .failure: return "\(date): \(day.runs == 1 ? "1 run" : "\(day.runs) runs"), \(day.failures) failed"
        }
    }
}

private struct RunRow: View {
    let record: RunRecord

    var body: some View {
        LabeledContent {
            result
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(record.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour(.defaultDigits(amPM: .abbreviated)).minute()))
                    .monospacedDigit()
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var detail: String {
        if let duration = record.duration { return "Ran for \(Self.format(duration))" }
        return record.end == nil ? "Finished between checks" : "Duration unknown"
    }

    @ViewBuilder
    private var result: some View {
        if record.succeeded {
            Label {
                Text("Success").foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else if let signal = record.signal {
            Label("Killed by \(signal)", systemImage: "xmark.circle.fill")
                .foregroundStyle(.red)
        } else if let code = record.exitCode {
            Label("Exit code \(code)", systemImage: "xmark.circle.fill")
                .foregroundStyle(.red)
                .help(ExitCodeExplanation.explain(code))
        } else {
            Label("Unknown", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "under a second" }
        return Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }
}

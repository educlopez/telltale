import Foundation

/// Turns launchd triggers into short phrases: "Weekdays at 8:00 AM".
nonisolated enum ScheduleDescription {
    /// Indexed by launchd weekday (0 = Sunday).
    static var weekdayNames: [String] { Calendar.current.weekdaySymbols }
    static var weekdayInitials: [String] { Calendar.current.veryShortStandaloneWeekdaySymbols }
    static var weekdayPlural: [String] { ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"] }

    static func describe(_ triggers: Triggers) -> String {
        var parts: [String] = []
        if !triggers.calendar.isEmpty { parts.append(describe(triggers.calendar)) }
        if let interval = triggers.interval { parts.append(describe(interval: interval)) }
        if triggers.keepAlive { parts.append("Always running") }
        if !triggers.watchPaths.isEmpty { parts.append(triggers.watchPaths.count == 1 ? "When a file changes" : "When \(triggers.watchPaths.count) files change") }
        if triggers.runAtLoad { parts.append(parts.isEmpty ? "At login only" : "and at login") }
        return parts.isEmpty ? "No schedule" : parts.joined(separator: ", ")
    }

    static func describe(interval seconds: Int) -> String {
        switch seconds {
        case ..<60: "Every \(seconds) seconds"
        case 60: "Every minute"
        case ..<3600 where seconds % 60 == 0: "Every \(seconds / 60) minutes"
        case 3600: "Every hour"
        case 86400: "Every day"
        case _ where seconds % 86400 == 0: "Every \(seconds / 86400) days"
        case _ where seconds % 3600 == 0: "Every \(seconds / 3600) hours"
        default: "Every \(seconds / 60) minutes"
        }
    }

    static func describe(_ slots: [CalendarSlot]) -> String {
        // Weekday slots that share one time collapse into a range: "Weekdays at 8:00 AM".
        if slots.allSatisfy({ $0.weekday != nil && $0.day == nil && $0.month == nil && $0.hour != nil }) {
            let times = Set(slots.map(time))
            if times.count == 1, let time = times.first {
                return "\(days(Set(slots.compactMap(\.weekday)))) at \(time)"
            }
        }
        var groups: [String: [String]] = [:]
        var order: [String] = []
        for slot in slots {
            let day = dayPhrase(slot)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(time(slot))
        }
        return order.map { "\($0) at \(list(groups[$0] ?? []))" }.joined(separator: "; ")
    }

    /// A crontab schedule in the same words as a launchd one: "Weekdays at 8:00 AM", "Every 15 minutes".
    static func describe(_ cron: CronSchedule) -> String {
        if cron.isReboot { return "At startup" }
        let allDays = cron.days.count == 31 && cron.weekdays.count == 7
        let allHours = cron.hours.count == 24
        let monthSuffix = cron.months.count == 12 ? "" : " in " + list(cron.months.sorted().map { Calendar.current.monthSymbols[$0 - 1] })
        let dayQualifier = allDays ? "" : ", " + dayPhrase(cron).lowercasedFirst

        if cron.minutes.count == 60 && allHours { return "Every minute" + dayQualifier + monthSuffix }
        if let step = step(cron.minutes, in: 60) {
            if allHours { return "Every \(step) minutes" + dayQualifier + monthSuffix }
            if let first = cron.hours.min(), let last = cron.hours.max(), cron.hours.count == last - first + 1 {
                let window = "from \(time(CalendarSlot(minute: 0, hour: first))) to \(time(CalendarSlot(minute: 60 - step, hour: last)))"
                return "Every \(step) minutes \(window)" + dayQualifier + monthSuffix
            }
        }
        if cron.minutes.count == 1, let minute = cron.minutes.first {
            let past = minute == 0 ? "" : " at minute \(minute)"
            if allHours { return "Every hour" + past + dayQualifier + monthSuffix }
            if let step = step(cron.hours, in: 24) { return "Every \(step) hours" + past + dayQualifier + monthSuffix }
        }

        // A few set times: reuse the launchd wording through calendar slots.
        let times = cron.hours.sorted().flatMap { hour in cron.minutes.sorted().map { (hour, $0) } }
        guard times.count <= 12 else { return "Custom schedule" + dayQualifier + monthSuffix }
        let timeText = list(times.map { time(CalendarSlot(minute: $0.1, hour: $0.0)) })
        if allDays { return "Every day at \(timeText)" + monthSuffix }
        if cron.weekdaysRestricted && !cron.daysRestricted && cron.days.count == 31 {
            return "\(days(cron.weekdays)) at \(timeText)" + monthSuffix
        }
        return "\(dayPhrase(cron)) at \(timeText)" + monthSuffix
    }

    /// The days a cron job runs on: "Weekdays", "Day 1 and 15 of the month", "Day 1 of the month or Mondays".
    private static func dayPhrase(_ cron: CronSchedule) -> String {
        let monthDays = cron.days.count == 31 ? nil : (cron.days.count == 1 ? "Day " : "Days ") + list(cron.days.sorted().map(String.init)) + " of the month"
        let weekDays = cron.weekdays.count == 7 ? nil : days(cron.weekdays)
        switch (monthDays, weekDays) {
        case let (month?, week?): return cron.daysRestricted && cron.weekdaysRestricted ? "\(month) or \(week.lowercasedFirst)" : "\(month), \(week.lowercasedFirst)"
        case let (month?, nil): return month
        case let (nil, week?): return week
        default: return "Every day"
        }
    }

    /// The step of an evenly spaced set that starts at 0: {0, 15, 30, 45} gives 15.
    private static func step(_ values: Set<Int>, in size: Int) -> Int? {
        let sorted = values.sorted()
        guard sorted.count > 1, sorted.first == 0 else { return nil }
        let step = sorted[1]
        guard size % step == 0, sorted == Array(stride(from: 0, to: size, by: step)) else { return nil }
        return step
    }

    static func days(_ days: Set<Int>) -> String {
        if days == [1, 2, 3, 4, 5] { return "Weekdays" }
        if days == [0, 6] { return "Weekends" }
        if days.count == 7 { return "Every day" }
        let ordered = days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }
        return list(ordered.map { weekdayPlural[$0] })
    }

    static func list(_ items: [String]) -> String {
        ListFormatter.localizedString(byJoining: items)
    }

    static func time(_ slot: CalendarSlot) -> String {
        guard let hour = slot.hour else {
            if let minute = slot.minute { return "minute \(minute) of every hour" }
            return "every minute"
        }
        let date = Calendar.current.date(from: DateComponents(hour: hour, minute: slot.minute ?? 0)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private static func dayPhrase(_ slot: CalendarSlot) -> String {
        if let weekday = slot.weekday { return weekdayPlural[weekday] }
        if let day = slot.day {
            if let month = slot.month {
                return "\(Calendar.current.monthSymbols[(month - 1).clamped(to: 0...11)]) \(day)"
            }
            return "Day \(day) of every month"
        }
        return "Every day"
    }
}

nonisolated extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    /// "Weekdays" becomes "weekdays" in the middle of a phrase; "Mondays" stays capitalized.
    var lowercasedFirst: String {
        let proper = ScheduleDescription.weekdayPlural.contains { hasPrefix($0) } || Calendar.current.monthSymbols.contains { hasPrefix($0) }
        return proper ? self : prefix(1).lowercased() + dropFirst()
    }
}

nonisolated extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

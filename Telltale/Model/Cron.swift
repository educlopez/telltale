import Foundation

/// A crontab schedule: five fields, or `@reboot`. Follows Vixie cron, the cron macOS ships.
nonisolated struct CronSchedule: Equatable, Sendable {
    var minutes: Set<Int> = Set(0...59)
    var hours: Set<Int> = Set(0...23)
    var days: Set<Int> = Set(1...31)
    var months: Set<Int> = Set(1...12)
    /// 0 is Sunday, like launchd; 7 in the crontab also means Sunday.
    var weekdays: Set<Int> = Set(0...6)
    /// Cron's odd rule: when both day fields are restricted (do not start with "*"), a day matches
    /// if either matches. When one is "*", only the other one counts.
    var daysRestricted = false
    var weekdaysRestricted = false
    var isReboot = false

    static let reboot = CronSchedule(isReboot: true)

    func matches(day date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.day, .month, .weekday], from: date)
        guard let day = parts.day, let month = parts.month, let weekday = parts.weekday, months.contains(month) else { return false }
        let dayMatches = days.contains(day)
        let weekdayMatches = weekdays.contains(weekday - 1)
        if daysRestricted && weekdaysRestricted { return dayMatches || weekdayMatches }
        return dayMatches && weekdayMatches
    }

    /// Every run inside `window`, capped so a per-minute job stays cheap.
    func occurrences(in window: DateInterval, limit: Int = 288, calendar: Calendar = .current) -> [Date] {
        guard !isReboot else { return [] }
        var dates: [Date] = []
        var day = calendar.startOfDay(for: window.start)
        while day <= window.end, dates.count < limit {
            if matches(day: day, calendar: calendar) {
                for date in times(on: day, calendar: calendar) where window.contains(date) {
                    dates.append(date)
                    if dates.count == limit { break }
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return dates
    }

    /// The next `count` runs after `date`. Looks up to eight years ahead, for February 29.
    func nextRuns(after date: Date = .now, count: Int = 3, calendar: Calendar = .current) -> [Date] {
        guard !isReboot else { return [] }
        var dates: [Date] = []
        var day = calendar.startOfDay(for: date)
        for _ in 0..<(366 * 8) where dates.count < count {
            if matches(day: day, calendar: calendar) {
                for time in times(on: day, calendar: calendar) where time > date {
                    dates.append(time)
                    if dates.count == count { break }
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return dates
    }

    private func times(on day: Date, calendar: Calendar) -> [Date] {
        hours.sorted().flatMap { hour in
            minutes.sorted().compactMap { minute in
                calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
            }
        }
    }
}

/// One line of the user's crontab.
nonisolated struct CronJob: Identifiable, Equatable, Sendable {
    var id: String { "cron:\(line):\(expression)" }
    /// 1-based line in `crontab -l`.
    let line: Int
    /// The schedule as written: "*/15 * * * *" or "@daily".
    let expression: String
    let command: String
    let schedule: CronSchedule

    /// The program's file name: "backup.sh" for "/Users/jane/bin/backup.sh --quiet".
    var displayName: String {
        var words = command.split(separator: " ").map(String.init)
        // "cd ~/site && ./deploy.sh" is named after the script, not after cd.
        if let and = words.lastIndex(of: "&&"), and + 1 < words.count { words = Array(words[(and + 1)...]) }
        // Skip environment assignments: "LANG=C /usr/bin/x".
        let program = words.first { !$0.contains("=") } ?? command
        let name = (program as NSString).lastPathComponent
        return name.isEmpty ? command : name
    }

    var program: String { command.split(separator: " ").first.map(String.init) ?? command }
}

nonisolated enum CronParser {
    static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let weekdayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    static let specials: [String: String] = [
        "@yearly": "0 0 1 1 *", "@annually": "0 0 1 1 *", "@monthly": "0 0 1 * *",
        "@weekly": "0 0 * * 0", "@daily": "0 0 * * *", "@midnight": "0 0 * * *", "@hourly": "0 * * * *",
    ]

    /// Every job in a crontab. Comments, blank lines, environment lines and lines that do not parse are skipped.
    static func parse(_ text: String) -> [CronJob] {
        text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            parseLine(String(line), number: index + 1)
        }
    }

    static func parseLine(_ raw: String, number: Int = 1) -> CronJob? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#"), !isEnvironmentLine(line) else { return nil }
        if line.hasPrefix("@") {
            let (keyword, rest) = split(line, fields: 1)
            guard let keyword = keyword.first?.lowercased(), !rest.isEmpty else { return nil }
            if keyword == "@reboot" {
                return CronJob(line: number, expression: keyword, command: rest, schedule: .reboot)
            }
            guard let fields = specials[keyword], let schedule = schedule(fields.split(separator: " ").map(String.init)) else { return nil }
            return CronJob(line: number, expression: keyword, command: rest, schedule: schedule)
        }
        let (fields, command) = split(line, fields: 5)
        guard fields.count == 5, !command.isEmpty, let schedule = schedule(fields) else { return nil }
        return CronJob(line: number, expression: fields.joined(separator: " "), command: command, schedule: schedule)
    }

    /// `NAME=value`, `NAME = value` or `MAILTO=""`.
    static func isEnvironmentLine(_ line: String) -> Bool {
        line.firstMatch(of: /^[A-Za-z_][A-Za-z0-9_]*\s*=/) != nil
    }

    static func schedule(_ fields: [String]) -> CronSchedule? {
        guard fields.count == 5,
              let minutes = field(fields[0], range: 0...59),
              let hours = field(fields[1], range: 0...23),
              let days = field(fields[2], range: 1...31),
              let months = field(fields[3], range: 1...12, names: monthNames, firstNameValue: 1),
              let weekdays = field(fields[4], range: 0...7, names: weekdayNames, firstNameValue: 0)
        else { return nil }
        return CronSchedule(
            minutes: minutes, hours: hours, days: days, months: months,
            weekdays: Set(weekdays.map { $0 == 7 ? 0 : $0 }),
            daysRestricted: !fields[2].hasPrefix("*"),
            weekdaysRestricted: !fields[4].hasPrefix("*")
        )
    }

    /// One field: "*", "5", "1-5", "*/15", "0-30/10", "mon-fri", "jan,jul" or a list of those.
    static func field(_ text: String, range: ClosedRange<Int>, names: [String] = [], firstNameValue: Int = 0) -> Set<Int>? {
        var values = Set<Int>()
        for part in text.lowercased().split(separator: ",", omittingEmptySubsequences: false) {
            let pieces = part.split(separator: "/", omittingEmptySubsequences: false)
            guard pieces.count <= 2, let base = pieces.first, !base.isEmpty else { return nil }
            var step = 1
            if pieces.count == 2 {
                guard let parsed = Int(pieces[1]), parsed > 0 else { return nil }
                step = parsed
            }
            let bounds: ClosedRange<Int>
            if base == "*" {
                bounds = range
            } else if let dash = base.firstIndex(of: "-") {
                guard let low = value(base[..<dash], names, firstNameValue), var high = value(base[base.index(after: dash)...], names, firstNameValue) else { return nil }
                // "fri-sun": Sunday is 0 by name, so a range that ends on it ends on 7.
                if range.upperBound == 7, high == 0, low > 0 { high = 7 }
                guard low <= high else { return nil }
                bounds = low...high
            } else {
                guard let single = value(base, names, firstNameValue) else { return nil }
                // "5/15" means from 5 to the end, every 15.
                bounds = pieces.count == 2 ? single...range.upperBound : single...single
            }
            guard range.contains(bounds.lowerBound), range.contains(bounds.upperBound) else { return nil }
            values.formUnion(stride(from: bounds.lowerBound, through: bounds.upperBound, by: step))
        }
        return values.isEmpty ? nil : values
    }

    private static func value(_ text: some StringProtocol, _ names: [String], _ firstNameValue: Int) -> Int? {
        if let number = Int(text) { return number }
        return names.firstIndex(of: String(text)).map { $0 + firstNameValue }
    }

    /// Takes `fields` whitespace-separated words and returns them with the rest of the line untouched.
    private static func split(_ line: String, fields count: Int) -> ([String], String) {
        var words: [String] = []
        var index = line.startIndex
        while words.count < count {
            while index < line.endIndex, line[index].isWhitespace { index = line.index(after: index) }
            guard index < line.endIndex else { break }
            let start = index
            while index < line.endIndex, !line[index].isWhitespace { index = line.index(after: index) }
            words.append(String(line[start..<index]))
        }
        let rest = line[index...].trimmingCharacters(in: .whitespaces)
        return (words, rest)
    }
}

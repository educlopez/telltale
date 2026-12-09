import Foundation
import Testing
@testable import Telltale

@Suite("Crontab parsing")
struct CronParserTests {
    @Test func skipsCommentsBlankAndEnvironmentLines() {
        let jobs = CronParser.parse("""
        # nightly jobs
        MAILTO=""
        PATH = /usr/bin:/bin
        SHELL=/bin/zsh

           # indented comment
        0 3 * * * /Users/jane/bin/backup.sh
        not a cron line at all
        """)
        #expect(jobs.count == 1)
        #expect(jobs[0].line == 7)
        #expect(jobs[0].command == "/Users/jane/bin/backup.sh")
        #expect(jobs[0].displayName == "backup.sh")
    }

    @Test func emptyCrontab() {
        #expect(CronParser.parse("").isEmpty)
    }

    @Test func keepsTheCommandSpacing() throws {
        let job = try #require(CronParser.parseLine("*/5  *   * * *   echo  'a  b' > /tmp/x"))
        #expect(job.expression == "*/5 * * * *")
        #expect(job.command == "echo  'a  b' > /tmp/x")
    }

    @Test func ranges() {
        #expect(CronParser.field("1-5", range: 0...59) == [1, 2, 3, 4, 5])
        #expect(CronParser.field("5-1", range: 0...59) == nil)
        #expect(CronParser.field("50-70", range: 0...59) == nil)
    }

    @Test func steps() {
        #expect(CronParser.field("*/15", range: 0...59) == [0, 15, 30, 45])
        #expect(CronParser.field("0-30/10", range: 0...59) == [0, 10, 20, 30])
        #expect(CronParser.field("5/20", range: 0...59) == [5, 25, 45])
        #expect(CronParser.field("*/0", range: 0...59) == nil)
    }

    @Test func lists() {
        #expect(CronParser.field("1,15,30", range: 0...59) == [1, 15, 30])
        #expect(CronParser.field("1-3,10-12/2", range: 0...59) == [1, 2, 3, 10, 12])
        #expect(CronParser.field("1,,2", range: 0...59) == nil)
    }

    @Test func names() throws {
        let weekdays = try #require(CronParser.parseLine("0 9 * * mon-fri x")).schedule.weekdays
        #expect(weekdays == [1, 2, 3, 4, 5])
        #expect(try #require(CronParser.parseLine("0 9 * * SAT,sun x")).schedule.weekdays == [0, 6])
        #expect(try #require(CronParser.parseLine("0 9 * * fri-sun x")).schedule.weekdays == [0, 5, 6])
        #expect(try #require(CronParser.parseLine("0 9 * jan,Jul * x")).schedule.months == [1, 7])
        #expect(try #require(CronParser.parseLine("0 9 1 jun-aug * x")).schedule.months == [6, 7, 8])
        #expect(CronParser.parseLine("0 9 * * funday x") == nil)
    }

    @Test func sundayIsZeroOrSeven() throws {
        #expect(try #require(CronParser.parseLine("0 9 * * 7 x")).schedule.weekdays == [0])
        #expect(try #require(CronParser.parseLine("0 9 * * 5-7 x")).schedule.weekdays == [0, 5, 6])
    }

    @Test func specials() throws {
        let daily = try #require(CronParser.parseLine("@daily /bin/x"))
        #expect(daily.schedule.hours == [0])
        #expect(daily.schedule.minutes == [0])
        #expect(daily.expression == "@daily")
        #expect(try #require(CronParser.parseLine("@hourly x")).schedule.minutes == [0])
        #expect(try #require(CronParser.parseLine("@weekly x")).schedule.weekdays == [0])
        #expect(try #require(CronParser.parseLine("@monthly x")).schedule.days == [1])
        #expect(try #require(CronParser.parseLine("@yearly x")).schedule.months == [1])
        #expect(try #require(CronParser.parseLine("@annually x")).schedule.months == [1])
        let reboot = try #require(CronParser.parseLine("@reboot /Users/jane/bin/mount.sh"))
        #expect(reboot.schedule.isReboot)
        #expect(reboot.schedule.nextRuns().isEmpty)
        #expect(CronParser.parseLine("@sometimes x") == nil)
        #expect(CronParser.parseLine("@daily") == nil)
    }

    @Test func rejectsMissingCommandOrBadValues() {
        #expect(CronParser.parseLine("0 9 * *") == nil)
        #expect(CronParser.parseLine("0 9 * * *") == nil)
        #expect(CronParser.parseLine("60 9 * * * x") == nil)
        #expect(CronParser.parseLine("0 24 * * * x") == nil)
        #expect(CronParser.parseLine("0 9 0 * * x") == nil)
        #expect(CronParser.parseLine("0 9 * 13 * x") == nil)
    }

    @Test func displayNameSkipsCdAndAssignments() throws {
        #expect(try #require(CronParser.parseLine("0 9 * * * cd ~/site && ./deploy.sh --prod")).displayName == "deploy.sh")
        #expect(try #require(CronParser.parseLine("0 9 * * * LANG=C /usr/local/bin/rotate-logs")).displayName == "rotate-logs")
    }
}

@Suite("Cron schedules")
struct CronScheduleTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func schedule(_ line: String) throws -> CronSchedule {
        try #require(CronParser.parseLine(line + " x")).schedule
    }

    @Test func weekdayNextRuns() throws {
        // Friday 11 December 2026, 10:00. Next weekday 9:00 is Monday the 14th.
        let next = try schedule("0 9 * * mon-fri").nextRuns(after: date(11, 10), count: 2, calendar: calendar)
        #expect(next == [date(14, 9), date(15, 9)])
    }

    @Test func stepsWithinTheHour() throws {
        let next = try schedule("*/20 * * * *").nextRuns(after: date(9, 10, 5), count: 3, calendar: calendar)
        #expect(next == [date(9, 10, 20), date(9, 10, 40), date(9, 11, 0)])
    }

    @Test func bothDayFieldsMatchEitherDay() throws {
        // Day 1 of the month OR any Monday. From Wednesday 9 Dec: Monday 14, Monday 21, Monday 28, Friday 1 Jan.
        let next = try schedule("0 9 1 * mon").nextRuns(after: date(9), count: 4, calendar: calendar)
        #expect(next == [date(14, 9), date(21, 9), date(28, 9), calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!])
    }

    @Test func oneStarredDayFieldMeansBoth() throws {
        // "*" weekdays: only the day of the month counts.
        let next = try schedule("0 9 15 * *").nextRuns(after: date(9), count: 1, calendar: calendar)
        #expect(next == [date(15, 9)])
        // A starred step ("*/2") still counts as "*", so both fields must match: odd days that are Mondays.
        let oddMondays = try schedule("0 9 */2 * mon")
        #expect(!oddMondays.daysRestricted)
        #expect(oddMondays.nextRuns(after: date(9), count: 1, calendar: calendar) == [date(21, 9)])
    }

    @Test func leapDay() throws {
        let next = try schedule("0 0 29 2 *").nextRuns(after: date(9), count: 1, calendar: calendar)
        #expect(next == [calendar.date(from: DateComponents(year: 2028, month: 2, day: 29))!])
    }

    @Test func occurrencesToday() throws {
        let day = DateInterval(start: date(9), duration: 86400)
        #expect(try schedule("*/30 9-18 * * mon-fri").occurrences(in: day, calendar: calendar).count == 20)
        #expect(try schedule("0 9 * * sat").occurrences(in: day, calendar: calendar).isEmpty)
        #expect(try schedule("* * * * *").occurrences(in: day, calendar: calendar).count == 288)
    }

    @Test func descriptions() throws {
        #expect(ScheduleDescription.describe(try schedule("0 9 * * mon-fri")).hasPrefix("Weekdays at "))
        #expect(ScheduleDescription.describe(try schedule("*/15 * * * *")) == "Every 15 minutes")
        #expect(ScheduleDescription.describe(try schedule("* * * * *")) == "Every minute")
        #expect(ScheduleDescription.describe(try schedule("0 * * * *")) == "Every hour")
        #expect(ScheduleDescription.describe(try schedule("5 * * * *")) == "Every hour at minute 5")
        #expect(ScheduleDescription.describe(try schedule("0 */6 * * *")) == "Every 6 hours")
        #expect(ScheduleDescription.describe(try schedule("30 7 * * *")).hasPrefix("Every day at "))
        #expect(ScheduleDescription.describe(try schedule("0 2 1 * *")).hasPrefix("Day 1 of the month at "))
        #expect(ScheduleDescription.describe(try schedule("0 9 1 * mon")).hasPrefix("Day 1 of the month or Mondays at "))
        #expect(ScheduleDescription.describe(try schedule("*/30 9-18 * * mon-fri")).hasPrefix("Every 30 minutes from "))
        #expect(ScheduleDescription.describe(try schedule("0 9 * jan *")).hasSuffix(" in January"))
        #expect(ScheduleDescription.describe(CronSchedule.reboot) == "At startup")
    }
}

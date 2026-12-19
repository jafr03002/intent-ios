import Foundation
import Testing
@testable import IntentCore

@Suite("dashboard logic")
struct DashboardLogicTests {
    let tz = TimeZone(identifier: "Europe/Stockholm")!

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test func greeting() {
        #expect(DashboardLogic.greeting(hour: 0) == "Good morning")
        #expect(DashboardLogic.greeting(hour: 11) == "Good morning")
        #expect(DashboardLogic.greeting(hour: 12) == "Good afternoon")
        #expect(DashboardLogic.greeting(hour: 17) == "Good evening")
        #expect(DashboardLogic.greeting(at: at(2026, 11, 4, 9), timeZone: tz) == "Good morning")
    }

    @Test func weekStartIsMonday() {
        // Wed 2026-11-04 -> Mon 11-02; Sun 2026-11-08 -> Mon 11-02; Mon stays.
        #expect(DashboardLogic.startOfWeekDateString(now: at(2026, 11, 4), timeZone: tz) == "2026-11-02")
        #expect(DashboardLogic.startOfWeekDateString(now: at(2026, 11, 8), timeZone: tz) == "2026-11-02")
        #expect(DashboardLogic.startOfWeekDateString(now: at(2026, 11, 2), timeZone: tz) == "2026-11-02")
        #expect(DashboardLogic.todayDateString(now: at(2026, 11, 4), timeZone: tz) == "2026-11-04")
    }

    @Test func daysSinceReadsDateOnlyAsUTC() {
        let now = at(2026, 11, 4, 0) // 2026-11-03T23:00Z
        // new Date("2026-11-03") is UTC midnight: 23h ago -> 0 days.
        #expect(DashboardLogic.daysSince("2026-11-03", now: now, timeZone: tz) == 0)
        #expect(DashboardLogic.daysSince(nil, now: now, timeZone: tz) == .infinity)
        #expect(DashboardLogic.recentPrCount(["2026-11-01", "2026-10-20", ""], now: now, timeZone: tz) == 1)
    }

    @Test func checkinCard() {
        #expect(DashboardLogic.checkinCardTitle(kind: "first") == "First check-in")
        #expect(DashboardLogic.checkinCardTitle(kind: "weekly") == "Weekly check-in")
        #expect(DashboardLogic.checkinCardTitle(kind: nil) == nil)
        #expect(DashboardLogic.checkinCardTitle(kind: "other") == nil)
        #expect(DashboardLogic.checkinCardSubtitle(daysOverdue: 0) == "2 min")
        #expect(DashboardLogic.checkinCardSubtitle(daysOverdue: nil) == "2 min")
        #expect(DashboardLogic.checkinCardSubtitle(daysOverdue: 1) == "2 min · due yesterday")
        #expect(DashboardLogic.checkinCardSubtitle(daysOverdue: 6) == "2 min · due 6 days ago")
        #expect(DashboardLogic.checkinCardSubtitle(kind: "weekly", daysOverdue: 2) == "2 min · due 2 days ago")
        #expect(DashboardLogic.checkinCardSubtitle(kind: "weekly", daysOverdue: 3) == "2 min · last day")
        // The first check-in never expires, so it never has a last day.
        #expect(DashboardLogic.checkinCardSubtitle(kind: "first", daysOverdue: 3) == "2 min · due 3 days ago")
    }

    @Test func checkinPopups() {
        let none: (String) -> Bool = { _ in false }
        func pick(_ kind: String?, _ days: Int?, seen: @escaping (String) -> Bool = { _ in false }) -> CheckinPopup? {
            CheckinPopups.popup(kind: kind, dueOn: "2026-12-14", daysOverdue: days, seen: seen)
        }
        #expect(pick("weekly", 0, seen: none) == .ready)
        #expect(pick("weekly", 2) == .ready)
        #expect(pick("weekly", 3) == .lastDay)
        #expect(pick("weekly", 4) == nil)
        #expect(pick("first", 0) == .firstWeekDone)
        #expect(pick("first", 9) == .firstWeekDone)
        #expect(pick(nil, 0) == nil)
        #expect(pick("weekly", nil) == nil)
        // Once shown for this check-in, never again.
        let readyKey = CheckinPopups.seenKey(.ready, dueOn: "2026-12-14")
        #expect(pick("weekly", 1, seen: { $0 == readyKey }) == nil)
        #expect(pick("weekly", 3, seen: { $0 == readyKey }) == .lastDay)
        // Next week's window has its own dueOn, so its popup shows again.
        #expect(CheckinPopups.popup(kind: "weekly", dueOn: "2026-12-21", daysOverdue: 0, seen: { $0 == readyKey }) == .ready)
    }

    @Test func sessionsInLastWeek() {
        let dates = ["2026-12-19", "2026-12-17", "2026-12-17T08:00:00Z", "2026-12-13", "2026-12-12"]
        #expect(CheckinPopups.sessionsInLastWeek(workoutDates: dates, today: "2026-12-19", timeZone: tz) == 3)
    }

    @Test func weekStrip() {
        let schedule = ProgramSchedule(mode: .fixed, slots: [1, 2, nil, 3, 4, nil, nil])
        let days = [DashboardPlannedDay(dayNumber: 1, label: "Upper A"), DashboardPlannedDay(dayNumber: 2, label: "Lower A"),
                    DashboardPlannedDay(dayNumber: 3, label: "Upper B"), DashboardPlannedDay(dayNumber: 4, label: "Lower B")]
        let week = DashboardLogic.weekStripDays(
            weekStart: "2026-11-02", today: "2026-11-04", schedule: schedule, programStartDate: "2026-10-19",
            days: days, sessions: [DashboardLoggedSession(id: 1, date: "2026-11-02", dayLabel: "Upper A")], timeZone: tz)
        #expect(week.map(\.date) == ["2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05", "2026-11-06", "2026-11-07", "2026-11-08"])
        #expect(week.map(\.dayOfMonth) == [2, 3, 4, 5, 6, 7, 8])
        #expect(week[0].done && week[0].label == "Upper A")
        #expect(!week[1].done && week[1].label == "Lower A")
        #expect(week[2].isToday && week[2].label == nil)
        #expect(DashboardLogic.accessibilityLabel(week[2]) == "Wed 4 - rest day, today, open details")
        #expect(DashboardLogic.accessibilityLabel(week[0]) == "Mon 2 - Upper A, done, open details")

        let rotating = DashboardLogic.weekStripDays(
            weekStart: "2026-11-02", today: "2026-11-04", schedule: ProgramSchedule(mode: .rotating, slots: [1, 2]),
            programStartDate: "2026-10-19", days: days, sessions: [], timeZone: tz)
        // 2026-10-19 + 14 = 11-02 -> slot 0 (Upper A), alternating from there.
        #expect(rotating.map { $0.planned?.label } == ["Upper A", "Lower A", "Upper A", "Lower A", "Upper A", "Lower A", "Upper A"])

        let rotatingRest = DashboardLogic.weekStripDays(
            weekStart: "2026-11-02", today: "2026-11-04", schedule: ProgramSchedule(mode: .rotating, slots: [1, nil, 2]),
            programStartDate: "2026-11-03", days: days, sessions: [], timeZone: tz)
        // Before the start date nothing is planned; then 1, rest, 2, 1, rest, 2.
        #expect(rotatingRest.map { $0.planned?.dayNumber } == [nil, 1, nil, 2, 1, nil, 2])
        #expect(DashboardLogic.accessibilityLabel(rotatingRest[2]) == "Wed 4 - rest day, today, open details")
    }

    @Test func weekStripCentresToday() {
        // Sun 2026-11-08 -> the strip runs Thu 11-05 .. Wed 11-11 with Sunday in the middle.
        let start = DashboardLogic.weekStripStartDateString(now: at(2026, 11, 8), timeZone: tz)
        #expect(start == "2026-11-05")
        let week = DashboardLogic.weekStripDays(
            weekStart: start, today: "2026-11-08", schedule: nil, programStartDate: nil,
            days: [], sessions: [], timeZone: tz)
        #expect(week.map(\.weekday) == ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"])
        #expect(week[3].isToday && week[3].date == "2026-11-08")
        // Across a month end: Mon 2026-11-02 -> Fri 10-30.
        #expect(DashboardLogic.weekStripStartDateString(now: at(2026, 11, 2), timeZone: tz) == "2026-10-30")
    }

    let days = [DashboardPlannedDay(dayNumber: 1, label: "Upper A"), DashboardPlannedDay(dayNumber: 2, label: "Lower A"),
                DashboardPlannedDay(dayNumber: 3, label: "Upper B"), DashboardPlannedDay(dayNumber: 4, label: "Lower B")]

    @Test func todayFixedSchedule() {
        let fixed = ProgramSchedule(mode: .fixed, slots: [1, 2, nil, 3, 4, nil, nil])
        // Wed 2026-11-04: rest; Thu is Upper B.
        let wed = DashboardLogic.today(schedule: fixed, programStartDate: "2026-10-19", days: days,
                                       today: "2026-11-04", timeZone: tz)
        #expect(wed.scheduleKnown && wed.isRestDay && !wed.isTraining)
        #expect(wed.todayDay == nil)
        #expect(wed.nextSessionDate == "2026-11-05")
        #expect(wed.nextSessionDay?.label == "Upper B")
        #expect(wed.daysUntilNext == 1)
        #expect(DashboardLogic.restDayLine(wed, timeZone: tz) == "Rest day. Next session tomorrow.")

        // Mon 2026-11-02: training (Upper A), next is Tue.
        let mon = DashboardLogic.today(schedule: fixed, programStartDate: "2026-10-19", days: days,
                                       today: "2026-11-02", timeZone: tz)
        #expect(mon.isTraining && !mon.isRestDay)
        #expect(mon.todayDay?.label == "Upper A")
        #expect(mon.nextSessionDate == "2026-11-03")

        // Sat 2026-11-07: rest; next is Mon, two days on.
        let sat = DashboardLogic.today(schedule: fixed, programStartDate: nil, days: days,
                                       today: "2026-11-07", timeZone: tz)
        #expect(sat.isRestDay && sat.daysUntilNext == 2)
        #expect(DashboardLogic.restDayLine(sat, timeZone: tz) == "Rest day. Next session Mon.")
    }

    @Test func todayRotatingSchedule() {
        let rotating = ProgramSchedule(mode: .rotating, slots: [1, nil, nil, 2])
        // Start 11-01: 11-01 = 1, 02 rest, 03 rest, 04 = 2, 05 = 1 ...
        let rest = DashboardLogic.today(schedule: rotating, programStartDate: "2026-11-01", days: days,
                                        today: "2026-11-02", timeZone: tz)
        #expect(rest.isRestDay)
        #expect(rest.nextSessionDate == "2026-11-04" && rest.daysUntilNext == 2)
        #expect(rest.nextSessionDay?.label == "Lower A")
        #expect(DashboardLogic.restDayLine(rest, timeZone: tz) == "Rest day. Next session Wed.")

        let training = DashboardLogic.today(schedule: rotating, programStartDate: "2026-11-01", days: days,
                                            today: "2026-11-04", timeZone: tz)
        #expect(training.isTraining && training.todayDay?.label == "Lower A")
        #expect(training.nextSessionDate == "2026-11-05")

        // Before the start date: no session today, the first one is the start date.
        let early = DashboardLogic.today(schedule: rotating, programStartDate: "2026-11-20", days: days,
                                         today: "2026-11-04", timeZone: tz)
        #expect(early.isRestDay && early.nextSessionDate == "2026-11-20")
        #expect(DashboardLogic.restDayLine(early, timeZone: tz) == "Rest day. Next session Nov 20.")
    }

    @Test func todayUnknownSchedule() {
        // No schedule, empty slots, or a rotating cycle with no anchor: can't tell, so not a rest day.
        for (schedule, start) in [(nil, "2026-11-01"), (ProgramSchedule(mode: .fixed, slots: []), "2026-11-01"),
                                  (ProgramSchedule(mode: .rotating, slots: [1, nil]), nil)] as [(ProgramSchedule?, String?)] {
            let t = DashboardLogic.today(schedule: schedule, programStartDate: start, days: days, today: "2026-11-04", timeZone: tz)
            #expect(!t.scheduleKnown && t.isTraining && !t.isRestDay)
            #expect(t.nextSessionDate == nil)
        }
        // All rest: known, no next session inside the lookahead.
        let none = DashboardLogic.today(schedule: ProgramSchedule(mode: .fixed, slots: [nil, nil, nil, nil, nil, nil, nil]),
                                        programStartDate: nil, days: days, today: "2026-11-04", timeZone: tz)
        #expect(none.isRestDay && none.nextSessionDate == nil)
        #expect(DashboardLogic.restDayLine(none, timeZone: tz) == "Rest day.")
    }

    @Test func arcAndCounts() {
        #expect(DashboardLogic.Arc.y(offset: 0) == 38)
        #expect(abs(DashboardLogic.Arc.y(offset: -3) - 52.4) < 1e-9)
        #expect(DashboardLogic.toGo(trendWeight: 78.4, goalWeight: 84).map { abs($0 - 5.6) < 1e-9 } == true)
        let start = at(2026, 11, 2, 0)
        #expect(DashboardLogic.calibrationDayNumber(start: start, now: at(2026, 11, 4, 15), timeZone: tz) == 3)
    }
}

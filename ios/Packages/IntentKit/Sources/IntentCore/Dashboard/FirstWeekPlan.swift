import Foundation

/// The first week as the "Your first week" pages show it: seven days from the start
/// day with the sessions on them, and the first check-in on day 7.
public struct FirstWeekPlan: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        public var date: Date
        /// The session planned that day; nil on a rest day (or without a schedule).
        public var session: String?
    }

    public var days: [Day]
    /// 1 on the start day. Past 7 for someone who opens the app late.
    public var todayNumber: Int
    public var sessionCount: Int
    private var timeZone: TimeZone

    public init(start: Date, now: Date = Date(), schedule: ProgramSchedule?, programStartDate: String?,
                programDays: [DashboardPlannedDay], timeZone: TimeZone = .current) {
        let slots = ProgramScheduleReader.upcomingSlots(
            schedule, startDate: programStartDate, from: Calibration.localDateString(start, timeZone: timeZone),
            count: ReminderPlanner.firstCheckinDay, timeZone: timeZone)
        days = (0..<ReminderPlanner.firstCheckinDay).map { i in
            let dayId = slots.indices.contains(i) ? slots[i].dayId : nil
            return Day(date: Calibration.addDays(start, i, timeZone: timeZone),
                       session: dayId.flatMap { id in programDays.first { $0.dayNumber == id }?.label })
        }
        let planned = days.filter { $0.session != nil }.count
        sessionCount = planned > 0 ? planned : programDays.count
        todayNumber = DashboardLogic.calibrationDayNumber(start: start, now: now, timeZone: timeZone)
        self.timeZone = timeZone
    }

    /// "Four sessions".
    public var sessionsTitle: String {
        guard sessionCount > 0 else { return "Your sessions" }
        let count = PresentationDeck.capitalise(PresentationDeck.numberWord(sessionCount))
        return "\(count) session\(sessionCount == 1 ? "" : "s")"
    }

    /// "Upper 1 is today." and how to log it.
    public var sessionsDetail: String {
        let how = "Just tick off each set, there are no weights to log."
        guard let next = days.enumerated().first(where: { $0.offset + 1 >= todayNumber && $0.element.session != nil }),
              let session = next.element.session else { return how }
        let when = next.offset + 1 == todayNumber ? "is today" : "is next, on \(words(next.element.date)[0])"
        return "\(session) \(when). \(how)"
    }

    public var isCheckinOpen: Bool { todayNumber >= ReminderPlanner.firstCheckinDay }

    /// "Sunday 3 January".
    public var checkinDate: String { words(days[days.count - 1].date).prefix(3).joined(separator: " ") }

    private func words(_ date: Date) -> [String] {
        CalendarMonth.longDate(Calibration.localDateString(date, timeZone: timeZone), timeZone: timeZone)
            .split(separator: " ").map(String.init)
    }
}

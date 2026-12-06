import Foundation

// The pure parts of pages/dashboard.tsx and components/dashboard/WeekStrip.tsx:
// the greeting, the week strip's days, the weekly check-in banner gate and the
// "PRs this week" count. View state stays in the app's Dashboard feature.

/// One planned program day, as the week strip needs it.
public struct DashboardPlannedDay: Sendable, Equatable, NamedDay {
    public var dayNumber: Int
    public var label: String
    public init(dayNumber: Int, label: String) { self.dayNumber = dayNumber; self.label = label }
}

/// One logged session, as the week strip needs it.
public struct DashboardLoggedSession: Sendable, Equatable {
    public var id: Int
    public var date: String
    public var dayLabel: String?
    public init(id: Int, date: String, dayLabel: String?) { self.id = id; self.date = date; self.dayLabel = dayLabel }
}

/// A day of the dashboard's week arc.
public struct WeekStripDay: Sendable, Equatable {
    /// Local YYYY-MM-DD.
    public var date: String
    /// "Mon".."Sun".
    public var weekday: String
    public var dayOfMonth: Int
    public var isToday: Bool
    /// Sessions logged on this date, in the order the API listed them (newest first).
    public var logged: [DashboardLoggedSession]
    /// What the schedule (fixed or rotating) pencils in for the date; nil on a rest day
    /// or when the schedule can't say.
    public var planned: DashboardPlannedDay?
    /// The logged session's label, else the planned one.
    public var label: String?
    public var done: Bool { !logged.isEmpty }
}

/// What today holds, read from the program's schedule (fixed or rotating).
public struct DashboardToday: Sendable, Equatable {
    /// The schedule can place days on dates. Without one (no schedule, empty slots, a
    /// rotating cycle with no start date) the dashboard can't tell rest from training,
    /// so it treats every day as one it could train on (the old behaviour).
    public var scheduleKnown: Bool
    /// Today resolves to a program day.
    public var isTraining: Bool
    /// Today's planned day, when it's a training day.
    public var todayDay: DashboardPlannedDay?
    /// The first date after today with a session (local YYYY-MM-DD), within the lookahead.
    public var nextSessionDate: String?
    public var nextSessionDay: DashboardPlannedDay?
    /// Whole days from today to `nextSessionDate`.
    public var daysUntilNext: Int?

    public init(scheduleKnown: Bool, isTraining: Bool, todayDay: DashboardPlannedDay? = nil,
                nextSessionDate: String? = nil, nextSessionDay: DashboardPlannedDay? = nil, daysUntilNext: Int? = nil) {
        self.scheduleKnown = scheduleKnown
        self.isTraining = isTraining
        self.todayDay = todayDay
        self.nextSessionDate = nextSessionDate
        self.nextSessionDay = nextSessionDay
        self.daysUntilNext = daysUntilNext
    }

    /// A rest day the schedule is sure about.
    public var isRestDay: Bool { scheduleKnown && !isTraining }
}

public enum DashboardLogic {
    // MARK: Today

    /// Resolves today and the next session through `ProgramScheduleReader.resolveDayForDate`
    /// (fixed AND rotating). A slot naming a day the program doesn't have still counts as
    /// training (the server's schedule wins; the label is just unknown).
    public static func today(schedule: ProgramSchedule?, programStartDate: String?, days: [DashboardPlannedDay],
                             today: String, lookahead: Int = 28, timeZone: TimeZone = .current) -> DashboardToday {
        guard let schedule, !schedule.slots.isEmpty, ProgramScheduleReader.ymd(today) != nil else {
            return DashboardToday(scheduleKnown: false, isTraining: true)
        }
        if schedule.mode == .rotating {
            guard let startDate = programStartDate, ProgramScheduleReader.daysBetween(startDate, today) != nil else {
                return DashboardToday(scheduleKnown: false, isTraining: true)
            }
        }
        let slots = ProgramScheduleReader.upcomingSlots(schedule, startDate: programStartDate, from: today,
                                                        count: max(1, lookahead + 1), timeZone: timeZone)
        func day(_ n: Int?) -> DashboardPlannedDay? { n.flatMap { n in days.first { $0.dayNumber == n } } }
        let todayNumber = slots.first?.dayId
        let next = slots.enumerated().dropFirst().first { $0.element.dayId != nil }
        return DashboardToday(
            scheduleKnown: true,
            isTraining: todayNumber != nil,
            todayDay: day(todayNumber),
            nextSessionDate: next?.element.date,
            nextSessionDay: day(next?.element.dayId),
            daysUntilNext: next?.offset)
    }

    static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// When the next session is, for "Next session ___": "tomorrow", a weekday within
    /// the week ("Thu"), else a date ("Dec 12"). Nil when nothing is scheduled.
    public static func nextSessionPhrase(_ today: DashboardToday, timeZone: TimeZone = .current) -> String? {
        guard let date = today.nextSessionDate, let days = today.daysUntilNext else { return nil }
        if days == 1 { return "tomorrow" }
        if days <= 6, let i = ProgramScheduleReader.mondayIndexOf(date, timeZone: timeZone) {
            return ProgramScheduleReader.weekdayLabels[i]
        }
        guard let (_, m, d) = ProgramScheduleReader.ymd(date), (1...12).contains(Int(m)) else { return nil }
        return "\(shortMonths[Int(m) - 1]) \(Int(d))"
    }

    /// The rest-day hero's line: "Rest day. Next session Thu."
    public static func restDayLine(_ today: DashboardToday, timeZone: TimeZone = .current) -> String {
        guard let when = nextSessionPhrase(today, timeZone: timeZone) else { return "Rest day." }
        return "Rest day. Next session \(when)."
    }

    // MARK: Dates

    /// `greet()`: by the local hour.
    public static func greeting(hour: Int) -> String {
        if hour < 12 { return "Good morning" }
        if hour < 17 { return "Good afternoon" }
        return "Good evening"
    }

    public static func greeting(at now: Date = Date(), timeZone: TimeZone = .current) -> String {
        greeting(hour: JSDate.localParts(JSDate.ms(now), timeZone)?.hour ?? 0)
    }

    /// `todayDateString()`: local YYYY-MM-DD.
    public static func todayDateString(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        ProgramScheduleReader.todayDateString(at: now, timeZone: timeZone)
    }

    /// `startOfWeekDateString()`: Monday of the current local week.
    public static func startOfWeekDateString(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let t = JSDate.ms(now)
        let day = JSDate.localParts(t, timeZone)?.weekday ?? 1 // 0 = Sunday
        let diffToMonday = day == 0 ? -6 : 1 - day
        return ProgramScheduleReader.dateString(JSDate.addDays(t, diffToMonday, timeZone), timeZone)
    }

    /// The week strip's first day: three days before today, so today always sits in
    /// the middle of the seven (the arc's front), whatever weekday it is.
    public static func weekStripStartDateString(now: Date = Date(), timeZone: TimeZone = .current) -> String {
        ProgramScheduleReader.dateString(JSDate.addDays(JSDate.ms(now), -3, timeZone), timeZone)
    }

    /// `daysSince(dateStr)`: whole days since `new Date(dateStr)`, floored; infinity
    /// for a missing date.
    ///
    /// NOTE (ported faithfully): `new Date("YYYY-MM-DD")` is UTC midnight, not local,
    /// so a date-only string reads up to a day off east/west of Greenwich.
    public static func daysSince(_ dateStr: String?, now: Date = Date(), timeZone: TimeZone = .current) -> Double {
        guard let dateStr, !dateStr.isEmpty else { return .infinity }
        let then = JSDate.parse(dateStr, timeZone)
        return ((JSDate.ms(now) - then) / JSDate.msPerDay).rounded(.down)
    }

    // MARK: Hero + banner

    /// "PRs this week": personal records dated within the last 7 days.
    public static func recentPrCount(_ prDates: [String], now: Date = Date(), timeZone: TimeZone = .current) -> Int {
        prDates.filter { daysSince($0, now: now, timeZone: timeZone) <= 7 }.count
    }

    /// `showCheckinBanner` once every query has settled: AI mode only, an AI program
    /// must exist, never during calibration, the first one a week after the review,
    /// then every 7 days.
    public static func showCheckinBanner(isIndependent: Bool, hasProgram: Bool, programs: [PhaseRow],
                                         latestCheckinSubmittedAt: String?, onboardingCompletedAt: String?,
                                         now: Date = Date(), timeZone: TimeZone = .current) -> Bool {
        if isIndependent { return false }
        if !hasProgram { return false }
        let gate = Calibration.checkinGate(programs, latestCheckinAt: latestCheckinSubmittedAt, now: now, timeZone: timeZone)
        guard case .open(let firstAfterReview) = gate else { return false }
        if firstAfterReview { return true }
        guard let latest = latestCheckinSubmittedAt else {
            // A program from before calibration existed: the original day-6 nudge.
            guard let start = Calibration.trainingStart(programs, onboardingCompletedAt: onboardingCompletedAt,
                                                        timeZone: timeZone) else { return false }
            return ((JSDate.ms(now) - JSDate.ms(start)) / JSDate.msPerDay).rounded(.down) >= 6
        }
        return daysSince(latest, now: now, timeZone: timeZone) >= 7
    }

    /// The "to go" figure under the progress card.
    public static func toGo(trendWeight: Double, goalWeight: Double?) -> Double? {
        goalWeight.map { abs(trendWeight - $0) }
    }

    /// The hero's quiet line under Start workout (or the rest-day row) when today is one
    /// of the user's cardio days: "Cardio today · 30 min". Nil on other days, with no
    /// cardio days set, or once today's cardio is logged.
    /// - Parameters:
    ///   - cardioDays: the profile's "Mon".."Sun" labels.
    ///   - today: local YYYY-MM-DD.
    public static func cardioTodayHint(cardioDays: [String], minutes: Int?, today: String,
                                       alreadyLogged: Bool) -> String? {
        guard !alreadyLogged, let weekday = weekdayLabel(of: today), cardioDays.contains(weekday) else { return nil }
        if let minutes, minutes > 0 { return "Cardio today · \(minutes) min" }
        return "Cardio today"
    }

    /// "Mon".."Sun" for a YYYY-MM-DD calendar date (the date itself, no time zone).
    public static func weekdayLabel(of date: String) -> String? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let d = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        // Calendar weekday: 1 = Sunday; the labels are Monday-first.
        let index = (cal.component(.weekday, from: d) + 5) % 7
        return ProgramScheduleReader.weekdayLabels[index]
    }

    /// "N/4 logged" on today's check-in.
    public static func loggedCount(weight: Double?, calories: Int?, steps: Int?, cardioType: String?) -> Int {
        [weight != nil, calories != nil, steps != nil, cardioType != nil].filter { $0 }.count
    }

    // MARK: Week strip

    /// The arc's geometry (WeekStrip.tsx): every circle's centre sits on one parabola.
    public enum Arc {
        public static let height: Double = 118
        public static let top: Double = 38
        public static let sink: Double = 1.6
        public static let todaySize: Double = 48
        public static let todayLift: Double = 8
        public static let daySize: Double = 38

        public static func y(offset: Int) -> Double { top + sink * Double(offset * offset) }
        public static func opacity(offset: Int) -> Double { 1 - 0.06 * Double(abs(offset)) }
    }

    /// Seven days from `weekStart` (three days before today). The schedule (fixed by weekday, or a
    /// rotating cycle anchored on the start date) pencils in what a day holds; a logged
    /// session shows either way. (The web's WeekStrip only reads fixed schedules; the
    /// app reads both so the strip agrees with the hero's rest-day state.)
    public static func weekStripDays(weekStart: String, today: String, schedule: ProgramSchedule?,
                                     programStartDate: String?, days: [DashboardPlannedDay],
                                     sessions: [DashboardLoggedSession],
                                     timeZone: TimeZone = .current) -> [WeekStripDay] {
        var byDate: [String: [DashboardLoggedSession]] = [:]
        for s in sessions { byDate[s.date, default: []].append(s) }
        let start = Calibration.parseLocalDateString(weekStart, timeZone: timeZone)
        return (0..<7).map { i in
            let dateValue = start.map { Calibration.addDays($0, i, timeZone: timeZone) }
            let date = dateValue.map { ProgramScheduleReader.todayDateString(at: $0, timeZone: timeZone) } ?? "NaN-NaN-NaN"
            let logged = byDate[date] ?? []
            let plannedNumber = ProgramScheduleReader.resolveDayForDate(
                schedule, startDate: programStartDate, date: date, timeZone: timeZone)
            let planned = plannedNumber.flatMap { n in days.first { $0.dayNumber == n } }
            let parts = dateValue.flatMap { JSDate.localParts(JSDate.ms($0), timeZone) }
            let dom = parts?.day ?? 0
            // weekday: 0 = Sunday; the labels are Monday-first.
            let weekdayIndex = parts.map { ($0.weekday + 6) % 7 } ?? i
            return WeekStripDay(
                date: date,
                weekday: ProgramScheduleReader.weekdayLabels[weekdayIndex],
                dayOfMonth: dom,
                isToday: date == today,
                logged: logged,
                planned: planned,
                label: logged.first?.dayLabel ?? planned?.label
            )
        }
    }

    /// The day's VoiceOver name (the fills and rings can't be heard).
    public static func accessibilityLabel(_ day: WeekStripDay) -> String {
        var s = "\(day.weekday) \(day.dayOfMonth)"
        if let label = day.label {
            s += " - \(label)\(day.done ? ", done" : "")"
        } else {
            s += " - rest day"
        }
        if day.isToday { s += ", today" }
        return s + ", open details"
    }

    /// Calibration walkthrough: today's day number inside the window (day 1 = start).
    public static func calibrationDayNumber(start: Date, now: Date = Date(), timeZone: TimeZone = .current) -> Int {
        let midnight = JSDate.localMidnight(JSDate.ms(now), timeZone)
        return Int(JS.round((midnight - JSDate.ms(start)) / JSDate.msPerDay)) + 1
    }
}

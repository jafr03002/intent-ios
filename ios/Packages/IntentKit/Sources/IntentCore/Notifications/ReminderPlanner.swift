import Foundation

// FEAT-4: which local notifications the phone should have scheduled. Pure: the app
// feeds it the program, the logged sessions and the check-in date, and hands the
// result to UNUserNotificationCenter (no push server). Rules from
// docs/product/notifications-research.md:
// - training reminders on planned training days only, skipped once a session is logged;
// - 17:00 until three sessions have a start time, then `leadMinutes` before the middle
//   of the last ten start times (when the person opened the app to train);
// - someone who usually starts before 08:00 is reminded at 20:00 the evening before
//   instead (quiet hours would otherwise push it past their session);
// - "check-in ready" at 09:00 the day it opens, one follow-up the next evening; the first
//   check-in (day 7 of the program) gets the same pair in its own words;
// - an AI program waiting for its start day gets no training reminders yet;
// - at most one a day (check-in ready > training > follow-up), never 21:00-08:00, and
//   no weights, calories or body weight in the text (lock screens are public).

public enum ReminderKind: String, Sendable, Equatable, CaseIterable {
    case training
    /// An early trainer's reminder, the evening before the session.
    case trainingEve
    case checkinReady
    case checkinFollowUp

    /// Higher wins when two land on the same day. The check-in gets its own day (it
    /// opens once a week); a training reminder beats the follow-up.
    var priority: Int {
        switch self {
        case .checkinReady: 3
        case .training, .trainingEve: 2
        case .checkinFollowUp: 1
        }
    }

    /// Where a tap takes the person (read by the app's notification delegate). The
    /// evening-before one opens Home, not the session picker.
    public var route: String {
        switch self {
        case .training: "start"
        case .trainingEve: "home"
        case .checkinReady, .checkinFollowUp: "checkin"
        }
    }
}

public struct PlannedReminder: Sendable, Equatable {
    /// Stable per kind and day, prefixed `intent.` so a reschedule can clear them all.
    public var id: String
    public var kind: ReminderKind
    /// Local YYYY-MM-DD.
    public var date: String
    public var hour: Int
    public var minute: Int
    public var fireAt: Date
    public var body: String
}

public struct ReminderSession: Sendable, Equatable {
    /// Local YYYY-MM-DD the session was logged on.
    public var date: String
    /// When the session clock started (the logger opening); nil for old logs.
    public var startedAt: Date?

    public init(date: String, startedAt: Date?) {
        self.date = date
        self.startedAt = startedAt
    }
}

public struct ReminderDay: Sendable, Equatable {
    public var dayNumber: Int
    public var label: String

    public init(dayNumber: Int, label: String) {
        self.dayNumber = dayNumber
        self.label = label
    }
}

public struct ReminderSettings: Sendable, Equatable {
    public var training: Bool
    public var checkin: Bool
    /// 0, 15 or 30: how long before the usual start time (once it's known).
    public var leadMinutes: Int

    public static let leadChoices = [0, 15, 30]
    public static let standard = ReminderSettings(training: true, checkin: true, leadMinutes: 15)

    public init(training: Bool, checkin: Bool, leadMinutes: Int) {
        self.training = training
        self.checkin = checkin
        self.leadMinutes = leadMinutes
    }
}

public struct ReminderInputs: Sendable {
    public var schedule: ProgramSchedule?
    public var programStartDate: String?
    /// An AI program only starts once its start day is picked; until then (nil start
    /// date) there is nothing to remind about. Manual programs have no start date.
    public var requiresStartDate: Bool
    public var days: [ReminderDay]
    public var sessions: [ReminderSession]
    /// The day the next check-in opens (local YYYY-MM-DD), or nil for none.
    public var checkinOpensOn: String?
    /// That check-in is the first one, at the end of the first week.
    public var checkinIsFirst: Bool
    public var settings: ReminderSettings

    public init(schedule: ProgramSchedule?, programStartDate: String?, requiresStartDate: Bool = false,
                days: [ReminderDay], sessions: [ReminderSession], checkinOpensOn: String?,
                checkinIsFirst: Bool = false, settings: ReminderSettings) {
        self.schedule = schedule
        self.programStartDate = programStartDate
        self.requiresStartDate = requiresStartDate
        self.days = days
        self.sessions = sessions
        self.checkinOpensOn = checkinOpensOn
        self.checkinIsFirst = checkinIsFirst
        self.settings = settings
    }
}

public enum ReminderPlanner {
    public static let idPrefix = "intent."
    /// iOS keeps at most 64 pending; two weeks is far below that and is refreshed on
    /// every Home load.
    public static let horizonDays = 14
    /// The day of the program the first check-in opens.
    public static let firstCheckinDay = 7
    /// Until this many sessions have a start time, reminders go at `defaultMinute`.
    public static let sessionsBeforeLearning = 3
    public static let learnFromLast = 10
    public static let defaultMinute = 17 * 60
    public static let checkinReadyMinute = 9 * 60
    public static let checkinFollowUpMinute = 19 * 60
    /// Early trainers (usual start before `earliestMinute`) hear the evening before.
    public static let eveningBeforeMinute = 20 * 60
    /// Quiet hours are 21:00-08:00: nothing fires outside [08:00, 21:00).
    public static let earliestMinute = 8 * 60
    public static let latestMinute = 21 * 60 - 1

    public static func plan(_ input: ReminderInputs, now: Date = Date(),
                            timeZone tz: TimeZone = .current) -> [PlannedReminder] {
        var candidates: [PlannedReminder] = []
        let today = ProgramScheduleReader.todayDateString(at: now, timeZone: tz)

        let awaitingStart = input.requiresStartDate && (input.programStartDate ?? "").isEmpty
        if input.settings.training, !awaitingStart {
            let usual = usualStartMinute(input.sessions, timeZone: tz)
            let eve = usual.map { $0 < earliestMinute } ?? false
            let minute = eve ? eveningBeforeMinute
                : trainingMinute(input.sessions, leadMinutes: input.settings.leadMinutes, timeZone: tz)
            let logged = Set(input.sessions.map(\.date))
            for slot in ProgramScheduleReader.upcomingSlots(input.schedule, startDate: input.programStartDate,
                                                            from: today, count: horizonDays, timeZone: tz) {
                guard let dayNumber = slot.dayId,
                      let day = input.days.first(where: { $0.dayNumber == dayNumber }) else { continue }
                if let start = input.programStartDate, !start.isEmpty,
                   let offset = ProgramScheduleReader.daysBetween(start, slot.date), offset < 0 { continue }
                if logged.contains(slot.date) { continue }
                let body = eve
                    ? "Tomorrow: \(day.label). Everything's ready for the morning."
                    : "\(day.label) is ready. Tap to start."
                let fireDate = eve ? dayBefore(slot.date, tz) : slot.date
                if let fireDate,
                   let r = make(eve ? .trainingEve : .training, date: fireDate, minute: minute, body: body,
                                now: now, tz: tz) {
                    candidates.append(r)
                }
            }
        }

        if input.settings.checkin, let opens = input.checkinOpensOn,
           let opensAt = Calibration.parseLocalDateString(opens, timeZone: tz) {
            let readyDate = Calibration.localDateString(opensAt, timeZone: tz)
            let followDate = Calibration.localDateString(Calibration.addDays(opensAt, 1, timeZone: tz), timeZone: tz)
            if let r = make(.checkinReady, date: readyDate, minute: checkinReadyMinute,
                            body: input.checkinIsFirst ? "Your first check-in is open. Tell me how the week felt."
                                : "Your weekly check-in is ready: two minutes.", now: now, tz: tz) {
                candidates.append(r)
            }
            if let r = make(.checkinFollowUp, date: followDate, minute: checkinFollowUpMinute,
                            body: input.checkinIsFirst ? "Your first check-in is still open. A few answers and I'll adjust your plan."
                                : "Your check-in is still open. Two minutes to shape next week.", now: now, tz: tz) {
                candidates.append(r)
            }
        }

        // At most one a day: the highest priority wins.
        var byDate: [String: PlannedReminder] = [:]
        for r in candidates {
            if let kept = byDate[r.date], kept.kind.priority >= r.kind.priority { continue }
            byDate[r.date] = r
        }
        return byDate.values.sorted { $0.fireAt < $1.fireAt }
    }

    /// Minute of the day for training reminders: 17:00 until enough start times are
    /// known, then `leadMinutes` before their median, kept out of quiet hours.
    public static func trainingMinute(_ sessions: [ReminderSession], leadMinutes: Int,
                                      timeZone tz: TimeZone = .current) -> Int {
        guard let usual = usualStartMinute(sessions, timeZone: tz) else { return defaultMinute }
        return clamp(usual - max(0, leadMinutes))
    }

    /// The middle of the last ten start times (minute of the local day), or nil while
    /// fewer than three sessions carry one. `sessions` may come in any order.
    public static func usualStartMinute(_ sessions: [ReminderSession], timeZone tz: TimeZone = .current) -> Int? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let starts = sessions.compactMap(\.startedAt).sorted(by: >).prefix(learnFromLast)
        guard starts.count >= sessionsBeforeLearning else { return nil }
        let minutes = starts.map { d -> Int in
            let c = cal.dateComponents([.hour, .minute], from: d)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }.sorted()
        let n = minutes.count
        return n % 2 == 1 ? minutes[n / 2] : (minutes[n / 2 - 1] + minutes[n / 2]) / 2
    }

    /// The local day the next weekly check-in opens, from the check-in gate. Nil in
    /// independent mode, without a program, during the first week (that one is
    /// `firstCheckinOpensOn`), and before anyone has checked in.
    public static func checkinOpensOn(gate: CheckinGate, latestSubmittedAt: String?, now: Date = Date(),
                                      timeZone tz: TimeZone = .current) -> String? {
        switch gate {
        case .closedForCalibration:
            return nil
        case .closedUntil(let date):
            return date.timeIntervalSince1970.isFinite ? Calibration.localDateString(date, timeZone: tz) : nil
        case .open(firstAfterReview: true):
            return ProgramScheduleReader.todayDateString(at: now, timeZone: tz)
        case .open(firstAfterReview: false):
            guard let latest = latestSubmittedAt, !latest.isEmpty else { return nil }
            let t = JSDate.parse(latest, tz)
            guard t.isFinite else { return nil }
            let opens = JSDate.addDays(t, 7, tz)
            return ProgramScheduleReader.dateString(opens, tz)
        }
    }

    /// The first check-in opens on day 7, where day 1 is the program's start date
    /// (the server's rule). Nil until a start day is picked.
    public static func firstCheckinOpensOn(startDate: String?, timeZone tz: TimeZone = .current) -> String? {
        guard let startDate, !startDate.isEmpty,
              let start = Calibration.parseLocalDateString(startDate, timeZone: tz) else { return nil }
        return Calibration.localDateString(Calibration.addDays(start, firstCheckinDay - 1, timeZone: tz), timeZone: tz)
    }

    static func clamp(_ minute: Int) -> Int { min(max(minute, earliestMinute), latestMinute) }

    private static func dayBefore(_ date: String, _ tz: TimeZone) -> String? {
        guard let midnight = Calibration.parseLocalDateString(date, timeZone: tz) else { return nil }
        return Calibration.localDateString(Calibration.addDays(midnight, -1, timeZone: tz), timeZone: tz)
    }

    private static func make(_ kind: ReminderKind, date: String, minute: Int, body: String,
                             now: Date, tz: TimeZone) -> PlannedReminder? {
        guard let midnight = Calibration.parseLocalDateString(date, timeZone: tz) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let m = clamp(minute)
        guard let fireAt = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: midnight),
              fireAt > now else { return nil }
        return PlannedReminder(id: "\(idPrefix)\(kind.rawValue).\(date)", kind: kind, date: date,
                               hour: m / 60, minute: m % 60, fireAt: fireAt, body: body)
    }
}

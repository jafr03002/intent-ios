import Foundation

/// The one-off moments around the dashboard's check-in card, from GET /checkins/due.
///
/// - `ready`: a weekly check-in has opened. A centered card with Genie, shown once on
///   the first Home open of its window.
/// - `firstWeekDone`: the first check-in (day 7). A full-screen "your first week is
///   done", shown once.
/// - `lastDay`: the weekly window's last day. Not a modal: Genie peeks out beside
///   the card with one line, until it's dismissed.
///
/// Each one shows once per check-in (keyed by kind and `dueOn`), so opening the app
/// again never nags. The card itself is always the way in, and a dismissed popup
/// leaves it where it is.
public enum CheckinPopup: String, Sendable, Equatable, Identifiable {
    public var id: String { rawValue }

    case ready
    case firstWeekDone
    case lastDay
}

public enum CheckinPopups {
    /// Days a weekly check-in is offered: the due day and the 3 after. Mirrors the
    /// server's WEEKLY_CHECKIN_WINDOW_DAYS (lib/checkinDue.ts), which stops offering
    /// it after that; the app only needs to know which day is the last.
    public static let weeklyWindowDays = 4

    /// The weekly window's last day ("2 min · last day" on the card).
    public static func isLastDay(kind: String?, daysOverdue: Int?) -> Bool {
        kind == "weekly" && daysOverdue == weeklyWindowDays - 1
    }

    /// The UserDefaults key recording that `popup` was shown for the check-in due on `dueOn`.
    public static func seenKey(_ popup: CheckinPopup, dueOn: String) -> String {
        "checkinPopup.\(popup.rawValue).\(dueOn)"
    }

    /// Which popup to show now, if any. `seen` says whether a key was already shown.
    /// The first check-in never expires, so its moment waits for the first open on
    /// or after day 7. A weekly one says "ready" on the first open before its last
    /// day, and "last day" on the last day.
    public static func popup(kind: String?, dueOn: String?, daysOverdue: Int?,
                             seen: (String) -> Bool) -> CheckinPopup? {
        guard let dueOn, let daysOverdue, daysOverdue >= 0 else { return nil }
        let candidate: CheckinPopup
        switch kind {
        case "first":
            candidate = .firstWeekDone
        case "weekly":
            if daysOverdue >= weeklyWindowDays { return nil }
            candidate = isLastDay(kind: kind, daysOverdue: daysOverdue) ? .lastDay : .ready
        default:
            return nil
        }
        return seen(seenKey(candidate, dueOn: dueOn)) ? nil : candidate
    }

    /// Sessions logged in the 7 days up to and including `today` (YYYY-MM-DD strings
    /// compare in date order), for the first-week moment's "4/4 sessions".
    public static func sessionsInLastWeek(workoutDates: [String], today: String,
                                          timeZone: TimeZone = .current) -> Int {
        guard let todayDate = Calibration.parseLocalDateString(today, timeZone: timeZone) else { return 0 }
        let from = Calibration.localDateString(Calibration.addDays(todayDate, -6, timeZone: timeZone), timeZone: timeZone)
        return Set(workoutDates.map { String($0.prefix(10)) }.filter { $0 >= from && $0 <= today }).count
    }
}

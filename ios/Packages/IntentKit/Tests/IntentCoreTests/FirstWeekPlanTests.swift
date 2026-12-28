import Foundation
import Testing
@testable import IntentCore

@Suite struct FirstWeekPlanTests {
    private let tz = TimeZone(identifier: "Europe/Stockholm")!
    private let days = [DashboardPlannedDay(dayNumber: 1, label: "Upper 1"), DashboardPlannedDay(dayNumber: 2, label: "Lower 1"),
                        DashboardPlannedDay(dayNumber: 3, label: "Upper 2"), DashboardPlannedDay(dayNumber: 4, label: "Lower 2")]
    /// Monday-first: Mon, Tue, Thu, Fri.
    private let schedule = ProgramSchedule(mode: .fixed, slots: [1, 2, nil, 3, 4, nil, nil])

    private func plan(today: String, schedule: ProgramSchedule?) -> FirstWeekPlan {
        // 28 December 2026 is a Monday.
        FirstWeekPlan(start: Calibration.parseLocalDateString("2026-12-28", timeZone: tz)!,
                      now: Calibration.parseLocalDateString(today, timeZone: tz)!.addingTimeInterval(10 * 3600),
                      schedule: schedule, programStartDate: "2026-12-28", programDays: days, timeZone: tz)
    }

    @Test func startDay() {
        let p = plan(today: "2026-12-28", schedule: schedule)
        #expect(p.days.map(\.session) == ["Upper 1", "Lower 1", nil, "Upper 2", "Lower 2", nil, nil])
        #expect(p.todayNumber == 1)
        #expect(p.sessionsTitle == "Four sessions")
        #expect(p.sessionsDetail == "Upper 1 is today. Just tick off each set, there are no weights to log.")
        #expect(p.checkinDate == "Sunday 3 January")
        #expect(!p.isCheckinOpen)
    }

    @Test func openedLater() {
        #expect(plan(today: "2026-12-30", schedule: schedule).sessionsDetail.hasPrefix("Upper 2 is next, on Thursday."))
        let last = plan(today: "2027-01-03", schedule: schedule)
        #expect(last.isCheckinOpen)
        #expect(last.sessionsDetail == "Just tick off each set, there are no weights to log.")
    }

    @Test func withoutASchedule() {
        let p = plan(today: "2026-12-28", schedule: nil)
        #expect(p.sessionsTitle == "Four sessions")
        #expect(p.days.allSatisfy { $0.session == nil })
        #expect(p.sessionsDetail == "Just tick off each set, there are no weights to log.")
    }
}

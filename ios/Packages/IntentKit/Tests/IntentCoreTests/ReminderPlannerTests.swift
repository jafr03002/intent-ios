import Foundation
import Testing
@testable import IntentCore

// FEAT-4: the local notification plan (docs/product/notifications-research.md).

private let stockholm = TimeZone(identifier: "Europe/Stockholm")!

private func at(_ date: String, _ hour: Int, _ minute: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = stockholm
    let p = date.split(separator: "-").map { Int($0)! }
    return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hour, minute: minute))!
}

// Mon / Wed / Fri, Upper / Lower / Full. 2026-12-14 is a Monday.
private let schedule = ProgramSchedule(mode: .fixed, slots: [1, nil, 2, nil, 3, nil, nil])
private let days = [ReminderDay(dayNumber: 1, label: "Upper"), ReminderDay(dayNumber: 2, label: "Lower"),
                    ReminderDay(dayNumber: 3, label: "Full body")]

private func inputs(sessions: [ReminderSession] = [], start: String? = "2026-12-14", aiProgram: Bool = false,
                    checkin: String? = nil, settings: ReminderSettings = .standard) -> ReminderInputs {
    ReminderInputs(schedule: schedule, programStartDate: start, requiresStartDate: aiProgram, days: days,
                   sessions: sessions, checkinOpensOn: checkin, settings: settings)
}

@Suite("Reminder planner (FEAT-4)")
struct ReminderPlannerTests {
    @Test func firstSessionsGoAtFivePm() {
        let plan = ReminderPlanner.plan(inputs(), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(plan.allSatisfy { $0.kind == .training })
        #expect(plan.map(\.date).prefix(3) == ["2026-12-14", "2026-12-16", "2026-12-18"])
        #expect(plan.allSatisfy { $0.hour == 17 && $0.minute == 0 })
        #expect(plan[0].body == "Upper is ready. Tap to start.")
        #expect(plan[1].body == "Lower is ready. Tap to start.")
        #expect(plan.count == 6) // two weeks of Mon/Wed/Fri
    }

    @Test func nothingBeforeTheStartDate() {
        let plan = ReminderPlanner.plan(inputs(start: "2026-12-18"), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(plan.first?.date == "2026-12-18")
        #expect(plan.first?.body == "Full body is ready. Tap to start.")
    }

    @Test func skipsADayAlreadyTrainedAndPastTimes() {
        let s = [ReminderSession(date: "2026-12-14", startedAt: at("2026-12-14", 7))]
        let plan = ReminderPlanner.plan(inputs(sessions: s), now: at("2026-12-14", 8), timeZone: stockholm)
        #expect(plan.first?.date == "2026-12-16")
        #expect(plan.first?.body == "Lower is ready. Tap to start.")
        // 18:00 on the Monday: today's 17:00 has passed.
        let late = ReminderPlanner.plan(inputs(), now: at("2026-12-14", 18), timeZone: stockholm)
        #expect(late.first?.date == "2026-12-16")
    }

    @Test func learnsTheUsualTimeFromTheThirdSession() {
        let two = [ReminderSession(date: "2026-12-07", startedAt: at("2026-12-07", 18, 30)),
                   ReminderSession(date: "2026-12-09", startedAt: at("2026-12-09", 18, 40))]
        #expect(ReminderPlanner.trainingMinute(two, leadMinutes: 15, timeZone: stockholm) == 17 * 60)
        let three = two + [ReminderSession(date: "2026-12-11", startedAt: at("2026-12-11", 19, 0))]
        // Median 18:40, 15 minutes before.
        #expect(ReminderPlanner.trainingMinute(three, leadMinutes: 15, timeZone: stockholm) == 18 * 60 + 25)
        #expect(ReminderPlanner.trainingMinute(three, leadMinutes: 0, timeZone: stockholm) == 18 * 60 + 40)
        // Old logs without a start time don't count.
        let noTimes = two + [ReminderSession(date: "2026-12-11", startedAt: nil)]
        #expect(ReminderPlanner.usualStartMinute(noTimes, timeZone: stockholm) == nil)
    }

    @Test func usesOnlyTheLastTenStarts() {
        let old = (1...10).map { ReminderSession(date: "2026-11-\(10 + $0)", startedAt: at("2026-11-\(10 + $0)", 7)) }
        let recent = (1...10).map { ReminderSession(date: "2026-12-0\($0 % 9 + 1)", startedAt: at("2026-12-01", 12).addingTimeInterval(Double($0) * 86_400)) }
        #expect(ReminderPlanner.usualStartMinute(old + recent, timeZone: stockholm) == 12 * 60)
    }

    @Test func neverInQuietHours() {
        let early = (0..<3).map { ReminderSession(date: "2026-12-0\($0 + 1)", startedAt: at("2026-12-0\($0 + 1)", 6)) }
        #expect(ReminderPlanner.trainingMinute(early, leadMinutes: 30, timeZone: stockholm) == 8 * 60)
        let late = (0..<3).map { ReminderSession(date: "2026-12-0\($0 + 1)", startedAt: at("2026-12-0\($0 + 1)", 22, 30)) }
        #expect(ReminderPlanner.trainingMinute(late, leadMinutes: 0, timeZone: stockholm) == 21 * 60 - 1)
    }

    @Test func checkinReadyAndOneFollowUp() {
        let off = ReminderSettings(training: false, checkin: true, leadMinutes: 15)
        let plan = ReminderPlanner.plan(inputs(checkin: "2026-12-20", settings: off), now: at("2026-12-14", 10),
                                        timeZone: stockholm)
        #expect(plan.map(\.kind) == [.checkinReady, .checkinFollowUp])
        #expect(plan.map(\.date) == ["2026-12-20", "2026-12-21"])
        #expect(plan[0].hour == 9 && plan[1].hour == 19)
        #expect(plan.allSatisfy { $0.kind.route == "checkin" })
    }

    @Test func atMostOneADayTrainingWins() {
        // Check-in opens Sun 20th (rest day), follow-up Mon 21st (training day).
        let plan = ReminderPlanner.plan(inputs(checkin: "2026-12-20"), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(Set(plan.map(\.date)).count == plan.count)
        #expect(plan.first { $0.date == "2026-12-20" }?.kind == .checkinReady)
        #expect(plan.first { $0.date == "2026-12-21" }?.kind == .training)
        #expect(!plan.contains { $0.kind == .checkinFollowUp })
    }

    @Test func togglesOffMeansNothing() {
        let off = ReminderSettings(training: false, checkin: false, leadMinutes: 15)
        #expect(ReminderPlanner.plan(inputs(checkin: "2026-12-20", settings: off), now: at("2026-12-14", 10),
                                     timeZone: stockholm).isEmpty)
    }

    @Test func noNumbersInAnyText() {
        let plan = ReminderPlanner.plan(inputs(checkin: "2026-12-20"), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(!plan.isEmpty)
        #expect(plan.allSatisfy { $0.body.rangeOfCharacter(from: .decimalDigits) == nil })
        #expect(plan.allSatisfy { $0.id.hasPrefix(ReminderPlanner.idPrefix) })
    }

    @Test func checkinOpensOnFromTheGate() {
        let now = at("2026-12-14", 10)
        #expect(ReminderPlanner.checkinOpensOn(gate: .closedForCalibration, latestSubmittedAt: nil, now: now,
                                               timeZone: stockholm) == nil)
        #expect(ReminderPlanner.checkinOpensOn(gate: .open(firstAfterReview: true), latestSubmittedAt: nil, now: now,
                                               timeZone: stockholm) == "2026-12-14")
        #expect(ReminderPlanner.checkinOpensOn(gate: .closedUntil(at("2026-12-19", 15)), latestSubmittedAt: nil,
                                               now: now, timeZone: stockholm) == "2026-12-19")
        #expect(ReminderPlanner.checkinOpensOn(gate: .open(firstAfterReview: false),
                                               latestSubmittedAt: "2026-12-13T08:30:00.000Z", now: now,
                                               timeZone: stockholm) == "2026-12-20")
        #expect(ReminderPlanner.checkinOpensOn(gate: .open(firstAfterReview: false), latestSubmittedAt: nil,
                                               now: now, timeZone: stockholm) == nil)
    }

    @Test func firstCheckinHasItsOwnReminder() {
        #expect(ReminderPlanner.firstCheckinOpensOn(startDate: "2026-12-14", timeZone: stockholm) == "2026-12-20")
        #expect(ReminderPlanner.firstCheckinOpensOn(startDate: "2026-12-28", timeZone: stockholm) == "2027-01-03")
        #expect(ReminderPlanner.firstCheckinOpensOn(startDate: nil, timeZone: stockholm) == nil)
        #expect(ReminderPlanner.firstCheckinOpensOn(startDate: "", timeZone: stockholm) == nil)
        var input = inputs(checkin: "2026-12-20", settings: ReminderSettings(training: false, checkin: true, leadMinutes: 15))
        input.checkinIsFirst = true
        let plan = ReminderPlanner.plan(input, now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(plan.map(\.kind) == [.checkinReady, .checkinFollowUp])
        #expect(plan.map(\.date) == ["2026-12-20", "2026-12-21"])
        #expect(plan.allSatisfy { $0.body.contains("first check-in") && !$0.body.contains("weekly") })
        #expect(plan.allSatisfy { $0.body.rangeOfCharacter(from: .decimalDigits) == nil })
        // Once both moments have passed there is nothing left to send.
        #expect(ReminderPlanner.plan(input, now: at("2026-12-22", 10), timeZone: stockholm).isEmpty)
    }

    @Test func earlyTrainersHearTheEveningBefore() {
        // Usually starts at 06:00: each reminder goes at 20:00 the day before.
        let early = (1...3).map { ReminderSession(date: "2026-12-0\($0)", startedAt: at("2026-12-0\($0)", 6)) }
        let plan = ReminderPlanner.plan(inputs(sessions: early), now: at("2026-12-14", 10), timeZone: stockholm)
        // Monday's session has no evening before left; Wednesday's goes Tuesday 20:00.
        #expect(plan.first?.date == "2026-12-15")
        #expect(plan.allSatisfy { $0.kind == .trainingEve && $0.hour == 20 && $0.minute == 0 })
        #expect(plan.first?.body == "Tomorrow: Lower. Everything's ready for the morning.")
        #expect(plan.first?.kind.route == "home")
        #expect(plan.allSatisfy { $0.body.rangeOfCharacter(from: .decimalDigits) == nil })
        // 08:10 with a 15-minute lead is not an early trainer: clamped to 08:00 the same day.
        let eight = (1...3).map { ReminderSession(date: "2026-12-0\($0)", startedAt: at("2026-12-0\($0)", 8, 10)) }
        let same = ReminderPlanner.plan(inputs(sessions: eight), now: at("2026-12-14", 7), timeZone: stockholm)
        #expect(same.first?.kind == .training && same.first?.date == "2026-12-14" && same.first?.hour == 8)
    }

    @Test func checkinWinsItsOwnDay() {
        // Check-in opens Wed 16th, a training day: the check-in reminder goes, training doesn't.
        let plan = ReminderPlanner.plan(inputs(checkin: "2026-12-16"), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(plan.first { $0.date == "2026-12-16" }?.kind == .checkinReady)
        #expect(Set(plan.map(\.date)).count == plan.count)
    }

    @Test func aiProgramWaitsForItsStartDay() {
        let waiting = ReminderPlanner.plan(inputs(start: nil, aiProgram: true, checkin: "2026-12-20"),
                                           now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(!waiting.contains { $0.kind == .training || $0.kind == .trainingEve })
        // A manual program has no start date and still gets them.
        let manual = ReminderPlanner.plan(inputs(start: nil), now: at("2026-12-14", 10), timeZone: stockholm)
        #expect(manual.first?.kind == .training)
    }
}

import Foundation
import Testing
@testable import IntentCore

@Suite("tour planner")
struct TourPlannerTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        c.locale = Locale(identifier: "en_US")
        return c
    }

    /// November 2026; the 4th is a Wednesday.
    func at(_ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))!
    }

    func plan(_ mode: TourContext.Mode = .ai, program: Bool = true, calibrating: Bool = false,
              training: Bool = false, next: Date? = nil) -> [TourStep] {
        TourPlanner.steps(for: TourContext(
            mode: mode, hasProgram: program, isCalibrating: calibrating,
            todayIsTraining: training, nextSessionDate: next, now: at(4, 9)
        ), calendar: cal)
    }

    func step(_ steps: [TourStep], _ id: String) -> TourStep? { steps.first { $0.id == id } }

    @Test func trainingDay() {
        let s = plan(training: true)
        #expect(s.map(\.id) == ["intro", "today", "dailyCheckin", "programTab"])
        #expect(step(s, "today") == TourStep(id: "today", kind: .info, anchor: "todayHero",
                                             text: "Today's session is ready. Tap Start when you're at the gym."))
        #expect(s.first?.kind == .center && s.first?.anchor == nil)
        #expect(step(s, "dailyCheckin")?.anchor == "dailyCheckin")
        #expect(step(s, "dailyCheckin")?.text == "One tap a day keeps your plan tuned to you.")
        #expect(s.last?.kind == .handOff && s.last?.anchor == "programTab")
        #expect(s.last?.text == "Your whole week lives here. Tap to have a look.")
    }

    @Test func restDayNamesTheWeekday() {
        let s = plan(next: at(6, 7)) // Friday
        #expect(step(s, "today")?.anchor == "weekStrip")
        #expect(step(s, "today")?.kind == .info)
        #expect(step(s, "today")?.text == "Today's a rest day. Your next session is Friday.")
    }

    @Test func restDayWithSessionTomorrow() {
        // Calendar days, not 24h spans: late tomorrow and just past midnight both count.
        #expect(step(plan(next: at(5, 22)), "today")?.text == "Today's a rest day. Your next session is tomorrow.")
        #expect(step(plan(next: at(5, 0)), "today")?.text == "Today's a rest day. Your next session is tomorrow.")
    }

    @Test func restDayWithoutKnownNextSession() {
        #expect(step(plan(next: nil), "today")?.text == "Today's a rest day.")
        // A "next" date that isn't after today is ignored rather than misnamed.
        #expect(step(plan(next: at(4, 18)), "today")?.text == "Today's a rest day.")
    }

    @Test func noProgramAI() {
        let s = plan(program: false)
        #expect(s.map(\.id) == ["intro", "today", "dailyCheckin"])
        #expect(step(s, "today")?.anchor == "todayHero")
        #expect(step(s, "today")?.text == "Tap here and I'll build your program.")
        #expect(!s.contains { $0.kind == .handOff })
    }

    @Test func independent() {
        let s = plan(.independent, training: true)
        #expect(s.map(\.id) == ["intro", "today", "programTab"])
        #expect(s.first?.text == "You're set up. Quick look around?")
        #expect(step(s, "dailyCheckin") == nil)

        let none = plan(.independent, program: false)
        #expect(none.map(\.id) == ["intro", "today"])
        #expect(step(none, "today")?.text == "Your plan lives here once you set it up.")
        #expect(step(none, "today")?.anchor == "todayHero")
    }

    @Test func calibration() {
        let s = plan(calibrating: true, training: true)
        #expect(s.map(\.id) == ["intro", "today", "dailyCheckin", "calibration", "programTab"])
        #expect(s.first?.text == "I've set up your first week. Quick look around?")
        let c = step(s, "calibration")
        #expect(c?.kind == .center && c?.anchor == nil)
        #expect(c?.text == "This week I'm just watching how you train. I'll prep a quick briefing before each session, and after a week you can ask me for your review.")
    }

    @Test func notCalibrating() {
        let s = plan(calibrating: false, training: true)
        #expect(s.first?.text == "Your plan is set up. Quick look around?")
        #expect(step(s, "calibration") == nil)
    }

    @Test func atMostFiveStepsWithUniqueIds() {
        for mode in [TourContext.Mode.ai, .independent] {
            for program in [true, false] {
                for calibrating in [true, false] {
                    for training in [true, false] {
                        for next in [nil, at(5), at(8)] as [Date?] {
                            let s = plan(mode, program: program, calibrating: calibrating, training: training, next: next)
                            #expect(s.count <= TourPlanner.maxSteps)
                            #expect(Set(s.map(\.id)).count == s.count)
                            #expect(s.first?.id == "intro")
                            // A hand-off ends the tour, so it can only be last.
                            #expect(s.dropLast().allSatisfy { $0.kind != .handOff })
                            #expect(s.allSatisfy { ($0.kind == .center) == ($0.anchor == nil) })
                        }
                    }
                }
            }
        }
    }

    @Test func copyFollowsTheVoiceRules() {
        let banned = ["you need to", "you must", "make sure", "don't forget", "every day", "required", "3 weeks", "!"]
        let all = [plan(), plan(program: false), plan(calibrating: true, training: true), plan(.independent, program: false)]
            .flatMap { $0 }.map { $0.text.lowercased() }
        for text in all {
            for word in banned { #expect(!text.contains(word), "\(text) contains \(word)") }
        }
    }
}

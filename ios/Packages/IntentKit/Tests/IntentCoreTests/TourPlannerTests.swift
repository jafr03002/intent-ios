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
              training: Bool = false, next: Date? = nil, today: String? = nil, nextLabel: String? = nil) -> [TourStep] {
        TourPlanner.homeSteps(for: TourContext(
            mode: mode, hasProgram: program, isCalibrating: calibrating,
            todayIsTraining: training, nextSessionDate: next, now: at(4, 9),
            todayLabel: today, nextSessionLabel: nextLabel
        ), calendar: cal)
    }

    func step(_ steps: [TourStep], _ id: String) -> TourStep? { steps.first { $0.id == id } }

    @Test func trainingDay() {
        let s = plan(training: true, today: "Upper A")
        #expect(s.map(\.id) == ["intro", "today", "dailyCheckin", "goalProgress", "programTab"])
        #expect(step(s, "today") == TourStep(id: "today", kind: .info, anchor: "todayHero",
                                             text: "Here's where you can start today's workout. Today it's Upper A."))
        #expect(s.first?.kind == .center && s.first?.anchor == nil)
        #expect(step(s, "dailyCheckin")?.text == "Log your weight and steps here each day. I'll use them to fine-tune your plan.")
        #expect(step(s, "goalProgress")?.anchor == "goalProgress")
        #expect(s.last?.kind == .handOff && s.last?.anchor == "programTab")
        #expect(s.last?.text == "Here's the program I built for you. Start workouts and see your full plan here.")
    }

    @Test func trainingDayWithoutALabel() {
        #expect(step(plan(training: true), "today")?.text == "Here's where you can start today's workout.")
    }

    @Test func restDayNamesTheNextSession() {
        #expect(step(plan(next: at(6, 7), nextLabel: "Lower A"), "today")?.text == "Today's a rest day. Next up: Lower A, Friday.")
        #expect(step(plan(next: at(5, 7), nextLabel: "Lower A"), "today")?.text == "Today's a rest day. Next up: Lower A, tomorrow.")
    }

    @Test func restDayNamesTheWeekday() {
        let s = plan(next: at(6, 7)) // Friday
        #expect(step(s, "today")?.anchor == "weekStrip")
        #expect(step(s, "today")?.text == "Today's a rest day. Your next session is Friday.")
    }

    @Test func restDayWithSessionTomorrow() {
        // Calendar days, not 24h spans: late tomorrow and just past midnight both count.
        #expect(step(plan(next: at(5, 22)), "today")?.text == "Today's a rest day. Your next session is tomorrow.")
        #expect(step(plan(next: at(5, 0)), "today")?.text == "Today's a rest day. Your next session is tomorrow.")
    }

    @Test func restDayWithoutKnownNextSession() {
        #expect(step(plan(next: nil), "today")?.text == "Today's a rest day.")
        #expect(step(plan(next: at(4, 18)), "today")?.text == "Today's a rest day.")
    }

    @Test func noProgramAI() {
        let s = plan(program: false)
        #expect(s.map(\.id) == ["intro", "today", "dailyCheckin", "goalProgress"])
        #expect(step(s, "today")?.text == "Tap here and I'll build your program.")
        #expect(!s.contains { $0.kind == .handOff })
    }

    @Test func independent() {
        let s = plan(.independent, training: true)
        #expect(s.map(\.id) == ["intro", "today", "goalProgress", "programTab"])
        #expect(s.first?.text == "You're set up. Quick look around?")
        #expect(s.last?.text == "Your program lives here. Tap to have a look.")

        let none = plan(.independent, program: false)
        #expect(none.map(\.id) == ["intro", "today", "goalProgress"])
        #expect(step(none, "today")?.text == "Your plan lives here once you set it up.")
    }

    @Test func calibratingIntro() {
        let s = plan(calibrating: true, training: true)
        #expect(s.first?.text == "I've set up your first week. Quick look around?")
        #expect(step(s, "calibration") == nil)
        #expect(plan(training: true).first?.text == "Your plan is set up. Quick look around?")
    }

    @Test func homeShape() {
        for mode in [TourContext.Mode.ai, .independent] {
            for program in [true, false] {
                for calibrating in [true, false] {
                    for training in [true, false] {
                        for next in [nil, at(5), at(8)] as [Date?] {
                            let s = plan(mode, program: program, calibrating: calibrating, training: training, next: next)
                            #expect(s.count <= TourPlanner.maxSteps)
                            #expect(Set(s.map(\.id)).count == s.count)
                            #expect(s.first?.id == "intro")
                            #expect(s.dropLast().allSatisfy { $0.kind != .handOff })
                            #expect(s.allSatisfy { ($0.kind == .center) == ($0.anchor == nil) })
                        }
                    }
                }
            }
        }
    }

    @Test func programChapter() {
        let s = TourPlanner.programSteps(mode: .ai)
        #expect(s.map(\.id) == ["programOverview", "dayPills", "exerciseList", "progressButton", "nutritionTab"])
        #expect(s.map(\.kind) == [.center, .action, .info, .optionalAction, .handOff])
        #expect(s.last?.anchor == "nutritionTab")
    }

    @Test func nutritionChapter() {
        let s = TourPlanner.nutritionSteps()
        #expect(s.first?.kind == .center && s.first?.anchor == nil)
        #expect(Set(s.map(\.id)).count == s.count)
        #expect(!s.contains { $0.kind == .handOff })
        #expect(s.dropFirst().allSatisfy { $0.anchor != nil })
        #expect(s.last?.id == TourPlanner.NutritionStep.demoReset)
    }

    @Test func copyFollowsTheVoiceRules() {
        // Genie's own demo lines may be playful ("my favourite!"); the rest may not shout.
        let banned = ["you need to", "you must", "make sure", "don't forget", "every day", "required", "3 weeks"]
        let homes = [plan(), plan(program: false), plan(calibrating: true, training: true), plan(.independent, program: false)]
        let all = (homes.flatMap { $0 } + TourPlanner.programSteps(mode: .ai) + TourPlanner.nutritionSteps())
        for text in all.map({ $0.text.lowercased() }) {
            for word in banned { #expect(!text.contains(word), "\(text) contains \(word)") }
        }
        for s in homes.flatMap({ $0 }) + TourPlanner.programSteps(mode: .ai) {
            #expect(!s.text.contains("!"), "\(s.text)")
        }
    }
}

import Foundation
import IntentCore
import Observation

/// What the coach changed after the first check-in (CalibrationReviewResult, read
/// into plain values for the result screen).
struct FirstCheckinOutcome: Equatable {
    struct Swap: Equatable { var dayLabel: String; var replaced: String; var replacement: String; var why: String }
    struct MealChange: Equatable { var mealLabel: String; var from: String; var to: String; var why: String }

    var paused: Bool
    var message: String
    var workOn: [String] = []
    var swaps: [Swap] = []
    /// Weekday labels before (nil when the program rotated) and after.
    var schedule: (before: [String]?, after: [String], restructured: Bool)?
    /// Average minutes before and after the trim.
    var sessionTrim: (requested: Int, before: Int?, after: Int?)?
    var mealOrder: [String]?
    var mealChanges: [MealChange] = []
    var declinedPreference: String?

    static func == (l: Self, r: Self) -> Bool {
        l.paused == r.paused && l.message == r.message && l.workOn == r.workOn && l.swaps == r.swaps
            && l.schedule?.after == r.schedule?.after && l.sessionTrim?.requested == r.sessionTrim?.requested
            && l.mealOrder == r.mealOrder && l.mealChanges == r.mealChanges && l.declinedPreference == r.declinedPreference
    }
}

/// Where the first check-in reads its form context and sends its answers.
/// The live one (GET /calibration/status, POST /calibration/reviews/jobs) lands
/// with the backend's CalibrationReviewInput; mock mode and CI use the sample.
@MainActor
protocol FirstCheckinService {
    func load() async throws -> FirstCheckinContext
    func submit(_ submission: FirstCheckinSubmission) async throws -> FirstCheckinOutcome
}

@MainActor
@Observable
final class FirstCheckinModel {
    var context: FirstCheckinContext?
    var loadFailed = false
    var step = 0
    var answers = FirstCheckinAnswers()
    var outcome: FirstCheckinOutcome?
    var isSubmitting = false
    var error: String?

    @ObservationIgnored private let service: any FirstCheckinService

    init(service: any FirstCheckinService) { self.service = service }

    var steps: [FirstCheckinStep] { FirstCheckinFlow.steps(illOrInjured: answers.illOrInjured) }
    var safeStep: Int { FirstCheckinFlow.clampedStep(step, count: steps.count) }
    var currentStep: FirstCheckinStep { steps[safeStep] }
    var isLastStep: Bool { safeStep == steps.count - 1 }
    var canAdvance: Bool {
        guard let context else { return false }
        return FirstCheckinFlow.canAdvance(currentStep, answers, context: context)
    }

    func load() async {
        do {
            let context = try await service.load()
            self.context = context
            answers = FirstCheckinAnswers(context: context)
        } catch {
            loadFailed = true
        }
    }

    func submit() async {
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            outcome = try await service.submit(FirstCheckinFlow.submission(answers))
        } catch {
            self.error = "Your check-in couldn't be sent. Please try again."
        }
    }
}

// MARK: - Sample (mock mode, CI screenshots, until the live service lands)

@MainActor
struct SampleFirstCheckinService: FirstCheckinService {
    var delay: Duration = .milliseconds(600)

    static let context = FirstCheckinContext(
        programDays: [
            .init(dayNumber: 1, label: "Upper A", estimatedMinutes: 70,
                  exercises: ["Barbell Bench Press", "Chest-Supported Row", "Seated Dumbbell Press", "Lat Pulldown", "Cable Lateral Raise"]),
            .init(dayNumber: 2, label: "Lower A", estimatedMinutes: 65,
                  exercises: ["Back Squat", "Romanian Deadlift", "Leg Press", "Seated Leg Curl", "Standing Calf Raise"]),
            .init(dayNumber: 3, label: "Upper B", estimatedMinutes: 70,
                  exercises: ["Incline Dumbbell Press", "Pendlay Row", "Machine Shoulder Press", "Pec Deck", "EZ-Bar Curl"]),
            .init(dayNumber: 4, label: "Lower B", estimatedMinutes: 60,
                  exercises: ["Hack Squat", "Hip Thrust", "Walking Lunge", "Lying Leg Curl", "Hanging Leg Raise"]),
        ],
        trainingWeekdays: ["mon", "tue", "thu", "fri"],
        meals: [
            .init(mealIndex: 0, label: "Breakfast", preWorkout: false),
            .init(mealIndex: 1, label: "Lunch", preWorkout: false),
            .init(mealIndex: 2, label: "Snack", preWorkout: true),
            .init(mealIndex: 3, label: "Dinner", preWorkout: false),
        ],
        sessionLength: .init(averageMinutes: 66, minCut: 5, maxCut: 30, step: 5),
        measured: .init(averageWeight: 81.4, weightUnit: "kg", weighIns: 5, nutritionDaysLogged: 6,
                        averageCalories: 2_310, calorieTarget: 2_400, loggedSessions: 3, plannedSessions: 4,
                        missedDays: ["Lower B"])
    )

    static let passed = FirstCheckinOutcome(
        paused: false,
        message: "Solid first week, Alex. You got three of four sessions in and weighed in five times, which gives me a clean starting point. I've swapped the leg press since your gym doesn't have one, moved you to Tuesday-Thursday-Saturday-Sunday, and trimmed every session by ten minutes. Keep logging your meals the way you did this week.",
        workOn: ["Log Lower B even when it runs short", "Keep the same setup on the hack squat"],
        swaps: [.init(dayLabel: "Lower A", replaced: "Leg Press", replacement: "Belt Squat",
                      why: "No leg press at your gym - same quads, same pattern.")],
        schedule: (before: ["Mon", "Tue", "Thu", "Fri"], after: ["Tue", "Thu", "Sat", "Sun"], restructured: false),
        sessionTrim: (requested: 10, before: 66, after: 56),
        mealOrder: nil,
        mealChanges: [.init(mealLabel: "Dinner", from: "Salmon and potatoes", to: "Chicken stir-fry",
                            why: "You asked for no fish.")],
        declinedPreference: nil
    )

    static let paused = FirstCheckinOutcome(
        paused: true,
        message: "Rest up. Your calibration is on hold, so nothing counts against you. Tell me when you're back and you'll get a fresh week."
    )

    func load() async throws -> FirstCheckinContext {
        try? await Task.sleep(for: delay)
        return Self.context
    }

    func submit(_ submission: FirstCheckinSubmission) async throws -> FirstCheckinOutcome {
        try? await Task.sleep(for: delay * 3)
        return submission.illOrInjured ? Self.paused : Self.passed
    }
}

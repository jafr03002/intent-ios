import Foundation
import IntentCore
import Observation

/// What the coach changed after the first check-in (FirstCheckInResult, read
/// into plain values for the result screen).
struct FirstCheckinOutcome: Equatable {
    struct Swap: Equatable { var dayLabel: String; var replaced: String; var replacement: String; var why: String }
    struct MealChange: Equatable { var mealLabel: String; var from: String; var to: String; var why: String }

    /// Ill or injured: nothing changed and the check-in stays open.
    var ill: Bool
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
        l.ill == r.ill && l.message == r.message && l.workOn == r.workOn && l.swaps == r.swaps
            && l.schedule?.after == r.schedule?.after && l.sessionTrim?.requested == r.sessionTrim?.requested
            && l.mealOrder == r.mealOrder && l.mealChanges == r.mealChanges && l.declinedPreference == r.declinedPreference
    }
}

/// Where the first check-in reads its form context and sends its answers.
/// `LiveFirstCheckinService` (in mock mode it reads the first-checkin fixtures).
@MainActor
protocol FirstCheckinService {
    func load() async throws -> FirstCheckinContext
    func submit(_ submission: FirstCheckinSubmission, context: FirstCheckinContext) async throws -> FirstCheckinOutcome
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

    var steps: [FirstCheckinStep] { FirstCheckinFlow.steps }
    var progress: Double { FirstCheckinFlow.progress(step: safeStep) }
    var safeStep: Int { FirstCheckinFlow.clampedStep(step, count: steps.count) }
    var currentStep: FirstCheckinStep { steps[safeStep] }
    var isLastStep: Bool { safeStep == steps.count - 1 }
    var canAdvance: Bool {
        guard let context else { return false }
        return FirstCheckinFlow.canAdvance(currentStep, answers, context: context)
    }

    /// The red line in the days page's hint spot; nil shows the friendly hint.
    var trainingDaysError: String?

    /// Continue's enabled look. Once "No" is picked on the days page it stays
    /// tappable even on a bad pick, so the tap can say what's wrong.
    var continueTappable: Bool {
        canAdvance || (currentStep == .trainingDays && answers.scheduleFits == false)
    }

    /// Continue was tapped: true when the step may advance. On the days page a bad
    /// pick puts its reason in `trainingDaysError` and holds the step.
    func validateContinue() -> Bool {
        guard let context else { return false }
        if currentStep == .trainingDays, let problem = FirstCheckinFlow.trainingDaysProblem(answers, context: context) {
            trainingDaysError = problem
            return false
        }
        trainingDaysError = nil
        return canAdvance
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
        guard let context else { return }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            outcome = try await service.submit(FirstCheckinFlow.submission(answers), context: context)
        } catch let failure as LiveFirstCheckinService.Failure {
            self.error = failure.message
        } catch {
            self.error = "Your check-in couldn't be sent. Please try again."
        }
    }
}

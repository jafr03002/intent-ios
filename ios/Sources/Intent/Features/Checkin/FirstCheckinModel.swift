import Foundation
import IntentAPI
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

/// What GET /first-check-in says.
struct FirstCheckinStatus {
    /// Nil once the first week is over (the form is closed).
    var context: FirstCheckinContext?
    var inFirstWeek: Bool
    /// The newest first check-in this week: an "ill" one, which leaves the form open.
    var latestId: Int?
    var latestOutcome: FirstCheckinOutcome?
}

/// Where the first check-in reads its form context and sends its answers.
/// `LiveFirstCheckinService` (in mock mode it reads the first-checkin fixtures).
@MainActor
protocol FirstCheckinService {
    /// - Parameter live: straight from the server, never a saved copy.
    func load(live: Bool) async throws -> FirstCheckinStatus
    /// Starts the coach's review; the answer is the job's id.
    func start(_ submission: FirstCheckinSubmission) async throws -> String
    /// Waits for a review. `askFirst`: an earlier visit's may be long done.
    func result(jobId: String, askFirst: Bool, context: FirstCheckinContext?) async throws -> FirstCheckinOutcome
}

@MainActor
@Observable
final class FirstCheckinModel {
    var context: FirstCheckinContext?
    var loadFailure: IntentFailure?
    /// The first week is over: there's nothing to fill in.
    private(set) var isClosed = false
    /// Picking up a review an earlier visit left running.
    private(set) var resuming = false
    /// Every change is kept on the phone until the coach has answered (`CheckinDraft`).
    var step = 0 { didSet { if step != oldValue { saveDraft() } } }
    var answers = FirstCheckinAnswers() { didSet { if answers != oldValue { saveDraft() } } }
    var outcome: FirstCheckinOutcome?
    var isSubmitting = false
    var error: String?

    @ObservationIgnored private let service: any FirstCheckinService
    @ObservationIgnored private let drafts: CheckinDraftStore<FirstCheckinAnswers>?
    /// Set once the answers have been sent: the newest first check-in there was just before.
    @ObservationIgnored private var sentAfterCheckinId: Int?
    @ObservationIgnored private var jobId: String?

    /// - Parameter drafts: nil keeps nothing (debug states).
    init(service: any FirstCheckinService, drafts: CheckinDraftStore<FirstCheckinAnswers>? = nil) {
        self.service = service
        self.drafts = drafts
    }

    private func saveDraft() {
        // Before the form is up, the only "change" is filling in its starting values.
        guard context != nil, outcome == nil else { return }
        drafts?.save(answers, step: step, sentAfterCheckinId: sentAfterCheckinId, jobId: jobId)
    }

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
        let draft = drafts?.load()
        sentAfterCheckinId = draft?.sentAfterCheckinId
        jobId = draft?.jobId
        if let jobId, context == nil {
            // Sent on an earlier visit: the coach's answer comes before anything else.
            resuming = true
            defer { resuming = false }
            if let answer = try? await service.result(jobId: jobId, askFirst: true, context: nil) {
                show(answer)
                return
            }
            if Task.isCancelled { return }
        }
        do {
            let status = try await service.load(live: false)
            loadFailure = nil
            if hasLanded(status) { show(status.latestOutcome ?? .taken); return }
            guard let context = status.context else { isClosed = true; return }
            self.context = nil // no draft writes while the form is being filled in
            answers = draft?.answers ?? FirstCheckinAnswers(context: context)
            step = draft?.step ?? 0
            self.context = context
        } catch {
            loadFailure = IntentFailure(error)
        }
    }

    /// The first week ends with the check-in being taken; an "ill" one leaves it open but
    /// is there to be seen.
    private func hasLanded(_ status: FirstCheckinStatus) -> Bool {
        guard sentAfterCheckinId != nil else { return false }
        return !status.inFirstWeek
            || CheckinSend.hasLanded(latestCheckinId: status.latestId, sentAfterCheckinId: sentAfterCheckinId)
    }

    private func show(_ answer: FirstCheckinOutcome) {
        outcome = answer
        error = nil
        drafts?.clear()
    }

    func submit() async {
        guard let context, !isSubmitting else { return }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            // A send whose answer got lost may well have been taken: look before sending.
            let status = try await service.load(live: true)
            if hasLanded(status) { show(status.latestOutcome ?? .taken); return }
            // Written down before the answers leave the phone.
            sentAfterCheckinId = status.latestId ?? 0
            jobId = nil
            saveDraft()
            let id = try await service.start(FirstCheckinFlow.submission(answers))
            jobId = id
            saveDraft()
            show(try await service.result(jobId: id, askFirst: false, context: context))
        } catch is CancellationError {
            // Left the screen: the review carries on, and the next visit picks it up.
        } catch let failure as LiveFirstCheckinService.Failure {
            jobId = nil
            saveDraft()
            self.error = failure.message
        } catch {
            self.error = IntentFailure(error).checkinLine
        }
    }
}

extension FirstCheckinOutcome {
    /// The check-in got through but its answer was lost on the way.
    static let taken = FirstCheckinOutcome(ill: false, message: CheckinFlow.takenMessage)
}

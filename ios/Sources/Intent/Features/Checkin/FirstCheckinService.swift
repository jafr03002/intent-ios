import Foundation
import IntentAPI
import IntentCore

/// The first check-in against the API: GET /first-check-in for the form
/// (`formContext`), POST /first-check-in/jobs to submit, then GET
/// /first-check-in/jobs/{id} every 2.5 s until the coach has answered.
@MainActor
struct LiveFirstCheckinService: FirstCheckinService {
    let client: IntentAPIClient
    var pollInterval: Duration = AiJobPolicy.pollInterval

    struct Failure: Error { let message: String }

    func load(live: Bool) async throws -> FirstCheckinStatus {
        let api = client.api
        let read: @Sendable () async throws -> IntentSchemas.FirstCheckInStatus = {
            switch try await api.getFirstCheckInStatus() {
            case .ok(let ok): return try ok.body.json
            case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
            }
        }
        let status = live ? try await IntentAPIClient.live(read) : try await read()
        // Post-session notes: the note left on each first-week session's finish screen.
        let notes = status.sessions.filter { !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let context = status.formContext.map { Self.context($0, postSessionNotes: notes) }
        return FirstCheckinStatus(context: context, inFirstWeek: status.inFirstWeek, latestId: status.latest?.id,
                                  latestOutcome: status.latest.map { Self.outcome($0, meals: context?.meals ?? []) })
    }

    func start(_ s: FirstCheckinSubmission) async throws -> String {
        switch try await client.api.startFirstCheckInJob(body: .json(Self.input(s))) {
        case .accepted(let ok): return try ok.body.json.jobId
        case .badRequest: throw Failure(message: "Your check-in isn't open right now. Close and try again.")
        case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    func result(jobId: String, askFirst: Bool, context: FirstCheckinContext?) async throws -> FirstCheckinOutcome {
        let started = Date()
        var skipNap = askFirst
        while true {
            if !skipNap { try await Task.sleep(for: pollInterval) }
            skipNap = false
            let job: IntentSchemas.FirstCheckInJob
            do {
                switch try await client.api.getFirstCheckInJob(path: .init(jobId: jobId)) {
                case .ok(let ok): job = try ok.body.json
                case .notFound: throw Failure(message: AiJobPolicy.checkinFailureMessage)
                case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
                }
            } catch let failure as Failure {
                throw failure
            } catch {
                try Task.checkCancellation()
                // A dropped connection says nothing about the job: keep asking until
                // the server's own time limit would have ended it.
                if AiJobPolicy.hasGivenUp(startedAt: started) { throw Failure(message: AiJobPolicy.checkinFailureMessage) }
                continue
            }
            if job.status == .succeeded, let result = job.result {
                return Self.outcome(result.checkIn, meals: context?.meals ?? [])
            }
            if job.status == .failed { throw Failure(message: job.error ?? AiJobPolicy.checkinFailureMessage) }
        }
    }

    // MARK: Mapping

    static func context(_ f: IntentSchemas.FirstCheckInFormContext, postSessionNotes: Int = 0) -> FirstCheckinContext {
        FirstCheckinContext(
            programDays: f.programDays.map {
                .init(dayNumber: $0.dayNumber, label: $0.label ?? "Day \($0.dayNumber)",
                      estimatedMinutes: $0.estimatedDurationMinutes, exercises: $0.exercises)
            },
            trainingWeekdays: f.trainingWeekdays?.map(\.rawValue),
            meals: f.meals.map { .init(mealIndex: $0.mealIndex, label: $0.label, preWorkout: $0.preWorkout) },
            sessionLength: .init(averageMinutes: f.sessionLength.averageEstimatedMinutes,
                                 minCut: f.sessionLength.minMinutesToCut, maxCut: f.sessionLength.maxMinutesToCut,
                                 step: f.sessionLength.step),
            measured: .init(averageWeight: f.measured.averageWeight, weightUnit: f.measured.weightUnit,
                            weighIns: f.measured.weighIns, nutritionDaysLogged: f.measured.nutritionDaysLogged,
                            averageCalories: f.measured.averageCalories, calorieTarget: f.measured.calorieTarget,
                            loggedSessions: f.measured.loggedSessions, plannedSessions: f.measured.plannedSessions,
                            missedDays: f.measured.missedDays, postSessionNotes: postSessionNotes)
        )
    }

    static func input(_ s: FirstCheckinSubmission) -> IntentSchemas.FirstCheckInInput {
        IntentSchemas.FirstCheckInInput(
            illOrInjured: s.illOrInjured,
            painDescription: s.painDescription,
            problemExercises: s.problemExercises.compactMap { p in
                IntentSchemas.FirstCheckInProblemExercise.ReasonPayload(rawValue: p.reason.rawValue).map {
                    IntentSchemas.FirstCheckInProblemExercise(dayNumber: p.dayNumber, exercise: p.exercise, reason: $0)
                }
            },
            techniqueConfidence: s.techniqueConfidence,
            scheduleFits: s.scheduleFits,
            trainingWeekdays: s.trainingWeekdays?.compactMap {
                IntentSchemas.FirstCheckInInput.TrainingWeekdaysPayloadPayload(rawValue: $0)
            },
            sessionLengthFits: s.sessionLengthFits,
            minutesToCut: s.minutesToCut,
            nutritionFitsSchedule: s.nutritionFitsSchedule,
            mealOrder: s.mealOrder,
            hasNutritionPreferences: s.hasNutritionPreferences,
            nutritionPreferences: s.nutritionPreferences,
            trackingEase: s.trackingEase,
            hunger: s.hunger,
            notes: s.notes
        )
    }

    static func outcome(_ r: IntentSchemas.FirstCheckIn, meals: [FirstCheckinContext.Meal]) -> FirstCheckinOutcome {
        let changes = r.appliedChanges
        let mealLabels = Dictionary(meals.map { ($0.mealIndex, $0.label) },
                                    uniquingKeysWith: { a, _ in a })
        let trimBefore = average(changes.sessionTrim?.days.compactMap(\.beforeMinutes) ?? [])
        let trimAfter = average(changes.sessionTrim?.days.compactMap(\.afterMinutes) ?? [])
        return FirstCheckinOutcome(
            ill: r.outcome == .ill,
            message: r.messageToUser,
            workOn: r.workOn,
            swaps: r.exerciseSwaps.map {
                .init(dayLabel: $0.dayLabel ?? "Day \($0.dayNumber)", replaced: $0.replaced,
                      replacement: $0.replacement.name, why: $0.why)
            },
            schedule: changes.schedule.map {
                (before: $0.before?.map(FirstCheckinFlow.weekdayLabel), after: $0.after.map(FirstCheckinFlow.weekdayLabel),
                 restructured: $0.restructured)
            },
            sessionTrim: changes.sessionTrim.map { (requested: $0.requestedMinutes, before: trimBefore, after: trimAfter) },
            // The result carries only indices; the labels come from the form's meals.
            mealOrder: changes.mealOrder.map { $0.map { mealLabels[$0] ?? "Meal \($0 + 1)" } },
            mealChanges: changes.mealOptionChanges.map {
                .init(mealLabel: $0.mealLabel, from: $0.replacedOptionName, to: $0.newOptionName, why: $0.why)
            },
            declinedPreference: changes.declinedPreference
        )
    }

    private static func average(_ xs: [Int]) -> Int? {
        xs.isEmpty ? nil : Int((Double(xs.reduce(0, +)) / Double(xs.count)).rounded())
    }
}

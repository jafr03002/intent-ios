import Foundation
import IntentCore

/// First check-in states the CI simulator screenshots (`-IntentScreen first-checkin-...`).
/// Each opens on its step with the answers a client would have given by then.
enum FirstCheckinDebug: Equatable {
    case none
    case step(FirstCheckinStep)
    /// "Yes, I'm ill": the two-step form ending in "Let my coach know".
    case ill
    case result
    /// "Ill" sent: the coach's rest message, nothing changed.
    case illResult

    /// In mock mode every variant but `.none` reads its own fixture scenario;
    /// `.none` follows the run's `-IntentMockScenario`.
    var pinnedScenario: String? {
        switch self {
        case .none: nil
        case .illResult, .ill: "first-checkin-ill"
        default: "first-checkin"
        }
    }

    static func sampleAnswers(_ context: FirstCheckinContext) -> FirstCheckinAnswers {
        var a = FirstCheckinAnswers(context: context)
        a.illOrInjured = false
        a.hadPain = true
        a.painDescription = "Front of my left shoulder on the incline press, at the bottom."
        a.problems = [ProgramExerciseRef(dayNumber: 2, name: "Leg Press"): .some(.noEquipment),
                      ProgramExerciseRef(dayNumber: 3, name: "Pendlay Row"): nil]
        a.techniqueConfidence = 3
        a.scheduleFits = false
        a.trainingWeekdays = ["tue", "thu", "sat", "sun"]
        a.sessionLengthFits = false
        a.minutesToCut = 10
        a.nutritionFitsSchedule = false
        a.mealOrder = [1, 2, 3]
        a.hasNutritionPreferences = true
        a.nutritionPreferences = "No fish please, and more rice at dinner."
        a.trackingEase = 4
        a.hunger = 3
        return a
    }

    @MainActor
    func apply(to model: FirstCheckinModel) async {
        guard let context = model.context else { return }
        switch self {
        case .none: return
        case .step(let step):
            model.answers = Self.sampleAnswers(context)
            model.step = model.steps.firstIndex(of: step) ?? 0
        case .ill:
            model.answers.illOrInjured = true
            model.step = 1
        case .result:
            model.answers = Self.sampleAnswers(context)
            model.answers.mealOrder = [1, 0, 2, 3]
            model.answers.problems = [ProgramExerciseRef(dayNumber: 2, name: "Leg Press"): .some(.noEquipment)]
            await model.submit()
        case .illResult:
            model.answers.illOrInjured = true
            await model.submit()
        }
    }
}

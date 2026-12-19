import Foundation
import IntentCore

/// First check-in states the CI simulator screenshots (`-IntentScreen first-checkin-...`).
/// Each opens on its step with the answers a client would have given by then.
enum FirstCheckinDebug: Equatable {
    case none
    case step(FirstCheckinStep)
    /// The step with its answer still open (sliders untouched, Yes/No unpicked).
    case blank(FirstCheckinStep)
    case result
    /// An "ill" answer from the server: the coach's rest message, nothing changed.
    case illResult

    /// In mock mode every variant but `.none` reads its own fixture scenario;
    /// `.none` follows the run's `-IntentMockScenario`.
    var pinnedScenario: String? {
        switch self {
        case .none: nil
        case .illResult: "first-checkin-ill"
        default: "first-checkin"
        }
    }

    static func sampleAnswers(_ context: FirstCheckinContext) -> FirstCheckinAnswers {
        var a = FirstCheckinAnswers(context: context)
        a.techniqueConfidence = 3
        a.scheduleFits = false
        a.trainingWeekdays = ["tue", "thu", "sat", "sun"]
        a.sessionLengthFits = false
        a.minutesToCut = 10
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
        case .blank(let step):
            model.step = model.steps.firstIndex(of: step) ?? 0
        case .result, .illResult:
            model.answers = Self.sampleAnswers(context)
            await model.submit()
        }
    }
}

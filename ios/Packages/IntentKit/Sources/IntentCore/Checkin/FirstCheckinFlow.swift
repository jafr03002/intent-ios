import Foundation

// The first check-in: the check-in that ends calibration (the client's first
// week), asked in onboarding's one-question-per-screen form. The questions are the
// "Evidence you get" list of api-server's ai-skills/i-first-check-in-engine.md;
// the measured half (weigh-ins, nutrition logs, missed days) is shown, not asked.
// The server contract is CalibrationReviewInput / CalibrationStatus.formContext.
//
// A yes/no question with a follow-up reveals it on the same screen once the
// answer that needs it is picked, as onboarding does with injuries.

public enum FirstCheckinStep: String, CaseIterable, Sendable {
    case week, ill, pain, problemExercises, technique, trainingDays, sessionLength
    case mealSchedule, foodPreferences, trackingEase, hunger, notes
}

/// Why an exercise didn't work (CalibrationProblemExercise.reason).
public enum ProblemReason: String, CaseIterable, Sendable {
    case noEquipment = "no_equipment"
    case noSetup = "no_setup"
    case didntFeelRight = "didnt_feel_right"

    public var label: String {
        switch self {
        case .noEquipment: "No equipment"
        case .noSetup: "Couldn't find a setup"
        case .didntFeelRight: "Didn't feel right"
        }
    }
}

/// An exercise as the program names it - the engine swaps by exact name.
public struct ProgramExerciseRef: Hashable, Sendable {
    public var dayNumber: Int
    public var name: String
    public init(dayNumber: Int, name: String) { self.dayNumber = dayNumber; self.name = name }
}

// MARK: - What the form draws from (CalibrationFormContext)

public struct FirstCheckinContext: Sendable, Equatable {
    public struct ProgramDay: Sendable, Equatable {
        public var dayNumber: Int
        public var label: String
        public var estimatedMinutes: Int?
        public var exercises: [String]
        public init(dayNumber: Int, label: String, estimatedMinutes: Int?, exercises: [String]) {
            self.dayNumber = dayNumber; self.label = label; self.estimatedMinutes = estimatedMinutes; self.exercises = exercises
        }
    }

    public struct Meal: Sendable, Equatable, Identifiable {
        public var mealIndex: Int
        public var label: String
        public var preWorkout: Bool
        public var id: Int { mealIndex }
        public init(mealIndex: Int, label: String, preWorkout: Bool) {
            self.mealIndex = mealIndex; self.label = label; self.preWorkout = preWorkout
        }
    }

    public struct SessionLength: Sendable, Equatable {
        public var averageMinutes: Int?
        public var minCut: Int
        public var maxCut: Int
        public var step: Int
        public init(averageMinutes: Int?, minCut: Int, maxCut: Int, step: Int) {
            self.averageMinutes = averageMinutes; self.minCut = minCut; self.maxCut = maxCut; self.step = max(step, 1)
        }
    }

    public struct Measured: Sendable, Equatable {
        public var averageWeight: Double?
        public var weightUnit: String
        public var weighIns: Int
        public var nutritionDaysLogged: Int
        public var averageCalories: Int?
        public var calorieTarget: Int?
        public var loggedSessions: Int
        public var plannedSessions: Int
        public var missedDays: [String]
        public init(averageWeight: Double?, weightUnit: String, weighIns: Int, nutritionDaysLogged: Int,
                    averageCalories: Int?, calorieTarget: Int?, loggedSessions: Int, plannedSessions: Int,
                    missedDays: [String]) {
            self.averageWeight = averageWeight; self.weightUnit = weightUnit; self.weighIns = weighIns
            self.nutritionDaysLogged = nutritionDaysLogged; self.averageCalories = averageCalories
            self.calorieTarget = calorieTarget; self.loggedSessions = loggedSessions
            self.plannedSessions = plannedSessions; self.missedDays = missedDays
        }
    }

    public var programDays: [ProgramDay]
    /// The weekdays trained now; nil for a rotating program.
    public var trainingWeekdays: [String]?
    /// In their current order.
    public var meals: [Meal]
    public var sessionLength: SessionLength
    public var measured: Measured

    public init(programDays: [ProgramDay], trainingWeekdays: [String]?, meals: [Meal],
                sessionLength: SessionLength, measured: Measured) {
        self.programDays = programDays; self.trainingWeekdays = trainingWeekdays; self.meals = meals
        self.sessionLength = sessionLength; self.measured = measured
    }
}

// MARK: - Answers

/// Everything the form collects. nil / 0 = not answered yet.
public struct FirstCheckinAnswers: Sendable, Equatable {
    public var illOrInjured: Bool?

    public var hadPain: Bool?
    public var painDescription = ""

    /// Exercise -> reason; a picked exercise with no reason yet maps to nil.
    public var problems: [ProgramExerciseRef: ProblemReason?] = [:]

    public var techniqueConfidence = 0

    public var scheduleFits: Bool?
    public var trainingWeekdays: [String] = []

    public var sessionLengthFits: Bool?
    public var minutesToCut = 0

    public var nutritionFitsSchedule: Bool?
    /// mealIndex values in the order tapped; complete once every meal has a place.
    public var mealOrder: [Int] = []

    public var hasNutritionPreferences: Bool?
    public var nutritionPreferences = ""

    public var trackingEase = 0
    public var hunger = 0
    public var notes = ""

    public init() {}

    /// Starting values the context gives: today's weekdays pre-picked, the slider
    /// at its first notch.
    public init(context: FirstCheckinContext) {
        self.init()
        trainingWeekdays = context.trainingWeekdays ?? []
        minutesToCut = context.sessionLength.minCut
    }
}

/// The answers as CalibrationReviewInput sends them (generated-type free, so the
/// app maps it in one place).
public struct FirstCheckinSubmission: Sendable, Equatable {
    public var illOrInjured: Bool
    public var painDescription: String?
    public var problemExercises: [(dayNumber: Int, exercise: String, reason: ProblemReason)]
    public var techniqueConfidence: Int?
    public var scheduleFits: Bool?
    public var trainingWeekdays: [String]?
    public var sessionLengthFits: Bool?
    public var minutesToCut: Int?
    public var nutritionFitsSchedule: Bool?
    public var mealOrder: [Int]?
    public var hasNutritionPreferences: Bool?
    public var nutritionPreferences: String?
    public var trackingEase: Int?
    public var hunger: Int?
    public var notes: String?

    public static func == (l: Self, r: Self) -> Bool {
        l.illOrInjured == r.illOrInjured && l.painDescription == r.painDescription
            && l.problemExercises.map { "\($0.dayNumber)|\($0.exercise)|\($0.reason.rawValue)" }
                == r.problemExercises.map { "\($0.dayNumber)|\($0.exercise)|\($0.reason.rawValue)" }
            && l.techniqueConfidence == r.techniqueConfidence && l.scheduleFits == r.scheduleFits
            && l.trainingWeekdays == r.trainingWeekdays && l.sessionLengthFits == r.sessionLengthFits
            && l.minutesToCut == r.minutesToCut && l.nutritionFitsSchedule == r.nutritionFitsSchedule
            && l.mealOrder == r.mealOrder && l.hasNutritionPreferences == r.hasNutritionPreferences
            && l.nutritionPreferences == r.nutritionPreferences && l.trackingEase == r.trackingEase
            && l.hunger == r.hunger && l.notes == r.notes
    }
}

// MARK: - Flow

public enum FirstCheckinFlow {
    public static let confidenceLabels = ["Lost", "Unsure", "Getting there", "Confident", "Dialled in"]
    public static let trackingLabels = ["Very hard", "Hard", "OK", "Easy", "Very easy"]
    public static let hungerLabels = CheckinFlow.hungerLabels

    /// Ill or injured ends the form: calibration pauses and nothing else is weighed.
    public static func steps(illOrInjured: Bool?) -> [FirstCheckinStep] {
        illOrInjured == true ? [.week, .ill] : FirstCheckinStep.allCases
    }

    public static func clampedStep(_ step: Int, count: Int) -> Int { min(max(step, 0), count - 1) }

    /// Whether Continue (or Submit) is enabled on a step.
    public static func canAdvance(_ step: FirstCheckinStep, _ a: FirstCheckinAnswers, context: FirstCheckinContext) -> Bool {
        switch step {
        case .week, .notes: true
        case .ill: a.illOrInjured != nil
        case .pain: a.hadPain == false || (a.hadPain == true && !a.painDescription.trimmed.isEmpty)
        // Picking nothing means nothing was a problem; each pick needs its reason.
        case .problemExercises: a.problems.values.allSatisfy { $0 != nil }
        case .technique: a.techniqueConfidence > 0
        case .trainingDays:
            a.scheduleFits == true || (a.scheduleFits == false && trainingDayRange.contains(a.trainingWeekdays.count))
        case .sessionLength: a.sessionLengthFits != nil
        case .mealSchedule:
            a.nutritionFitsSchedule == true
                || (a.nutritionFitsSchedule == false && a.mealOrder.count == context.meals.count
                    && mealOrderProblem(a.mealOrder, context.meals) == nil)
        case .foodPreferences:
            a.hasNutritionPreferences == false
                || (a.hasNutritionPreferences == true && !a.nutritionPreferences.trimmed.isEmpty)
        case .trackingEase: a.trackingEase > 0
        case .hunger: a.hunger > 0
        }
    }

    public static func submission(_ a: FirstCheckinAnswers) -> FirstCheckinSubmission {
        if a.illOrInjured == true {
            return FirstCheckinSubmission(illOrInjured: true, painDescription: nil, problemExercises: [],
                                          techniqueConfidence: nil, scheduleFits: nil, trainingWeekdays: nil,
                                          sessionLengthFits: nil, minutesToCut: nil, nutritionFitsSchedule: nil,
                                          mealOrder: nil, hasNutritionPreferences: nil, nutritionPreferences: nil,
                                          trackingEase: nil, hunger: nil, notes: nullIfBlank(a.notes))
        }
        let problems = a.problems
            .compactMap { ref, reason in reason.map { (dayNumber: ref.dayNumber, exercise: ref.name, reason: $0) } }
            .sorted { ($0.dayNumber, $0.exercise) < ($1.dayNumber, $1.exercise) }
        return FirstCheckinSubmission(
            illOrInjured: false,
            painDescription: a.hadPain == true ? nullIfBlank(a.painDescription) : nil,
            problemExercises: problems,
            techniqueConfidence: a.techniqueConfidence > 0 ? a.techniqueConfidence : nil,
            scheduleFits: a.scheduleFits,
            trainingWeekdays: a.scheduleFits == false ? sortedWeekdays(a.trainingWeekdays) : nil,
            sessionLengthFits: a.sessionLengthFits,
            minutesToCut: a.sessionLengthFits == false ? a.minutesToCut : nil,
            nutritionFitsSchedule: a.nutritionFitsSchedule,
            mealOrder: a.nutritionFitsSchedule == false ? a.mealOrder : nil,
            hasNutritionPreferences: a.hasNutritionPreferences,
            nutritionPreferences: a.hasNutritionPreferences == true ? nullIfBlank(a.nutritionPreferences) : nil,
            trackingEase: a.trackingEase > 0 ? a.trackingEase : nil,
            hunger: a.hunger > 0 ? a.hunger : nil,
            notes: nullIfBlank(a.notes)
        )
    }

    // MARK: Problem exercises

    public static func toggleProblem(_ ref: ProgramExerciseRef, in problems: [ProgramExerciseRef: ProblemReason?])
        -> [ProgramExerciseRef: ProblemReason?] {
        var next = problems
        if next.keys.contains(ref) { next.removeValue(forKey: ref) } else { next[ref] = .some(nil) }
        return next
    }

    // MARK: Training days

    /// Onboarding's 2-6 days.
    public static let trainingDayRange = 2...6

    /// Monday first.
    public static func sortedWeekdays(_ days: [String]) -> [String] {
        let week = OnboardingOptions.weekdays.map(\.value)
        return days.sorted { (week.firstIndex(of: $0) ?? 7) < (week.firstIndex(of: $1) ?? 7) }
    }

    public static func toggleWeekday(_ day: String, in days: [String]) -> [String] {
        if days.contains(day) { return days.filter { $0 != day } }
        guard days.count < trainingDayRange.upperBound else { return days }
        return sortedWeekdays(days + [day])
    }

    /// The caption under the day chips. A count other than the program's means the
    /// program gets rebuilt, so that's said out loud.
    public static func trainingDaysCaption(picked: [String], programDays: Int) -> String {
        let n = picked.count
        if n < trainingDayRange.lowerBound { return "Pick at least two days." }
        if programDays > 0 && n != programDays {
            return "Your program has \(programDays) sessions. I'll rebuild it around \(n) days, keeping it as close as I can."
        }
        let rest = OnboardingOptions.weekdays.map(\.value).filter { !picked.contains($0) }
        return "Rest on " + PresentationDeck.joinWithAnd(rest.map(weekdayLabel)) + "."
    }

    public static func weekdayLabel(_ value: String) -> String {
        OnboardingOptions.weekdays.first { $0.value == value }?.label ?? value
    }

    // MARK: Session length

    public static func cutLine(_ length: FirstCheckinContext.SessionLength, cut: Int) -> String {
        guard let average = length.averageMinutes else { return "Every session gets about \(cut) minutes shorter." }
        return "Sessions go from about \(average) to \(max(average - cut, 0)) minutes."
    }

    // MARK: Meal order

    /// Tap the meals in the order you eat them. Tapping a placed meal takes it and
    /// every meal after it back out, so numbers already shown never shift.
    public static func toggleMeal(_ index: Int, in order: [Int]) -> [Int] {
        if let i = order.firstIndex(of: index) { return Array(order[..<i]) }
        return order + [index]
    }

    /// Why an order can't be accepted, or nil when it can: the pre-workout meal can't
    /// be the last meal (the server answers 400 too).
    public static func mealOrderProblem(_ order: [Int], _ meals: [FirstCheckinContext.Meal]) -> String? {
        guard let pre = meals.first(where: \.preWorkout), order.last == pre.mealIndex,
              order.count == meals.count else { return nil }
        return "\(pre.label) fuels your session, so it can't be your last meal."
    }

    public static func nullIfBlank(_ s: String) -> String? { s.trimmed.isEmpty ? nil : s.trimmed }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

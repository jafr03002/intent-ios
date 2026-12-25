import Foundation

// The first check-in: the check-in at the end of the client's first week (from
// day 7), in onboarding's one-question-per-screen form. It opens on what the week
// measured (shown, not asked) and asks seven questions from api-server's
// ai-skills/i-first-check-in-engine.md "Evidence you get" list.
//
// Dec 2026 review (Jakob): ill/injured, pain, problem exercises and meal order are
// no longer asked - the session notes and finish-screen answers already carry pain
// and equipment, and week one shouldn't feel like an interrogation. The server
// contract (FirstCheckInInput) still has those fields; they go out as "not asked".
//
// A yes/no question with a follow-up reveals it on the same screen once the
// answer that needs it is picked, as onboarding does with injuries.

public enum FirstCheckinStep: String, CaseIterable, Sendable {
    case week, technique, trainingDays, sessionLength, foodPreferences, trackingEase, hunger, notes
}

/// Why an exercise didn't work (FirstCheckInProblemExercise.reason). No longer
/// asked, kept so the submission type still maps onto the server's input.
public enum ProblemReason: String, CaseIterable, Sendable {
    case noEquipment = "no_equipment"
    case noSetup = "no_setup"
    case didntFeelRight = "didnt_feel_right"
}

// MARK: - What the form draws from (FirstCheckInFormContext)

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
        /// Notes the client left after their first-week sessions (status.sessions[].note).
        public var postSessionNotes: Int
        public init(averageWeight: Double?, weightUnit: String, weighIns: Int, nutritionDaysLogged: Int,
                    averageCalories: Int?, calorieTarget: Int?, loggedSessions: Int, plannedSessions: Int,
                    missedDays: [String], postSessionNotes: Int = 0) {
            self.averageWeight = averageWeight; self.weightUnit = weightUnit; self.weighIns = weighIns
            self.nutritionDaysLogged = nutritionDaysLogged; self.averageCalories = averageCalories
            self.calorieTarget = calorieTarget; self.loggedSessions = loggedSessions
            self.plannedSessions = plannedSessions; self.missedDays = missedDays
            self.postSessionNotes = postSessionNotes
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
public struct FirstCheckinAnswers: Codable, Sendable, Equatable {
    public var techniqueConfidence = 0

    public var scheduleFits: Bool?
    public var trainingWeekdays: [String] = []

    public var sessionLengthFits: Bool?
    public var minutesToCut = 0

    public var hasNutritionPreferences: Bool?
    public var nutritionPreferences = ""

    public var trackingEase = 0
    public var hunger = 0
    public var notes = ""

    public init() {}

    /// Starting values the context gives: today's weekdays pre-picked, the cut
    /// slider at its first notch.
    public init(context: FirstCheckinContext) {
        self.init()
        trainingWeekdays = context.trainingWeekdays ?? []
        minutesToCut = context.sessionLength.minCut
    }
}

/// The answers as FirstCheckInInput sends them (generated-type free, so the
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

/// A 1-5 answer on the level slider: a name and a line saying what it means in a
/// real week for every stop.
public struct FirstCheckinLevelScale: Sendable, Equatable {
    public let labels: [String]
    public let hints: [String]
    public var lowEnd: String { labels.first ?? "" }
    public var highEnd: String { labels.last ?? "" }

    /// `value` 1...5; nil while unanswered or out of range.
    public func label(_ value: Int) -> String? { labels.indices.contains(value - 1) ? labels[value - 1] : nil }
    public func hint(_ value: Int) -> String? { hints.indices.contains(value - 1) ? hints[value - 1] : nil }
}

// MARK: - Flow

public enum FirstCheckinFlow {
    public static let steps = FirstCheckinStep.allCases

    public static let technique = FirstCheckinLevelScale(
        labels: ["Lost", "Unsure", "Getting there", "Confident", "Dialled in"],
        hints: ["Most lifts felt new and I'm not sure I'm doing them right.",
                "I can do the lifts, but I'm not sure my form is right.",
                "Most lifts feel OK. A couple still need work.",
                "I know how each lift should feel.",
                "My form feels solid on every lift."])

    public static let tracking = FirstCheckinLevelScale(
        labels: ["Very hard", "Hard", "OK", "Easy", "Very easy"],
        hints: ["Logging took more time than I had.",
                "I skipped meals because logging was a hassle.",
                "Doable, but it took some effort.",
                "It fit into my day without much thought.",
                "I barely noticed doing it."])

    /// The weekly check-in's hunger words, with "Hearty" for the top end here.
    public static let hunger = FirstCheckinLevelScale(
        labels: ["None", "Low", "Normal", "High", "Hearty"],
        hints: ["I rarely felt like eating.",
                "A smaller appetite than usual.",
                "Hungry at meals, fine in between.",
                "Often hungry between meals.",
                "Hungry most of the day."])

    public static func clampedStep(_ step: Int, count: Int) -> Int { min(max(step, 0), count - 1) }

    /// 0 on the opener, 1 on the last question: drives the progress bar and the
    /// dawn wash, as onboarding's form does.
    public static func progress(step: Int) -> Double {
        guard steps.count > 1 else { return 1 }
        return Double(clampedStep(step, count: steps.count)) / Double(steps.count - 1)
    }

    /// Whether Continue (or Send) is enabled on a step.
    public static func canAdvance(_ step: FirstCheckinStep, _ a: FirstCheckinAnswers, context: FirstCheckinContext) -> Bool {
        switch step {
        case .week, .notes: true
        case .technique: a.techniqueConfidence > 0
        case .trainingDays:
            a.scheduleFits == true || (a.scheduleFits == false && trainingDaysProblem(a, context: context) == nil)
        case .sessionLength: a.sessionLengthFits != nil
        case .foodPreferences:
            a.hasNutritionPreferences == false
                || (a.hasNutritionPreferences == true && !a.nutritionPreferences.trimmed.isEmpty)
        case .trackingEase: a.trackingEase > 0
        case .hunger: a.hunger > 0
        }
    }

    /// Questions no longer asked go out as "not asked": not ill, no pain, no
    /// problem exercises, meals unchanged.
    public static func submission(_ a: FirstCheckinAnswers) -> FirstCheckinSubmission {
        FirstCheckinSubmission(
            illOrInjured: false,
            painDescription: nil,
            problemExercises: [],
            techniqueConfidence: a.techniqueConfidence > 0 ? a.techniqueConfidence : nil,
            scheduleFits: a.scheduleFits,
            trainingWeekdays: a.scheduleFits == false ? sortedWeekdays(a.trainingWeekdays) : nil,
            sessionLengthFits: a.sessionLengthFits,
            minutesToCut: a.sessionLengthFits == false ? a.minutesToCut : nil,
            nutritionFitsSchedule: nil,
            mealOrder: nil,
            hasNutritionPreferences: a.hasNutritionPreferences,
            nutritionPreferences: a.hasNutritionPreferences == true ? nullIfBlank(a.nutritionPreferences) : nil,
            trackingEase: a.trackingEase > 0 ? a.trackingEase : nil,
            hunger: a.hunger > 0 ? a.hunger : nil,
            notes: nullIfBlank(a.notes)
        )
    }

    // MARK: Opener

    /// The letter sentence on the opener; nothing about sessions when none were logged.
    public static func openerSessions(_ m: FirstCheckinContext.Measured) -> (logged: Int, planned: Int)? {
        m.loggedSessions > 0 && m.plannedSessions > 0 ? (m.loggedSessions, m.plannedSessions) : nil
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

    /// The line under the day chips while nothing is wrong.
    public static let trainingDaysHint = "Pick the days that suit you and I'll adjust the program."

    /// Shown in red in the hint's place when a seventh day is tapped (the chips
    /// cap at six, so it can only come from that tap).
    public static let tooManyDaysMessage = "Six days is the most I'll plan. Untap one to pick another."

    /// Why the days picked after a "No" can't go to the coach, in the words shown
    /// in red in the hint's place when Continue is tapped; nil when they can.
    public static func trainingDaysProblem(_ a: FirstCheckinAnswers, context: FirstCheckinContext) -> String? {
        guard a.scheduleFits == false else { return nil }
        let n = a.trainingWeekdays.count
        if n == 0 { return "Pick at least two days to continue." }
        if n < trainingDayRange.lowerBound { return "Pick one more day. I need at least two." }
        if n > trainingDayRange.upperBound { return tooManyDaysMessage }
        if let current = context.trainingWeekdays, !current.isEmpty, Set(current) == Set(a.trainingWeekdays) {
            return "Those are the days you have now. Change one, or tap Yes if they fit."
        }
        return nil
    }

    /// The caption under the day chips. A count other than the program's means the
    /// program gets rebuilt, so that's said out loud.
    public static func trainingDaysCaption(picked: [String], programDays: Int) -> String {
        let n = picked.count
        if n < trainingDayRange.lowerBound { return "Pick at least two days." }
        if programDays > 0 && n != programDays {
            return "I'll rebuild your \(programDays) sessions around \(n) days, keeping it as close as I can."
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

    public static func nullIfBlank(_ s: String) -> String? { s.trimmed.isEmpty ? nil : s.trimmed }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

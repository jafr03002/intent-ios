import Foundation

// Port of lib/fieldLimits.ts: the plausibility bands the API enforces, restated for
// inline validation. MUST stay in step with the min/max on openapi.yaml's input
// schemas. None of these are coaching opinions.

public struct FieldLimit: Sendable, Equatable {
    public enum Article: String, Sendable { case a, an }
    public var min: Double
    public var max: Double
    /// Singular noun phrase that reads inside "Enter a ___ between X and Y".
    public var noun: String
    public var article: Article
    /// Follows the numbers in the message, e.g. "kcal".
    public var unit: String?
    /// Whole numbers only.
    public var integer: Bool

    public init(min: Double, max: Double, noun: String, article: Article, unit: String? = nil, integer: Bool = false) {
        self.min = min; self.max = max; self.noun = noun; self.article = article; self.unit = unit; self.integer = integer
    }
}

public struct Bounds: Sendable, Equatable {
    public var min: Double
    public var max: Double
    public init(min: Double, max: Double) { self.min = min; self.max = max }
}

public enum FieldLimits {
    /// 18+ (LEGAL-1a): Intent is for adults. `ageError` words the under-18 case.
    public static let age = FieldLimit(min: 18, max: 120, noun: "age", article: .an, integer: true)

    /// The age field's message: under 18 gets "Intent is for adults", not a range
    /// (lib/fieldLimits.ts ageError).
    public static func ageError(_ raw: String) -> String? {
        let value = JS.number(JS.trim(raw))
        if !JS.trim(raw).isEmpty, value.isFinite, value == value.rounded(.towardZero), value > 0, value < age.min {
            return "Intent is for adults. You need to be 18 or older to use it."
        }
        return rangeError(raw, age)
    }
    /// Body weight has a band per unit (300 kg = 660 lbs); pick one with
    /// `weight(unit:)` / `goalWeight(unit:)`. The server checks the same ranges.
    public static let weightKg = FieldLimit(min: 30, max: 300, noun: "weight", article: .a, unit: "kg")
    public static let weightLbs = FieldLimit(min: 66, max: 660, noun: "weight", article: .a, unit: "lbs")
    public static let goalWeightKg = FieldLimit(min: 30, max: 300, noun: "goal weight", article: .a, unit: "kg")
    public static let goalWeightLbs = FieldLimit(min: 66, max: 660, noun: "goal weight", article: .a, unit: "lbs")
    /// The body-weight band for a unit ("lbs", else kg).
    public static func weight(unit: String?) -> FieldLimit { unit == "lbs" ? weightLbs : weightKg }
    /// The goal-weight band for a unit ("lbs", else kg).
    public static func goalWeight(unit: String?) -> FieldLimit { unit == "lbs" ? goalWeightLbs : goalWeightKg }
    public static let dailyCalorieTarget = FieldLimit(min: 800, max: 10000, noun: "calorie target", article: .a, unit: "kcal", integer: true)
    public static let dailyStepTarget = FieldLimit(min: 0, max: 100_000, noun: "step target", article: .a, unit: "steps", integer: true)
    public static let cardioMinutes = FieldLimit(min: 0, max: 1440, noun: "cardio duration", article: .a, unit: "minutes", integer: true)
    public static let calories = FieldLimit(min: 0, max: 20000, noun: "calorie count", article: .a, unit: "kcal", integer: true)
    public static let steps = FieldLimit(min: 0, max: 200_000, noun: "step count", article: .a, unit: "steps", integer: true)
    public static let sets = FieldLimit(min: 1, max: 50, noun: "set count", article: .a, integer: true)

    /// All of the above by their web key, for table-driven callers.
    public static let all: [String: FieldLimit] = [
        "age": age, "weightKg": weightKg, "weightLbs": weightLbs, "goalWeightKg": goalWeightKg,
        "goalWeightLbs": goalWeightLbs, "dailyCalorieTarget": dailyCalorieTarget,
        "dailyStepTarget": dailyStepTarget, "cardioMinutes": cardioMinutes, "calories": calories,
        "steps": steps, "sets": sets,
    ]

    /// Bounds for a logged set - clamped at the input rather than reported.
    public static let loggedSetWeight = Bounds(min: 0, max: 2000)
    /// Two digits: nobody logs 100 reps in a set.
    public static let loggedSetReps = Bounds(min: 0, max: 99)

    public static let maxExerciseName = 80
    public static let maxDayLabel = 60
    public static let maxProfileName = 80
    // Free-text caps, the same maxLength as openapi.yaml (SEC-4).
    public static let maxProgramName = 120
    public static let maxReps = 50
    public static let maxInjuries = 1000
    public static let maxProgramFeedback = 1000
    public static let maxCheckinText = 2000
    public static let maxWorkoutNote = 2000
    public static let maxDictation = 300

    /// Typing rules for a logged set's load (kg/lb, 2 decimals) and reps.
    public static let loggedSetWeightRule = InputRule.decimal(maxDigits: 4)
    public static let loggedSetRepsRule = InputRule.integer(maxDigits: 2)

    public static func clampToBounds(_ value: Double, _ bounds: Bounds) -> Double {
        guard value.isFinite else { return bounds.min }
        return Swift.min(Swift.max(value, bounds.min), bounds.max)
    }

    /// The message to show under the field, or nil. Blank input is always fine.
    /// `raw` is parsed with JS `Number()` semantics ("1e3" and "0x10" are numbers,
    /// "80kg" is not).
    public static func rangeError(_ raw: String, _ limit: FieldLimit) -> String? {
        let trimmed = JS.trim(raw)
        if trimmed.isEmpty { return nil }
        let value = JS.number(trimmed)
        if !value.isFinite { return "Enter a valid \(limit.noun)." }
        if limit.integer && value != value.rounded(.towardZero) {
            return "Enter your \(limit.noun) as a whole number."
        }
        if value < limit.min || value > limit.max {
            let suffix = limit.unit.map { " \($0)" } ?? ""
            return "Enter \(limit.article.rawValue) \(limit.noun) between \(JS.groupedEnUS(limit.min)) and \(JS.groupedEnUS(limit.max))\(suffix)."
        }
        return nil
    }

    /// True when every value is blank or in range.
    public static func allInRange(_ pairs: [(String, FieldLimit)]) -> Bool {
        pairs.allSatisfy { rangeError($0.0, $0.1) == nil }
    }
}

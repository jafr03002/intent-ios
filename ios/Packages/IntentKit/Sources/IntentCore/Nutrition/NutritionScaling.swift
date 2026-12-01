import Foundation

/// How the Nutrition tab sizes each meal's three options to the day.
///
/// Rules (decided with Jakob, Dec 2026):
/// - Only meals that aren't logged yet move. The calories left in the day are split
///   across them in the proportions the plan started with (each meal's average option).
/// - Portions scale, meals never swap: every food's grams scale by one factor,
///   clamped to 60–150% and rounded to 5 g, so dinner stays something you planned.
/// - It's per day: nothing carries over, every day starts at full size.
/// - Resizing is a user setting. Off, every option stays at its planned share of the target.
/// - With no calorie target, options keep their library portions.
public enum NutritionScaling {
    public static let minFactor = 0.6
    public static let maxFactor = 1.5

    public struct Food: Equatable, Sendable {
        public var grams: Double
        public var protein: Double
        public var carbs: Double
        public var fat: Double

        /// Per-100 g macros, as the API sends them.
        public init(grams: Double, protein: Double, carbs: Double, fat: Double) {
            self.grams = grams
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
        }
    }

    public struct Macros: Equatable, Sendable {
        public var kcal: Double
        public var protein: Double
        public var carbs: Double
        public var fat: Double

        public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0) {
            self.kcal = kcal
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
        }

        public static func + (a: Macros, b: Macros) -> Macros {
            Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat)
        }
    }

    /// Atwater: 4 kcal per gram of protein or carbs, 9 per gram of fat.
    public static func macros(of food: Food) -> Macros {
        let p = food.protein * food.grams / 100
        let c = food.carbs * food.grams / 100
        let f = food.fat * food.grams / 100
        return Macros(kcal: p * 4 + c * 4 + f * 9, protein: p, carbs: c, fat: f)
    }

    public static func macros(of foods: [Food]) -> Macros {
        foods.reduce(Macros()) { $0 + macros(of: $1) }
    }

    /// A portion as the app shows it: whole 5 g steps, never below 5 g.
    public static func round5(_ grams: Double) -> Double {
        max(5, (grams / 5).rounded() * 5)
    }

    /// The meal's starting share of the day: its options' average kcal at library size.
    public static func baseKcal(ofMeal options: [[Food]]) -> Double {
        guard !options.isEmpty else { return 0 }
        return options.map { macros(of: $0).kcal }.reduce(0, +) / Double(options.count)
    }

    /// What meal `index` is planned at on a fresh day.
    public static func initialBudget(index: Int, targetKcal: Double, mealBases: [Double]) -> Double {
        let total = mealBases.reduce(0, +)
        guard total > 0, mealBases.indices.contains(index) else { return 0 }
        return targetKcal * mealBases[index] / total
    }

    /// The kcal an unlogged meal's options are sized to, or nil when there's no target.
    public static func budget(
        index: Int,
        targetKcal: Double?,
        eatenKcal: Double,
        mealBases: [Double],
        logged: Set<Int>,
        resize: Bool
    ) -> Double? {
        guard let targetKcal, targetKcal > 0 else { return nil }
        guard resize else { return initialBudget(index: index, targetKcal: targetKcal, mealBases: mealBases) }
        let open = mealBases.indices.filter { !logged.contains($0) }
        let openTotal = open.map { mealBases[$0] }.reduce(0, +)
        guard openTotal > 0, mealBases.indices.contains(index) else { return 0 }
        return max(0, targetKcal - eatenKcal) * mealBases[index] / openTotal
    }

    /// The option's foods scaled to `budget` kcal (unchanged when budget is nil).
    public static func scaled(_ foods: [Food], toKcal budget: Double?) -> (factor: Double, foods: [Food]) {
        let base = macros(of: foods).kcal
        guard let budget, base > 0 else { return (1, foods) }
        let factor = min(maxFactor, max(minFactor, budget / base))
        return (factor, foods.map { var f = $0; f.grams = round5($0.grams * factor); return f })
    }

    /// "Resized −14% for earlier meals": the change against a fresh day, or nil under 5%.
    public static func resizePercent(budget: Double?, initial: Double) -> Int? {
        guard let budget, initial > 0 else { return nil }
        let pct = Int(((budget / initial - 1) * 100).rounded())
        return abs(pct) >= 5 ? pct : nil
    }
}

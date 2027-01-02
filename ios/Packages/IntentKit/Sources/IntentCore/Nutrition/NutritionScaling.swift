import Foundation

/// How the Nutrition tab sizes each meal's three options to the day.
///
/// Rules (decided with Jakob, Dec 2026):
/// - Only meals that aren't logged yet move. The calories left in the day are split
///   across them in the proportions the plan started with (each meal's average option).
/// - Portions scale, meals never swap: a meal stays within 60–150% of its planned
///   calories, in 5 g steps, so dinner stays something you planned.
/// - Protein first (Jan 2027): the protein left in the day is split like the calories.
///   Protein foods are sized to reach it and the rest of the meal fills the calories
///   left. Calories win when a meal can't reach both. Vegetables follow the meal's size.
///   On a big day the protein foods may shrink and the rest grows past 150%, so protein
///   stays near its target instead of growing with the calories.
/// - The pre-workout meal keeps its high share of carbs: it only scales as a whole, and
///   the other meals make up the protein.
/// - It's per day: nothing carries over, every day starts at full size.
/// - Resizing is a user setting. Off, every option stays at its planned share of the target.
/// - With no calorie target, options keep their library portions.
public enum NutritionScaling {
    public static let minFactor = 0.6
    public static let maxFactor = 1.5
    /// How far rice, bread and the like may shrink to make room for protein.
    public static let minRestFactor = 0.4
    /// How far they may grow, so a big day's extra calories don't all come from protein foods.
    public static let maxRestFactor = 2.0

    public struct Food: Equatable, Sendable {
        public var grams: Double
        public var protein: Double
        public var carbs: Double
        public var fat: Double

        private var kcalPer100: Double { protein * 4 + carbs * 4 + fat * 9 }

        /// Eaten for its protein: meat, fish, eggs, whey. At least 10 g per 100 g and 30% of
        /// its calories, which leaves out pasta, nuts and feta.
        var isProteinFood: Bool { protein >= 10 && protein * 4 >= kcalPer100 * 0.3 }

        /// Vegetables and berries: too few calories to be worth cutting, and they keep a small
        /// meal filling. (0% yogurt and egg whites are as light, but they're protein foods.)
        var isLight: Bool { !isProteinFood && kcalPer100 < 60 }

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

    /// The same share for protein: its options' average grams at library size.
    public static func baseProtein(ofMeal options: [[Food]]) -> Double {
        guard !options.isEmpty else { return 0 }
        return options.map { macros(of: $0).protein }.reduce(0, +) / Double(options.count)
    }

    /// What meal `index` is planned at on a fresh day. Like `budget`, for kcal or protein:
    /// target and bases in the same unit.
    public static func initialBudget(index: Int, target: Double, mealBases: [Double]) -> Double {
        let total = mealBases.reduce(0, +)
        guard total > 0, mealBases.indices.contains(index) else { return 0 }
        return target * mealBases[index] / total
    }

    /// The kcal (or protein) an unlogged meal's options are sized to, or nil when there's no target.
    public static func budget(
        index: Int,
        target: Double?,
        eaten: Double,
        mealBases: [Double],
        logged: Set<Int>,
        resize: Bool
    ) -> Double? {
        guard let target, target > 0 else { return nil }
        guard resize else { return initialBudget(index: index, target: target, mealBases: mealBases) }
        let open = mealBases.indices.filter { !logged.contains($0) }
        let openTotal = open.map { mealBases[$0] }.reduce(0, +)
        guard openTotal > 0, mealBases.indices.contains(index) else { return 0 }
        return max(0, target - eaten) * mealBases[index] / openTotal
    }

    /// How much a meal of `base` kcal grows or shrinks to land on `budget` (1 without a target).
    public static func factor(budget: Double?, base: Double) -> Double {
        guard let budget, base > 0 else { return 1 }
        return min(maxFactor, max(minFactor, budget / base))
    }

    /// The protein an unlogged meal's protein foods are sized to, or nil when the meal isn't
    /// sized for protein: no target, or a pre-workout meal. `preWorkout` is what those meals
    /// hold at their own size; the other meals share what that leaves of the target.
    public static func proteinBudget(
        index: Int,
        target: Double?,
        eaten: Double,
        mealBases: [Double],
        preWorkout: [Int: Double],
        logged: Set<Int>,
        resize: Bool
    ) -> Double? {
        guard let target, preWorkout[index] == nil else { return nil }
        // A logged pre-workout meal is already in `eaten`, which a fixed day ignores.
        let held = preWorkout.filter { !resize || !logged.contains($0.key) }.values.reduce(0, +)
        return budget(
            index: index,
            target: target - held,
            eaten: eaten,
            mealBases: mealBases.enumerated().map { preWorkout[$0.offset] == nil ? $0.element : 0 },
            logged: logged,
            resize: resize
        )
    }

    /// The option's foods scaled to `budget` kcal (unchanged when budget is nil), with the
    /// protein foods sized towards `protein` grams. `factor` is the whole meal's.
    public static func scaled(_ foods: [Food], toKcal budget: Double?, protein: Double? = nil) -> (factor: Double, foods: [Food]) {
        let base = macros(of: foods).kcal
        guard budget != nil, base > 0 else { return (1, foods) }
        let factor = Self.factor(budget: budget, base: base)
        let split = protein.flatMap { proteinSplit(foods, factor: factor, protein: $0) } ?? (protein: factor, rest: factor)
        return (factor, foods.map {
            var f = $0
            f.grams = round5($0.grams * ($0.isLight ? factor : $0.isProteinFood ? split.protein : split.rest))
            return f
        })
    }

    /// One factor for the protein foods and one for the rest, so the meal keeps the calories
    /// `factor` gives it and comes as close to `target` grams of protein as the limits allow.
    /// Nil when the meal has only one of the two kinds.
    private static func proteinSplit(_ foods: [Food], factor: Double, protein target: Double) -> (protein: Double, rest: Double)? {
        let light = macros(of: foods.filter(\.isLight))
        let p = macros(of: foods.filter { !$0.isLight && $0.isProteinFood })
        let r = macros(of: foods.filter { !$0.isLight && !$0.isProteinFood })
        // > 0: a protein food always has more protein per kcal than the rest.
        let spread = p.protein * r.kcal - r.protein * p.kcal
        guard p.kcal > 0, r.kcal > 0, spread > 0 else { return nil }
        let kcal = factor * (p.kcal + r.kcal)
        let wanted = target - factor * light.protein

        var pf = min(maxFactor, max(minFactor, (wanted * r.kcal - kcal * r.protein) / spread))
        var rf = (kcal - pf * p.kcal) / r.kcal
        // The rest hit a limit: the protein foods take the calories it can't.
        let clamped = min(maxRestFactor, max(minRestFactor, rf))
        if clamped != rf {
            rf = clamped
            pf = min(maxFactor, max(minFactor, (kcal - rf * r.kcal) / p.kcal))
        }
        return (pf, rf)
    }

    /// "Resized −14% for earlier meals": the change against a fresh day, or nil under 5%.
    public static func resizePercent(budget: Double?, initial: Double) -> Int? {
        guard let budget, initial > 0 else { return nil }
        let pct = Int(((budget / initial - 1) * 100).rounded())
        return abs(pct) >= 5 ? pct : nil
    }
}

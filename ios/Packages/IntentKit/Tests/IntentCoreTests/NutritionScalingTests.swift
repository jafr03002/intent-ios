import Foundation
import Testing
@testable import IntentCore

// The Nutrition tab's portion rules (NutritionScaling): only unlogged meals move,
// portions scale by one clamped factor in 5 g steps, the setting can turn it off,
// and no target means library portions.

@Suite("Nutrition scaling")
struct NutritionScalingTests {
    typealias Food = NutritionScaling.Food

    let chicken = Food(grams: 100, protein: 31, carbs: 0, fat: 3.6)
    let rice = Food(grams: 100, protein: 7, carbs: 79, fat: 0.6)

    @Test func atwaterMacros() {
        let m = NutritionScaling.macros(of: [chicken, rice])
        #expect(abs(m.protein - 38) < 0.0001)
        #expect(abs(m.carbs - 79) < 0.0001)
        #expect(abs(m.fat - 4.2) < 0.0001)
        #expect(abs(m.kcal - (38 * 4 + 79 * 4 + 4.2 * 9)) < 0.0001)
    }

    @Test func roundsToFiveGramStepsNeverBelowFive() {
        #expect(NutritionScaling.round5(87) == 85)
        #expect(NutritionScaling.round5(88) == 90)
        #expect(NutritionScaling.round5(1) == 5)
    }

    @Test func budgetSplitsWhatIsLeftAcrossUnloggedMealsOnly() {
        let bases: [Double] = [500, 700, 300, 700] // sums to 2200
        // Fresh day: each meal gets its share of the target.
        let fresh = NutritionScaling.budget(index: 1, targetKcal: 2200, eatenKcal: 0, mealBases: bases, logged: [], resize: true)
        #expect(fresh == 700)
        // Breakfast logged at 900: 1300 left over lunch/snack/dinner (1700 of base).
        let after = NutritionScaling.budget(index: 1, targetKcal: 2200, eatenKcal: 900, mealBases: bases, logged: [0], resize: true)!
        #expect(abs(after - 1300 * 700 / 1700) < 0.0001)
        // Over the target: nothing left, budget floors at 0 (the scale clamp keeps 60%).
        let over = NutritionScaling.budget(index: 3, targetKcal: 2200, eatenKcal: 2600, mealBases: bases, logged: [0, 1], resize: true)
        #expect(over == 0)
    }

    @Test func resizeOffKeepsThePlannedShare() {
        let bases: [Double] = [500, 700, 300, 700]
        let b = NutritionScaling.budget(index: 1, targetKcal: 2200, eatenKcal: 1500, mealBases: bases, logged: [0], resize: false)
        #expect(b == 700)
    }

    @Test func noTargetMeansLibraryPortions() {
        let b = NutritionScaling.budget(index: 0, targetKcal: nil, eatenKcal: 0, mealBases: [500], logged: [], resize: true)
        #expect(b == nil)
        let s = NutritionScaling.scaled([chicken, rice], toKcal: b)
        #expect(s.factor == 1)
        #expect(s.foods == [chicken, rice])
    }

    @Test func scalingClampsBetween60And150Percent() {
        let base = NutritionScaling.macros(of: [chicken, rice]).kcal
        let up = NutritionScaling.scaled([chicken, rice], toKcal: base * 3)
        #expect(up.factor == 1.5)
        #expect(up.foods.map(\.grams) == [150, 150])
        let down = NutritionScaling.scaled([chicken, rice], toKcal: 0)
        #expect(down.factor == 0.6)
        #expect(down.foods.map(\.grams) == [60, 60])
        let mid = NutritionScaling.scaled([chicken, rice], toKcal: base * 0.87)
        #expect(mid.foods.map(\.grams) == [85, 85])
        // Macros per 100 g travel unchanged.
        #expect(mid.foods[0].protein == 31)
    }

    @Test func resizeLineOnlyFromFivePercent() {
        #expect(NutritionScaling.resizePercent(budget: 700, initial: 700) == nil)
        #expect(NutritionScaling.resizePercent(budget: 680, initial: 700) == nil)
        #expect(NutritionScaling.resizePercent(budget: 600, initial: 700) == -14)
        #expect(NutritionScaling.resizePercent(budget: 805, initial: 700) == 15)
        #expect(NutritionScaling.resizePercent(budget: nil, initial: 700) == nil)
    }

    @Test func baseKcalIsTheOptionsAverage() {
        let a = [chicken]               // 31*4 + 3.6*9 = 156.4
        let b = [rice]                  // 7*4 + 79*4 + 0.6*9 = 349.4
        #expect(abs(NutritionScaling.baseKcal(ofMeal: [a, b]) - (156.4 + 349.4) / 2) < 0.0001)
        #expect(NutritionScaling.baseKcal(ofMeal: []) == 0)
    }
}

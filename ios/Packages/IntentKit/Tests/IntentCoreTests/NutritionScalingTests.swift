import Foundation
import Testing
@testable import IntentCore

// The Nutrition tab's portion rules (NutritionScaling): only unlogged meals move,
// portions scale in 5 g steps within limits, protein foods towards the protein target,
// the setting can turn it off, and no target means library portions.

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
        let fresh = NutritionScaling.budget(index: 1, target: 2200, eaten: 0, mealBases: bases, logged: [], resize: true)
        #expect(fresh == 700)
        // Breakfast logged at 900: 1300 left over lunch/snack/dinner (1700 of base).
        let after = NutritionScaling.budget(index: 1, target: 2200, eaten: 900, mealBases: bases, logged: [0], resize: true)!
        #expect(abs(after - 1300 * 700 / 1700) < 0.0001)
        // Over the target: nothing left, budget floors at 0 (the scale clamp keeps 60%).
        let over = NutritionScaling.budget(index: 3, target: 2200, eaten: 2600, mealBases: bases, logged: [0, 1], resize: true)
        #expect(over == 0)
    }

    @Test func resizeOffKeepsThePlannedShare() {
        let bases: [Double] = [500, 700, 300, 700]
        let b = NutritionScaling.budget(index: 1, target: 2200, eaten: 1500, mealBases: bases, logged: [0], resize: false)
        #expect(b == 700)
    }

    @Test func noTargetMeansLibraryPortions() {
        let b = NutritionScaling.budget(index: 0, target: nil, eaten: 0, mealBases: [500], logged: [], resize: true)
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

    // The library's chicken and rice, with its real values.
    let dinner = [
        Food(grams: 170, protein: 23.1, carbs: 0, fat: 1.2),   // chicken, raw
        Food(grams: 90, protein: 7.5, carbs: 78.2, fat: 0.7),  // rice, dry
        Food(grams: 150, protein: 2.9, carbs: 3.5, fat: 0.6),  // broccoli
        Food(grams: 10, protein: 0, carbs: 0, fat: 92),        // olive oil
    ]

    @Test func aSmallMealKeepsItsProteinAndCutsTheRest() {
        let base = NutritionScaling.macros(of: dinner)
        let s = NutritionScaling.scaled(dinner, toKcal: base.kcal * 0.8, protein: base.protein)
        let m = NutritionScaling.macros(of: s.foods)
        #expect(abs(m.protein - base.protein) < 2)
        #expect(abs(m.kcal - base.kcal * 0.8) < 25)
        #expect(s.foods[0].grams >= 170)
        #expect(s.foods[1].grams < 90 * 0.8)
        // Broccoli only follows the meal.
        #expect(s.foods[2].grams == 120)
    }

    @Test func aBigMealAddsTheRestNotMoreProteinThanPlanned() {
        let base = NutritionScaling.macros(of: dinner)
        let s = NutritionScaling.scaled(dinner, toKcal: base.kcal * 1.3, protein: 0)
        #expect(s.foods[0].grams == 170)
        #expect(s.foods[1].grams > 90 * 1.3)
        #expect(abs(NutritionScaling.macros(of: s.foods).kcal - base.kcal * 1.3) < 25)
    }

    @Test func caloriesWinWhenTheProteinIsOutOfReach() {
        let base = NutritionScaling.macros(of: dinner)
        for share in [0.6, 0.8, 1, 1.2, 1.5] {
            let s = NutritionScaling.scaled(dinner, toKcal: base.kcal * share, protein: 500)
            #expect(abs(NutritionScaling.macros(of: s.foods).kcal - base.kcal * share) < 25)
            #expect(s.foods[0].grams <= 255) // 150%
            #expect(s.foods[1].grams >= 35)  // 40%
        }
    }

    @Test func aMealOfOneKindScalesEvenly() {
        let s = NutritionScaling.scaled([rice, rice], toKcal: NutritionScaling.macros(of: [rice, rice]).kcal * 0.8, protein: 100)
        #expect(s.foods.map(\.grams) == [80, 80])
    }

    @Test func proteinFoodsAreTheOnesEatenForIt() {
        #expect(Food(grams: 1, protein: 20.2, carbs: 0.7, fat: 14.1).isProteinFood)  // salmon
        #expect(Food(grams: 1, protein: 12.1, carbs: 0, fat: 9.8).isProteinFood)     // eggs
        #expect(!Food(grams: 1, protein: 11.9, carbs: 71.5, fat: 1.3).isProteinFood) // pasta
        #expect(!Food(grams: 1, protein: 20.7, carbs: 0.5, fat: 53.2).isProteinFood) // almonds
        #expect(!Food(grams: 1, protein: 16.7, carbs: 2.1, fat: 22.1).isProteinFood) // feta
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

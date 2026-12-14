import Testing
@testable import IntentCore

// The daily water recommendation on the Nutrition tab: 55 ml/kg plus 0.5 L per
// weekly session averaged over 7 days, 0.1 L steps, 1.5–6 L.

@Suite("Water recommendation")
struct WaterRecommendationTests {
    @Test func scalesWithWeightAndTraining() {
        // 78.4 kg × 55 = 4312 ml + 4 × 500 / 7 ≈ 286 ml → 4.60 L → 4.6
        #expect(WaterRecommendation.dailyLitres(weight: 78.4, unit: "kg", trainingDaysPerWeek: 4) == 4.6)
        // 70 × 55 = 3850 ml → 3.85 → 3.9
        #expect(WaterRecommendation.dailyLitres(weight: 70, unit: "kg", trainingDaysPerWeek: 0) == 3.9)
    }

    @Test func convertsPounds() {
        // 176 lb ≈ 79.8 kg × 55 ≈ 4391 ml + 3 × 500 / 7 ≈ 214 → 4.6
        #expect(WaterRecommendation.dailyLitres(weight: 176, unit: "lbs", trainingDaysPerWeek: 3) == 4.6)
    }

    @Test func clampsToASaneRange() {
        #expect(WaterRecommendation.dailyLitres(weight: 20, unit: "kg", trainingDaysPerWeek: 0) == 1.5)
        #expect(WaterRecommendation.dailyLitres(weight: 200, unit: "kg", trainingDaysPerWeek: 7) == 6.0)
        // 100 × 55 = 5500 ml + 4 × 500 / 7 ≈ 286 → 5.79 L → 5.8 (sat at 5.0 before the 6 L ceiling)
        #expect(WaterRecommendation.dailyLitres(weight: 100, unit: "kg", trainingDaysPerWeek: 4) == 5.8)
    }

    @Test func noWeightNoNumber() {
        #expect(WaterRecommendation.dailyLitres(weight: nil, unit: "kg", trainingDaysPerWeek: 4) == nil)
        #expect(WaterRecommendation.dailyLitres(weight: 0, unit: "kg", trainingDaysPerWeek: 4) == nil)
    }
}

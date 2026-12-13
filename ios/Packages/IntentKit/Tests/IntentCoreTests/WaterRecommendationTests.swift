import Testing
@testable import IntentCore

// The daily water recommendation on the Nutrition tab: 35 ml/kg plus 0.5 L per
// weekly session averaged over 7 days, 0.1 L steps, 1.5–5 L.

@Suite("Water recommendation")
struct WaterRecommendationTests {
    @Test func scalesWithWeightAndTraining() {
        // 78.4 kg × 35 = 2744 ml + 4 × 500 / 7 ≈ 286 ml → 3.03 L → 3.0
        #expect(WaterRecommendation.dailyLitres(weight: 78.4, unit: "kg", trainingDaysPerWeek: 4) == 3.0)
        #expect(WaterRecommendation.dailyLitres(weight: 70, unit: "kg", trainingDaysPerWeek: 0) == 2.5)
    }

    @Test func convertsPounds() {
        // 176 lb ≈ 79.8 kg × 35 ≈ 2794 ml + 3 × 500 / 7 ≈ 214 → 3.0
        #expect(WaterRecommendation.dailyLitres(weight: 176, unit: "lbs", trainingDaysPerWeek: 3) == 3.0)
    }

    @Test func clampsToASaneRange() {
        #expect(WaterRecommendation.dailyLitres(weight: 30, unit: "kg", trainingDaysPerWeek: 0) == 1.5)
        #expect(WaterRecommendation.dailyLitres(weight: 200, unit: "kg", trainingDaysPerWeek: 7) == 5.0)
    }

    @Test func noWeightNoNumber() {
        #expect(WaterRecommendation.dailyLitres(weight: nil, unit: "kg", trainingDaysPerWeek: 4) == nil)
        #expect(WaterRecommendation.dailyLitres(weight: 0, unit: "kg", trainingDaysPerWeek: 4) == nil)
    }
}

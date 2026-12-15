import Foundation

/// How much water to drink in a day: a recommendation only, nothing is tracked.
///
/// 55 ml per kg of body weight (Jakob's pick, generous on purpose: shown as a rough
/// "≈" guide, not a target to log against), plus about 0.5 L for each training session, spread over the week since the
/// nutrition page doesn't know whether today is a training day. Rounded to 0.1 L
/// and kept between 1.5 and 6 L (Jakob's ceiling) so an odd weight can't give a silly number.
public enum WaterRecommendation {
    static let mlPerKg = 55.0
    static let mlPerSession = 500.0
    static let minLitres = 1.5
    static let maxLitres = 6.0

    /// Litres per day, or nil without a usable body weight.
    public static func dailyLitres(weight: Double?, unit: String?, trainingDaysPerWeek: Int?) -> Double? {
        guard let weight, weight > 0 else { return nil }
        let kg = unit?.lowercased() == "lbs" || unit?.lowercased() == "lb" ? weight * 0.45359237 : weight
        let sessions = Double(min(max(trainingDaysPerWeek ?? 0, 0), 7))
        let ml = kg * mlPerKg + sessions * mlPerSession / 7
        let litres = (ml / 100).rounded() / 10
        return min(max(litres, minLitres), maxLitres)
    }
}

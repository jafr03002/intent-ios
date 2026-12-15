import Foundation

/// LEGAL-1a: the accept screen's texts and the pre-exercise screening, the same as
/// the web's lib/legal.ts (from docs/legal/health-disclaimer.md, drafts until a
/// lawyer has reviewed them). `version` must equal the server's LEGAL_VERSION:
/// the server refuses an acceptance of any other version.
public enum LegalTexts {
    public static let version = "1.1"

    /// Since 1.1 the screening is one general question, plus one follow-up shown only
    /// after a Yes (Jakob, 2026-12-15). The server gets question numbers: 1, or 1 and 2.
    public static let screeningQuestion = "Is there any medical reason you should be careful with training or dieting?"
    public static let screeningExamples = "For example a heart condition, chest pain or fainting, a chronic illness or its medication, a joint injury, pregnancy, or an eating disorder."
    public static let screeningFollowUp = "Is it pregnancy, a recent birth, or an eating disorder?"

    /// Question numbers whose Yes means maintenance calories only (server: NO_DEFICIT_QUESTIONS).
    public static let noDeficitQuestions: Set<Int> = [2]

    public static let disclaimerPoints: [String] = [
        "Intent gives general fitness and nutrition guidance, made by an AI from what you tell it. It is not a doctor, physiotherapist or dietitian, and it doesn't diagnose, treat or prevent any illness or injury.",
        "Check with a doctor before starting a new training or nutrition plan, especially if you have a health condition or an injury, are pregnant or have recently given birth, take medication, or haven't trained in a long time.",
        "Stop and get medical help if you feel chest pain, faintness, severe shortness of breath, or sharp or worsening pain.",
        "Pain isn't something to push through. If an exercise hurts, stop it and tell Intent at your next check-in. For an injury, see a physiotherapist or doctor: Intent can avoid loading a painful area, but it can't treat it.",
        "Calorie and step targets are estimates for healthy adults, not a diet prescription. If you have, or have had, an eating disorder, please work with a healthcare professional instead of following calorie targets.",
        "You're responsible for training safely: using equipment correctly, choosing weights you can control, and asking for help when unsure.",
        "The AI can make mistakes. If something looks wrong, don't follow it, and tell us.",
    ]

    /// The three boxes on "Before you start". All start unticked; all are required.
    public static let consents: [(key: String, label: String, sub: String?)] = [
        ("terms", "I accept the Terms and the Health disclaimer, and I take part at my own risk.", nil),
        ("health", "Intent may use my health answers (injuries, weight, food, these screening answers) to build my plan.", "You can withdraw this in Settings."),
        ("ai", "My profile, injuries, check-ins, notes and dictated meals are sent to an AI (Anthropic) to create and update my plan.", nil),
    ]

    /// True when the stored acceptance is for the current texts.
    public static func hasCurrentConsent(version: String?, acceptedAt: String?) -> Bool {
        acceptedAt != nil && version == Self.version
    }

    /// The question numbers answered Yes: [], [1], or [1, 2]. The follow-up only
    /// counts after a Yes on the general question.
    public static func yesNumbers(healthYes: Bool, followUpYes: Bool) -> [Int] {
        healthYes ? (followUpYes ? [1, 2] : [1]) : []
    }
}

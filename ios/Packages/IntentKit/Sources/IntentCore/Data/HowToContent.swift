import Foundation

/// What the how-to page says about one exercise. Every exercise gets a page: the ones
/// without a guide (made up by the user, or the guides didn't load) show their muscle group.
public struct HowToContent: Sendable, Equatable {
    /// As the program spells it.
    public var name: String
    public var mainMuscles: [String]
    public var otherMuscles: [String]
    /// Nil: not written yet.
    public var howTo: String?
    /// Nil: not written yet, or not needed (`needsNoSetup`).
    public var setup: String?
    /// The guide has its how-to but no setup: there is nothing to set up (a standing curl).
    public var needsNoSetup: Bool

    /// `muscle`: the exercise's muscle group in the program. `cue`: the coach's note on it,
    /// shown until the guide has its own text.
    public init(name: String, muscle: String, cue: String?, guide: ExerciseGuide?) {
        self.name = name
        let main = Self.labels(guide?.primaryMuscles ?? [])
        mainMuscles = main.isEmpty ? [muscle].filter { !$0.isEmpty } : main
        otherMuscles = Self.labels(guide?.secondaryMuscles ?? []).filter { !main.contains($0) }
        howTo = Self.text(guide?.howTo) ?? Self.text(cue)
        setup = Self.text(guide?.setup)
        needsNoSetup = setup == nil && Self.text(guide?.howTo) != nil
    }

    /// Two muscles can share a name ("Glutes"), which is then shown once.
    private static func labels(_ muscles: [GuideMuscle]) -> [String] {
        muscles.map(\.label).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private static func text(_ s: String?) -> String? {
        let trimmed = s?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

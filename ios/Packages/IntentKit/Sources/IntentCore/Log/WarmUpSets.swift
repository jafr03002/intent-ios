import Foundation

// Suggested warm-up sets above a lift's working sets in the logger. They're a hint
// only: never logged, never part of volume/e1RM/PR maths.
//
// The protocol is the coach's "Warmup protocol - autoregulation" in
// artifacts/api-server/src/lib/ai-skills/i-training-tempos.md:
//
//   first exercise of the session, or new to the exercise:
//     6-8 reps at 50%, 2-3 reps at 75%, 1-2 reps at 90% of the expected top set
//   the first leg press or squat when only hamstring curls came before it (the coach
//   puts the curl first on leg days, and it doesn't warm the quads or hips up):
//     the same full ramp
//   any other exercise:
//     2-5 reps at 75% of the expected top set
//   same movement as the exercise just before (e.g. flat smith press -> flat db press):
//     no warm-up
//
// The skill's other "full ramp" triggers (not confident with the setup, injuries)
// aren't known to the logger, so they aren't applied here.

public struct WarmUpSet: Sendable, Equatable {
    /// Share of the expected top set, e.g. 50.
    public var percent: Int
    /// A rep range as the skill writes it: "6-8".
    public var reps: String
    /// The load, snapped down to a plate step; nil when there's no top set to work
    /// from (new to the exercise), so the row shows the percentage instead.
    public var weight: Double?

    public init(percent: Int, reps: String, weight: Double? = nil) {
        self.percent = percent
        self.reps = reps
        self.weight = weight
    }
}

public enum WarmUpSets {
    static let fullRamp: [(percent: Int, reps: String)] = [(50, "6-8"), (75, "2-3"), (90, "1-2")]
    static let shortRamp: [(percent: Int, reps: String)] = [(75, "2-5")]

    static func isPounds(_ unit: String) -> Bool { unit == "lb" || unit == "lbs" }

    /// Warm-ups snap down to a loadable step.
    static func step(unit: String) -> Double { isPounds(unit) ? 5 : 2.5 }

    /// The ramp for a lift: the full one or the single 75% set.
    public static func ramp(full: Bool, topSet: Double?, unit: String) -> [WarmUpSet] {
        let plan = full ? fullRamp : shortRamp
        guard let topSet else { return plan.map { WarmUpSet(percent: $0.percent, reps: $0.reps) } }
        guard topSet.isFinite, topSet > 0 else { return [] }
        let step = step(unit: unit)
        var out: [WarmUpSet] = []
        for r in plan {
            let weight = (topSet * Double(r.percent) / 100 / step).rounded(.down) * step
            // Too light to load (snaps to nothing) or no lighter than the top set itself.
            guard weight > 0, weight < topSet else { continue }
            // Two ramps that snap to the same load would be the same set twice.
            if let last = out.last?.weight, last >= weight { continue }
            out.append(WarmUpSet(percent: r.percent, reps: r.reps, weight: weight))
        }
        return out
    }

    /// The heaviest set expected today: the top target when progression targets are
    /// on, else last session's heaviest set. Nil with no history.
    public static func expectedTopSet(prevSets: [LoggedSet]?, name: String, targetReps: String,
                                      useTargets: Bool, unit: String) -> Double? {
        guard let prevSets, !prevSets.isEmpty else { return nil }
        let weights = prevSets.map { set in
            useTargets
                ? TrainingTargets.targetFromPreviousSet(set, name: name, targetReps: targetReps, weightUnit: unit)?.weight
                    ?? set.weight
                : set.weight
        }
        return weights.max()
    }

    /// Equipment and setup words that don't change the movement: "Flat Smith Press"
    /// and "Flat DB Press" are the same press.
    static let equipmentWords: Set<String> = [
        "barbell", "bb", "dumbbell", "dumbbells", "db", "smith", "machine", "cable", "cables", "kettlebell", "kb",
        "ez", "ez-bar", "bar", "trap", "hex", "plate", "loaded", "plate-loaded", "hammer", "strength", "seated",
        "standing", "single", "single-arm", "one", "one-arm", "arm", "unilateral", "band", "banded", "resistance",
        "assisted", "weighted", "the", "with", "on", "a",
    ]

    /// A name reduced to its movement: lowercase words minus equipment words.
    static func movementKey(_ name: String) -> String {
        let words = JS.lower(name)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" })
            .map(String.init)
            .filter { !equipmentWords.contains($0) }
        return words.joined(separator: " ")
    }

    /// Whether two lifts are the same biomechanical movement on different kit.
    public static func sameMovement(_ a: DraftExercise, _ b: DraftExercise) -> Bool {
        let ka = movementKey(a.name), kb = movementKey(b.name)
        guard !ka.isEmpty, ka == kb else { return false }
        let ma = a.muscle.trimmingCharacters(in: .whitespaces).lowercased()
        let mb = b.muscle.trimmingCharacters(in: .whitespaces).lowercased()
        return ma.isEmpty || mb.isEmpty || ma == mb
    }

    static func isHamstringCurl(_ name: String) -> Bool {
        let n = JS.lower(name)
        return ["leg curl", "hamstring curl", "nordic", "sliding curl", "slider curl"].contains { n.contains($0) }
    }

    /// A leg press or squat pattern, as the coach's exercise order rule counts pressing.
    static func isLegPressing(_ name: String) -> Bool {
        let n = JS.lower(name)
        return ["leg press", "hip press", "squat"].contains { n.contains($0) } && !n.contains("sissy") && !n.contains("calf")
    }

    /// The warm-ups to show on `exercises[index]`.
    public static func suggestions(_ exercises: [DraftExercise], at index: Int, prevSets: [LoggedSet]?,
                                   useTargets: Bool, calibration: Bool, unit: String) -> [WarmUpSet] {
        guard !calibration, exercises.indices.contains(index) else { return [] }
        let ex = exercises[index]
        guard ex.kind == .lift else { return [] }
        let earlierLifts = exercises[..<index].filter { $0.kind == .lift }
        if let previous = earlierLifts.last, sameMovement(previous, ex) { return [] }
        let isNew = prevSets?.isEmpty ?? true
        let top = expectedTopSet(prevSets: prevSets, name: ex.name, targetReps: ex.targetReps,
                                 useTargets: useTargets, unit: unit)
        // A bodyweight lift: there's no load to take a share of.
        if !isNew, top.map({ $0 <= 0 }) ?? true { return [] }
        let firstPress = isLegPressing(ex.name) && earlierLifts.allSatisfy { isHamstringCurl($0.name) }
        return ramp(full: earlierLifts.isEmpty || isNew || firstPress, topSet: top, unit: unit)
    }

    /// "40 kg × 6-8", or "50% × 6-8" with no top set; " / side" on a unilateral lift.
    public static func label(_ set: WarmUpSet, unit: String, isUnilateral: Bool) -> String {
        let load = set.weight.map { "\(JS.string($0)) \(unit)" } ?? "\(set.percent)%"
        return "\(load) × \(set.reps)\(isUnilateral ? " / side" : "")"
    }
}

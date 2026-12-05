import Foundation

// Suggested warm-up sets above a lift's working sets in the logger. They're a hint
// only: never logged, never part of volume/e1RM/PR maths.
//
// Two ramps, ~50% × 10 then ~70% × 5 of the working weight, shown on the first
// compound lift for each muscle in the session (later lifts for that muscle are
// already warm). The working weight is set 1's target when progression targets
// are on, else what set 1 was last session. No working weight, a bodyweight lift
// or a light one (under 20 kg / 45 lb) gets none.

public struct WarmUpSet: Sendable, Equatable {
    public var weight: Double
    public var reps: Int
}

public enum WarmUpSets {
    static let ramps: [(fraction: Double, reps: Int)] = [(0.5, 10), (0.7, 5)]

    static func isPounds(_ unit: String) -> Bool { unit == "lb" || unit == "lbs" }

    /// The lightest working weight worth warming up for.
    static func minimumWorkingWeight(unit: String) -> Double { isPounds(unit) ? 45 : 20 }

    /// Warm-ups snap down to a loadable step.
    static func step(unit: String) -> Double { isPounds(unit) ? 5 : 2.5 }

    /// The warm-ups for a working weight; empty when it's too light to need any.
    public static func ramp(workingWeight: Double, unit: String) -> [WarmUpSet] {
        guard workingWeight.isFinite, workingWeight >= minimumWorkingWeight(unit: unit) else { return [] }
        let step = step(unit: unit)
        var out: [WarmUpSet] = []
        for r in ramps {
            let weight = (workingWeight * r.fraction / step).rounded(.down) * step
            guard weight > 0, weight < workingWeight else { continue }
            // Two ramps that snap to the same load would be the same set twice.
            if let last = out.last, last.weight >= weight { continue }
            out.append(WarmUpSet(weight: weight, reps: r.reps))
        }
        return out
    }

    /// The weight set 1 will be lifted at, or nil when there's nothing to go on.
    public static func workingWeight(prevSets: [LoggedSet]?, name: String, targetReps: String,
                                     useTargets: Bool, unit: String) -> Double? {
        guard let first = prevSets?.first(where: { $0.setNumber == 1 }) ?? prevSets?.first else { return nil }
        if useTargets, let target = TrainingTargets.targetFromPreviousSet(first, name: name, targetReps: targetReps,
                                                                           weightUnit: unit) {
            return target.weight
        }
        return first.weight
    }

    /// Whether this lift is the first compound one for its muscle in the session.
    public static func isFirstForMuscle(_ exercises: [DraftExercise], at index: Int) -> Bool {
        guard exercises.indices.contains(index) else { return false }
        let ex = exercises[index]
        guard ex.kind == .lift, TrainingTargets.classifyExercise(ex.name) == .compound else { return false }
        let muscle = ex.muscle.trimmingCharacters(in: .whitespaces).lowercased()
        guard !muscle.isEmpty else { return true }
        return !exercises[..<index].contains {
            $0.kind == .lift && $0.muscle.trimmingCharacters(in: .whitespaces).lowercased() == muscle
        }
    }

    /// Everything together: the warm-ups to show on `exercises[index]`.
    public static func suggestions(_ exercises: [DraftExercise], at index: Int, prevSets: [LoggedSet]?,
                                   useTargets: Bool, calibration: Bool, unit: String) -> [WarmUpSet] {
        guard !calibration, isFirstForMuscle(exercises, at: index) else { return [] }
        let ex = exercises[index]
        guard let working = workingWeight(prevSets: prevSets, name: ex.name, targetReps: ex.targetReps,
                                          useTargets: useTargets, unit: unit) else { return [] }
        return ramp(workingWeight: working, unit: unit)
    }

    /// "40 kg × 10", with " / side" on a unilateral lift.
    public static func label(_ set: WarmUpSet, unit: String, isUnilateral: Bool) -> String {
        "\(JS.string(set.weight)) \(unit) × \(set.reps)\(isUnilateral ? " / side" : "")"
    }
}

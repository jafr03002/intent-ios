import Foundation
import Testing
@testable import IntentCore

@Suite struct WarmUpSetsTests {
    private func lift(_ name: String, muscle: String, kind: ItemKind = .lift) -> DraftExercise {
        DraftExercise(name: name, muscle: muscle, sets: [DraftSet(setNumber: 1)], targetSets: 3, targetReps: "6-8",
                      kind: kind)
    }

    @Test func rampIsHalfThenSeventyPercentSnappedDown() {
        #expect(WarmUpSets.ramp(workingWeight: 82.5, unit: "kg")
            == [WarmUpSet(weight: 40, reps: 10), WarmUpSet(weight: 57.5, reps: 5)])
        #expect(WarmUpSets.ramp(workingWeight: 100, unit: "kg")
            == [WarmUpSet(weight: 50, reps: 10), WarmUpSet(weight: 70, reps: 5)])
        #expect(WarmUpSets.ramp(workingWeight: 185, unit: "lb")
            == [WarmUpSet(weight: 90, reps: 10), WarmUpSet(weight: 125, reps: 5)])
    }

    @Test func lightOrBodyweightLiftsGetNone() {
        #expect(WarmUpSets.ramp(workingWeight: 17.5, unit: "kg").isEmpty)
        #expect(WarmUpSets.ramp(workingWeight: 0, unit: "kg").isEmpty)
        #expect(WarmUpSets.ramp(workingWeight: 40, unit: "lb").isEmpty)
        #expect(WarmUpSets.ramp(workingWeight: .nan, unit: "kg").isEmpty)
        #expect(WarmUpSets.ramp(workingWeight: 20, unit: "kg") == [WarmUpSet(weight: 10, reps: 10), WarmUpSet(weight: 12.5, reps: 5)])
    }

    @Test func workingWeightUsesTheTargetWhenTargetsAreOn() {
        // Bench 80 × 9 hits the compound cap, so the target adds load.
        let prev = [LoggedSet(setNumber: 1, weight: 80, reps: 9, completed: true)]
        #expect(WarmUpSets.workingWeight(prevSets: prev, name: "Bench Press", targetReps: "6-8", useTargets: true, unit: "kg") == 82.5)
        #expect(WarmUpSets.workingWeight(prevSets: prev, name: "Bench Press", targetReps: "6-8", useTargets: false, unit: "kg") == 80)
        #expect(WarmUpSets.workingWeight(prevSets: nil, name: "Bench Press", targetReps: "6-8", useTargets: true, unit: "kg") == nil)
    }

    @Test func onlyTheFirstCompoundLiftPerMuscle() {
        let session = [
            lift("Mobility flow", muscle: "", kind: .checklist),
            lift("Bench Press", muscle: "Chest"),
            lift("Incline Dumbbell Press", muscle: "chest "),
            lift("Lateral Raise", muscle: "Shoulders"),
            lift("Overhead Press", muscle: "Shoulders"),
        ]
        #expect(!WarmUpSets.isFirstForMuscle(session, at: 0))
        #expect(WarmUpSets.isFirstForMuscle(session, at: 1))
        #expect(!WarmUpSets.isFirstForMuscle(session, at: 2))
        #expect(!WarmUpSets.isFirstForMuscle(session, at: 3)) // isolation
        // The raise came first but was isolation; it still counts as having trained shoulders.
        #expect(!WarmUpSets.isFirstForMuscle(session, at: 4))
        #expect(!WarmUpSets.isFirstForMuscle(session, at: 9))
    }

    @Test func calibrationGetsNone() {
        let session = [lift("Bench Press", muscle: "Chest")]
        let prev = [LoggedSet(setNumber: 1, weight: 80, reps: 8, completed: true)]
        #expect(WarmUpSets.suggestions(session, at: 0, prevSets: prev, useTargets: true, calibration: true, unit: "kg").isEmpty)
        #expect(WarmUpSets.suggestions(session, at: 0, prevSets: prev, useTargets: true, calibration: false, unit: "kg")
            == [WarmUpSet(weight: 40, reps: 10), WarmUpSet(weight: 55, reps: 5)])
    }

    @Test func labels() {
        let set = WarmUpSet(weight: 57.5, reps: 5)
        #expect(WarmUpSets.label(set, unit: "kg", isUnilateral: false) == "57.5 kg × 5")
        #expect(WarmUpSets.label(set, unit: "kg", isUnilateral: true) == "57.5 kg × 5 / side")
    }
}

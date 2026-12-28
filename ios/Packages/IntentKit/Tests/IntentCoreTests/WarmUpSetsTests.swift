import Foundation
import Testing
@testable import IntentCore

// The protocol under test is "Warmup protocol - autoregulation" in
// artifacts/api-server/src/lib/ai-skills/i-training-tempos.md.
@Suite struct WarmUpSetsTests {
    private func lift(_ name: String, muscle: String, kind: ItemKind = .lift) -> DraftExercise {
        DraftExercise(name: name, muscle: muscle, sets: [DraftSet(setNumber: 1)], targetSets: 3, targetReps: "6-8",
                      kind: kind)
    }

    private func history(_ weights: [Double], reps: Int = 8) -> [LoggedSet] {
        weights.enumerated().map { LoggedSet(setNumber: $0.offset + 1, weight: $0.element, reps: reps, completed: true) }
    }

    @Test func fullRampIsFiftySeventyFiveNinetyOfTheTopSet() {
        #expect(WarmUpSets.ramp(full: true, topSet: 100, unit: "kg") == [
            WarmUpSet(percent: 50, reps: "6-8", weight: 50),
            WarmUpSet(percent: 75, reps: "2-3", weight: 75),
            WarmUpSet(percent: 90, reps: "1-2", weight: 90),
        ])
        // Snapped down to a 2.5 kg / 5 lb step.
        #expect(WarmUpSets.ramp(full: true, topSet: 85, unit: "kg").map(\.weight) == [42.5, 62.5, 75])
        #expect(WarmUpSets.ramp(full: true, topSet: 185, unit: "lb").map(\.weight) == [90, 135, 165])
    }

    @Test func shortRampIsOneSetAtSeventyFive() {
        #expect(WarmUpSets.ramp(full: false, topSet: 60, unit: "kg") == [WarmUpSet(percent: 75, reps: "2-5", weight: 45)])
    }

    @Test func lightLoadsDropRampsThatSnapToNothingOrRepeat() {
        // 5 kg: 2.5 / 3.75 -> 2.5 (repeat) / 4.5 -> 2.5 (repeat).
        #expect(WarmUpSets.ramp(full: true, topSet: 5, unit: "kg") == [WarmUpSet(percent: 50, reps: "6-8", weight: 2.5)])
        #expect(WarmUpSets.ramp(full: false, topSet: 2.5, unit: "kg").isEmpty)
        #expect(WarmUpSets.ramp(full: true, topSet: .nan, unit: "kg").isEmpty)
    }

    @Test func noTopSetShowsPercentages() {
        let ramp = WarmUpSets.ramp(full: true, topSet: nil, unit: "kg")
        #expect(ramp.map(\.percent) == [50, 75, 90])
        #expect(ramp.allSatisfy { $0.weight == nil })
        #expect(WarmUpSets.label(ramp[0], unit: "kg", isUnilateral: false) == "50% × 6-8")
    }

    @Test func topSetIsTheHeaviestTargetOrLastHeaviestSet() {
        // 80 × 9 hits the compound cap, so its target adds load; 77.5 × 8 adds a rep.
        let prev = [LoggedSet(setNumber: 1, weight: 77.5, reps: 8, completed: true),
                    LoggedSet(setNumber: 2, weight: 80, reps: 9, completed: true)]
        #expect(WarmUpSets.expectedTopSet(prevSets: prev, name: "Bench Press", targetReps: "6-8", useTargets: true, unit: "kg") == 82.5)
        #expect(WarmUpSets.expectedTopSet(prevSets: prev, name: "Bench Press", targetReps: "6-8", useTargets: false, unit: "kg") == 80)
        #expect(WarmUpSets.expectedTopSet(prevSets: nil, name: "Bench Press", targetReps: "6-8", useTargets: true, unit: "kg") == nil)
        #expect(WarmUpSets.expectedTopSet(prevSets: [], name: "Bench Press", targetReps: "6-8", useTargets: true, unit: "kg") == nil)
    }

    @Test func sameMovementIgnoresEquipment() {
        #expect(WarmUpSets.sameMovement(lift("Flat Smith Press", muscle: "Chest"), lift("Flat DB Press", muscle: "Chest")))
        #expect(WarmUpSets.sameMovement(lift("Barbell Bench Press", muscle: "Chest"), lift("Dumbbell Bench Press", muscle: "chest")))
        #expect(!WarmUpSets.sameMovement(lift("Barbell Bench Press", muscle: "Chest"), lift("Incline Dumbbell Press", muscle: "Chest")))
        #expect(!WarmUpSets.sameMovement(lift("Cable Row", muscle: "Back"), lift("Cable Fly", muscle: "Chest")))
    }

    @Test func sessionFollowsTheProtocol() {
        let session = [
            lift("Mobility flow", muscle: "", kind: .checklist),
            lift("Flat Smith Press", muscle: "Chest"),     // first lift: full ramp
            lift("Flat DB Press", muscle: "Chest"),        // same movement as just before: none
            lift("Lat Pulldown", muscle: "Back"),          // known lift: one set at 75%
            lift("Cable Fly", muscle: "Chest"),            // new to it: full ramp, as percentages
            lift("Push-up", muscle: "Chest"),              // bodyweight: none
        ]
        let prev: [String: [LoggedSet]] = [
            "Flat Smith Press": history([80]), "Flat DB Press": history([30]), "Lat Pulldown": history([60]),
            "Push-up": history([0], reps: 15),
        ]
        func at(_ i: Int) -> [WarmUpSet] {
            WarmUpSets.suggestions(session, at: i, prevSets: prev[session[i].name], useTargets: false,
                                   calibration: false, unit: "kg")
        }
        #expect(at(0).isEmpty)
        #expect(at(1).map(\.weight) == [40, 60, 70])
        #expect(at(2).isEmpty)
        #expect(at(3) == [WarmUpSet(percent: 75, reps: "2-5", weight: 45)])
        #expect(at(4).map(\.percent) == [50, 75, 90])
        #expect(at(4).allSatisfy { $0.weight == nil })
        #expect(at(5).isEmpty)
        #expect(WarmUpSets.suggestions(session, at: 9, prevSets: nil, useTargets: false, calibration: false, unit: "kg").isEmpty)
    }

    @Test func firstPressAfterTheHamstringCurlGetsTheFullRamp() {
        let session = [
            lift("Seated Hamstring Curl", muscle: "Hamstrings"),
            lift("Hack Squat", muscle: "Quads"),
            lift("Leg Press", muscle: "Quads"),
            lift("Romanian Deadlift", muscle: "Hamstrings"),
        ]
        func percents(_ s: [DraftExercise], _ i: Int) -> [Int] {
            WarmUpSets.suggestions(s, at: i, prevSets: history([100]), useTargets: false, calibration: false, unit: "kg")
                .map(\.percent)
        }
        #expect(percents(session, 0) == [50, 75, 90])
        #expect(percents(session, 1) == [50, 75, 90])
        #expect(percents(session, 2) == [75]) // the legs are warm from the squat
        // Only a press gets it, and only straight after the curl.
        #expect(percents([session[0], session[3]], 1) == [75])
        #expect(percents([session[0], lift("Leg Extension", muscle: "Quads"), session[1]], 2) == [75])
    }

    @Test func calibrationGetsNone() {
        let session = [lift("Bench Press", muscle: "Chest")]
        #expect(WarmUpSets.suggestions(session, at: 0, prevSets: history([80]), useTargets: true, calibration: true, unit: "kg").isEmpty)
    }

    @Test func labels() {
        let set = WarmUpSet(percent: 75, reps: "2-5", weight: 57.5)
        #expect(WarmUpSets.label(set, unit: "kg", isUnilateral: false) == "57.5 kg × 2-5")
        #expect(WarmUpSets.label(set, unit: "kg", isUnilateral: true) == "57.5 kg × 2-5 / side")
    }
}

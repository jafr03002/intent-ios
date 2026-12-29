import IntentCore
import SwiftUI

/// The How to page opened directly, for screenshots (see DebugScreen).
struct HowToDebugHost: View {
    let screen: DebugScreen

    var body: some View {
        HowToScreen(request: request,
                    mode: screen == .howToSetup ? .setup : .howTo,
                    fullscreen: screen == .howToFullscreen,
                    yaw: screen == .howToTurned ? 0.35 : 0,
                    startAtMuscles: screen == .howToMuscles)
    }

    private var request: HowToRequest {
        let (name, muscle): (String, Muscle) = switch screen {
        case .howToChest, .howToMuscles: ("Incline Dumbbell Press", .chest)
        case .howToShoulders: ("Dumbbell Lateral Raises", .shoulders)
        case .howToBiceps: ("Dumbbell Hammer Curl", .biceps)
        case .howToTriceps: ("Tricep Pushdown", .triceps)
        case .howToUpperBack: ("Machine Row", .upperBack)
        case .howToLats: ("Cable Wide Pulldown", .lats)
        case .howToHamstrings: ("Romanian Deadlift", .hamstrings)
        case .howToGlutes: ("Glute Biased Bulgarian Split Squat Dumbbell", .glutes)
        case .howToCalves: ("Standing Calf Raise", .calves)
        case .howToCore: ("Cable Crunch", .core)
        case .howToCustom: ("Garage Sled Push", .quads)
        default: ("Leg Extension", .quads)
        }
        return HowToRequest(name: name, muscle: muscle.label, cue: nil)
    }
}

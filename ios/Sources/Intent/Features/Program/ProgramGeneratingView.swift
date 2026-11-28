// The Program tab's generation screen. Its post-generation deck now reuses
// OnboardingDeckView (Onboarding feature), so the two copies can't drift apart.
import IntentCore
import IntentDesign
import SwiftUI

/// "Building your program" (components/onboarding/GeneratingScreen.tsx): a turning
/// dumbbell disc and status lines that step forward every 1.8s and stop at the last.
struct ProgramGeneratingView: View {
    private static let messages = [
        "Laying out the schedule…", "Setting up workouts…", "Structuring your split…",
        "Balancing muscle groups…", "Dialing in sets and reps…", "Almost there…",
    ]

    @State private var index = 0
    @State private var spin = false

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "dumbbell")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.intent.foreground)
                .frame(width: 72, height: 72)
                .background(Circle().fill(Color.intent.secondary))
                .rotationEffect(.degrees(spin ? 360 : 0))
                .animation(.linear(duration: 2.4).repeatForever(autoreverses: false), value: spin)
                .padding(.bottom, 32)
            Text("Building your program")
                .font(.intent(28, .light))
                .tracking(-0.56)
                .foregroundStyle(Color.intent.foreground)
                .padding(.bottom, 12)
            Text(Self.messages[index])
                .font(.intent(14, .regular))
                .foregroundStyle(Color.intent.mutedForeground)
                .id(index)
                .transition(.opacity.combined(with: .offset(y: 8)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.intent.background.ignoresSafeArea())
        .onAppear { spin = true }
        .task {
            while index < Self.messages.count - 1 {
                try? await Task.sleep(for: .milliseconds(1800))
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.25)) { index += 1 }
            }
        }
    }
}


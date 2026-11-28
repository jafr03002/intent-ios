import SwiftUI

/// Genie's expressions. Moods animate into each other.
public enum GenieMood: String, Hashable, Sendable, CaseIterable {
    case idle   // floating, blinking
    case wave   // greeting / reacting to a tap
    case think  // working on something for you (generating, long-press)
    case cheer  // something done
    case sleep  // rest day
}

/// Genie, the coach's mascot (SwiftUI port of the web `CoachRobot`, glass style).
///
/// STUB: the Genie agent replaces this body. The public signature is a shared
/// contract with the tour (bubble avatar) and the dashboard; keep it stable.
public struct GenieView: View {
    public var size: CGFloat
    public var mood: GenieMood
    public var onTap: (() -> Void)?

    public init(size: CGFloat, mood: GenieMood = .idle, onTap: (() -> Void)? = nil) {
        self.size = size
        self.mood = mood
        self.onTap = onTap
    }

    public var body: some View {
        Circle()
            .fill(Color(red: 0.24, green: 0.46, blue: 0.52))
            .frame(width: size, height: size)
            .onTapGesture { onTap?() }
            .accessibilityLabel("Genie")
    }
}

#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
/// `size` is the width, as on the web; the view is `size * 214 / 150` tall. The
/// float / sway / bounce overflow the frame a little (never clipped), so leave a
/// few points around him.
///
/// Interaction: tap waves (light haptic) and calls `onTap`; press and hold thinks
/// while held; a small drag tugs him along and he springs back. With Reduce
/// Motion on he holds still (moods switch without blending).
public struct GenieView: View {
    public var size: CGFloat
    public var mood: GenieMood
    public var onTap: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var blend: GenieMoodBlend
    @State private var isWaving = false
    @State private var waveTask: Task<Void, Never>?
    @GestureState private var isHolding = false
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.45, dampingFraction: 0.42)))
    private var tug: CGSize = .zero

    public init(size: CGFloat, mood: GenieMood = .idle, onTap: (() -> Void)? = nil) {
        self.size = size
        self.mood = mood
        self.onTap = onTap
        _blend = State(initialValue: GenieMoodBlend(settled: GeniePose.target(for: mood)))
    }

    /// The mood on screen: interaction overrides the caller's mood.
    private var shownMood: GenieMood {
        if isHolding { return .think }
        if isWaving { return .wave }
        return mood
    }

    public var body: some View {
        let height = GenieGeometry.height(forWidth: size)
        let pad = size * GenieGeometry.overflow

        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { timeline in
            let date = timeline.date
            let frame = GenieFrame(
                pose: reduceMotion ? blend.to : blend.pose(at: date),
                time: reduceMotion ? 0 : date.timeIntervalSinceReferenceDate,
                width: size
            )
            Canvas { context, canvasSize in
                GenieRenderer.draw(&context, canvasSize: canvasSize, frame: frame)
            }
            .frame(width: size + pad * 2, height: height + pad * 2)
        }
        // A frame smaller than the canvas: Genie lays out at his body size and
        // the motion overflows it.
        .frame(width: size, height: height)
        .rotationEffect(.degrees(tugAngle), anchor: .bottom)
        .offset(tugOffset)
        .contentShape(Rectangle())
        .gesture(tapOrHold.simultaneously(with: drag))
        .onChange(of: shownMood) { _, newMood in
            let target = GeniePose.target(for: newMood)
            if reduceMotion {
                blend = GenieMoodBlend(settled: target)
            } else {
                let now = Date()
                blend = GenieMoodBlend(from: blend.pose(at: now), to: target, start: now)
            }
        }
        .onDisappear { waveTask?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Genie")
        .accessibilityAddTraits(onTap == nil ? [] : .isButton)
        .accessibilityAction { wave(andCall: true) }
    }

    // MARK: Gestures

    /// Hold (think while held) takes precedence; a quick release is a tap.
    private var tapOrHold: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isHolding) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .exclusively(before: TapGesture().onEnded { wave(andCall: true) })
    }

    /// A small drag tugs Genie; the reset spring (on `tug`) brings him back.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($tug) { value, state, transaction in
                state = value.translation
                transaction.animation = .interactiveSpring(response: 0.25, dampingFraction: 0.8)
            }
    }

    /// Rubber-banded: follows the finger at first, then resists.
    private var tugOffset: CGSize {
        let limit = max(size * 0.18, 1)
        func band(_ v: CGFloat) -> CGFloat { limit * CGFloat(tanh(Double(v / (limit * 2.2)))) }
        return CGSize(width: band(tug.width), height: band(tug.height))
    }

    private var tugAngle: Double {
        let degrees = Double(tug.width) / Double(max(size, 1)) * 40
        return max(-14, min(14, degrees))
    }

    private func wave(andCall callTap: Bool) {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
        isWaving = true
        waveTask?.cancel()
        waveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            isWaving = false
        }
        if callTap { onTap?() }
    }
}

#Preview("Genie moods") {
    HStack(spacing: 24) {
        ForEach(GenieMood.allCases, id: \.self) { mood in
            VStack(spacing: 16) {
                GenieView(size: 52, mood: mood)
                Text(mood.rawValue)
                    .intentText(.caps)
                    .foregroundStyle(Color.intent.mutedForeground)
            }
        }
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.intent.background)
}

#Preview("Genie interactive") {
    @Previewable @State var taps = 0
    VStack(spacing: 32) {
        GenieView(size: 120) { taps += 1 }
        Text("Tapped \(taps)x. Hold to think, drag to tug.")
            .intentText(.caption)
            .foregroundStyle(Color.intent.mutedForeground)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.intent.background)
}

#Preview("Genie small") {
    HStack(spacing: 20) {
        GenieView(size: 28)
        GenieView(size: 28, mood: .think)
        GenieView(size: 28, mood: .sleep)
    }
    .padding(24)
    .background(Color.intent.background)
}
#endif

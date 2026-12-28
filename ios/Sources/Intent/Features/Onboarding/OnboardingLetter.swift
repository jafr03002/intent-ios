import IntentDesign
import SwiftUI

// The "Coach's letter" kit (components/onboarding/letter.tsx) shared by the
// generating screen's successors: the presentation deck and the start-day screen.
// Each page opens with one sentence built from the client's data - facts white,
// the connecting words grey.

/// A piece of a letter sentence: `.fact` reads white, `.plain` softer. White at 70%, not
/// the usual grey: on the blue wash that grey is only 2.5:1.
enum OnboardingSayPart {
    case plain(String)
    case fact(String)
}

/// `Say`: light, tight tracking, grey with white facts.
struct OnboardingSay: View {
    let parts: [OnboardingSayPart]
    let size: CGFloat
    let lineHeight: CGFloat

    init(_ parts: [OnboardingSayPart], size: CGFloat, lineHeight: CGFloat) {
        self.parts = parts
        self.size = size
        self.lineHeight = lineHeight
    }

    var body: some View {
        parts.reduce(Text("")) { text, part in
            switch part {
            case .plain(let s): text + Text(s).foregroundStyle(Color.white.opacity(0.7))
            case .fact(let s): text + Text(s).foregroundStyle(Color.intent.foreground)
            }
        }
        .font(.intent(size, .light))
        .tracking(-0.02 * size)
        .lineSpacing(max(0, size * (lineHeight - 1.2)))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `PageHead`: a plain 34pt title with the letter sentence under it.
struct OnboardingPageHead: View {
    let title: String
    let parts: [OnboardingSayPart]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).onboardingTitle()
            OnboardingSay(parts, size: 20, lineHeight: 1.35)
        }
    }
}

/// `LetterWash`: the full storm wash bookends a flow; the pages between get the
/// colourless one. Pinned to the top, scrolls away with nothing (it's behind).
struct OnboardingLetterWash: View {
    let bookend: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h: CGFloat = bookend ? 560 : 440
            ZStack {
                if bookend {
                    LinearGradient(stops: [
                        .init(color: Color(red: 0x2f / 255, green: 0x35 / 255, blue: 0x38 / 255), location: 0),
                        .init(color: Color(red: 0x1b / 255, green: 0x22 / 255, blue: 0x24 / 255), location: 0.38),
                        .init(color: .black, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    EllipseGlow(Color(red: 214 / 255, green: 222 / 255, blue: 222 / 255).opacity(0.22),
                                center: CGPoint(x: w / 2, y: h * 0.18),
                                radii: CGSize(width: w * 0.75, height: h * 0.6))
                    EllipseGlow(Color.intent.sessionsCyan.opacity(0.3),
                                center: CGPoint(x: w / 2, y: h * 0.3),
                                radii: CGSize(width: w * 0.6, height: h * 0.55))
                } else {
                    LinearGradient(stops: [
                        .init(color: Color(red: 0x17 / 255, green: 0x18 / 255, blue: 0x1a / 255), location: 0),
                        .init(color: Color(red: 0x0b / 255, green: 0x0b / 255, blue: 0x0c / 255), location: 0.42),
                        .init(color: .black, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    EllipseGlow(Color.white.opacity(0.07),
                                center: CGPoint(x: w / 2, y: h * 0.22),
                                radii: CGSize(width: w * 0.6, height: h * 0.5))
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The form's dawn: the colourless wash with the coach's cyan light rising from
/// above the screen, brighter with every answer (`progress` 0...1) until the review,
/// where it meets the storm wash the generating screen and the deck open on. Kept
/// fainter than the bookend so the grey ledes under it still read.
struct OnboardingDawnWash: View {
    let progress: Double

    var body: some View {
        DawnLight(progress: progress)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(.easeOut(duration: 0.6), value: progress)
    }
}

/// `Animatable`, so the light grows with each answer: a Canvas doesn't tween by itself.
private struct DawnLight: View, Animatable {
    var progress: Double
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let p = min(max(progress, 0), 1)
            let h: CGFloat = 400 + 140 * p
            ZStack {
                LinearGradient(stops: [
                    .init(color: Color(red: 0x17 / 255, green: 0x19 / 255, blue: 0x1b / 255), location: 0),
                    .init(color: Color(red: 0x0b / 255, green: 0x0c / 255, blue: 0x0d / 255), location: 0.42),
                    .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                EllipseGlow(Color.white.opacity(0.06),
                            center: CGPoint(x: w / 2, y: h * 0.1),
                            radii: CGSize(width: w * 0.65, height: h * 0.5))
                EllipseGlow(Color.intent.sessionsCyan.opacity(0.16 + 0.12 * p),
                            center: CGPoint(x: w * 0.62, y: h * 0.02),
                            radii: CGSize(width: w * 0.8, height: h * 0.6))
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }
}

/// `LetterDock`: one white pill in thumb reach, a round Back beside it when there
/// is somewhere to go back to, over a fade to black. Every onboarding screen (form,
/// deck, start day) pins it to the bottom so the controls never move; `footer`
/// carries a quiet secondary link or an error under the pill.
struct OnboardingLetterDock<Footer: View>: View {
    let label: String
    var disabled = false
    let onNext: () -> Void
    var onBack: (() -> Void)?
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .light))
                            .frame(width: 52, height: 52)
                            .foregroundStyle(Color.intent.foreground)
                            .background(Circle().fill(Color.intent.card))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                }
                Button(label, action: onNext)
                    .buttonStyle(.intentPrimary)
                    .disabled(disabled)
            }
            footer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 8)
        .background(
            LinearGradient(stops: [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black.opacity(0.9), location: 0.5),
                .init(color: .black, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        )
    }
}

extension OnboardingLetterDock where Footer == EmptyView {
    init(label: String, disabled: Bool = false, onNext: @escaping () -> Void, onBack: (() -> Void)? = nil) {
        self.init(label: label, disabled: disabled, onNext: onNext, onBack: onBack, footer: { EmptyView() })
    }
}

/// `PageDots`: the current page is a 24pt white bar, the rest 6pt grey dots.
struct OnboardingPageDots: View {
    let count: Int
    let index: Int
    var onSelect: ((Int) -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Color.white : Color.white.opacity(0.28)) // secondary (#202023) vanished on black
                    .frame(width: i == index ? 24 : 6, height: 6)
                    .contentShape(Rectangle().inset(by: -8))
                    .onTapGesture { onSelect?(i) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: index)
        // One element to VoiceOver, swiped up and down: six 6pt dots are not worth six stops.
        .accessibilityElement()
        .accessibilityLabel("Page \(index + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            let next = direction == .increment ? index + 1 : index - 1
            if (0..<count).contains(next) { onSelect?(next) }
        }
    }
}

/// The white Intent sun (the web's intent-sun.png; an SF Symbol stand-in until the
/// app bundles the asset).
struct OnboardingSun: View {
    let size: CGFloat
    var body: some View {
        IntentSunMark(size: size)
    }
}

/// The "Building your program" screen (GeneratingScreen.tsx): the dumbbell disc
/// ringed by the live cyan arc (the Start disc's "something is running" mark) under
/// the storm wash the deck opens on, and a status line that steps through six
/// messages, 1.8 s apart, and stays on the last. The one generating screen:
/// onboarding and the AI program page (generate later, rebuilds) both show it.
struct OnboardingGeneratingView: View {
    static let messages = [
        "Laying out your week…", "Setting up your workouts…", "Structuring your split…",
        "Balancing muscle groups…", "Dialing in sets and reps…", "Almost there…",
    ]
    @State private var index = 0

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "dumbbell")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.intent.foreground)
                .frame(width: 72, height: 72)
                .background(Circle().fill(Color.intent.secondary))
                .overlay { SpinningArc().frame(width: 86, height: 86) }
                .padding(.bottom, 36)
            Text("Building your program")
                .font(.intent(28, .light)).tracking(-0.56)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.intent.foreground)
                .padding(.bottom, 12)
            ZStack {
                Text(Self.messages[index])
                    .font(.intent(14))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, IntentSpacing.gutter)
                    .id(index)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                            removal: .opacity.combined(with: .offset(y: -8))))
            }
            .frame(minHeight: 24)
            .animation(.easeOut(duration: 0.25), value: index)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack(alignment: .top) {
                Color.intent.background
                OnboardingLetterWash(bookend: true)
            }
            .ignoresSafeArea()
        }
        .task {
            while index < Self.messages.count - 1 {
                try? await Task.sleep(for: .milliseconds(1800))
                if Task.isCancelled { return }
                index += 1
            }
        }
    }
}

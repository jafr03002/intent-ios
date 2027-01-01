#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// The Intent brand: the white sun (web `src/assets/intent-sun.png`, from
// docs/design/references/intent-logo.png) and the "Intent" wordmark beside it.
// White on transparent, so it sits straight on black or the dashboard wash.

public enum IntentBrand {
    /// The white sun as a template-free `Image` (it is already white), 96px: the
    /// dashboard mark and other small sizes. Nil only if the resource is missing.
    @MainActor public static let sunImage: Image? = load("intent-sun")

    /// The same sun at 768px, cut from the 1024px logo master, for the ~520pt half
    /// sun behind "Your plan is ready" and the calibration cover.
    @MainActor public static let sunImageHD: Image? = load("intent-sun-hd")

    /// The welcome screen's backdrop (IOS-3): one still frame (t = 52 s) of the
    /// graphite + teal liquid that `WelcomeLiquid` then animates from, 1170x2532.
    /// Rendered from the same shader, JPEG q88.
    @MainActor public static let welcomeLiquid: Image? = load("welcome-liquid", ext: "jpg")

    /// The HD sun's file, for the how-to page's room, which draws it with Metal.
    public static var sunDataHD: Data? { data("intent-sun-hd") }

    private static func data(_ name: String, ext: String = "png") -> Data? {
        let bundle = Bundle.module
        let url = bundle.url(forResource: name, withExtension: ext)
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "Images")
        guard let url, let data = try? Data(contentsOf: url) else {
            IntentDesign.log.error("\(name, privacy: .public).\(ext, privacy: .public) missing from IntentDesign resources")
            return nil
        }
        return data
    }

    @MainActor static func load(_ name: String, ext: String = "png") -> Image? {
        guard let data = data(name, ext: ext) else { return nil }
        #if canImport(UIKit)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return nil
        #endif
    }
}

/// The standing body on the how-to page, grey on transparent, 290 x 440: a stand-in
/// until the exercise's own 3D animation and muscle picture are in the app.
public enum IntentFigure {
    @MainActor public static let front: Image? = IntentBrand.load("figure-front")
    @MainActor public static let back: Image? = IntentBrand.load("figure-back")
}

/// The white Intent sun at `size` points.
public struct IntentSunMark: View {
    private let size: CGFloat
    public init(size: CGFloat = 20) { self.size = size }

    public var body: some View {
        Group {
            if let image = IntentBrand.sunImage {
                image.resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "sun.max").resizable().scaledToFit().foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// "Eclipse" (the Nov 2026 deck review): the Intent sun, the dashboard's own mark,
/// cut in half by the left edge with its core on the screen's vertical centre, a
/// faint watermark with the teal light rising out of its hollow middle. Behind
/// "Your plan is ready" and the calibration cover. Full screen; ignores the safe area.
/// The whole picture is dimmed: at full strength the sun and its sweeping sheen hid the
/// text on top of it (1.2:1 at worst, now 5:1 or better at rest).
///
/// Motion (prototype `.lavish/eclipse-sun.html`, Nov 30 2026): on appear the sun
/// ignites (fades in, settles 6°, the core light flares and eases back). Then on a
/// 7.5 s cycle a sheen masked by the sun's own shape sweeps down its rays from the
/// top ray to the bottom one, and the core light breathes. Reduce Motion: a plain
/// fade, no loops. The loops pause while the app isn't active.
public struct IntentEclipseBackdrop: View {
    public init() {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var ignited = false
    @State private var flared = false
    @State private var start = Date()

    private static let cyan = Color(hue: 187 / 360, saturation: 0.83, brightness: 0.94)

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let radius = min(h * 0.31, w * 0.75)
            ZStack {
                LinearGradient(stops: [
                    .init(color: Color(red: 0x1d / 255, green: 0x22 / 255, blue: 0x24 / 255), location: 0),
                    .init(color: Color(red: 0x10 / 255, green: 0x14 / 255, blue: 0x15 / 255), location: 0.45),
                    .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                EllipticalGradient(colors: [Color(red: 214 / 255, green: 222 / 255, blue: 222 / 255).opacity(0.16), .clear],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: w * 1.6, height: h * 0.96)
                    .position(x: 0, y: h / 2)
                EllipticalGradient(colors: [Self.cyan.opacity(0.42), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: w * 0.84, height: h * 0.6)
                    .position(x: 0, y: h / 2)
                    .opacity(ignited ? 1 : 0)
                TimelineView(.animation(paused: reduceMotion || scenePhase != .active)) { context in
                    let t = reduceMotion ? 0 : context.date.timeIntervalSince(start)
                    let breath = EclipseMotion.breath(at: t)
                    let sheen = EclipseMotion.sheen(at: t)
                    ZStack {
                        RadialGradient(colors: [Self.cyan.opacity(0.4), .clear], center: .center, startRadius: 0, endRadius: radius * 0.6)
                            .frame(width: radius * 1.2, height: radius * 1.2)
                            .scaleEffect(1 + 0.14 * breath)
                            .opacity(1 - 0.28 * breath)
                            .scaleEffect(flared || reduceMotion ? 1 : 0.6)
                            .opacity(ignited ? 1 : 0)
                        EclipseSun(diameter: radius * 2, rayOpacity: 0.16 + 0.06 * breath,
                                   sheenAngle: sheen.angle, sheenOpacity: sheen.opacity, tint: Self.cyan)
                            .opacity(ignited ? 1 : 0)
                            .scaleEffect(ignited || reduceMotion ? 1 : 0.965)
                            .rotationEffect(.degrees(ignited || reduceMotion ? 0 : -6))
                    }
                    .position(x: 0, y: h / 2)
                }
                Color.black.opacity(0.7)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !ignited else { return }
            start = Date()
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.4)) { ignited = true }
                flared = true
            } else {
                // The sun and the light settle on the deck's arrival curve; the core
                // rides a soft spring so it overshoots (the flare) and eases back.
                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.1)) { ignited = true }
                withAnimation(.spring(response: 0.9, dampingFraction: 0.55)) { flared = true }
            }
        }
    }
}

/// The sun itself: a white fill and a sweeping sheen, both masked by the real mark,
/// with a teal bloom around the lit shape.
private struct EclipseSun: View {
    let diameter: CGFloat
    let rayOpacity: Double
    let sheenAngle: Double
    let sheenOpacity: Double
    let tint: Color

    var body: some View {
        let r = diameter / 2
        ZStack {
            Color.white.opacity(rayOpacity)
            // A narrow wedge: white at its leading edge fading to teal. AngularGradient's
            // zero is 3 o'clock, so the angle (zero at 12, as in the prototype) shifts 90°.
            AngularGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .white.opacity(0), location: 4 / 360),
                .init(color: .white.opacity(0.9), location: 16 / 360),
                .init(color: tint.opacity(0.7), location: 22 / 360),
                .init(color: .clear, location: 38 / 360),
                .init(color: .clear, location: 1),
            ], center: .center, angle: .degrees(sheenAngle - 90))
            .opacity(sheenOpacity)
        }
        .frame(width: diameter, height: diameter)
        .mask {
            if let sun = IntentBrand.sunImageHD ?? IntentBrand.sunImage {
                sun.resizable().interpolation(.high).scaledToFit()
            }
        }
        .drawingGroup()
        .shadow(color: tint.opacity(0.55), radius: r * 0.024)
        .shadow(color: tint.opacity(0.25), radius: r * 0.075)
        .accessibilityHidden(true)
    }
}

/// The Eclipse loops as pure functions of seconds since the page appeared.
enum EclipseMotion {
    static let cycle = 7.5
    static let sheenDelay = 1.1
    static let breathDelay = 1.6

    /// 0 → 1 → 0 over each cycle (a cosine swell), 0 before it starts.
    static func breath(at t: Double) -> Double {
        guard t > breathDelay else { return 0 }
        let p = (t - breathDelay).truncatingRemainder(dividingBy: cycle) / cycle
        return (1 - cos(2 * .pi * p)) / 2
    }

    /// The sheen's leading angle (degrees, zero at 12 o'clock, clockwise) and opacity.
    /// It travels from above the top ray (-60°) past the bottom one (185°) in the first
    /// 34% of the cycle, fading in over 6% and out by 40%, then rests.
    static func sheen(at t: Double) -> (angle: Double, opacity: Double) {
        guard t > sheenDelay else { return (-60, 0) }
        let p = (t - sheenDelay).truncatingRemainder(dividingBy: cycle) / cycle
        let travel = min(p / 0.34, 1)
        let eased = travel * travel * (3 - 2 * travel) // smoothstep, like the prototype's ease-in-out
        let opacity: Double
        switch p {
        case ..<0.06: opacity = p / 0.06
        case ..<0.34: opacity = 1
        case ..<0.40: opacity = 1 - (p - 0.34) / 0.06
        default: opacity = 0
        }
        return (-60 + 245 * eased, opacity)
    }
}

/// The dashboard's `BrandMark`: the 20pt sun and "Intent" in white, 7pt apart.
public struct IntentBrandMark: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 7) {
            IntentSunMark(size: 20)
            Text("Intent")
                .font(.intent(16, .regular))
                .tracking(-0.005 * 16)
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Intent")
    }
}
#endif

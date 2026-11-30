#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// The launch splash: the white Intent sun (the dashboard's mark) centred on black,
/// with a blue light falling from the top and melting through beige into black by
/// about two thirds down. Prototype: `.lavish/splash.html` (Nov 30 2026 review).
///
/// `animated` fades the wash and the sun in (the cold-launch overlay, which follows
/// the system's black launch screen). The static form stands in for the loading
/// spinner, so the overlay can fade out onto an identical screen without a flash.
public struct IntentSplashView: View {
    private let animated: Bool
    @State private var shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(animated: Bool = false) {
        self.animated = animated
        _shown = State(initialValue: !animated)
    }

    public var body: some View {
        ZStack {
            IntentSplashWash()
                .opacity(shown ? 1 : 0)
            IntentSunMark(size: 52)
                .shadow(color: .white.opacity(0.12), radius: 9)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown || reduceMotion ? 1 : 0.96)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .accessibilityElement()
        .accessibilityLabel("Intent")
        .onAppear {
            guard !shown else { return }
            withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: reduceMotion ? 0.3 : 1.1)) { shown = true }
        }
    }
}

/// The splash's top-down wash, full screen. Values match the prototype's CSS: a
/// linear blue → beige → black ramp under two soft ellipses centred just above the top.
struct IntentSplashWash: View {
    private static let blue = Color(red: 0x6f / 255, green: 0x9f / 255, blue: 0xd8 / 255)
    private static let beige = Color(red: 0xe6 / 255, green: 0xd6 / 255, blue: 0xbd / 255)

    /// `color` mixed toward black, keeping `amount` of it (CSS `color-mix(... , #000)`).
    private static func dim(_ rgb: (Double, Double, Double), _ amount: Double) -> Color {
        Color(red: rgb.0 * amount, green: rgb.1 * amount, blue: rgb.2 * amount)
    }
    private static let blueRGB = (0x6f / 255.0, 0x9f / 255.0, 0xd8 / 255.0)
    private static let beigeRGB = (0xe6 / 255.0, 0xd6 / 255.0, 0xbd / 255.0)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(stops: [
                    .init(color: Self.dim(Self.blueRGB, 0.70), location: 0),
                    .init(color: Self.dim(Self.beigeRGB, 0.38), location: 0.26),
                    .init(color: Self.dim(Self.beigeRGB, 0.10), location: 0.48),
                    .init(color: .black, location: 0.72),
                ], startPoint: .top, endPoint: .bottom)
                // beige glow: 140% x 70% radii, centred 5% above the top, gone by 70%
                EllipticalGradient(colors: [Self.beige.opacity(0.55), .clear], center: .center,
                                   startRadiusFraction: 0, endRadiusFraction: 0.35)
                    .frame(width: w * 2.8, height: h * 1.4)
                    .position(x: w / 2, y: -h * 0.05)
                // blue light: 120% x 55% radii, centred 8% above the top, gone by 62%
                EllipticalGradient(colors: [Self.blue.opacity(0.85), .clear], center: .center,
                                   startRadiusFraction: 0, endRadiusFraction: 0.31)
                    .frame(width: w * 2.4, height: h * 1.1)
                    .position(x: w / 2, y: -h * 0.08)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif

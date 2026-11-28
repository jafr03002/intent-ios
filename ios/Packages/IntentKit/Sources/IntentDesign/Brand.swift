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
    /// The white sun as a template-free `Image` (it is already white). Nil only if
    /// the resource is missing from the bundle.
    @MainActor public static let sunImage: Image? = {
        let bundle = Bundle.module
        let url = bundle.url(forResource: "intent-sun", withExtension: "png")
            ?? bundle.url(forResource: "intent-sun", withExtension: "png", subdirectory: "Images")
        guard let url, let data = try? Data(contentsOf: url) else {
            IntentDesign.log.error("intent-sun.png missing from IntentDesign resources")
            return nil
        }
        #if canImport(UIKit)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return nil
        #endif
    }()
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

/// The sun's twelve rays as a vector, for sizes the 96px PNG can't hold (the half
/// sun behind "Your plan is ready" is ~520pt across). Straight spikes every 60°
/// from 12 o'clock, wavy flames between them; the ring is drawn by `IntentSunVector`.
public struct IntentSunRays: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let base = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: r, y: r)
        var out = Path()
        for i in 0..<12 {
            let ray = i.isMultiple(of: 2) ? Self.spike : Self.flame
            out.addPath(ray, transform: CGAffineTransform(rotationAngle: CGFloat(i) * .pi / 6).concatenating(base))
        }
        return out
    }

    /// Unit-radius rays pointing up (y down), from the ring out.
    private static var spike: Path { Path { p in
        p.move(to: CGPoint(x: -0.07, y: -0.44)); p.addLine(to: CGPoint(x: 0, y: -1)); p.addLine(to: CGPoint(x: 0.07, y: -0.44))
        p.closeSubpath()
    } }

    private static var flame: Path { Path { p in
        p.move(to: CGPoint(x: -0.085, y: -0.44))
        p.addCurve(to: CGPoint(x: -0.085, y: -0.76), control1: CGPoint(x: -0.03, y: -0.54), control2: CGPoint(x: -0.15, y: -0.64))
        p.addCurve(to: CGPoint(x: 0.01, y: -0.955), control1: CGPoint(x: -0.055, y: -0.82), control2: CGPoint(x: -0.02, y: -0.88))
        p.addCurve(to: CGPoint(x: 0.065, y: -0.74), control1: CGPoint(x: 0.02, y: -0.88), control2: CGPoint(x: 0.075, y: -0.82))
        p.addCurve(to: CGPoint(x: 0.085, y: -0.44), control1: CGPoint(x: 0.055, y: -0.63), control2: CGPoint(x: -0.005, y: -0.55))
        p.closeSubpath()
    } }
}

/// The Intent sun as a vector at any size: the ring and the rays, one flat colour.
public struct IntentSunVector: View {
    private let diameter: CGFloat
    public init(diameter: CGFloat) { self.diameter = diameter }

    public var body: some View {
        ZStack {
            Circle().stroke(Color.white, lineWidth: diameter * 0.035).frame(width: diameter * 0.425, height: diameter * 0.425)
            IntentSunRays().fill(Color.white)
        }
        .frame(width: diameter, height: diameter)
        .compositingGroup() // one layer, so a parent opacity doesn't double where rays meet the ring
        .accessibilityHidden(true)
    }
}

/// "Eclipse" (the Nov 2026 deck review): the Intent sun cut in half by the left
/// edge, its core on the screen's vertical centre, a faint watermark with the teal
/// light rising out of its hollow middle. Behind "Your plan is ready" and the
/// calibration cover. Full screen; ignores the safe area.
public struct IntentEclipseBackdrop: View {
    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let radius = min(h * 0.31, w * 0.75)
            let cyan = Color(hue: 187 / 360, saturation: 0.83, brightness: 0.94)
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
                EllipticalGradient(colors: [cyan.opacity(0.42), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: w * 0.84, height: h * 0.6)
                    .position(x: 0, y: h / 2)
                RadialGradient(colors: [cyan.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: radius * 0.6)
                    .frame(width: radius * 0.78, height: radius * 0.78)
                    .clipShape(Circle())
                    .position(x: 0, y: h / 2)
                IntentSunVector(diameter: radius * 2)
                    .opacity(0.14)
                    .position(x: 0, y: h / 2)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

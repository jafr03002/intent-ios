#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// One soft ellipse of light, `color` at `center` fading out to nothing at `radii`
/// (both in points of the area it fills; the centre may lie outside it).
///
/// Drawn in a Canvas on purpose. The same light as an `EllipticalGradient` in a frame
/// larger than its parent is right on iOS 26, but iOS 17 and 18 paint it the size of the
/// parent and centred in it: the launch splash became a blue oval around the sun.
public struct EllipseGlow: View {
    private let color: Color
    private let center: CGPoint
    private let radii: CGSize

    public init(_ color: Color, center: CGPoint, radii: CGSize) {
        self.color = color
        self.center = center
        self.radii = radii
    }

    public var body: some View {
        Canvas { context, _ in
            guard radii.width > 0, radii.height > 0 else { return }
            let r = radii.width
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: 1, y: radii.height / r)
            context.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                         with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                               center: .zero, startRadius: 0, endRadius: r))
        }
    }
}
#endif

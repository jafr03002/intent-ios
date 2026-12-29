import IntentDesign
import SwiftUI

/// Stands in for the 3D lifter when an exercise has no animation: a dark figure in front of the sun.
struct HowToFigure: View {
    let height: CGFloat

    var body: some View {
        IntentFigure.front?
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .colorMultiply(Color(white: 0.42))
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A plain body in the muscles card, until its muscles are coloured in.
struct HowToBody: View {
    let image: Image?

    var body: some View {
        image?
            .resizable()
            .renderingMode(.template)
            .scaledToFit()
            .foregroundStyle(Color(white: 0.26))
            .frame(maxWidth: 150)
            .accessibilityHidden(true)
    }
}

struct HowToRoundButton: View {
    let label: String
    let systemImage: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .regular))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .howToGlass(Circle())
        .accessibilityLabel(label)
    }
}

extension View {
    /// Apple's Liquid Glass; before iOS 26 the same clear glass as the calendar's day lens.
    @ViewBuilder func howToGlass<S: InsettableShape>(_ shape: S) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.ultraThinMaterial).opacity(0.6)
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.12), .white.opacity(0.24)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.28), radius: 10, y: 8)
            }
        }
    }
}

extension Text {
    func howToHeading() -> some View {
        font(.intent(13, .medium)).foregroundStyle(Color.white.opacity(0.74))
    }
}

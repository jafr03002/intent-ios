#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

// Skeleton loaders: grey placeholders in the shape of the page that's on its way, so
// a screen waiting on its first read keeps its layout instead of showing a spinner or
// "Loading..." text. Sessions-style: flat `secondary` blocks (one step up from the
// card grey), no borders, and one faint light sweep across the whole skeleton.

// MARK: - Blocks

/// One placeholder bar or shape. Without a width it fills the row.
public struct IntentSkeletonBlock: View {
    private let width: CGFloat?
    private let height: CGFloat
    private let radius: CGFloat

    public init(width: CGFloat? = nil, height: CGFloat = 12, radius: CGFloat = 6) {
        self.width = width
        self.height = height
        self.radius = radius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.intent.secondary)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// A placeholder circle (avatars, day discs, icon buttons).
public struct IntentSkeletonCircle: View {
    private let size: CGFloat

    public init(size: CGFloat) { self.size = size }

    public var body: some View {
        Circle().fill(Color.intent.secondary).frame(width: size, height: size)
    }
}

/// A text placeholder: `lines` bars at the given type size, the last one shorter.
public struct IntentSkeletonText: View {
    private let lines: Int
    private let lineHeight: CGFloat
    private let lastLineWidth: CGFloat

    public init(lines: Int = 2, lineHeight: CGFloat = 11, lastLineWidth: CGFloat = 140) {
        self.lines = max(1, lines)
        self.lineHeight = lineHeight
        self.lastLineWidth = lastLineWidth
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: lineHeight * 0.75) {
            ForEach(0..<lines, id: \.self) { i in
                IntentSkeletonBlock(width: i == lines - 1 && lines > 1 ? lastLineWidth : nil,
                                    height: lineHeight, radius: lineHeight / 2)
            }
        }
    }
}

/// The plain page title placeholder: a 34pt screen title bar and a muted meta line.
public struct IntentSkeletonPageHeader: View {
    private let titleWidth: CGFloat
    private let showsMeta: Bool

    public init(titleWidth: CGFloat = 150, showsMeta: Bool = true) {
        self.titleWidth = titleWidth
        self.showsMeta = showsMeta
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            IntentSkeletonBlock(width: titleWidth, height: 30, radius: 8)
            if showsMeta { IntentSkeletonBlock(width: 210, height: 11) }
        }
    }
}

/// A card-shaped placeholder: the usual card surface holding skeleton content.
public struct IntentSkeletonCard<Content: View>: View {
    private let radius: CGFloat
    private let padding: CGFloat
    private let content: Content

    public init(radius: CGFloat = IntentRadius.card, padding: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.radius = radius
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .intentSurface(radius: radius)
    }
}

/// An inset grouped list placeholder: `rows` rows of a label bar and a trailing bar.
public struct IntentSkeletonGroupedList: View {
    private let rows: Int

    public init(rows: Int = 3) { self.rows = max(1, rows) }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { i in
                HStack(spacing: 12) {
                    IntentSkeletonBlock(width: [96, 120, 80, 108][i % 4], height: 12)
                    Spacer(minLength: 0)
                    IntentSkeletonBlock(width: [64, 44, 72, 52][i % 4], height: 12)
                }
                .frame(minHeight: 52)
                .padding(.horizontal, IntentSpacing.rowInset)
                if i < rows - 1 { IntentDivider().padding(.leading, IntentSpacing.rowInset) }
            }
        }
        .intentSurface(radius: IntentRadius.groupedList)
    }
}

// MARK: - Shimmer

public extension View {
    /// Marks a skeleton: one faint light sweep across it (still under Reduce Motion),
    /// no taps, and a single "Loading" element for VoiceOver in place of the shapes.
    func intentSkeleton(_ label: String = "Loading") -> some View {
        modifier(IntentShimmer())
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct IntentShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.overlay {
                TimelineView(.animation) { context in
                    // 1.6 s per sweep: a band moves from off the left edge to off the right.
                    let t = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 1.6) / 1.6
                    GeometryReader { geo in
                        let band = max(geo.size.width * 0.55, 160)
                        LinearGradient(colors: [.clear, Color.white.opacity(0.07), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + (geo.size.width + band) * t)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}
#endif

#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public extension View {
    /// Apple's 44pt minimum touch target around something drawn smaller, without moving
    /// or resizing anything. Goes on a button's label, after its background.
    func touchTarget(visible: CGFloat, vertical: CGFloat? = nil) -> some View {
        let x = max(0, (IntentMetrics.touchTarget - visible) / 2)
        let y = max(0, (IntentMetrics.touchTarget - (vertical ?? visible)) / 2)
        return padding(.horizontal, x).padding(.vertical, y)
            .contentShape(Rectangle())
            .padding(.horizontal, -x).padding(.vertical, -y)
    }

    /// Chrome that can't grow with the text (the tab bar, a fixed control): capped size,
    /// and a long press shows it large, as iOS does for its own bars.
    func largeContentChrome(_ title: String, systemImage: String) -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}

public extension View {
    /// One line at the usual text sizes; as many as it takes at the accessibility sizes,
    /// where cutting off "Chest & back" would leave "Che…".
    func oneLine() -> some View { modifier(OneLine()) }

    /// Keeps its natural width at the usual text sizes (`fixedSize()`), and wraps at the
    /// accessibility sizes, where natural width would push the page off the screen.
    func hugsText() -> some View { modifier(HugsText()) }

    /// For numbers in a fixed grid (a month, a week, a set's columns): the cell can't grow,
    /// so the text stops where it would no longer fit. The details behind it do grow.
    /// Also for display numbers that are huge at the standard size already.
    func gridTextSize() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }

    /// The app's text range: up to 235% of the standard body size (accessibility 3).
    /// Apple asks for at least 200%; the two sizes above it leave two or three words a line.
    func intentTextRange() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility3) }
}

public extension View {
    /// A bottom sheet of a fixed height. It grows with the text (full height at the
    /// accessibility sizes) and scrolls, so its buttons are always within reach.
    func sheetHeight(_ height: CGFloat) -> some View { modifier(SheetHeight(height: height)) }

    /// A pill's label: centred, at least `height` tall, and taller when its text wraps.
    func pillLabel(minHeight height: CGFloat) -> some View {
        multilineTextAlignment(.center).padding(.vertical, 6).frame(minHeight: height)
    }
}

private struct SheetHeight: ViewModifier {
    let height: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // Always a ScrollView: swapping it in on a size change would reset the sheet's fields.
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .intentTextRange()
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(typeSize > .large ? height * 1.3 : height)])
    }
}

private struct OneLine: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        content.lineLimit(typeSize.isAccessibilitySize ? nil : 1)
    }
}

private struct HugsText: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        content.fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
    }
}

public extension AnyTransition {
    /// Slides in from an edge while fading; with Reduce Motion on, only fades.
    @MainActor static func slideFade(_ edge: Edge) -> AnyTransition {
        #if canImport(UIKit)
        if UIAccessibility.isReduceMotionEnabled { return .opacity }
        #endif
        return .move(edge: edge).combined(with: .opacity)
    }
}

public extension View {
    /// Reads a message out when it appears: toasts are gone before VoiceOver finds them.
    func announces(_ text: String?) -> some View {
        onChange(of: text, initial: true) { _, new in
            if let new, !new.isEmpty { AccessibilityNotification.Announcement(new).post() }
        }
    }
}

/// Side by side, and stacked at the accessibility text sizes, where two columns would
/// leave neither enough room.
public struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let alignment: VerticalAlignment
    private let spacing: CGFloat
    private let content: Content

    public init(alignment: VerticalAlignment = .center, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: min(spacing, 8)))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}
#endif

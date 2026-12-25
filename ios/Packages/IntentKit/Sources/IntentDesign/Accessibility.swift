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

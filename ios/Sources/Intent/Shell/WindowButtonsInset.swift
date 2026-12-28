import SwiftUI
import UIKit

extension View {
    /// Moves the top safe area down past the red/yellow/green window buttons that
    /// iPadOS 27 draws over an iPhone app's top left corner, where they cover the logo,
    /// the page titles and any button there, and take its taps. Does nothing elsewhere.
    ///
    /// Goes on the root and on the content of each `fullScreenCover`: a cover is its own
    /// view controller and doesn't inherit the root's safe area.
    func clearsWindowButtons() -> some View {
        background { WindowButtonsInset().accessibilityHidden(true) }
    }
}

/// Set on the view controller rather than with `.safeAreaInset`, which doesn't reach the
/// scroll views inside the tabs' NavigationStacks (see MainTabView).
private struct WindowButtonsInset: UIViewRepresentable {
    func makeUIView(context: Context) -> InsetView { InsetView() }
    func updateUIView(_ view: InsetView, context: Context) {}

    final class InsetView: UIView {
        /// The buttons end 33 pt below the safe area's top (measured on iPadOS 27.2,
        /// iPad A16 and iPad Pro 11-inch); the safe area doesn't count them.
        private static let height: CGFloat = 36

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, Self.hasWindowButtons else { return }
            var responder: UIResponder? = next
            while let r = responder, !(r is UIViewController) { responder = r.next }
            guard var controller = responder as? UIViewController else { return }
            while let parent = controller.parent { controller = parent }
            controller.additionalSafeAreaInsets.top = Self.height
        }

        /// An iPhone app on an iPad is told it runs on a phone (`userInterfaceIdiom`),
        /// so this asks for the hardware's own name.
        private static let hasWindowButtons: Bool = {
            guard #available(iOS 27, *) else { return false }
            if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
                return simulated.hasPrefix("iPad")
            }
            var info = utsname()
            uname(&info)
            let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return machine.hasPrefix("iPad")
        }()
    }
}

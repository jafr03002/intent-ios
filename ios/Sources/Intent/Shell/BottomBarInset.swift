import SwiftUI
import UIKit

/// The space the floating tab bar covers, as safe area for every page in the tabs'
/// NavigationStacks, pushed ones included.
///
/// Set on the navigation controller rather than with `.safeAreaInset`: put around a
/// NavigationStack, that never reaches the scroll views inside it.
@MainActor
final class BottomBarInset {
    private let controllers = NSHashTable<UINavigationController>.weakObjects()

    var height: CGFloat = 0 {
        didSet {
            guard height != oldValue else { return }
            for controller in controllers.allObjects { controller.additionalSafeAreaInsets.bottom = height }
        }
    }

    fileprivate func add(_ controller: UINavigationController) {
        controllers.add(controller)
        controller.additionalSafeAreaInsets.bottom = height
    }
}

extension View {
    /// Goes on the root page of a NavigationStack in the tab shell.
    func reservesBottomBar(_ inset: BottomBarInset) -> some View {
        background { BottomBarInsetFinder(inset: inset).accessibilityHidden(true) }
    }
}

/// An empty view in the page, to find the navigation controller around it.
private struct BottomBarInsetFinder: UIViewRepresentable {
    let inset: BottomBarInset

    func makeUIView(context: Context) -> FinderView { FinderView(inset: inset) }
    func updateUIView(_ view: FinderView, context: Context) {}

    final class FinderView: UIView {
        private let inset: BottomBarInset

        init(inset: BottomBarInset) {
            self.inset = inset
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var responder: UIResponder? = next
            while let current = responder {
                if let controller = current as? UINavigationController { return inset.add(controller) }
                responder = current.next
            }
        }
    }
}

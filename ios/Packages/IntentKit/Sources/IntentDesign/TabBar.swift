#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// The app's navigation: a clear glass capsule that floats over the page, five icons
/// with Start as a white disc in the middle. Pages run behind it to the bottom of the
/// screen (MainTabView gives them room to scroll clear of it).
///
/// Visuals only: it reports taps, the app owns navigation.
public struct IntentTabBar: View {
    public enum Tab: String, CaseIterable, Sendable {
        case home, program, nutrition, you

        public var title: String {
            switch self {
            case .home: "Home"
            case .program: "Program"
            case .nutrition: "Nutrition"
            case .you: "You"
            }
        }

        /// SF Symbol stand-ins for the web's lucide House, Dumbbell, Salad, CircleUser.
        public var systemImage: String {
            switch self {
            case .home: "house"
            case .program: "dumbbell"
            case .nutrition: "carrot"
            case .you: "person.crop.circle"
            }
        }

        /// The navigation tour's spotlight id for this tab.
        public var tourAnchor: TourAnchorID? {
            switch self {
            case .home: nil
            case .program: .programTab
            case .nutrition: .nutritionTab
            case .you: .youTab
            }
        }
    }

    /// What the middle button is doing.
    public enum Start: Equatable, Sendable {
        case idle
        /// The workout picker is open: the disc closes it.
        case pickerOpen
        /// A workout is running: the disc widens to hold its clock, and resumes it.
        case live(clock: String)

        var title: String {
            switch self {
            case .idle: "Start a workout"
            case .pickerOpen: "Close"
            case .live: "Resume your workout"
            }
        }

        var systemImage: String {
            switch self {
            case .idle: "play.fill"
            case .pickerOpen: "xmark"
            case .live: "dumbbell.fill"
            }
        }

        var isLive: Bool { if case .live = self { true } else { false } }
    }

    private let selection: Tab?
    private let spotlit: Tab?
    private let start: Start
    private let onSelect: (Tab) -> Void
    private let onStart: () -> Void
    @Namespace private var bubble
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - selection: the lit tab, or nil when none is (e.g. a full-screen flow).
    ///   - spotlit: a tab the navigation tour is pointing at, drawn at full brightness
    ///     like the selected one so it reads inside the spotlight.
    public init(
        selection: Tab?,
        spotlit: Tab? = nil,
        start: Start = .idle,
        onSelect: @escaping (Tab) -> Void = { _ in },
        onStart: @escaping () -> Void = {}
    ) {
        self.selection = selection
        self.spotlit = spotlit
        self.start = start
        self.onSelect = onSelect
        self.onStart = onStart
    }

    public var body: some View {
        HStack(spacing: 0) {
            tab(.home)
            tab(.program)
            startButton
            tab(.nutrition)
            tab(.you)
        }
        .padding(4)
        .frame(maxWidth: 400)
        .frame(height: IntentMetrics.tabBarHeight)
        .background { BarGlass() }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: start.isLive)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .environment(\.colorScheme, .dark)
    }

    private func tab(_ tab: Tab) -> some View {
        let active = tab == selection
        let lit = active || tab == spotlit
        return Button { onSelect(tab) } label: {
            Image(systemName: tab.systemImage)
                .font(.system(size: 22, weight: active ? .medium : .regular))
                // Bright rows pass right behind the clear glass: keep the icon's edge.
                .shadow(color: .black.opacity(0.45), radius: 3)
                .foregroundStyle(Color.white.opacity(lit ? 1 : 0.78))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if active {
                        Capsule().fill(Color.white.opacity(0.16))
                            .matchedGeometryEffect(id: "selection", in: bubble)
                    }
                }
                .contentShape(Rectangle())
                .largeContentChrome(tab.title, systemImage: tab.systemImage)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .modifier(TabTourAnchor(id: tab.tourAnchor))
    }

    /// Tags a tab for the navigation tour (Home has no anchor: the tour starts there).
    private struct TabTourAnchor: ViewModifier {
        let id: TourAnchorID?
        @ViewBuilder func body(content: Content) -> some View {
            if let id { content.tourAnchor(id) } else { content }
        }
    }

    private var startButton: some View {
        Button(action: onStart) {
            HStack(spacing: 6) {
                Image(systemName: start.systemImage)
                    .font(.system(size: start.isLive ? 17 : 20, weight: .semibold))
                    .offset(x: start == .idle ? 1 : 0)
                if case .live(let clock) = start {
                    Text(clock)
                        .font(.intent(14, .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, start.isLive ? 13 : 0)
            .frame(minWidth: IntentMetrics.startDisc)
            .frame(height: IntentMetrics.startDisc)
            .background(Capsule().fill(Color.white))
            .fixedSize()
            // The tour spotlights the white disc itself, not the whole column.
            .tourAnchor(.startDisc)
            .padding(.horizontal, 6)
            // The whole column takes the tap; with the clock in it, it needs its own width.
            .frame(maxWidth: start.isLive ? nil : .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .largeContentChrome(start.title, systemImage: start.systemImage)
        }
        .buttonStyle(StartPressStyle())
        .accessibilityLabel(start.title)
    }

    /// Apple's clear Liquid Glass; before iOS 26 frosted glass with the same bright rim.
    private struct BarGlass: View {
        var body: some View {
            if #available(iOS 26, macOS 26, *) {
                Color.clear.glassEffect(.clear, in: Capsule())
            } else {
                ZStack {
                    Capsule().fill(.ultraThinMaterial).opacity(0.75)
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.12), .white.opacity(0.24)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.28), radius: 10, y: 8)
            }
        }
    }

    private struct StartPressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}
#endif

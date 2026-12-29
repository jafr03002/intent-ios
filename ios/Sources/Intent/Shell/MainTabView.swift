import IntentCore
import IntentDesign
import SwiftUI
import UIKit

/// The tab shell: Home / Program / Start / Nutrition / You, each tab its own
/// NavigationStack. Start toggles the workout picker overlay (owned by the Log feature).
/// While a workout session runs, Start becomes the live resume button, and the logger
/// (Log feature's `WorkoutLauncher`) opens in place of the tab content with the
/// Program tab lit, as /log does on the web.
///
/// The bar floats over the page, which runs behind it to the bottom of the screen.
/// `BottomBarInset` tells the pages how much of it is covered, so the last row, docks
/// and anything else hung on the bottom safe area still end up above the bar.
struct MainTabView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: IntentTabBar.Tab
    @State private var showStart = false
    @State private var launcher: WorkoutLauncher
    @State private var hideTabBar = false
    @State private var keyboardUp = false
    @State private var barInset = BottomBarInset()
    /// The bar, and the status line on top of it when there is one.
    @State private var barStackHeight = IntentMetrics.tabBarHeight
    /// The home indicator's strip; 0 on iPhones with a Home button.
    @State private var safeBottom: CGFloat = 34
    @State private var tour = DashboardTourController()
    /// Outlives the Home tab's view (rebuilt on every tab switch), so going back to
    /// Home shows the last dashboard at once while it refreshes.
    @State private var dashboard = DashboardModel()

    init(initialTab: IntentTabBar.Tab = .home, startOpen: Bool = false, launcher: WorkoutLauncher? = nil) {
        _tab = State(initialValue: initialTab)
        _showStart = State(initialValue: startOpen)
        _launcher = State(initialValue: launcher ?? WorkoutLauncher())
    }

    private var showsBar: Bool { !hideTabBar && !keyboardUp }

    /// From the bottom safe area up to the bar. Negative with a home indicator: the bar
    /// hangs into its strip, 21 pt off the screen's edge.
    private var barLift: CGFloat { safeBottom > 0 ? 21 - safeBottom : 10 }

    /// How far the bar's top is above the bottom safe area.
    private var barTop: CGFloat { barStackHeight + barLift }

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                if let route = launcher.route {
                    NavigationStack { LogScreen(request: route.request, debugShowFinish: route.debugShowFinish).reservesBottomBar(barInset) }
                        .id(route.id)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The picker is modal over the page but not over the bar: Close is the bar's
            // disc. (`.isModal` on the picker made iOS 27 hide Close from VoiceOver.)
            .accessibilityHidden(showStart)
            .overlay {
                if showStart {
                    StartWorkoutOverlay(isPresented: $showStart, barTop: barTop)
                }
            }
            // Not while typing: the bar would ride up on the keyboard, under its Done button.
            if showsBar {
                // White icons on clear glass need the page a little darker down there.
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
                    .frame(height: 96)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ShellStatusLine(uploads: launcher.uploads, connection: services.api.connection)
                    ShellTabBar(
                        launcher: launcher,
                        pickerOpen: showStart,
                        selection: showStart ? nil : (launcher.route != nil ? .program : tab),
                        spotlit: tour.spotlitTab,
                        onSelect: { next in
                            // Leaving a paused tour detour (Progress) for another tab: its
                            // step can't come back, so the tour ends instead of hiding forever.
                            if next != tab { tour.endIfPausedDetour() }
                            tab = next; showStart = false; launcher.closeLog()
                        },
                        onStart: {
                            tour.endIfPausedDetour()
                            launcher.handleStart(pickerOpen: $showStart)
                        }
                    )
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barStackHeight = $0 }
                .padding(.bottom, barLift)
            }
        }
        // The keyboard counts as safe area too; only the home indicator's strip is wanted.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { if $0 <= 50 { safeBottom = $0 } }
        .onChange(of: showsBar ? barTop + 8 : 0, initial: true) { _, height in barInset.height = max(0, height) }
        .background(Color.intent.background.ignoresSafeArea())
        .onPreferenceChange(HidesTabBarKey.self) { hideTabBar = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            // With a hardware keyboard only the slim Done bar comes up; the tab bar stays.
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            withAnimation(.easeOut(duration: 0.25)) { keyboardUp = (frame?.height ?? 0) > 120 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.25)) { keyboardUp = false }
        }
        // The first-visit tour sits over content AND tab bar so it can spotlight both.
        .modifier(DashboardTourHost(controller: tour, onHandOff: handOff))
        .environment(tour)
        .onChange(of: tour.replayToken) { _, _ in
            // Settings' "Replay tour" (every tap, even if an earlier one is still
            // pending): back to Home, where the dashboard presents it from step 0.
            selectTab(.home)
        }
        .workoutLauncherChrome(launcher, selectTab: { tab = $0; showStart = false })
        // FEAT-4: a tapped reminder. Training opens the session picker on Home (unless a
        // session is already running); a check-in reminder lands on Home's banner.
        .onChange(of: Reminders.shared.pendingRoute, initial: true) { _, route in
            guard let route else { return }
            Reminders.shared.pendingRoute = nil
            tour.endIfPausedDetour()
            selectTab(.home)
            if route == "start", launcher.active == nil { showStart = true }
        }
        // FEAT-4: back from the background, a session logged meanwhile (on the web, or
        // before the app was closed) cancels that day's reminder without a Home visit.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await Reminders.shared.refreshSessions(services.api.api) } }
        }
    }

    /// A tab-bar tap's switch (also closes an open logger), for the tour's hand-offs
    /// and replays.
    private func selectTab(_ next: IntentTabBar.Tab) {
        tab = next
        showStart = false
        launcher.closeLog()
    }

    /// The user tapped the highlighted tab or Start disc: the chapter ends there (the
    /// next one, if any, starts when that tab's screen is up).
    private func handOff(_ step: TourStep) {
        if let target = DashboardTourController.tab(forHandOff: step) {
            selectTab(target)
        } else if step.anchor == TourAnchorID.startDisc.rawValue {
            launcher.handleStart(pickerOpen: $showStart)
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .home: NavigationStack { DashboardScreen(model: dashboard).reservesBottomBar(barInset) }
        case .program: NavigationStack { ProgramScreen().reservesBottomBar(barInset) }
        case .nutrition: NavigationStack { NutritionScreen().reservesBottomBar(barInset) }
        case .you: NavigationStack { SettingsScreen().reservesBottomBar(barInset) }
        }
    }
}

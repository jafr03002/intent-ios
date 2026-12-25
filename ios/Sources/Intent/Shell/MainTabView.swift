import IntentCore
import IntentDesign
import SwiftUI

/// The tab shell: Home / Program / Start / Nutrition / You, each tab its own
/// NavigationStack. Start toggles the workout picker overlay (owned by the Log feature).
/// While a workout session runs, Start becomes the live resume button, and the logger
/// (Log feature's `WorkoutLauncher`) opens in place of the tab content with the
/// Program tab lit, as /log does on the web.
///
/// The bar is laid out *below* the content (a VStack), not hung on it with
/// `.safeAreaInset`: that inset never reached the scroll views inside the tabs'
/// NavigationStacks, so bottom buttons (onboarding's Continue, docks, the last row of
/// a page) ended up under the bar. A real frame boundary can't be missed.
struct MainTabView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: IntentTabBar.Tab
    @State private var showStart = false
    @State private var launcher: WorkoutLauncher
    @State private var hideTabBar = false
    @State private var tour = DashboardTourController()
    /// Outlives the Home tab's view (rebuilt on every tab switch), so going back to
    /// Home shows the last dashboard at once while it refreshes.
    @State private var dashboard = DashboardModel()

    init(initialTab: IntentTabBar.Tab = .home, startOpen: Bool = false, launcher: WorkoutLauncher? = nil) {
        _tab = State(initialValue: initialTab)
        _showStart = State(initialValue: startOpen)
        _launcher = State(initialValue: launcher ?? WorkoutLauncher())
    }

    var body: some View {
        let live = launcher.active != nil
        VStack(spacing: 0) {
            ZStack {
                if let route = launcher.route {
                    NavigationStack { LogScreen(request: route.request, debugShowFinish: route.debugShowFinish) }
                        .id(route.id)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if showStart {
                    StartWorkoutOverlay(isPresented: $showStart)
                }
            }
            if !hideTabBar {
                ShellStatusLine(uploads: launcher.uploads, connection: services.api.connection)
                IntentTabBar(
                    selection: showStart ? nil : (launcher.route != nil ? .program : tab),
                    spotlit: tour.spotlitTab,
                    startTitle: live ? " " : (showStart ? "Close" : "Start"),
                    startSystemImage: live ? "dumbbell.fill" : (showStart ? "xmark" : "play.fill"),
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
                .overlay {
                    LiveStartDiscOverlay(launcher: launcher) {
                        tour.endIfPausedDetour()
                        launcher.handleStart(pickerOpen: $showStart)
                    }
                }
            }
        }
        .background(Color.intent.background.ignoresSafeArea())
        .onPreferenceChange(HidesTabBarKey.self) { hideTabBar = $0 }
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
        case .home: NavigationStack { DashboardScreen(model: dashboard) }
        case .program: NavigationStack { ProgramScreen() }
        case .nutrition: NavigationStack { NutritionScreen() }
        case .you: NavigationStack { SettingsScreen() }
        }
    }
}

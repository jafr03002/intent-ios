import IntentAPI
import IntentCore
import IntentDesign
import Observation
import SwiftUI

/// The first-visit navigation tour's state, shared by the shell and its tabs.
///
/// The tour runs in three chapters (`TourChapter`): Home, then Program, then
/// Nutrition. Each chapter ends on a tab hand-off; the shell switches tab and the
/// tab's screen presents the next chapter when its content is on screen
/// (`presentPendingChapter`). Skipping anywhere ends the whole tour.
///
/// MainTabView owns it (one per signed-in shell, so it outlives the tabs'
/// NavigationStacks, which are rebuilt on every tab switch) and hangs the overlay on
/// the whole shell with `DashboardTourHost`, so the spotlight can reach the tab bar's
/// anchors as well as the page's. `driver` is the overlay's line to the screens:
/// which step shows, advance, pause, demo-ready, Genie's tap marker.
@MainActor
@Observable
final class DashboardTourController {
    /// The steps being shown (built by `TourPlanner`).
    private(set) var steps: [TourStep] = []
    var isPresented = false
    private(set) var chapter: TourChapter = .home
    /// The chapter a tab should present when it appears (set by a hand-off).
    private(set) var pendingChapter: TourChapter?
    private(set) var numbering: TourNumbering?
    private(set) var showsIntro = true
    let driver = TourDriver()
    /// The option names Genie's Nutrition lines use; the Nutrition screen sets them
    /// from the example day just before it presents that chapter.
    var nutritionNames = TourPlanner.NutritionNames()
    /// Settings' "Replay tour": the shell switches to Home, the dashboard presents.
    private(set) var replayRequested = false
    /// Auto-presented (or replayed) once in this shell already. The mock backend is
    /// stateless, so the refetched profile can't be trusted to carry the seen stamp.
    private(set) var shownThisSession = false
    /// Debug only (`dashboard-tour-N` screens): open on step N to screenshot it.
    var startAt = 0
    /// The last in-page tap on an `action` / `optionalAction` step, for its screen:
    /// the step's id, and a counter that changes on every tap.
    private(set) var lastActionStepID: String?
    private(set) var actionToken = 0
    /// Settings' "Replay tour" taps; the shell switches to Home on each one (a bool
    /// alone wouldn't change if a previous request is still pending).
    private(set) var replayToken = 0

    // MARK: End hook
    //
    // Bumped every time the *whole* tour ends: Done, Skip tour / Not now, VoiceOver
    // escape, a replay restarting it mid-run, or the user leaving a paused detour
    // through the tab bar. Not bumped by a chapter hand-off (Home → Program →
    // Nutrition), where the tour carries on. A screen that set something up for its
    // chapter (Nutrition's demo sandbox) watches it:
    //
    //     .onChange(of: tour?.endToken ?? 0) { _, _ in
    //         if tour?.endedChapter == .nutrition { wipeDemo() }
    //     }
    //
    // `isPresented` and `chapter` stay observable too: `chapter == .nutrition &&
    // isPresented` is true exactly while the Nutrition chapter is up.

    /// Changes once per tour ending (see above).
    private(set) var endToken = 0
    /// How the tour last ended; nil until it has.
    private(set) var lastOutcome: TourOutcome?
    /// The chapter that was running when the tour last ended (or queued, if it ended
    /// between a hand-off and the next chapter opening).
    private(set) var endedChapter: TourChapter?

    /// Home's counted steps (intro excluded), to number the Program chapter after them.
    private var homeCounted = 0
    private var mode: TourContext.Mode = .ai

    /// Opens the Home chapter, from a clean slate: a tour still running (a replay
    /// mid-tour, a paused detour) is ended first and the driver is reset, so no pause,
    /// demo flag, marker or queued chapter from the last run carries over.
    func present(_ steps: [TourStep], mode: TourContext.Mode = .ai) {
        guard !steps.isEmpty else { return }
        end(.dismissed)
        driver.reset()
        handedOff = false
        lastActionStepID = nil
        self.mode = mode
        chapter = .home
        pendingChapter = nil
        showsIntro = true
        homeCounted = steps.count - (steps.first?.kind == .center ? 1 : 0)
        let continues = steps.last?.kind == .handOff
        let programCount = continues ? TourPlanner.programSteps(mode: mode).count : 0
        numbering = TourNumbering(offset: 0, total: homeCounted + programCount)
        self.steps = steps
        shownThisSession = true
        replayRequested = false
        isPresented = true
    }

    /// Opens `chapter` if a hand-off asked for it; called by the tab's screen once its
    /// content (and anchors) are up.
    func presentPendingChapter(_ chapter: TourChapter) {
        guard pendingChapter == chapter, !isPresented else { return }
        pendingChapter = nil
        driver.reset()
        handedOff = false
        lastActionStepID = nil
        self.chapter = chapter
        startAt = 0
        switch chapter {
        case .home:
            return
        case .program:
            showsIntro = false
            let program = TourPlanner.programSteps(mode: mode)
            numbering = TourNumbering(offset: homeCounted, total: homeCounted + program.count)
            steps = program
        case .nutrition:
            // Its own little tour: an intro card, then counted from 1.
            showsIntro = true
            numbering = nil
            steps = TourPlanner.nutritionSteps(names: nutritionNames)
        }
        isPresented = true
    }

    /// Settings' "Replay tour": ends whatever is still running (a paused detour) and
    /// asks the shell to go Home, where the dashboard presents the tour from step 0.
    func requestReplay() {
        end(.dismissed)
        startAt = 0
        replayRequested = true
        replayToken += 1
    }

    /// The overlay closed. A hand-off has already queued the next chapter; any other
    /// ending (Done, Skip tour, Not now, VoiceOver escape) ends the whole tour.
    func finish(_ outcome: TourOutcome) {
        isPresented = false
        driver.reset()
        lastActionStepID = nil
        let continues = handedOff && pendingChapter != nil
        handedOff = false
        // A hand-off that queued the next chapter: the tour carries on there.
        if continues { return }
        pendingChapter = nil
        startAt = 0
        recordEnd(outcome, chapter: chapter)
    }

    /// Ends the tour from outside the overlay (a replay, the user leaving a paused
    /// detour through the tab bar). No-op when nothing is running or queued.
    func end(_ outcome: TourOutcome = .dismissed) {
        guard isPresented || pendingChapter != nil else { return }
        // Between a hand-off and the next chapter opening, that next chapter is the
        // one being cut short.
        let ended = isPresented ? chapter : (pendingChapter ?? chapter)
        isPresented = false
        driver.reset()
        handedOff = false
        lastActionStepID = nil
        pendingChapter = nil
        recordEnd(outcome, chapter: ended)
    }

    /// While the user is off on a detour (the overlay paused) and taps the tab bar
    /// away from it, the paused step's target is gone for good: end the tour rather
    /// than leave it invisible and stuck.
    func endIfPausedDetour() {
        guard isPresented, driver.isPaused else { return }
        end(.dismissed)
    }

    private func recordEnd(_ outcome: TourOutcome, chapter ended: TourChapter) {
        lastOutcome = outcome
        endedChapter = ended
        endToken += 1
    }

    /// Set by a tab hand-off just before the overlay finishes the chapter.
    private var handedOff = false

    /// A tab hand-off: queue the chapter that tab runs, if there is one.
    func handOff(_ step: TourStep) {
        handedOff = true
        switch step.anchor {
        case TourPlanner.Anchor.programTab: pendingChapter = .program
        case TourPlanner.Anchor.nutritionTab: pendingChapter = .nutrition
        default: pendingChapter = nil
        }
    }

    func action(_ step: TourStep) {
        lastActionStepID = step.id
        actionToken += 1
    }

    /// The tab drawn lit while the tour spotlights it.
    var spotlitTab: IntentTabBar.Tab? {
        switch driver.currentAnchor {
        case .programTab: .program
        case .nutritionTab: .nutrition
        case .youTab: .you
        default: nil
        }
    }

    /// Whether the dashboard should open the tour on its own: never seen on this
    /// account (`dashboardTourSeenAt` is null), and not already shown in this shell.
    func shouldAutoPresent(seenAt: String?) -> Bool {
        !isPresented && !shownThisSession && (seenAt ?? "").isEmpty
    }

    /// The context `TourPlanner` adapts to.
    static func context(for model: DashboardModel, firstName: String?) -> TourContext {
        let plan = model.todayPlan
        let hasProgram = model.program != nil
        return TourContext(
            mode: model.isIndependent ? .independent : .ai,
            hasProgram: hasProgram,
            isCalibrating: model.isCalibrationProgram,
            todayIsTraining: hasProgram && !plan.isRestDay,
            nextSessionDate: plan.nextSessionDate.flatMap { Calibration.parseLocalDateString($0) },
            firstName: firstName,
            todayLabel: plan.todayDay?.label,
            nextSessionLabel: plan.nextSessionDay?.label)
    }

    /// Stamps `dashboardTourSeenAt` (when the tour opens, so a mid-tour kill doesn't
    /// replay it forever). Failures are ignored: the shell won't re-show it this
    /// session either way, and a later visit just offers it again.
    static func markSeen(_ client: IntentAPIClient) async {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        _ = try? await client.api.updateProfile(body: .json(.init(dashboardTourSeenAt: iso.string(from: Date())))).ok.body.json
    }
}

/// Hangs the tour overlay over the whole shell (content + tab bar), so every
/// `.tourAnchor` below it is in reach.
struct DashboardTourHost: ViewModifier {
    @Bindable var controller: DashboardTourController
    /// A hand-off step's target was tapped "for real": the shell acts on it (e.g. the
    /// Program tab opens). The chapter has ended by then.
    let onHandOff: (TourStep) -> Void

    func body(content: Content) -> some View {
        // Sits on the shell (above MainTabView's VStack) so the spotlight can read
        // the tab bar's anchors as well as the page's.
        content.navigationTour(
            steps: controller.steps,
            isPresented: $controller.isPresented,
            showsIntro: controller.showsIntro,
            startAt: controller.startAt,
            numbering: controller.numbering,
            driver: controller.driver,
            onFinish: { controller.finish($0) },
            onHandOff: { step in
                controller.handOff(step)
                onHandOff(step)
            },
            onAction: { controller.action($0) })
    }
}

/// IntentDesign can't see IntentCore, so the overlay takes any step shaped like one.
extension TourStep: @retroactive TourStepRepresentable {}

extension DashboardTourController {
    /// The tab a hand-off step's anchor stands for, if it is a tab.
    static func tab(forHandOff step: TourStep) -> IntentTabBar.Tab? {
        switch step.anchor.flatMap(TourAnchorID.init(rawValue:)) {
        case .programTab: .program
        case .nutritionTab: .nutrition
        case .youTab: .you
        default: nil
        }
    }
}

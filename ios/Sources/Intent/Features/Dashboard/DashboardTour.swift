import IntentAPI
import IntentCore
import IntentDesign
import Observation
import SwiftUI

/// The first-visit navigation tour's state, shared by the shell and its tabs.
///
/// MainTabView owns it (one per signed-in shell, so it outlives the Home tab's
/// NavigationStack, which is rebuilt on every tab switch) and hangs the overlay on
/// the whole shell with `DashboardTourHost`, so the spotlight can reach the tab bar's
/// anchors as well as the dashboard's. The dashboard decides *when* (first visit,
/// or a replay asked for in Settings) and builds the steps; Settings only asks.
@MainActor
@Observable
final class DashboardTourController {
    /// The steps being shown (built by `TourPlanner` from the dashboard's context).
    private(set) var steps: [TourStep] = []
    var isPresented = false
    /// Settings' "Replay tour": the shell switches to Home, the dashboard presents.
    private(set) var replayRequested = false
    /// Auto-presented (or replayed) once in this shell already. The mock backend is
    /// stateless, so the refetched profile can't be trusted to carry the seen stamp.
    private(set) var shownThisSession = false
    /// Debug only (`dashboard-tour-N` screens): open on step N to screenshot it.
    var startAt = 0

    func present(_ steps: [TourStep]) {
        guard !steps.isEmpty else { return }
        self.steps = steps
        shownThisSession = true
        replayRequested = false
        isPresented = true
    }

    func requestReplay() { replayRequested = true }

    func finish() {
        isPresented = false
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
            firstName: firstName)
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
    /// Program tab opens). The tour has ended by then.
    let onHandOff: (TourStep) -> Void

    func body(content: Content) -> some View {
        // Sits on the shell (above MainTabView's VStack) so the spotlight can read
        // the tab bar's anchors as well as the dashboard's.
        content.navigationTour(
            steps: controller.steps,
            isPresented: $controller.isPresented,
            startAt: controller.startAt,
            onFinish: { _ in controller.finish() },
            onHandOff: { step in
                controller.finish()
                onHandOff(step)
            })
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

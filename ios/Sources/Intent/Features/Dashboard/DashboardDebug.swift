import Foundation
import IntentCore
import SwiftUI

/// Where a debug variant opens the dashboard scrolled to.
enum DashboardAnchor: String {
    case top, targets, checkin, bottom

    var id: String { "dashboard-anchor-\(rawValue)" }
    var unitPoint: UnitPoint {
        switch self {
        case .top: .top
        case .targets, .checkin: .top
        case .bottom: .bottom
        }
    }
}

/// What the `-IntentScreen dashboard-*` variants change, so CI can screenshot every
/// state in one run: a fixture scenario (mock mode only), a scroll position, the day
/// sheet open, the targets editor open, the walkthrough's second page. Inert for the
/// real app (no variant -> all defaults).
struct DashboardDebugOptions {
    var scenario: String?
    var scrollAnchor: DashboardAnchor?
    var openTodaySheet = false
    var editTargets = false
    /// Open the first-visit tour on this step (screenshots of later steps).
    var tourStartAt = 0
    var walkthroughStep = 0
    /// Open this check-in moment once loaded (the real app picks it from GET /checkins/due).
    var checkinPopup: CheckinPopup?
    /// Ask the usage-statistics question once loaded (the real app: only with no answer stored).
    var asksAnalytics = false

    static func fromLaunchArguments() -> DashboardDebugOptions {
        var o = DashboardDebugOptions()
        switch DebugScreen.fromLaunchArguments() {
        case .dashboardMiddle: o.scrollAnchor = .checkin
        case .dashboardBottom: o.scrollAnchor = .bottom
        case .dashboardDay: o.openTodaySheet = true
        case .dashboardIndependent: o.scenario = "independent"
        case .dashboardIndependentBottom: o.scenario = "independent"; o.scrollAnchor = .bottom
        case .dashboardIndependentEdit: o.scenario = "independent"; o.editTargets = true; o.scrollAnchor = .targets
        case .dashboardCalibration: o.scenario = "dashboard-calibration"
        case .dashboardCalibrationCover: o.scenario = "dashboard-calibration-intro"
        case .dashboardCalibrationIntro: o.scenario = "dashboard-calibration-intro"; o.walkthroughStep = 1
        case .dashboardCalibrationReview: o.scenario = "dashboard-calibration-intro"; o.walkthroughStep = 2
        case .dashboardPrecalibration: o.scenario = "dashboard-precalibration"
        case .dashboardNoProgram: o.scenario = "dashboard-noprogram"
        case .dashboardFirstVisit: o.scenario = "dashboard-firstvisit"
        case .dashboardTour1: o.scenario = "dashboard-firstvisit"; o.tourStartAt = 1
        case .dashboardTour2: o.scenario = "dashboard-firstvisit"; o.tourStartAt = 2
        case .dashboardTour3: o.scenario = "dashboard-firstvisit"; o.tourStartAt = 3
        case .dashboardTour4: o.scenario = "dashboard-firstvisit"; o.tourStartAt = 4
        case .dashboardFirstVisitRest: o.scenario = "dashboard-firstvisit-rest"
        case .dashboardCheckinReady: o.scenario = "checkin"; o.checkinPopup = .ready
        case .dashboardCheckinLastDay: o.scenario = "dashboard-checkin-lastday"; o.checkinPopup = .lastDay
        case .dashboardFirstWeekDone: o.checkinPopup = .firstWeekDone
        case .dashboardAnalytics: o.asksAnalytics = true
        default: break
        }
        return o
    }
}

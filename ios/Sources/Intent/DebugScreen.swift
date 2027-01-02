import Foundation

/// Screens the simulator workflow can open directly:
/// `xcrun simctl launch <udid> com.jakobfreij.Intent -IntentScreen <rawValue> [-IntentMock]`.
/// Every feature screen gets a case so CI can screenshot it. Without -IntentScreen the
/// app starts the real flow (`home`).
enum DebugScreen: String, CaseIterable {
    /// The real app: sign-in gate → onboarding gate → tab shell.
    case home

    // [shell] tab shell opened on a given tab / with the Start picker open
    case dashboard
    case program
    case nutrition
    case settings
    case start
    case startLive = "start-live"

    // [program] deeper Program-tab states (standalone, no tab bar)
    case programDay = "program-day"
    case programEditor = "program-editor"
    case programEditorChecklist = "program-editor-checklist"
    case programLibrary = "program-library"
    case programNew = "program-new"
    case programGenerating = "program-generating"
    case programDeck = "program-deck"
    case programDeckLetter = "program-deck-letter"
    case programJourney = "program-journey"
    case programFeedback = "program-feedback"

    // [dashboard] Home tab variants (DashboardDebugOptions): scrolled, the day sheet,
    // and other fixture scenarios (mock mode) for Independent mode and calibration.
    case dashboardMiddle = "dashboard-middle"
    case dashboardBottom = "dashboard-bottom"
    case dashboardDay = "dashboard-day"
    case dashboardIndependent = "dashboard-independent"
    case dashboardIndependentBottom = "dashboard-independent-bottom"
    case dashboardIndependentEdit = "dashboard-independent-edit"
    case dashboardCalibration = "dashboard-calibration"
    /// The first-visit tour opened on step N (0 = intro), first-visit scenario.
    case dashboardTour1 = "dashboard-tour-1"
    case dashboardTour2 = "dashboard-tour-2"
    case dashboardTour3 = "dashboard-tour-3"
    case dashboardTour4 = "dashboard-tour-4"
    case dashboardCalibrationCover = "dashboard-calibration-cover"
    case dashboardCalibrationIntro = "dashboard-calibration-intro"
    case dashboardCalibrationReview = "dashboard-calibration-review"
    case dashboardPrecalibration = "dashboard-precalibration"
    case dashboardNoProgram = "dashboard-noprogram"
    /// First visit (tour unseen, nothing logged), today a session / a rest day.
    case dashboardFirstVisit = "dashboard-firstvisit"
    case dashboardFirstVisitRest = "dashboard-firstvisit-rest"
    /// The check-in moments: ready (due day), the weekly window's last day, day 7's first week done.
    case dashboardCheckinReady = "dashboard-checkin-ready"
    case dashboardCheckinLastDay = "dashboard-checkin-lastday"
    case dashboardFirstWeekDone = "dashboard-first-week-done"
    /// The usage-statistics question, asked once on Home of an account with no answer.
    case dashboardAnalytics = "dashboard-analytics"

    // [features] standalone screens
    case log
    case logMidsession = "log-midsession"
    case logCalibration = "log-calibration"
    case logCalibrationFinish = "log-calibration-finish"
    case logFinish = "log-finish"
    case logEmpty = "log-empty"
    case briefing = "calibration-briefing"
    /// A finished workout still on the phone: waiting for a connection (use it with
    /// `@offline-saved`), or turned down by the server.
    case uploadWaiting = "upload-waiting"
    case uploadRejected = "upload-rejected"
    case calendar
    case progress
    case checkin
    case onboarding

    // [calendar] / [progress] states worth seeing
    case calendarDay = "calendar-day"
    case calendarDelete = "calendar-delete"
    case calendarPrev = "calendar-prev"
    case progressStrength = "progress-strength"
    case progressWeeks = "progress-weeks"
    case progressBottom = "progress-bottom"

    // [checkin] weekly check-in states (pinned to the "checkin" fixture scenarios;
    // add -CheckinStep <step> to deep-link any step)
    case checkinStep2 = "checkin-step2"
    case checkinSessions = "checkin-sessions"
    case checkinMissed = "checkin-missed"
    case checkinText = "checkin-text"
    case checkinResult = "checkin-result"
    case checkinLocked = "checkin-locked"
    // [first-checkin] the check-in after week one (the "first-checkin" fixture scenarios)
    case firstCheckin = "first-checkin"
    case firstCheckinTechnique = "first-checkin-technique"
    /// Technique before the slider is touched: label prompt, Continue disabled.
    case firstCheckinBlank = "first-checkin-blank"
    case firstCheckinDays = "first-checkin-days"
    case firstCheckinLength = "first-checkin-length"
    case firstCheckinFood = "first-checkin-food"
    case firstCheckinTracking = "first-checkin-tracking"
    case firstCheckinHunger = "first-checkin-hunger"
    case firstCheckinNotes = "first-checkin-notes"
    case firstCheckinResult = "first-checkin-result"
    case firstCheckinRest = "first-checkin-rest"
    // [onboarding] steps and phases, with sample answers (read the `onboarding` scenario)
    case onboardingAnalytics = "onboarding-analytics"
    case onboardingGoal = "onboarding-goal"
    case onboardingGoalWeight = "onboarding-goal-weight"
    case onboardingDays = "onboarding-days"
    case onboardingRest = "onboarding-rest"
    case onboardingEquipment = "onboarding-equipment"
    case onboardingDetails = "onboarding-details"
    case onboardingMuscles = "onboarding-muscles"
    case onboardingTargets = "onboarding-targets"
    case onboardingReview = "onboarding-review"
    case onboardingReviewIndependent = "onboarding-review-independent"
    case onboardingGenerating = "onboarding-generating"
    case onboardingDeck = "onboarding-deck"
    case onboardingDeckProgram = "onboarding-deck-program"
    case onboardingDeckJourney = "onboarding-deck-journey"
    case onboardingDeckVolume = "onboarding-deck-volume"
    case onboardingDeckHappy = "onboarding-deck-happy"
    case onboardingTweak = "onboarding-tweak"
    /// The tweak's second step: the "Change" pop-up, its list and three of its answers.
    case onboardingChange = "onboarding-change"
    case onboardingChangeDays = "onboarding-change-days"
    case onboardingChangeEquipment = "onboarding-change-equipment"
    case onboardingChangeMuscles = "onboarding-change-muscles"
    case onboardingCommit = "onboarding-commit"
    case onboardingCommitOther = "onboarding-commit-other"
    // [nutrition] / [settings] states worth seeing
    case nutritionOpen = "nutrition-open"
    case nutritionLogged = "nutrition-logged"
    case nutritionCustom = "nutrition-custom"
    case nutritionToast = "nutrition-toast"
    case nutritionToastLimit = "nutrition-toast-limit"
    case nutritionListening = "nutrition-listening"
    case nutritionSending = "nutrition-sending"
    case nutritionHeard = "nutrition-heard"
    case nutritionCalendar = "nutrition-calendar"
    case nutritionBasics = "nutrition-basics"
    case nutritionMore = "nutrition-more"
    case settingsColors = "settings-colors"
    case settingsBottom = "settings-bottom"
    case settingsDelete = "settings-delete"
    case settingsMode = "settings-mode"
    case settingsPrivacy = "settings-privacy"
    // [notifications] FEAT-4: Settings' Notifications section, and the start-day ask.
    case settingsNotifications = "settings-notifications"
    case reminderAsk = "reminder-ask"

    // [paywall] Intent Pro, the layouts under test (C2–C4 are takes on C) (PaywallVariant).
    case paywallTimeline = "paywall-a"
    case paywallYourPlan = "paywall-b"
    case paywallCompare = "paywall-c"
    case paywallCompareCards = "paywall-c2"
    case paywallCompareRows = "paywall-c3"
    case paywallCompareToggle = "paywall-c4"
    case paywallCarousel = "paywall-d"
    case paywallSingle = "paywall-e"
    /// The live layout when the App Store's prices can't be loaded.
    case paywallNoPrices = "paywall-no-prices"
    /// What someone losing weight sees: the line in the 3-month plan.
    case paywallCut = "paywall-cut"

    // [legal] LEGAL-1a: the health pop-up from the top, at the health check (Yes on the question, so the
    // follow-up shows) and at the doctor part (Yes on both, so the no-deficit line shows)
    case legalAccept = "legal-accept"
    case legalScreening = "legal-screening"
    case legalClearance = "legal-clearance"

    // [how-to] the How to page: one exercise per muscle group, then its other states
    case howToChest = "how-to-chest"
    case howToShoulders = "how-to-shoulders"
    case howToBiceps = "how-to-biceps"
    case howToTriceps = "how-to-triceps"
    case howToUpperBack = "how-to-upper-back"
    case howToLats = "how-to-lats"
    case howToQuads = "how-to-quads"
    case howToHamstrings = "how-to-hamstrings"
    case howToGlutes = "how-to-glutes"
    case howToCalves = "how-to-calves"
    case howToCore = "how-to-core"
    case howToSetup = "how-to-setup"
    case howToTurned = "how-to-turned"
    case howToFullscreen = "how-to-fullscreen"
    /// Scrolled to the muscles.
    case howToMuscles = "how-to-muscles"
    /// An exercise the user made up, with no guide.
    case howToCustom = "how-to-custom"

    // [design] Sessions styleguide, split so each part fits one screenshot.
    case styleguide
    case styleguideComponents = "styleguide-components"
    case styleguideLists = "styleguide-lists"
    case genie
    /// Each screen's first-load skeleton, held on screen.
    case skeletonDashboard = "skeleton-dashboard"
    case skeletonProgram = "skeleton-program"
    case skeletonLog = "skeleton-log"
    case skeletonNutrition = "skeleton-nutrition"
    case skeletonProgress = "skeleton-progress"
    case skeletonSettings = "skeleton-settings"
    case skeletonFirstCheckin = "skeleton-first-checkin"
    /// The launch splash on its own, animated in (it otherwise shows for 1.6s).
    case splash

    // [api] / [auth] diagnostics
    case api
    case signIn
    /// The signed-out welcome screen (IOS-3); its buttons open Clerk's sign-in sheet.
    case welcome

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> DebugScreen {
        guard let flag = arguments.firstIndex(of: "-IntentScreen"),
              arguments.indices.contains(flag + 1) else { return .home }
        let name = arguments[flag + 1]
        guard let screen = DebugScreen(rawValue: name) else {
            appLog.error("Unknown -IntentScreen '\(name, privacy: .public)', falling back to home")
            return .home
        }
        return screen
    }
}

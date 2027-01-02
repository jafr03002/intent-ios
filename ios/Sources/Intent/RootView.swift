import IntentDesign
import SwiftUI

struct RootView: View {
    let screen: DebugScreen

    var body: some View {
        content.intentTextRange().clearsWindowButtons()
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .home: AppRootView()

        case .dashboard: MainTabView(initialTab: .home)
        case .program: MainTabView(initialTab: .program)
        case .nutrition: MainTabView(initialTab: .nutrition)
        case .settings: MainTabView(initialTab: .you)
        case .start: MainTabView(initialTab: .home, startOpen: true)
        case .dashboardMiddle, .dashboardBottom, .dashboardDay, .dashboardIndependent, .dashboardIndependentBottom,
             .dashboardIndependentEdit, .dashboardCalibration, .dashboardCalibrationCover, .dashboardCalibrationIntro, .dashboardCalibrationReview,
             .dashboardPrecalibration, .dashboardNoProgram, .dashboardFirstVisit, .dashboardFirstVisitRest,
             .dashboardTour1, .dashboardTour2, .dashboardTour3, .dashboardTour4,
             .dashboardCheckinReady, .dashboardCheckinLastDay, .dashboardFirstWeekDone, .dashboardAnalytics:
            MainTabView(initialTab: .home)

        case .log: LogDebugHost(variant: .fresh)
        case .logMidsession: LogDebugHost(variant: .midsession)
        case .logCalibration: LogDebugHost(variant: .calibration)
        case .logCalibrationFinish: LogDebugHost(variant: .calibrationFinish)
        case .logFinish: LogDebugHost(variant: .finish)
        case .logEmpty: LogDebugHost(variant: .empty)
        case .briefing: LogDebugHost(variant: .briefing)
        case .uploadWaiting: UploadDebugHost()
        case .uploadRejected: UploadDebugHost(rejected: true)
        case .startLive: LogDebugHost(variant: .startLive)
        case .programDay: NavigationStack { ProgramScreen(debug: .day) }
        case .programEditor: NavigationStack { ProgramScreen(debug: .editor) }
        case .programEditorChecklist: NavigationStack { ProgramScreen(debug: .editorChecklist) }
        case .programLibrary: NavigationStack { ProgramScreen(debug: .library) }
        case .programNew: NavigationStack { ProgramScreen(debug: .newProgram) }
        case .programGenerating: NavigationStack { ProgramScreen(debug: .generating) }
        case .programDeck: NavigationStack { ProgramScreen(debug: .deck(page: 1)) }
        case .programDeckLetter: NavigationStack { ProgramScreen(debug: .deck(page: 0)) }
        case .programJourney: NavigationStack { ProgramScreen(debug: .deck(page: 2)) }
        case .programFeedback: NavigationStack { ProgramScreen(debug: .feedback) }

        case .howToChest, .howToShoulders, .howToBiceps, .howToTriceps, .howToUpperBack, .howToLats,
             .howToQuads, .howToHamstrings, .howToGlutes, .howToCalves, .howToCore,
             .howToSetup, .howToTurned, .howToFullscreen, .howToMuscles, .howToCustom:
            HowToDebugHost(screen: screen)

        case .calendar: NavigationStack { CalendarScreen() }
        case .progress: NavigationStack { ProgressScreen() }
        case .checkin: NavigationStack { CheckinScreen() }
        case .onboarding, .onboardingAnalytics, .onboardingGoal, .onboardingGoalWeight, .onboardingDays, .onboardingRest,
             .onboardingEquipment, .onboardingDetails, .onboardingMuscles, .onboardingTargets, .onboardingReview,
             .onboardingReviewIndependent, .onboardingGenerating, .onboardingDeck, .onboardingDeckProgram,
             .onboardingDeckJourney, .onboardingDeckVolume, .onboardingDeckHappy,
             .onboardingTweak, .onboardingChange, .onboardingChangeDays, .onboardingChangeEquipment,
             .onboardingChangeMuscles, .onboardingCommit, .onboardingCommitOther:
            OnboardingScreen(debug: screen.rawValue)

        case .calendarDay: NavigationStack { CalendarScreen(debug: .openLatest) }
        case .calendarDelete: NavigationStack { CalendarScreen(debug: .deleteConfirm) }
        case .calendarPrev: NavigationStack { CalendarScreen(debug: .previousMonth) }
        case .progressStrength: NavigationStack { ProgressScreen(debug: .strength) }
        case .progressWeeks: NavigationStack { ProgressScreen(debug: .weeks) }
        case .progressBottom: NavigationStack { ProgressScreen(debug: .bottom) }

        case .checkinStep2: NavigationStack { CheckinScreen(debug: .step2) }
        case .checkinSessions: NavigationStack { CheckinScreen(debug: .sessions) }
        case .checkinMissed: NavigationStack { CheckinScreen(debug: .missed) }
        case .checkinText: NavigationStack { CheckinScreen(debug: .text) }
        case .checkinResult: NavigationStack { CheckinScreen(debug: .result) }
        case .checkinLocked: NavigationStack { CheckinScreen(debug: .locked) }
        case .firstCheckin: NavigationStack { FirstCheckinScreen(debug: .step(.week)) }
        case .firstCheckinTechnique: NavigationStack { FirstCheckinScreen(debug: .step(.technique)) }
        case .firstCheckinBlank: NavigationStack { FirstCheckinScreen(debug: .blank(.technique)) }
        case .firstCheckinDays: NavigationStack { FirstCheckinScreen(debug: .step(.trainingDays)) }
        case .firstCheckinLength: NavigationStack { FirstCheckinScreen(debug: .step(.sessionLength)) }
        case .firstCheckinFood: NavigationStack { FirstCheckinScreen(debug: .step(.foodPreferences)) }
        case .firstCheckinTracking: NavigationStack { FirstCheckinScreen(debug: .step(.trackingEase)) }
        case .firstCheckinHunger: NavigationStack { FirstCheckinScreen(debug: .step(.hunger)) }
        case .firstCheckinNotes: NavigationStack { FirstCheckinScreen(debug: .step(.notes)) }
        case .firstCheckinResult: NavigationStack { FirstCheckinScreen(debug: .result) }
        case .firstCheckinRest: NavigationStack { FirstCheckinScreen(debug: .illResult) }
        // [nutrition] / [settings] (standalone: the tab shell takes no debug state)
        case .nutritionOpen: NavigationStack { NutritionScreen(debug: .open) }
        case .nutritionLogged: NavigationStack { NutritionScreen(debug: .logged) }
        case .nutritionCustom: NavigationStack { NutritionScreen(debug: .custom) }
        case .nutritionToast: NavigationStack { NutritionScreen(debug: .toast) }
        case .nutritionToastLimit: NavigationStack { NutritionScreen(debug: .toastLimit) }
        case .nutritionListening: NavigationStack { NutritionScreen(debug: .listening) }
        case .nutritionSending: NavigationStack { NutritionScreen(debug: .sending) }
        case .nutritionHeard: NavigationStack { NutritionScreen(debug: .heard) }
        case .nutritionCalendar: NavigationStack { NutritionScreen(debug: .calendar) }
        case .nutritionBasics: NavigationStack { NutritionScreen(debug: .basics) }
        case .nutritionMore: NavigationStack { NutritionScreen(debug: .more) }
        case .settingsColors: NavigationStack { SettingsScreen(debug: .colors) }
        case .settingsBottom: NavigationStack { SettingsScreen(debug: .bottom) }
        case .settingsDelete: NavigationStack { SettingsScreen(debug: .deleteConfirm) }
        case .settingsMode: NavigationStack { SettingsScreen(debug: .modeConfirm) }
        case .settingsPrivacy: NavigationStack { SettingsScreen(debug: .privacy) }
        case .settingsNotifications: NavigationStack { SettingsScreen(debug: .notifications) }
        case .paywallTimeline: PaywallScreen(variant: .timeline)
        case .paywallYourPlan: PaywallScreen(variant: .yourPlan)
        case .paywallCompare: PaywallScreen(variant: .compare, afterFirstCheckin: true, goalText: "80 kg")
        case .paywallCompareCards: PaywallScreen(variant: .compareCards, afterFirstCheckin: true, goalText: "80 kg")
        case .paywallCompareRows: PaywallScreen(variant: .compareRows)
        case .paywallCompareToggle: PaywallScreen(variant: .compareToggle)
        case .paywallCarousel: PaywallScreen(variant: .carousel, autoAdvance: false)
        case .paywallSingle: PaywallScreen(variant: .single)
        case .paywallNoPrices: PaywallScreen(pricesFail: true)
        case .paywallCut: PaywallScreen(cutting: true)
        case .reminderAsk: ReminderAskView(startDate: Date().addingTimeInterval(3 * 86_400)) {}
        case .legalAccept: legalPopup(.disclaimer)
        case .legalScreening: legalPopup(.health, yes: [1])
        case .legalClearance: legalPopup(.doctor, yes: [1, 2])

        case .styleguide: StyleguideView(part: .tokens)
        case .styleguideComponents: StyleguideView(part: .components)
        case .styleguideLists: StyleguideView(part: .lists)
        case .skeletonDashboard: SkeletonPreview(kind: .dashboard)
        case .skeletonProgram: SkeletonPreview(kind: .program)
        case .skeletonLog: SkeletonPreview(kind: .log)
        case .skeletonNutrition: SkeletonPreview(kind: .nutrition)
        case .skeletonProgress: SkeletonPreview(kind: .progress)
        case .skeletonSettings: SkeletonPreview(kind: .settings)
        case .skeletonFirstCheckin: SkeletonPreview(kind: .firstCheckin)
        case .genie: GenieGallery()
        case .splash: IntentSplashView(animated: true)
        case .api: ApiDebugView()
        case .signIn: SignInDebugView()
        case .welcome: WelcomeDebugView()
        }
    }

    private func legalPopup(_ section: LegalFlowView.Section, yes: [Int] = []) -> some View {
        IntentSplashView().legalSheet(isPresented: .constant(true)) {
            LegalFlowView(onDone: { _ in }, onClose: {}, initialSection: section, initialYes: yes)
        }
    }
}

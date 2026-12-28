import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The Home tab: port of pages/dashboard.tsx (Sessions). Top to bottom: the week on
/// an arc over the wash, the greeting, the hero (current week, PRs this week, and
/// Start workout - or the rest-day state when the schedule keeps today clear), the
/// check-in card (AI: first check-in, then weekly), daily tracking (bodyweight and
/// steps, each saving on its own), this week's targets (AI narrative or Independent's
/// editable card) and progress toward goal (one quiet card until there's history).
/// Two takeovers replace it: the pre-calibration lock and the one-time calibration
/// walkthrough. The first visit opens the navigation tour (DashboardTour.swift).
///
/// Not ported yet: the calendar nudge tour, and the live WebGL wash (the static
/// `.sessions-wash` fallback is drawn instead).
struct DashboardScreen: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil outside MainTabView (standalone debug hosts): no tour then.
    @Environment(DashboardTourController.self) private var tour: DashboardTourController?
    @State private var model: DashboardModel
    @State private var openDate: String?
    @State private var showCalendar = false
    /// "Weight saved" / "Steps saved", shown briefly at the top after a daily-tracking save.
    @State private var savedPill: String?
    @State private var savedPillToken = 0
    /// The check-in moment on screen (ready / first week done), see DashboardCheckinPopups.
    @State private var checkinPopup: CheckinPopup?
    @State private var asksAnalytics = false
    /// The weekly window's last day: Genie's note under the card, until dismissed.
    @State private var showLastDayNote = false
    @State private var openCheckin = false
    /// The page has moved up under the clock.
    @State private var isScrolled = false
    @State private var pageTop = PageTop()
    @State private var openFirstCheckin = false
    /// Standalone hosts only: the program page pushed (in the tab shell the hero
    /// switches to the Program tab instead, see `openProgram`).
    @State private var showProgram = false
    /// The tab shell's launcher, for switching tabs (absent in standalone hosts).
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    private let debug = DashboardDebugOptions.fromLaunchArguments()

    /// - Parameter model: the tab shell's, kept across tab switches so coming back to
    ///   Home shows the last dashboard at once and refreshes it in place. Nil makes a
    ///   fresh one (standalone hosts).
    init(model: DashboardModel? = nil) {
        _model = State(initialValue: model ?? DashboardModel())
    }

    var body: some View {
        content
            .background(Color.intent.background.ignoresSafeArea())
            .overlay(alignment: .top) { DashboardSavedPill(text: savedPill) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showCalendar) { CalendarScreen() }
            .navigationDestination(isPresented: $openCheckin) { CheckinScreen() }
            .navigationDestination(isPresented: $openFirstCheckin) { FirstCheckinScreen() }
            .navigationDestination(isPresented: $showProgram) { ProgramScreen() }
            .fullScreenCover(item: $checkinPopup) { popup in
                checkinPopupView(popup)
                    .intentTextRange() // a cover doesn't inherit the root's
                    .clearsWindowButtons()
            }
            // Pulled down without an answer counts as no: nothing is sent, and it isn't
            // asked again. The switch in Settings can still turn it on.
            .sheet(isPresented: $asksAnalytics, onDismiss: {
                if Analytics.shouldAsk { Analytics.answer(false) }
            }) {
                AnalyticsAskView { yes in
                    Analytics.answer(yes)
                    asksAnalytics = false
                }
                .presentationDragIndicator(.visible)
            }
            .task {
                // Back on Home with nothing written since: keep the page up and refresh it
                // in place. After a write, load afresh as a first visit would.
                if model.isLoaded {
                    let inPlace = await model.canRefreshInPlace(client)
                    if !inPlace { model.isLoaded = false }
                }
                let first = !model.isLoaded
                await model.load(client)
                if first, debug.openTodaySheet { openDate = model.today }
                // FEAT-4: every Home load re-plans the local reminders (a logged
                // session, a new program or a check-in all change them).
                if model.isLoaded { await Reminders.shared.reschedule(from: model) }
            }
            // A workout that had been waiting is on the server now, or the network is back
            // after something here came from the phone's saved copy.
            .onChange(of: launcher?.uploads.landed ?? 0) { _, _ in Task { await reload() } }
            .reloadsWhenBackOnline { await reload() }
            .onNewDay {
                guard model.isLoaded, model.today != DashboardLogic.todayDateString() else { return }
                await model.load(client)
            }
    }

    private func reload() async {
        await model.load(client)
        if model.isLoaded { await Reminders.shared.reschedule(from: model) }
    }

    private func showSaved(_ text: String) {
        savedPillToken += 1
        let token = savedPillToken
        savedPill = text
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if token == savedPillToken { savedPill = nil }
        }
    }

    /// The services' client, or (debug variants in mock mode) another fixture scenario.
    private var client: IntentAPIClient {
        if services.isMock, let scenario = debug.scenario {
            return IntentAPIClient(environment: .production, transport: FixtureTransport(scenario: scenario))
        }
        return services.api
    }

    @ViewBuilder private var content: some View {
        if let failure = model.loadFailure {
            page {
                IntentBrandMark()
                LoadFailureView(failure: failure) { await reload() }
            }
        } else if !model.isLoaded {
            page { DashboardSkeleton() }
        } else if model.isPreCalibrationLocked, let program = model.program {
            page {
                DashboardPreCalibrationLock(name: displayName, startDate: program.startDate ?? "") {
                    await startToday(program.id)
                }
            }
        } else if let start = model.walkthroughStart {
            // The one-time calibration walkthrough comes first; the navigation tour
            // opens when the real dashboard appears after it.
            DashboardCalibrationWalkthrough(calibrationStart: start, initialStep: debug.walkthroughStep) {
                await finishWalkthrough()
            }
        } else {
            dashboard
        }
    }

    /// The profile's name, else the sign-in account's first name (the web's
    /// `profile?.name || user?.firstName`). With neither, a neutral word rather than
    /// the web's "Coach", which read as the user being called Coach.
    private var displayName: String {
        let candidates = [model.profile?.name, services.auth.state.user?.firstName]
        return candidates.lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "Welcome"
    }

    // MARK: Page frame

    /// `DashboardShell`: black page, the wash behind the top 420pt reaching up under
    /// the status bar, `p-6` gutter, `space-y-6`.
    private func page<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        let built = content()
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: IntentSpacing.section) {
                    built
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(IntentSpacing.gutter)
                // A tap on anything that isn't itself tappable (text, gaps, the
                // margins) puts the keyboard away. Rows, buttons and the fields keep
                // their own taps: a child's gesture wins over this one.
                .contentShape(Rectangle())
                .onTapGesture { Self.dismissKeyboard() }
                .background(alignment: .top) {
                    DashboardWash().frame(height: 420 + 120).offset(y: -120)
                        .ignoresSafeArea(edges: .horizontal) // the folded iPhone Duo's status strip
                }
                .onGeometryChange(for: CGFloat.self) { min($0.frame(in: .global).minY, 200) } action: { y in
                    pageTop.content = y
                    updateScrolled()
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top in
                pageTop.safeArea = top
                updateScrolled()
            }
            // At rest the wash runs up behind the clock. Once the page scrolls, its text
            // would too, so a black band fades in there.
            .overlay(alignment: .top) {
                VStack(spacing: 0) {
                    Color.intent.background.ignoresSafeArea(edges: .top).frame(height: 0)
                    LinearGradient(colors: [Color.intent.background, Color.intent.background.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 14)
                }
                .opacity(isScrolled ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: isScrolled)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // The weight, steps and target fields use number pads, which have no
            // return key. This sits on the page, unconditionally: a keyboard toolbar
            // inside the field's own view and gated on its focus never showed, since
            // the bar is built as the field takes focus, before the gate opens.
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { Self.dismissKeyboard() }
                        .font(.intent(15, .medium))
                }
            }
            .defaultScrollAnchor(debug.scrollAnchor == .bottom && model.isLoaded ? .bottom : .top)
            .foregroundStyle(Color.intent.foreground)
            .task {
                // Debug variants open scrolled so CI sees the whole page.
                guard model.isLoaded, let anchor = debug.scrollAnchor, anchor != .bottom else { return }
                try? await Task.sleep(for: .milliseconds(300))
                proxy.scrollTo(anchor.id, anchor: anchor.unitPoint)
            }
            // The tour's progress step sits below the fold: bring it up, and go back
            // to the top for the steps around it.
            .onChange(of: tour?.chapter == .home ? tour?.driver.currentStepID : nil) { _, stepID in
                guard let stepID else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    if stepID == "goalProgress" {
                        proxy.scrollTo(DashboardAnchor.bottom.id, anchor: .bottom)
                    } else if stepID == "today" || stepID == "dailyCheckin" || stepID == "programTab" {
                        proxy.scrollTo(DashboardAnchor.top.id, anchor: .top)
                    }
                }
            }
        }
    }

    /// Where the page's top edge is and where it rests. Kept out of the view's state:
    /// it changes on every frame of a scroll, and only crossing the line matters.
    private final class PageTop {
        var content: CGFloat?
        var safeArea: CGFloat?
    }

    /// The two arrive in either order, so this runs on both.
    private func updateScrolled() {
        guard let content = pageTop.content, let rest = pageTop.safeArea else { return }
        let scrolled = content < rest - 12
        if scrolled != isScrolled { isScrolled = scrolled }
    }

    /// Ends editing in whichever field has focus; its `@FocusState` follows, so the
    /// field's leave-to-save still runs.
    private static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: The dashboard

    /// Today first: the hero (train or rest), then daily tracking, then the week's
    /// targets and the longer view. Stats that would all read zero for a newcomer fold
    /// into one quiet card at the bottom.
    private var dashboard: some View {
        page {
            // One block (same spacing as the page) so the tour's first step can light
            // it all at once: "Full month" down to the bottom of today's hero.
            VStack(alignment: .leading, spacing: IntentSpacing.section) {
                DashboardWeekStrip(model: model, openDate: $openDate)
                    .tourAnchor(.weekStrip)
                    .id(DashboardAnchor.top.id)
                greeting
                hero
                    .tourAnchor(.todayHero)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Merged, not `.tourAnchor`: an outer anchorPreference would replace the
            // week strip's and hero's own anchors set inside it.
            .transformAnchorPreference(key: TourAnchorKey.self, value: .bounds) { anchors, bounds in
                anchors[.dashboardTop] = bounds
            }
            if let card = model.checkinCard {
                VStack(alignment: .leading, spacing: 0) {
                    checkinCard(kind: card.kind, title: card.title, subtitle: card.subtitle)
                    if showLastDayNote {
                        CheckinLastDayNote { dismissLastDayNote() }
                            .padding(.leading, 6)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: showLastDayNote)
            }
            DashboardDailyCheckin(model: model, client: client, onSaved: showSaved)
                // A new day starts with empty fields, not yesterday's numbers.
                .id(model.today)
                .tourAnchor(.dailyCheckin)
                .id(DashboardAnchor.checkin.id)
            if !model.isIndependent, let program = model.program, program.aiGenerated,
               program.shortTermPhase != nil || program.dailyCalorieTarget != nil || program.dailyStepTarget != nil {
                narrative(program)
            }
            if model.isIndependent, let profile = model.profile {
                DashboardIndependentTargets(model: model, client: client, profile: profile,
                                            startEditing: debug.editTargets)
                    .id(DashboardAnchor.targets.id)
            }
            Group {
                if model.goal == nil && !model.hasTrainingHistory {
                    DashboardNewcomerProgressCard()
                } else {
                    progressSection
                }
            }
            .tourAnchor(.goalProgress)
            .id(DashboardAnchor.bottom.id)
        }
        .sheet(item: Binding(get: { openDate.map(DashboardSheetDate.init) }, set: { openDate = $0?.date })) { item in
            daySheet(item.date)
        }
        .task {
            await presentTourIfDue()
            presentCheckinPopupIfDue()
            presentAnalyticsQuestionIfDue()
        }
        .onChange(of: tour?.replayRequested ?? false) { _, requested in
            if requested { Task { await presentTourIfDue() } }
        }
    }

    // MARK: First-visit tour

    /// Opens the navigation tour on the first dashboard visit (`dashboardTourSeenAt`
    /// null) or when Settings asked for a replay. Only called from `dashboard`, so
    /// never over a takeover (pre-calibration lock, walkthrough) - those replace this
    /// view, and its `.task` runs when the real dashboard appears.
    private func presentTourIfDue() async {
        guard let tour, model.isLoaded, !model.isPreCalibrationLocked else { return }
        let replay = tour.replayRequested
        guard replay || tour.shouldAutoPresent(seenAt: model.profile?.dashboardTourSeenAt) else { return }
        // Let the page (and its anchors) settle before the scrim comes down.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, openDate == nil else { return }
        let context = DashboardTourController.context(for: model, firstName: firstName)
        tour.startAt = replay ? 0 : debug.tourStartAt
        tour.present(TourPlanner.homeSteps(for: context), mode: context.mode)
        if !replay {
            await DashboardTourController.markSeen(client)
        }
    }

    // MARK: Check-in moments

    /// After the tour (which wins): the check-in's one-off popup, if this check-in
    /// hasn't had it yet. Debug variants only show one when they ask for it, so every
    /// other screenshot stays clean.
    private func presentCheckinPopupIfDue() {
        guard model.isLoaded, tour?.isPresented != true, checkinPopup == nil else { return }
        let due = model.checkinDue
        let popup: CheckinPopup?
        if let forced = debug.checkinPopup {
            popup = forced
        } else if DebugScreen.fromLaunchArguments() != .home || model.isIndependent {
            popup = nil
        } else {
            popup = CheckinPopups.popup(kind: due?.kind?.rawValue, dueOn: due?.dueOn,
                                        daysOverdue: due?.daysOverdue, seen: CheckinPopupStore.seen)
        }
        guard let popup else { return }
        if let dueOn = due?.dueOn, popup != .lastDay { CheckinPopupStore.markSeen(popup, dueOn: dueOn) }
        if popup == .lastDay { showLastDayNote = true } else { checkinPopup = popup }
    }

    /// Last in line, after the tour and a check-in moment: the usage-statistics question,
    /// once, for an account that has no answer on this phone. New accounts answer it in
    /// onboarding; this asks everyone else: accounts onboarded before it existed, on the
    /// web or on another phone, and anyone who signed in again (sign-out forgets the answer).
    private func presentAnalyticsQuestionIfDue() {
        guard model.isLoaded, tour?.isPresented != true, checkinPopup == nil, !showLastDayNote else { return }
        if debug.asksAnalytics || (DebugScreen.fromLaunchArguments() == .home && Analytics.shouldAsk) {
            asksAnalytics = true
        }
    }

    private func dismissLastDayNote() {
        showLastDayNote = false
        if let dueOn = model.checkinDue?.dueOn { CheckinPopupStore.markSeen(.lastDay, dueOn: dueOn) }
    }

    @ViewBuilder private func checkinPopupView(_ popup: CheckinPopup) -> some View {
        switch popup {
        case .ready:
            CheckinReadyPopup(
                onStart: { checkinPopup = nil; openCheckin = true },
                onDismiss: { checkinPopup = nil }
            )
            .presentationBackground(.clear)
        case .firstWeekDone:
            FirstWeekDonePopup(
                sessions: CheckinPopups.sessionsInLastWeek(workoutDates: model.workouts.map(\.date), today: model.today),
                planned: model.program.map { $0.days.count },
                prs: model.recentPrCount,
                onStart: { checkinPopup = nil; startFirstCheckin() },
                onDismiss: { checkinPopup = nil }
            )
        case .lastDay:
            EmptyView()
        }
    }

    private func startFirstCheckin() { openFirstCheckin = true }

    /// The name the tour may greet with (nil rather than the "Welcome" fallback).
    private var firstName: String? {
        let name = displayName
        return name == "Welcome" ? nil : name
    }

    private var greeting: some View {
        AdaptiveRow(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                DashboardEyebrow(text: DashboardLogic.greeting())
                DashboardTitle(text: displayName)
                Text(greetingLine)
                    .intentText(.lede)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Phases only exist in the AI lineage - never label an independent dashboard.
            if !model.isIndependent, let phase = model.program?.shortTermPhase?.rawValue {
                DashboardPhasePill(phase: phase).padding(.bottom, 4)
            }
        }
    }

    private var greetingLine: String {
        if model.program != nil, model.todayPlan.isRestDay { return "Recovery is part of the plan." }
        if model.program != nil, let next = model.nextDay { return GreetingLines.greetingLine(dayLabel: next.label) }
        // No program yet: don't count weeks of a program that doesn't exist.
        if model.program == nil { return "Your program will show up here." }
        if model.isCalibrationProgram { return "Your first week." }
        if let stats = model.stats { return "Week \(stats.currentWeek) of your program." }
        return "Your program will show up here."
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 0) {
            // A newcomer's stats would read "week 1, 0 PRs": skip them until there's
            // something to count (the newcomer card at the bottom says when).
            if model.hasTrainingHistory {
                HStack(spacing: 0) {
                    heroStat(model.stats.map { "\($0.currentWeek)" } ?? "-", "Current week")
                    IntentDivider(.vertical)
                    heroStat("\(model.recentPrCount)", "PRs this week")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 16)
            } else {
                Color.clear.frame(height: 8)
            }

            Group {
                if model.program == nil {
                    Button(action: openProgram) {
                        DashboardHeroActionLabel(
                            title: model.isIndependent ? "Build your program" : "Build my program",
                            subtitle: model.isIndependent ? "Set up your training days" : "I'll write it from your answers",
                            systemImage: "chevron.right")
                    }
                    .buttonStyle(DashboardSurfaceButtonStyle())
                } else if model.todayPlan.isRestDay {
                    DashboardRestDayRow(line: DashboardLogic.restDayLine(model.todayPlan),
                                        nextLabel: model.todayPlan.nextSessionDay?.label,
                                        anywayLabel: model.anywayDay?.label,
                                        onTrainAnyway: openProgram)
                } else if let next = model.nextDay {
                    // To the program page, not straight into the logger: a session only
                    // starts from the day's Start workout button there.
                    Button(action: openProgram) {
                        DashboardHeroActionLabel(title: "Start workout", subtitle: next.label, systemImage: "play.fill")
                    }
                    .buttonStyle(DashboardSurfaceButtonStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .intentSurface(radius: IntentRadius.hero)
    }

    /// The hero's way to the program page (Build / Start workout / Train anyway): the
    /// Program tab itself, so the tab bar lights Program, not Home with the page pushed
    /// on top. Standalone hosts (no tab shell, so no `selectTab`) push it instead.
    private func openProgram() {
        if let selectTab = launcher?.selectTab {
            selectTab(.program)
        } else {
            showProgram = true
        }
    }

    private func heroStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).intentText(.statNumber).monospacedDigit().foregroundStyle(Color.intent.foreground)
            Text(label).intentText(.caps).foregroundStyle(Color.intent.mutedForeground).oneLine()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
    }

    // MARK: Check-in card (AI)

    /// The quiet nudge card under the hero: sun icon, "First check-in" / "Weekly
    /// check-in", "2 min" - and from the day after it fell due, a soft grey "due 2
    /// days ago" (never red, no badge). "first" opens the first check-in's own form.
    private func checkinCard(kind: String, title: String, subtitle: String) -> some View {
        AdaptiveRow(spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.intent.secondary)
                    if let sun = IntentBrand.sunImage {
                        sun.resizable().scaledToFit().frame(width: 18, height: 18)
                    }
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.intent(15, .medium)).foregroundStyle(Color.intent.foreground)
                    Text(subtitle).font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            NavigationLink("Start") {
                if kind == "first" { FirstCheckinScreen() } else { CheckinScreen() }
            }
                .buttonStyle(DashboardSmallPillStyle(primary: true))
        }
        .padding(.vertical, 14)
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .intentSurface(radius: IntentRadius.notice)
    }

    // MARK: This week (AI narrative)

    private func narrative(_ program: IntentSchemas.Program) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AdaptiveRow(alignment: .firstTextBaseline, spacing: 12) {
                HStack(spacing: 8) {
                    if let phase = program.shortTermPhase?.rawValue {
                        Circle().fill(dashboardPhaseColor(phase)).frame(width: 6, height: 6)
                    }
                    Text(program.shortTermPhase.map { PhaseColors.label($0.rawValue).capitalized } ?? "This week")
                        .intentText(.sectionTitle)
                        .oneLine()
                }
                Spacer(minLength: 0)
                if program.shortTermPhase == .calibration {
                    // Calibration is "your first week", never a count ("Week 1 of 1").
                    Text("Your first week")
                        .intentText(.caption)
                        .foregroundStyle(Color.intent.mutedForeground)
                        .hugsText()
                } else if let week = program.weekInPhase {
                    Text("Week \(week)\(program.phaseTotalWeeks.map { " of \($0)" } ?? "")")
                        .intentText(.caption)
                        .foregroundStyle(Color.intent.mutedForeground)
                        .hugsText()
                }
            }
            .padding(.bottom, IntentSpacing.sectionTitle)
            IntentGroupedSection {
                if let kcal = program.dailyCalorieTarget {
                    IntentGroupedRow("Calorie target", value: "\(DashboardFormat.grouped(kcal)) kcal / day")
                }
                if let steps = program.dailyStepTarget {
                    IntentGroupedRow("Step target", value: "\(DashboardFormat.grouped(steps)) steps / day")
                }
            }
        }
    }

    // MARK: Progress toward goal

    private var progressSection: some View {
        let unit = model.profile?.weightUnit ?? "kg"
        return VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                ProgressScreen()
            } label: {
                HStack(spacing: 6) {
                    Text("Progress toward goal").intentText(.sectionTitle).foregroundStyle(Color.intent.foreground)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color.intent.mutedForeground)
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, IntentSpacing.sectionTitle)

            VStack(alignment: .leading, spacing: 0) {
                if let goal = model.goal {
                    AdaptiveRow(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            (Text(DashboardFormat.fixed1(goal.currentTrendWeight)).font(.intent(40, .light)).tracking(-1.2)
                                + Text(" \(unit)").font(.intent(15)).foregroundColor(Color.intent.mutedForeground))
                                .monospacedDigit()
                                .foregroundStyle(Color.intent.foreground)
                            Text("Trend weight").intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
                        }
                        Spacer(minLength: 0)
                        if let toGo = DashboardLogic.toGo(trendWeight: goal.currentTrendWeight, goalWeight: goal.goalWeight) {
                            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                                Text("\(DashboardFormat.fixed1(toGo)) \(unit)").font(.intent(20, .light)).tracking(-0.2)
                                    .monospacedDigit().foregroundStyle(Color.intent.foreground)
                                Text("to go").intentText(.caps).foregroundStyle(Color.intent.mutedForeground)
                            }
                            .hugsText()
                        }
                    }
                    if let goalWeight = goal.goalWeight, let pct = goal.percentToGoal {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.intent.secondary)
                                // NOTE (ported): the web sets width: pct% unclamped.
                                Capsule().fill(Color.white).frame(width: max(0, geo.size.width * CGFloat(pct) / 100))
                            }
                        }
                        .frame(height: 6)
                        .clipShape(Capsule())
                        .padding(.top, 20)
                        .padding(.bottom, 10)
                        AdaptiveRow(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(DashboardFormat.js(goal.startWeight)) \(unit)").font(.intent(13, .medium))
                                    .foregroundStyle(Color.intent.foreground)
                                Text("started \(DashboardFormat.date(goal.startDate, "MMM d"))")
                            }
                            Spacer(minLength: 0)
                            Text("\(Int(pct.rounded()))% there").frame(maxHeight: .infinity)
                            Spacer(minLength: 0)
                            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                                Text("\(DashboardFormat.js(goalWeight)) \(unit)").font(.intent(13, .medium))
                                    .foregroundStyle(Color.intent.foreground)
                                Text(goal.targetDate.map { "~\(DashboardFormat.date($0, "MMM d")) at this rate" } ?? "still calibrating")
                            }
                            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.intent(11.5))
                        .foregroundStyle(Color.intent.mutedForeground)
                    }
                } else {
                    Text("Log your bodyweight to start tracking progress")
                        .intentText(.caption)
                        .foregroundStyle(Color.intent.mutedForeground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                }
            }
            .padding(20)
            .intentSurface(radius: IntentRadius.groupedList)
        }
    }

    // MARK: Day sheet

    private func daySheet(_ date: String) -> some View {
        let day = model.weekDays.first { $0.date == date }
        return Group {
            if let day {
                DashboardDayDetailSheet(
                    day: day,
                    entry: model.entry(for: date),
                    sessions: model.workouts.filter { $0.date == date },
                    phase: model.isIndependent ? nil : model.week?.shortTermPhase?.rawValue,
                    weightUnit: model.profile?.weightUnit ?? "kg",
                    colorFor: { dashboardColor(hex: model.dayColorHex($0)) },
                    openCalendar: {
                        openDate = nil
                        showCalendar = true
                    })
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(IntentRadius.hero)
        .presentationBackground(Color.intent.card)
        .preferredColorScheme(.dark)
    }

    // MARK: Actions

    private func startToday(_ id: Int) async -> Bool {
        do {
            let today = Calibration.localDateString(Date())
            _ = try await client.api.setProgramStartDate(path: .init(id: id), body: .json(.init(startDate: today))).ok.body.json
        } catch {
            return false
        }
        await model.reloadProgram(client)
        // Starting moves day 1; mirror it locally too (the mock backend is stateless).
        let today = Calibration.localDateString(Date())
        if model.program?.id == id { model.program?.startDate = today }
        if let i = model.programs.firstIndex(where: { $0.id == id }) { model.programs[i].startDate = today }
        return true
    }

    private func finishWalkthrough() async -> Bool {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = iso.string(from: Date())
        do {
            _ = try await client.api.updateProfile(body: .json(.init(calibrationWalkthroughSeenAt: now))).ok.body.json
        } catch {
            return false
        }
        model.walkthroughFinished = true
        return true
    }
}

/// `openDate` as a sheet item.
private struct DashboardSheetDate: Identifiable {
    let date: String
    var id: String { date }
}

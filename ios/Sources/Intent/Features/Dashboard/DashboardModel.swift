import Foundation
import IntentAPI
import IntentCore
import Observation

/// Everything the dashboard reads, loaded together (the web fires the same queries
/// from pages/dashboard.tsx and WeekStrip.tsx). Data the server doesn't have (a 404) reads
/// as absent; data that couldn't be read keeps what was shown, or fails the page.
@MainActor
@Observable
final class DashboardModel {
    var isLoaded = false
    /// Why there's nothing to show yet: the profile, the program or the session list
    /// couldn't be read. Without them the page would greet a stranger and offer to build
    /// a program they already have.
    private(set) var loadFailure: IntentFailure?

    var profile: IntentSchemas.UserProfile?
    var program: IntentSchemas.Program?
    var programs: [IntentSchemas.Program] = []
    var stats: IntentSchemas.WorkoutStats?
    var latestCheckin: IntentSchemas.Checkin?
    /// GET /checkins/due: which check-in the card nudges for, and how late it is.
    var checkinDue: IntentSchemas.CheckinDue?
    /// Days with food logged in the last seven, read only while the first check-in is due.
    var firstWeekFoodDays: Int?
    var personalRecords: [IntentSchemas.PersonalRecord] = []
    /// Newest first.
    var workouts: [IntentSchemas.WorkoutLog] = []
    var week: IntentSchemas.DailyLogsWeekResult?
    var goal: IntentSchemas.GoalProgress?
    /// Settings' calendar colour overrides, by day label.
    var colorOverrides: [String: String] = [:]

    /// Set once the walkthrough's "Show me around" saved (the mock backend is
    /// stateless, so the refetched profile can't be trusted to carry it).
    var walkthroughFinished = false

    /// Whether the last load read what reminders are planned from: the profile, the
    /// session list, and the program (the programs list answering stands in for "no
    /// current program" being a real answer, not a failed request).
    private(set) var remindersDataComplete = false

    /// The client's write generation when the shown data was read (see `canRefreshInPlace`).
    @ObservationIgnored private var loadedGeneration: Int?

    /// Re-read on every load: the tab shell keeps this model across tab switches, so
    /// it can outlive the day it was made on.
    private(set) var weekStart: String
    private(set) var today: String

    init(now: Date = Date()) {
        weekStart = DashboardLogic.weekStripStartDateString(now: now)
        today = DashboardLogic.todayDateString(now: now)
    }

    /// The first load fills the page; later ones (the Home tab shown again) refresh it
    /// in place while the last answer stays on screen.
    func load(_ client: IntentAPIClient) async {
        let generation = await client.writeGeneration()
        let now = Date()
        let weekStart = DashboardLogic.weekStripStartDateString(now: now)
        let today = DashboardLogic.todayDateString(now: now)
        let api = client.api
        async let profile = loadResult { try await Self.fetchProfile(api) }
        async let program = loadResult { try await Self.fetchProgram(api) }
        async let programs = loadResult { try await api.listPrograms().ok.body.json }
        async let stats = loadResult { try await api.getWorkoutStats().ok.body.json }
        async let latest = loadResult { try await Self.fetchLatestCheckin(api) }
        async let due = try? await api.getCheckinDue().ok.body.json
        async let prs = loadResult { try await api.getPersonalRecords().ok.body.json }
        async let workouts = loadResult { try await api.listWorkouts(query: .init(limit: 200)).ok.body.json }
        async let week = loadResult { try await api.getDailyLogsWeek(query: .init(startDate: weekStart)).ok.body.json }
        async let goal = loadResult { try await Self.fetchGoal(api) }
        async let colors = loadResult { try await api.getCalendarColors().ok.body.json }

        let fetchedProfile = await profile
        let fetchedProgram = await program
        let fetchedPrograms = await programs
        let fetchedStats = await stats
        let fetchedLatest = await latest
        let fetchedDue = await due
        let fetchedPrs = await prs
        let fetchedWorkouts = await workouts
        let fetchedWeek = await week
        let fetchedGoal = await goal
        let fetchedColors = await colors
        var foodDays: Int?
        if fetchedDue?.kind?.rawValue == "first", let day = Calibration.parseLocalDateString(today) {
            let from = Calibration.localDateString(Calibration.addDays(day, -6))
            let logs = try? await api.getDailyLogsWeek(query: .init(startDate: from)).ok.body.json
            foodDays = logs?.days.filter { $0.calories != nil }.count
        }

        // Left mid-way (the tab switched): the reads came back cancelled, not empty.
        if Task.isCancelled { return }
        // The day moves on even when nothing could be read: saves go to `today`.
        self.weekStart = weekStart
        self.today = today
        let failure = fetchedProfile.failure ?? fetchedProgram.failure ?? fetchedWorkouts.failure
        if !hasShownData, let failure {
            loadFailure = failure
            return
        }
        loadFailure = nil
        hasShownData = true

        // A read that failed keeps what's shown; only an answer can change or empty it.
        if case .success(let value) = fetchedProfile { self.profile = value }
        if case .success(let value) = fetchedProgram { self.program = value }
        if case .success(let value) = fetchedPrograms { self.programs = value }
        if case .success(let value) = fetchedStats { self.stats = value }
        if case .success(let value) = fetchedLatest { self.latestCheckin = value }
        self.checkinDue = fetchedDue
        self.firstWeekFoodDays = foodDays
        if case .success(let value) = fetchedPrs { self.personalRecords = value }
        if case .success(let value) = fetchedWorkouts { self.workouts = value }
        if case .success(let value) = fetchedWeek { self.week = value }
        if case .success(let value) = fetchedGoal { self.goal = value }
        if case .success(let value) = fetchedColors {
            var overrides: [String: String] = [:]
            for c in value { overrides[c.dayLabel] = c.hexColor }
            self.colorOverrides = overrides
        }
        remindersDataComplete = fetchedProfile.value != nil && fetchedWorkouts.value != nil
            && (fetchedProgram.failure == nil || fetchedPrograms.value != nil)
        loadedGeneration = generation
        isLoaded = true
    }

    /// Set by the first complete load, and kept when `isLoaded` is cleared for a fresh one.
    @ObservationIgnored private var hasShownData = false

    // MARK: Reads where "there is none" is an answer (a failure throws)

    nonisolated private static func fetchProfile(_ api: Client) async throws -> IntentSchemas.UserProfile? {
        switch try await api.getProfile() {
        case .ok(let ok): return try ok.body.json
        case .notFound: return nil
        case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    nonisolated private static func fetchProgram(_ api: Client) async throws -> IntentSchemas.Program? {
        switch try await api.getCurrentProgram() {
        case .ok(let ok): return try ok.body.json
        case .notFound: return nil
        case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    nonisolated private static func fetchLatestCheckin(_ api: Client) async throws -> IntentSchemas.Checkin? {
        guard case .ok(let ok) = try await api.getLatestCheckin() else { return nil }
        return try ok.body.json
    }

    nonisolated private static func fetchGoal(_ api: Client) async throws -> IntentSchemas.GoalProgress? {
        guard case .ok(let ok) = try await api.getGoalProgress() else { return nil }
        return try ok.body.json
    }

    /// Whether the page on screen can stay up while `load` refreshes it: loaded, and
    /// nothing written through the client since (a logged workout, a check-in, a mode
    /// switch, a program change would otherwise flash the old page before the new one).
    func canRefreshInPlace(_ client: IntentAPIClient) async -> Bool {
        guard isLoaded, let loadedGeneration else { return false }
        return await client.writeGeneration() == loadedGeneration
    }

    func reloadGoalAndProfile(_ client: IntentAPIClient) async {
        let api = client.api
        async let goal = loadResult { try await Self.fetchGoal(api) }
        async let profile = try? await api.getProfile().ok.body.json
        if case .success(let value) = await goal { self.goal = value }
        if let p = await profile { self.profile = p }
    }

    func reloadProgram(_ client: IntentAPIClient) async {
        let api = client.api
        async let program = loadResult { try await Self.fetchProgram(api) }
        async let programs = try? await api.listPrograms().ok.body.json
        async let profile = try? await api.getProfile().ok.body.json
        if case .success(let value) = await program { self.program = value }
        self.programs = await programs ?? self.programs
        if let p = await profile { self.profile = p }
    }

    // MARK: Derived

    var isIndependent: Bool { profile?.mode == "independent" }

    var todayEntry: IntentSchemas.DailyLogWeekEntry? {
        week?.days.first { $0.date == today }
    }

    func entry(for date: String) -> IntentSchemas.DailyLogWeekEntry? {
        week?.days.first { $0.date == date }
    }

    /// The AI lineage maths reads these fields of every program row.
    var phaseRows: [PhaseRow] { programs.map(dashboardPhaseRow) }

    var coreProgramDays: [DashboardPlannedDay] {
        (program?.days ?? []).map { DashboardPlannedDay(dayNumber: $0.dayNumber, label: $0.label) }
    }

    var coreSchedule: ProgramSchedule? {
        guard let s = program?.schedule else { return nil }
        return ProgramSchedule(mode: s.mode == .fixed ? .fixed : .rotating, slots: s.slots)
    }

    var weekDays: [WeekStripDay] {
        DashboardLogic.weekStripDays(
            weekStart: weekStart, today: today, schedule: coreSchedule, programStartDate: program?.startDate,
            days: coreProgramDays,
            sessions: workouts.map { DashboardLoggedSession(id: $0.id, date: $0.date, dayLabel: $0.dayLabel) })
    }

    /// Same positional order the program page and calendar use.
    func dayColorHex(_ label: String) -> String {
        let order = DayColors.buildDayColorOrder(programLabels: (program?.days ?? []).map(\.label),
                                                 extraLabels: workouts.map(\.dayLabel))
        return DayColors.dayColorHex(label, order: order, custom: colorOverrides)
    }

    /// What today holds by the schedule (fixed or rotating): training, or a rest day
    /// and when the next session is.
    var todayPlan: DashboardToday {
        DashboardLogic.today(schedule: coreSchedule, programStartDate: program?.startDate,
                             days: coreProgramDays, today: today)
    }

    /// The session the hero offers. A scheduled training day names the day the
    /// schedule puts on today; without a schedule (or a slot naming a day the program
    /// doesn't have) it's the one after whatever they last finished. Nil on a rest day:
    /// the hero shows the rest state instead (see `anywayDay`).
    var nextDay: DashboardPlannedDay? {
        let plan = todayPlan
        if plan.isRestDay { return nil }
        return plan.todayDay ?? sequenceNextDay
    }

    /// The session "Train anyway" would start on a rest day.
    var anywayDay: DashboardPlannedDay? { sequenceNextDay }

    private var sequenceNextDay: DashboardPlannedDay? {
        GreetingLines.nextSessionDay(coreProgramDays, lastCompletedDayNumber: workouts.first?.dayNumber)
    }

    /// Nothing trained yet: the PR / progress stats would all read zero, so the
    /// dashboard folds them into one quiet card.
    var hasTrainingHistory: Bool {
        !workouts.isEmpty || (stats?.totalLogged ?? 0) > 0 || !personalRecords.isEmpty
    }

    /// The dashboard's check-in card: the server decides which one is open (first or
    /// weekly) and how late it is; the app only words it.
    var checkinCard: (kind: String, title: String, subtitle: String)? {
        guard !isIndependent, let due = checkinDue, let kind = due.kind?.rawValue,
              let title = DashboardLogic.checkinCardTitle(kind: kind) else { return nil }
        return (kind, title, DashboardLogic.checkinCardSubtitle(kind: kind, daysOverdue: due.daysOverdue))
    }

    var recentPrCount: Int { DashboardLogic.recentPrCount(personalRecords.map(\.date)) }

    var isPreCalibrationLocked: Bool {
        guard let program else { return false }
        return Calibration.isPreCalibrationLocked(aiGenerated: program.aiGenerated, startDate: program.startDate, today: Date())
    }

    /// The calibration window's first day when the one-time walkthrough is due.
    var walkthroughStart: Date? {
        guard let profile, !isIndependent, !walkthroughFinished else { return nil }
        let rows = phaseRows
        guard Calibration.shouldShowCalibrationWalkthrough(
            rows, onboardingCompletedAt: profile.onboardingCompletedAt,
            calibrationWalkthroughSeenAt: profile.calibrationWalkthroughSeenAt, today: Date()) else { return nil }
        let groups = Calibration.buildCalibrationGroups(
            Calibration.buildPhaseRanges(rows, onboardingCompletedAt: profile.onboardingCompletedAt))
        return Calibration.findCalibrationGroup(groups, Date())?.start
    }

    var isCalibrationProgram: Bool {
        Calibration.isCalibrationProgram(aiGenerated: program?.aiGenerated, shortTermPhase: program?.shortTermPhase?.rawValue)
    }
}

func dashboardPhaseRow(_ p: IntentSchemas.Program) -> PhaseRow {
    PhaseRow(shortTermPhase: p.shortTermPhase?.rawValue, weekInPhase: p.weekInPhase, generatedAt: p.generatedAt,
             aiGenerated: p.aiGenerated, startDate: p.startDate)
}

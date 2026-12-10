import Foundation
import IntentAPI
import IntentCore
import Observation

/// Everything the dashboard reads, loaded together (the web fires the same queries
/// from pages/dashboard.tsx and WeekStrip.tsx). Missing data (a 404, an error) reads
/// as absent, as `query.data` would on the web.
@MainActor
@Observable
final class DashboardModel {
    var isLoaded = false

    var profile: IntentSchemas.UserProfile?
    var program: IntentSchemas.Program?
    var programs: [IntentSchemas.Program] = []
    var stats: IntentSchemas.WorkoutStats?
    var latestCheckin: IntentSchemas.Checkin?
    var personalRecords: [IntentSchemas.PersonalRecord] = []
    /// Newest first.
    var workouts: [IntentSchemas.WorkoutLog] = []
    var week: IntentSchemas.DailyLogsWeekResult?
    var goal: IntentSchemas.GoalProgress?
    /// Where the client is in calibration: drives the first check-in banner and the
    /// paused card. nil outside AI mode or when the call fails.
    var calibration: IntentSchemas.CalibrationStatus?
    /// Settings' calendar colour overrides, by day label.
    var colorOverrides: [String: String] = [:]

    /// Set once the walkthrough's "Show me around" saved (the mock backend is
    /// stateless, so the refetched profile can't be trusted to carry it).
    var walkthroughFinished = false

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
        async let profile = try? await api.getProfile().ok.body.json
        async let program = try? await api.getCurrentProgram().ok.body.json
        async let programs = try? await api.listPrograms().ok.body.json
        async let stats = try? await api.getWorkoutStats().ok.body.json
        async let latest = try? await api.getLatestCheckin().ok.body.json
        async let prs = try? await api.getPersonalRecords().ok.body.json
        async let workouts = try? await api.listWorkouts(query: .init(limit: 200)).ok.body.json
        async let week = try? await api.getDailyLogsWeek(query: .init(startDate: weekStart)).ok.body.json
        async let goal = try? await api.getGoalProgress().ok.body.json
        async let colors = try? await api.getCalendarColors().ok.body.json
        async let calibration = try? await api.getCalibrationStatus().ok.body.json

        let fetchedProfile = await profile
        let fetchedProgram = await program
        let fetchedPrograms = await programs
        let fetchedStats = await stats
        let fetchedLatest = await latest
        let fetchedPrs = await prs
        let fetchedWorkouts = await workouts
        let fetchedWeek = await week
        let fetchedGoal = await goal
        let fetchedColors = await colors
        let fetchedCalibration = await calibration

        // Left mid-way (the tab switched): the reads came back cancelled, not empty.
        if Task.isCancelled { return }
        // A refresh that couldn't even read the profile (offline) keeps what's shown.
        if isLoaded, fetchedProfile == nil { return }

        self.weekStart = weekStart
        self.today = today
        self.profile = fetchedProfile
        self.program = fetchedProgram
        self.programs = fetchedPrograms ?? []
        self.stats = fetchedStats
        self.latestCheckin = fetchedLatest
        self.personalRecords = fetchedPrs ?? []
        self.workouts = fetchedWorkouts ?? []
        self.week = fetchedWeek
        self.goal = fetchedGoal
        self.calibration = fetchedCalibration
        var overrides: [String: String] = [:]
        for c in fetchedColors ?? [] { overrides[c.dayLabel] = c.hexColor }
        self.colorOverrides = overrides
        loadedGeneration = generation
        isLoaded = true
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
        async let goal = try? await api.getGoalProgress().ok.body.json
        async let profile = try? await api.getProfile().ok.body.json
        self.goal = await goal
        if let p = await profile { self.profile = p }
    }

    func reloadProgram(_ client: IntentAPIClient) async {
        let api = client.api
        async let program = try? await api.getCurrentProgram().ok.body.json
        async let programs = try? await api.listPrograms().ok.body.json
        async let profile = try? await api.getProfile().ok.body.json
        self.program = await program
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

    var showCheckinBanner: Bool {
        // Never during calibration (the gate already says so; kept explicit here).
        if isCalibrationProgram { return false }
        return DashboardLogic.showCheckinBanner(
            isIndependent: isIndependent, hasProgram: program != nil, programs: phaseRows,
            latestCheckinSubmittedAt: latestCheckin?.submittedAt,
            onboardingCompletedAt: profile?.onboardingCompletedAt)
    }

    /// The first check-in (the one that ends calibration) is open.
    var showFirstCheckinBanner: Bool {
        !isIndependent && calibration?.inCalibration == true && calibration?.reviewOpen == true
    }

    /// Ill or injured at the first check-in: calibration waits for "I'm back".
    var isCalibrationPaused: Bool {
        !isIndependent && calibration?.inCalibration == true && calibration?.paused == true
    }

    /// POST /calibration/recovered: a fresh week, and the first check-in open again.
    func resumeCalibration(_ client: IntentAPIClient) async -> Bool {
        guard let status = try? await client.api.resumeCalibration().ok.body.json else { return false }
        calibration = status
        return true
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

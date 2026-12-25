import Foundation
import IntentAPI
import IntentCore
import Observation

/// What the calendar reads from the API (the web's five queries), mapped to IntentCore.
@MainActor
@Observable
final class CalendarData {
    struct ProgramDayRef: Equatable {
        var label: String
        var dayNumber: Int
    }

    var workouts: [WorkoutLog] = []
    /// dayLabel -> user-picked hex.
    var customColors: [String: String] = [:]
    var programDays: [ProgramDayRef] = []
    var schedule: ProgramSchedule?
    var programStartDate: String?
    var programs: [PhaseRow] = []
    var profileLoaded = false
    var isIndependent = false
    var goal: String?
    var onboardingCompletedAt: String?
    var isLoading = true
    /// The sessions couldn't be read and there are none from before to show.
    private(set) var loadFailure: IntentFailure?
    @ObservationIgnored private var hasSessions = false

    func load(_ client: IntentAPIClient) async {
        let api = client.api
        async let workoutsReq = Self.fetchWorkouts(api)
        async let colorsReq = Self.fetchColors(api)
        async let currentReq = Self.fetchCurrent(api)
        async let programsReq = Self.fetchPrograms(api)
        async let profileReq = Self.fetchProfile(api)

        let fetchedWorkouts = await workoutsReq
        let fetchedColors = await colorsReq
        let fetchedCurrent = await currentReq
        let fetchedPrograms = await programsReq
        // Left mid-way: the reads came back cancelled, which says nothing about the data.
        if Task.isCancelled { return }

        // A read that failed keeps what's shown; only an answer can change or empty it.
        if case .success(let value) = fetchedWorkouts {
            workouts = value
            hasSessions = true
        }
        loadFailure = hasSessions ? nil : fetchedWorkouts.failure

        if let fetchedColors {
            var colors: [String: String] = [:]
            for c in fetchedColors { colors[c.dayLabel] = c.hexColor }
            customColors = colors
        }
        if case .success(let current) = fetchedCurrent {
            programDays = current?.days.map { ProgramDayRef(label: $0.label, dayNumber: $0.dayNumber) } ?? []
            schedule = current.flatMap { CalendarAPIMapping.schedule($0.schedule) }
            programStartDate = current?.startDate
        }
        if let fetchedPrograms { programs = fetchedPrograms.map(CalendarAPIMapping.phaseRow) }

        if let profile = await profileReq {
            profileLoaded = true
            isIndependent = profile.mode == "independent"
            goal = profile.goal
            onboardingCompletedAt = profile.onboardingCompletedAt
        }
        isLoading = false
    }

    /// Workouts only (after a delete), as the web invalidates listWorkouts.
    func reloadWorkouts(_ client: IntentAPIClient) async {
        if let fetched = await Self.fetchWorkouts(client.api).value {
            workouts = fetched
        }
    }

    func delete(_ id: Int, client: IntentAPIClient) async throws {
        switch try await client.api.deleteWorkout(path: .init(id: id)) {
        case .noContent: break
        case .notFound: throw IntentAPIError.http(statusCode: 404, message: "Not found")
        case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    // MARK: Requests (nil = failed or absent)

    /// Mapped to IntentCore here, off the main actor: up to 200 JSON round trips.
    nonisolated private static func fetchWorkouts(_ api: Client) async -> Result<[WorkoutLog], any Error> {
        let result = await loadResult {
            try await api.listWorkouts(query: .init(limit: 200)).ok.body.json
                .compactMap { CalendarAPIMapping.convert($0, to: WorkoutLog.self) }
        }
        if case .failure(let error) = result {
            appLog.error("calendar: listWorkouts failed: \(String(describing: error), privacy: .public)")
        }
        return result
    }

    nonisolated private static func fetchColors(_ api: Client) async -> [IntentSchemas.CalendarColor]? {
        try? await api.getCalendarColors().ok.body.json
    }

    /// Nil inside a success: the user has no program.
    nonisolated private static func fetchCurrent(_ api: Client) async -> Result<IntentSchemas.Program?, any Error> {
        await loadResult {
            guard case .ok(let ok) = try await api.getCurrentProgram() else { return nil }
            return try ok.body.json
        }
    }

    nonisolated private static func fetchPrograms(_ api: Client) async -> [IntentSchemas.Program]? {
        try? await api.listPrograms().ok.body.json
    }

    nonisolated private static func fetchProfile(_ api: Client) async -> IntentSchemas.UserProfile? {
        try? await api.getProfile().ok.body.json
    }
}

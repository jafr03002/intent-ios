import Foundation
import IntentAPI
import IntentCore
import Observation

enum SettingsSaveError: Error {
    /// The account has no profile row yet (onboarding never finished saving).
    case noProfile
}

/// What the "You" tab reads and writes (the web page's seven queries and five
/// mutations, minus checkout: no purchase flow until StoreKit vs Stripe is decided).
@MainActor
@Observable
final class SettingsData {
    var profile: IntentSchemas.UserProfile?
    var subscription: IntentSchemas.Subscription?
    var subscriptionLoading = true
    /// dayLabel -> stored hex.
    var storedColors: [IntentSchemas.CalendarColor] = []
    var currentProgram: IntentSchemas.Program?
    var programs: [IntentSchemas.Program] = []
    var isLoaded = false
    /// The profile couldn't be read and there's none from before to show.
    private(set) var loadFailure: IntentFailure?
    /// The plan couldn't be read: "Free" and "Upgrade" would be a guess.
    private(set) var subscriptionFailed = false

    var mode: String { profile?.mode ?? "ai" }
    var isIndependent: Bool { mode == "independent" }
    var isPro: Bool { subscription?.plan == "pro" }

    /// The recolourable days (current program first, then this lineage's stored labels).
    var colorLabels: (labels: [String], order: [String: Int]) {
        SettingsLogic.colorLabels(
            currentProgramLabels: currentProgram?.days.map(\.label) ?? [],
            programs: programs.map { .init(aiGenerated: $0.aiGenerated, labels: $0.days.map(\.label)) },
            storedLabels: storedColors.map(\.dayLabel),
            isIndependent: isIndependent
        )
    }

    func load(_ client: IntentAPIClient) async {
        let api = client.api
        async let profileReq = loadResult { try await Self.fetchProfile(api) }
        async let subReq = Self.fetch { try await api.getSubscription().ok.body.json }
        async let colorsReq = Self.fetch { try await api.getCalendarColors().ok.body.json }
        async let currentReq = Self.fetch { try await api.getCurrentProgram().ok.body.json }
        async let programsReq = Self.fetch { try await api.listPrograms().ok.body.json }
        let fetchedProfile = await profileReq
        let fetchedSubscription = await subReq
        let fetchedColors = await colorsReq
        let fetchedCurrent = await currentReq
        let fetchedPrograms = await programsReq
        // Left mid-way: the reads came back cancelled, which says nothing about the data.
        if Task.isCancelled { return }

        // Blank fields over a profile that exists would invite saving them.
        if !isLoaded, let failure = fetchedProfile.failure {
            loadFailure = failure
            return
        }
        loadFailure = nil
        if case .success(let value) = fetchedProfile { profile = value }
        // A read that failed keeps what's shown.
        subscription = fetchedSubscription ?? subscription
        subscriptionFailed = subscription == nil
        subscriptionLoading = false
        storedColors = fetchedColors ?? storedColors
        currentProgram = fetchedCurrent ?? currentProgram
        programs = fetchedPrograms ?? programs
        isLoaded = true
    }

    /// Nil: onboarding never saved a profile for this account.
    nonisolated private static func fetchProfile(_ api: Client) async throws -> IntentSchemas.UserProfile? {
        switch try await api.getProfile() {
        case .ok(let ok): return try ok.body.json
        case .notFound: return nil
        case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    /// Mode-scoped reads after a mode switch (the web invalidates profile, current
    /// program, stats and the program list).
    func reloadAfterModeSwitch(_ client: IntentAPIClient) async {
        let api = client.api
        async let profileReq = Self.fetch { try await api.getProfile().ok.body.json }
        async let currentReq = Self.fetch { try await api.getCurrentProgram().ok.body.json }
        async let programsReq = Self.fetch { try await api.listPrograms().ok.body.json }
        if let p = await profileReq { profile = p }
        currentProgram = await currentReq
        programs = await programsReq ?? programs
    }

    // MARK: Writes (throw on any non-2xx)

    func saveProfile(_ patch: SettingsLogic.ProfilePatch, client: IntentAPIClient) async throws {
        let body = IntentSchemas.UserProfileUpdate(name: patch.name, age: patch.age, weight: patch.weight, weightUnit: patch.weightUnit)
        let response = try await client.api.updateProfile(body: .json(body))
        // PATCH only edits a profile that exists; onboarding creates it.
        if case .undocumented(statusCode: 404, _) = response { throw SettingsSaveError.noProfile }
        if case .undocumented(let code, let payload) = response {
            throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
        profile = try response.ok.body.json
    }

    func switchMode(to mode: String, client: IntentAPIClient) async throws {
        _ = try await client.api.updateProfile(body: .json(.init(mode: mode))).ok
        await reloadAfterModeSwitch(client)
    }

    func upsertColor(label: String, hex: String, client: IntentAPIClient) async throws {
        let saved = try await client.api.upsertCalendarColor(body: .json(.init(dayLabel: label, hexColor: hex))).ok.body.json
        storedColors.removeAll { $0.dayLabel == saved.dayLabel }
        storedColors.append(saved)
    }

    /// DELETE /account: application data only. The Clerk user is deleted afterwards by
    /// the caller (see SettingsScreen.deleteAccount).
    func deleteAccount(client: IntentAPIClient) async throws {
        _ = try await client.api.deleteAccount().noContent
    }

    func portalURL(client: IntentAPIClient) async throws -> URL? {
        URL(string: try await client.api.createPortalSession().ok.body.json.url)
    }

    nonisolated private static func fetch<T: Sendable>(_ op: @Sendable () async throws -> T) async -> T? {
        do { return try await op() } catch {
            appLog.error("settings: read failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

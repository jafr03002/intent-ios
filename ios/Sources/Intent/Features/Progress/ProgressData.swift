import Foundation
import IntentAPI
import IntentCore
import Observation

/// What the progress page reads (the web's queries), mapped to IntentCore.
///
/// NOTE (web parity): the web also fetches getVolumeProgress but renders nothing
/// from it - the volume card is built from getMuscleVolumeBreakdown - so it isn't
/// fetched here.
@MainActor
@Observable
final class ProgressData {
    var trackedExercises: [String] = []
    var strength: [ProgressMath.StrengthPoint] = []
    var strengthLoading = false
    var records: [PersonalRecord] = []
    var muscleWeeks: [ProgressMath.MuscleWeek] = []
    var bodyweight: [ProgressMath.BodyweightPoint] = []
    var bodyweightLoading = true
    var weightUnit = "kg"
    var goalWeight: Double?
    /// The first load has landed; volume and records show skeletons until then.
    var isLoaded = false
    /// Something couldn't be read and there's nothing older to show for it.
    private(set) var loadFailure: IntentFailure?
    private(set) var strengthFailure: IntentFailure?

    func load(_ client: IntentAPIClient) async {
        let api = client.api
        async let trackedReq = Self.tracked(api)
        async let prsReq = Self.prs(api)
        async let muscleReq = Self.muscle(api)
        async let bodyReq = Self.bodyweight(api)
        async let profileReq = Self.profile(api)

        let tracked = await trackedReq, prs = await prsReq, muscle = await muscleReq, body = await bodyReq
        // Left mid-way: the reads came back cancelled, which says nothing about the data.
        if Task.isCancelled { return }
        // "No records yet" has to be the server's answer, never a failed request.
        if !isLoaded, let failure = tracked.failure ?? prs.failure ?? muscle.failure ?? body.failure {
            loadFailure = failure
            return
        }
        loadFailure = nil
        if case .success(let value) = tracked { trackedExercises = value }
        if case .success(let value) = prs {
            records = value.map { PersonalRecord(exercise: $0.exercise, maxWeight: $0.maxWeight, reps: $0.reps, date: $0.date) }
        }
        if case .success(let value) = muscle { muscleWeeks = value.map(Self.muscleWeek) }
        if case .success(let value) = body {
            bodyweight = value.map { ProgressMath.BodyweightPoint(date: $0.date, weight: $0.weight) }
        }
        bodyweightLoading = false
        if let profile = await profileReq {
            weightUnit = profile.weightUnit ?? "kg"
            goalWeight = profile.goalWeight
        }
        isLoaded = true
    }

    func loadStrength(_ exercise: String, client: IntentAPIClient) async {
        guard !exercise.isEmpty else {
            strength = []
            return
        }
        strengthLoading = true
        strengthFailure = nil
        let api = client.api
        let fetched = await loadResult { try await api.getStrengthProgress(query: .init(exercise: exercise)).ok.body.json }
        // Another exercise was picked meanwhile: its own load is on the way.
        if Task.isCancelled { return }
        strengthFailure = fetched.failure
        strength = (fetched.value ?? []).map {
            ProgressMath.StrengthPoint(date: $0.date, maxWeight: $0.maxWeight, exercise: $0.exercise)
        }
        strengthLoading = false
    }

    nonisolated private static func muscleWeek(_ w: IntentSchemas.MuscleVolumeWeek) -> ProgressMath.MuscleWeek {
        let pairs: [(String, Int?)] = [
            ("chest", w.chest), ("shoulders", w.shoulders), ("biceps", w.biceps), ("triceps", w.triceps),
            ("upperBack", w.upperBack), ("lats", w.lats), ("quads", w.quads), ("hamstrings", w.hamstrings),
            ("glutes", w.glutes), ("calves", w.calves), ("core", w.core),
        ]
        var sets: [String: Int] = [:]
        for (key, value) in pairs { if let value { sets[key] = value } }
        return ProgressMath.MuscleWeek(week: w.week, sets: sets)
    }

    nonisolated private static func tracked(_ api: Client) async -> Result<[String], any Error> {
        await loadResult { try await api.listTrackedExercises().ok.body.json }
    }

    nonisolated private static func prs(_ api: Client) async -> Result<[IntentSchemas.PersonalRecord], any Error> {
        await loadResult { try await api.getPersonalRecords().ok.body.json }
    }

    nonisolated private static func muscle(_ api: Client) async -> Result<[IntentSchemas.MuscleVolumeWeek], any Error> {
        await loadResult { try await api.getMuscleVolumeBreakdown().ok.body.json }
    }

    nonisolated private static func bodyweight(_ api: Client) async -> Result<[IntentSchemas.BodyweightPoint], any Error> {
        await loadResult { try await api.getBodyweightProgress().ok.body.json }
    }

    nonisolated private static func profile(_ api: Client) async -> IntentSchemas.UserProfile? {
        try? await api.getProfile().ok.body.json
    }
}

import Foundation
import IntentAPI
import IntentCore
import Observation

/// What the check-in reads (the web's adherence, programs and latest-check-in
/// queries) plus the answers and the submit job.
@MainActor
@Observable
final class CheckinModel {
    // Queries. nil adherence = loading or unavailable (404 before an AI program exists).
    var adherence: IntentSchemas.SessionAdherence?
    var adherenceLoading = true
    /// nil until both programs and the latest check-in have answered (the web shows
    /// the form meanwhile). A failed programs call leaves it nil, as on the web.
    var gate: CheckinGate?

    /// The program or the latest check-in couldn't be read, so there's no telling
    /// whether the check-in is open.
    var loadFailure: IntentFailure?

    /// Every change is kept on the phone until the coach has answered (see
    /// `CheckinDraft`): a lost connection or a closed app never costs what was typed.
    var step = 0 { didSet { if step != oldValue { saveDraft() } } }
    var answers = CheckinAnswers() { didSet { if answers != oldValue { saveDraft() } } }
    var resultMessage: String?
    /// Why the answers couldn't be sent, under the button.
    var sendError: String?
    /// Checking whether an earlier send got through, before sending again.
    private(set) var isChecking = false
    var isSending: Bool { job.isPending || isChecking }
    /// A job from an earlier visit is being picked up instead of asking the week again.
    var resuming = false

    let job: CheckinJobRunner
    @ObservationIgnored private let client: IntentAPIClient
    @ObservationIgnored private let drafts: CheckinDraftStore<CheckinAnswers>?
    /// Set once the answers have been sent: the newest check-in the server had just before.
    @ObservationIgnored private var sentAfterCheckinId: Int?
    @ObservationIgnored private var jobId: String?

    /// - Parameter drafts: nil keeps nothing (debug states).
    init(client: IntentAPIClient, job: CheckinJobRunner, drafts: CheckinDraftStore<CheckinAnswers>? = nil) {
        self.client = client
        self.job = job
        self.drafts = drafts
        resuming = job.resumable != nil
        if let draft = drafts?.load() {
            sentAfterCheckinId = draft.sentAfterCheckinId
            jobId = draft.jobId
            answers = draft.answers
            step = draft.step
        }
        job.onStarted = { [weak self] id in
            self?.jobId = id
            self?.saveDraft()
        }
    }

    private func saveDraft() {
        guard resultMessage == nil else { return }
        drafts?.save(answers, step: step, sentAfterCheckinId: sentAfterCheckinId, jobId: jobId)
    }

    var steps: [CheckinStep] {
        CheckinFlow.steps(loggedSessions: adherence?.loggedSessions, plannedSessions: adherence?.plannedSessions)
    }
    var safeStep: Int { CheckinFlow.clampedStep(step, count: steps.count) }
    var currentStep: CheckinStep { steps[safeStep] }
    var isLastStep: Bool { safeStep == steps.count - 1 }
    var canAdvance: Bool { CheckinFlow.canAdvance(currentStep, answers) }

    /// The week's logged sessions couldn't be read (a 404 is an answer: nothing planned).
    private(set) var adherenceFailed = false

    func load() async {
        let api = client.api
        async let adherenceReq = loadResult { try await Self.fetchAdherence(api) }
        async let programsReq = loadResult { try await api.listPrograms().ok.body.json }
        async let latestReq = loadResult { try await Self.fetchLatest(api) }

        let fetchedAdherence = await adherenceReq
        if case .success(let value) = fetchedAdherence { adherence = value }
        adherenceFailed = adherence == nil && fetchedAdherence.failure != nil
        adherenceLoading = false
        let programs = await programsReq
        let latest = await latestReq
        switch (programs, latest) {
        case (.success(let programs), .success(let latest)):
            loadFailure = nil
            if let latest, !resuming, !isSending,
               CheckinSend.hasLanded(latestCheckinId: latest.id, sentAfterCheckinId: sentAfterCheckinId) {
                // Sent last time and answered while the app was away.
                await showLanded()
            }
            gate = Calibration.checkinGate(programs.map(Self.phaseRow), latestCheckinAt: latest?.submittedAt)
        default:
            if case .failure(let error) = programs { appLog.error("checkin: listPrograms failed: \(String(describing: error), privacy: .public)") }
            if gate == nil { loadFailure = programs.failure ?? latest.failure }
        }
    }

    func reloadAdherence() async {
        let api = client.api
        let fetched = await loadResult { try await Self.fetchAdherence(api) }
        if case .success(let value) = fetched {
            adherence = value
            adherenceFailed = false
        }
    }

    /// Mount only: picks up the job an earlier visit left running.
    func resumeIfNeeded() async {
        guard job.resumable != nil else { return }
        await finish { try await self.job.resume() }
        resuming = false
    }

    func submit() async {
        guard !isSending else { return }
        sendError = nil
        isChecking = true
        // A send whose answer got lost may well have been taken. The newest check-in on
        // the server tells: if it's newer than the one from before sending, it's this one.
        let latest: IntentSchemas.Checkin?
        do {
            let api = client.api
            latest = try await IntentAPIClient.live { try await Self.fetchLatest(api) }
        } catch {
            isChecking = false
            sendError = IntentFailure(error).checkinLine
            return
        }
        if CheckinSend.hasLanded(latestCheckinId: latest?.id, sentAfterCheckinId: sentAfterCheckinId) {
            await showLanded()
            isChecking = false
            return
        }
        isChecking = false
        // Written down before the answers leave the phone.
        sentAfterCheckinId = latest?.id ?? 0
        jobId = nil
        saveDraft()
        let a = answers
        let input = IntentSchemas.CheckinInput(
            energy: a.energy,
            sleep: a.sleep,
            soreness: a.soreness,
            hungerAppetite: a.hungerAppetite,
            // Only meaningful when the missed-session step was shown.
            // (`missedReason || null`: "" must go out as null, not the generated `_empty_` case.)
            missedSessionReason: a.missedReason.isEmpty
                ? nil : IntentSchemas.CheckinInput.MissedSessionReasonPayload(rawValue: a.missedReason),
            exerciseIssues: CheckinFlow.nullIfEmpty(a.exerciseIssues),
            wentWell: CheckinFlow.nullIfEmpty(a.wentWell),
            didntGoWell: CheckinFlow.nullIfEmpty(a.didntGoWell),
            sleepDecline: CheckinFlow.nullIfEmpty(a.sleepDecline),
            digestionIssues: CheckinFlow.nullIfEmpty(a.digestionIssues),
            notes: CheckinFlow.nullIfEmpty(a.notes)
        )
        await finish { try await self.job.run(input) }
    }

    private func finish(_ work: () async throws -> IntentSchemas.CheckinResult) async {
        do {
            let result = try await work()
            // The web invalidates the current-program query here; screens on iOS
            // reload when they appear.
            show(result.aiMessage)
        } catch {
            // Leaving mid-review isn't a failure: the job carries on and resumes next visit.
            sendError = job.error
        }
    }

    /// The check-in was taken without this phone hearing back. The review's message is
    /// still with its job; without the job's id, say that it went through.
    private func showLanded() async {
        var message: String?
        if let jobId { message = await job.message(jobId: jobId) }
        show(message ?? CheckinFlow.takenMessage)
    }

    /// The coach has answered: nothing left to keep.
    private func show(_ message: String) {
        resultMessage = message
        sendError = nil
        drafts?.clear()
    }

    // MARK: Requests (nil = the server has none; anything else that goes wrong throws)

    nonisolated private static func fetchAdherence(_ api: Client) async throws -> IntentSchemas.SessionAdherence? {
        switch try await api.getCheckinAdherence() {
        case .ok(let ok): return try ok.body.json
        case .notFound: return nil
        case .undocumented(let code, let payload):
            if code == 404 { return nil }
            throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    nonisolated private static func fetchLatest(_ api: Client) async throws -> IntentSchemas.Checkin? {
        switch try await api.getLatestCheckin() {
        case .ok(let ok): return try ok.body.json
        case .notFound: return nil
        case .undocumented(let code, let payload):
            if code == 404 { return nil }
            throw await IntentAPIError.undocumented(statusCode: code, payload)
        }
    }

    nonisolated private static func phaseRow(_ p: IntentSchemas.Program) -> PhaseRow {
        let phase = p.shortTermPhase?.rawValue
        return PhaseRow(shortTermPhase: (phase?.isEmpty ?? true) ? nil : phase, weekInPhase: p.weekInPhase,
                        generatedAt: p.generatedAt, aiGenerated: p.aiGenerated, startDate: p.startDate)
    }
}

// MARK: - Job runner

/// Port of hooks/useAiJob.ts for the check-in: start a server-side job, then poll it
/// every 2.5 s instead of holding one POST open for the minute a Claude call takes.
/// The job id is stored (UserDefaults, the web's localStorage key) so leaving the
/// screen or the app being killed mid-review doesn't lose it: the next visit resumes.
@MainActor
@Observable
final class CheckinJobRunner {
    struct StoredJob: Codable, Equatable {
        var jobId: String
        /// Epoch ms, as the web stores it.
        var startedAt: Double
        var startedDate: Date { Date(timeIntervalSince1970: startedAt / 1000) }
    }

    private(set) var isPending = false
    private(set) var error: String?
    /// Read once: whether an earlier visit left a job running.
    let resumable: StoredJob?
    /// The server took the answers and is reviewing them under this id.
    @ObservationIgnored var onStarted: ((String) -> Void)?

    @ObservationIgnored private let client: IntentAPIClient
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var wakeUp: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var napID = 0

    static let storageKey = "trainient-ai-job:checkin"

    /// - Parameters:
    ///   - defaults: where the job id is kept; nil disables resuming (mock mode, so one
    ///     CI screenshot can't leave a job behind for the next).
    init(client: IntentAPIClient, pollInterval: Duration = AiJobPolicy.pollInterval, defaults: UserDefaults? = .standard) {
        self.client = client
        self.pollInterval = pollInterval
        self.defaults = defaults
        resumable = Self.readStoredJob(defaults)
    }

    var isError: Bool { error != nil }

    func run(_ input: IntentSchemas.CheckinInput) async throws -> IntentSchemas.CheckinResult {
        isPending = true
        error = nil
        let jobId: String
        do {
            // A retry while a job is still running gets that job back (the server dedupes).
            switch try await client.api.startCheckinJob(body: .json(input)) {
            case .accepted(let ok): jobId = try ok.body.json.jobId
            case .badRequest:
                // The spec gives the 400 no body, so the server's own message ("Complete
                // onboarding first") can't be read; the web shows it when present.
                throw IntentAPIError.http(statusCode: 400, message: nil)
            case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
            }
        } catch {
            isPending = false
            self.error = Self.startFailure(error)
            throw error
        }
        let job = StoredJob(jobId: jobId, startedAt: (Date().timeIntervalSince1970 * 1000).rounded())
        writeStoredJob(job)
        onStarted?(jobId)
        let result = try await follow(job)
        writeStoredJob(nil)
        return result
    }

    /// The coach's message from a finished review, if the server still has it.
    func message(jobId: String) async -> String? {
        try? await client.api.getCheckinJob(path: .init(jobId: jobId)).ok.body.json.result?.aiMessage
    }

    /// Picks up the job an earlier visit left running. Only call when `resumable` is set.
    func resume() async throws -> IntentSchemas.CheckinResult {
        guard let resumable else { throw IntentAPIError.transport("No job to resume") }
        let result = try await follow(resumable, askFirst: true)
        writeStoredJob(nil)
        return result
    }

    /// The app came back to the foreground (or back online): poll now rather than
    /// waiting out the nap - timers freeze while a phone is locked.
    func wake() {
        wakeUp?.resume()
        wakeUp = nil
    }

    /// - Parameter askFirst: an earlier visit's job may be long done, so ask before napping.
    private func follow(_ job: StoredJob, askFirst: Bool = false) async throws -> IntentSchemas.CheckinResult {
        generation += 1
        let mine = generation
        isPending = true
        error = nil
        defer { if generation == mine { isPending = false } }
        do {
            var skipNap = askFirst
            while true {
                if !skipNap { try await nap() }
                skipNap = false
                let snapshot: IntentSchemas.CheckinJob
                do {
                    switch try await client.api.getCheckinJob(path: .init(jobId: job.jobId)) {
                    case .ok(let ok): snapshot = try ok.body.json
                    case .notFound: throw JobFailure(message: AiJobPolicy.checkinFailureMessage)
                    case .undocumented(let code, let payload):
                        throw await IntentAPIError.undocumented(statusCode: code, payload)
                    }
                } catch let failure as JobFailure {
                    throw failure
                } catch {
                    // Offline, a dropped connection, a cold function: none of these say
                    // anything about the job, so keep asking until the server's own
                    // timeout would have ended it.
                    if AiJobPolicy.hasGivenUp(startedAt: job.startedDate) {
                        throw JobFailure(message: AiJobPolicy.checkinFailureMessage)
                    }
                    continue
                }
                if snapshot.status == .succeeded, let result = snapshot.result { return result }
                if snapshot.status == .failed {
                    throw JobFailure(message: snapshot.error ?? AiJobPolicy.checkinFailureMessage)
                }
            }
        } catch is CancellationError {
            // Left the screen: the job carries on server-side and its id stays stored.
            throw CancellationError()
        } catch {
            writeStoredJob(nil)
            self.error = (error as? JobFailure)?.message ?? AiJobPolicy.checkinFailureMessage
            throw error
        }
    }

    /// Waits one poll interval, or less if `wake()` is called.
    private func nap() async throws {
        try Task.checkCancellation()
        let interval = pollInterval
        napID += 1
        let id = napID
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            wakeUp = continuation
            Task { [weak self] in
                try? await Task.sleep(for: interval)
                // A timer from an earlier nap (cut short by wake()) must not end this one.
                guard let self, self.napID == id else { return }
                self.wake()
            }
        }
        try Task.checkCancellation()
    }

    private struct JobFailure: Error { let message: String }

    private static func startFailure(_ error: any Error) -> String {
        if case .http(400, let message) = error as? IntentAPIError {
            return message ?? "Your check-in isn't open right now. Close it and try again."
        }
        return IntentFailure(error).checkinLine
    }

    // MARK: Storage

    private static func readStoredJob(_ defaults: UserDefaults?) -> StoredJob? {
        guard let data = defaults?.data(forKey: storageKey),
              let job = try? JSONDecoder().decode(StoredJob.self, from: data) else { return nil }
        return AiJobPolicy.isResumable(startedAt: job.startedDate) ? job : nil
    }

    private func writeStoredJob(_ job: StoredJob?) {
        guard let defaults else { return }
        if let job, let data = try? JSONEncoder().encode(job) {
            defaults.set(data, forKey: Self.storageKey)
        } else {
            defaults.removeObject(forKey: Self.storageKey)
        }
    }
}

import Foundation

// The finished workouts that still have to reach the server.
//
// Gyms are dead zones, so "Save and finish" writes the session here first and sends it
// second: the phone holds the workout until the server has it. An upload is a POST with
// no idempotency key, so a request that failed half-way may still have been saved. Every
// retry therefore asks the server what it has before sending again (`isOnServer`), which
// is Apple's own advice for non-idempotent requests (QA1941).

/// A finished session waiting to be uploaded.
public struct PendingWorkout: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// Exactly what was logged, frozen when the user finished.
    public var input: WorkoutLogInput
    /// Epoch ms of the finish.
    public var finishedAt: Double
    /// Uploads started so far.
    public var attempts: Int
    /// Epoch ms of the last upload that may have reached the server; nil when none could
    /// have. Written before the request goes out, so an app killed mid-request still
    /// knows it has to check.
    public var lastAttemptAt: Double?
    /// The server turned it down for good (a 4xx). It stays until the user decides.
    public var rejection: String?

    public init(id: String, input: WorkoutLogInput, finishedAt: Double, attempts: Int = 0,
                lastAttemptAt: Double? = nil, rejection: String? = nil) {
        self.id = id; self.input = input; self.finishedAt = finishedAt; self.attempts = attempts
        self.lastAttemptAt = lastAttemptAt; self.rejection = rejection
    }
}

/// The stored queue, one per user. Never expires: a workout leaves it when the server has
/// it, or when the user throws it away.
public struct WorkoutOutbox {
    public let store: KeyValueStore
    public var now: () -> Double

    public init(store: KeyValueStore, now: @escaping () -> Double = { (Date().timeIntervalSince1970 * 1000).rounded() }) {
        self.store = store
        self.now = now
    }

    public static func key(userId: String) -> String { "intent.workout-outbox.\(userId)" }

    /// Oldest first.
    public func pending(userId: String) -> [PendingWorkout] {
        guard let raw = store.string(forKey: Self.key(userId: userId)), let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([PendingWorkout].self, from: data)) ?? []
    }

    /// Nil when the phone refused to store it (full disk): the caller must not end the
    /// session then.
    public func add(_ input: WorkoutLogInput, userId: String, id: String = UUID().uuidString) -> PendingWorkout? {
        let item = PendingWorkout(id: id, input: input, finishedAt: now())
        write(pending(userId: userId) + [item], userId: userId)
        return pending(userId: userId).contains { $0.id == id } ? item : nil
    }

    public func update(_ item: PendingWorkout, userId: String) {
        var items = pending(userId: userId)
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i] = item
        write(items, userId: userId)
    }

    public func remove(id: String, userId: String) {
        write(pending(userId: userId).filter { $0.id != id }, userId: userId)
    }

    public func removeAll(userId: String) {
        store.removeValue(forKey: Self.key(userId: userId))
    }

    private func write(_ items: [PendingWorkout], userId: String) {
        guard !items.isEmpty else { return removeAll(userId: userId) }
        guard let data = try? JSONEncoder().encode(items), let json = String(data: data, encoding: .utf8) else { return }
        store.set(json, forKey: Self.key(userId: userId))
    }
}

/// When to send, when to ask first, and what an answer means.
public enum WorkoutUpload {
    /// After an upload that may have landed, the server gets this long to finish writing it
    /// before it's asked whether it has it.
    public static let settleMs: Double = 15_000
    /// The server replaces the submitted duration with "now - startedAt" once the two differ
    /// by more than 60 s. An upload later than this leaves `startedAt` out, so a workout
    /// uploaded the next morning isn't saved as a 14-hour session.
    public static let lateMs: Double = 45_000

    /// The body to send now.
    public static func body(_ item: PendingWorkout, now: Double) -> WorkoutLogInput {
        var input = item.input
        if input.durationSeconds != nil, now - item.finishedAt > lateMs { input.startedAt = nil }
        return input
    }

    /// Whether the server already has this workout, from its newest logs.
    public static func isOnServer(_ item: PendingWorkout, logs: [WorkoutLog]) -> Bool {
        logs.contains { isSame(item.input, $0) }
    }

    static func isSame(_ input: WorkoutLogInput, _ log: WorkoutLog) -> Bool {
        guard log.date == input.date, log.dayNumber == input.dayNumber else { return false }
        if let sent = input.startedAt, let saved = log.startedAt { return instant(sent) == instant(saved) }
        // Uploaded late (without its start time), or a session that never had one.
        guard log.startedAt == nil || input.startedAt == nil else { return false }
        return log.durationSeconds == input.durationSeconds && content(log.exercisesLogged) == content(input.exercisesLogged)
    }

    private static func instant(_ iso: String) -> Double {
        let ms = JSDate.parse(iso, TimeZone(secondsFromGMT: 0)!)
        return ms.isFinite ? ms.rounded() : -1
    }

    /// The logged numbers only: the server may add defaults around them.
    private static func content(_ exercises: [LoggedExercise]) -> [String] {
        exercises.map { ex in
            let sets = ex.sets.map { "\($0.weight)/\($0.reps ?? 0)/\($0.repsLeft ?? 0)/\($0.repsRight ?? 0)/\($0.completed)" }
            return "\(ex.name)|\(ex.completedRounds ?? 0)|\(sets.joined(separator: ","))"
        }
    }

    /// The session still open on this phone was already finished: the app was closed
    /// between storing the workout and clearing the draft. Resuming it would log it twice.
    public static func isFinished(startedAt: Double?, pending: [PendingWorkout]) -> Bool {
        guard let startedAt, startedAt > 0 else { return false }
        return pending.contains { $0.input.startedAt.map(instant) == startedAt.rounded() }
    }

    /// What a refusal means. Nil status: no answer at all.
    public enum Verdict: Sendable, Equatable { case retry, rejected }

    public static func verdict(status: Int?) -> Verdict {
        guard let status else { return .retry }
        switch status {
        // Signed out, consent screens, timeouts and limits all pass; the workout is fine.
        case 401, 403, 408, 425, 429: return .retry
        case 400..<500: return .rejected
        default: return .retry
        }
    }

    /// Why the server turned a workout down, in the coach's words. A calibration session is
    /// only taken during the first week, so one uploaded after the first check-in is refused
    /// however often it's sent: the user has to hear that, not "try again".
    public static func refusal(_ reason: String?) -> String {
        reason?.contains("calibration phase") == true
            ? "Your first week is already wrapped up, so I can't add this session to it."
            : "I couldn't save this one."
    }

    /// Seconds until the next automatic try while the app is open.
    public static func retryDelay(attempts: Int) -> Double {
        let delays: [Double] = [15, 30, 60, 120, 300]
        return delays[min(max(attempts - 1, 0), delays.count - 1)]
    }

    /// The quiet line above the tab bar; nil with nothing waiting.
    public static func statusLine(_ pending: [PendingWorkout]) -> String? {
        let rejected = pending.filter { $0.rejection != nil }.count
        if rejected > 0 { return "\(count(rejected)) couldn't be saved" }
        return pending.isEmpty ? nil : "\(count(pending.count)) waiting to upload"
    }

    private static func count(_ n: Int) -> String { n == 1 ? "1 workout" : "\(n) workouts" }
}

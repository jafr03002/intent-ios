import Foundation

// The finished workouts that still have to reach the server.
//
// Gyms are dead zones, so "Save and finish" writes the session here first and sends it
// second: the phone holds the workout until the server has it. A request that failed
// half-way may still have been saved, so each one carries the workout's id: the server
// saves an id once and answers a repeat with the row it has. App versions before that
// sent no id. A workout one of them tried to send is looked up first (`isOnServer`).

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
    /// Every upload that may have landed carried the id. Nil in what older versions stored.
    public var sentWithId: Bool?

    public init(id: String, input: WorkoutLogInput, finishedAt: Double, attempts: Int = 0,
                lastAttemptAt: Double? = nil, rejection: String? = nil, sentWithId: Bool? = nil) {
        self.id = id; self.input = input; self.finishedAt = finishedAt; self.attempts = attempts
        self.lastAttemptAt = lastAttemptAt; self.rejection = rejection; self.sentWithId = sentWithId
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

    /// The body to send, the same on every try. The server works out the length, the
    /// training week and the first-week check from `finishedAt`, not from the upload.
    public static func body(_ item: PendingWorkout) -> WorkoutLogInput {
        var input = item.input
        // Stored by a version that didn't cap it yet: one over a day was refused for good.
        input.durationSeconds = input.durationSeconds.map(SetEditing.storableDuration)
        input.clientId = item.id
        input.finishedAt = JSDate.isoString(item.finishedAt)
        return input
    }

    /// Whether to ask the server for this workout before sending it: only when an older
    /// app version may have uploaded it without its id, which the server can't match.
    public static func mustLookFirst(_ item: PendingWorkout) -> Bool {
        item.lastAttemptAt != nil && item.sentWithId != true
    }

    /// Whether the server already has this workout, from its newest logs.
    public static func isOnServer(_ item: PendingWorkout, logs: [WorkoutLog]) -> Bool {
        logs.contains { isSame(item.input, $0) }
    }

    static func isSame(_ input: WorkoutLogInput, _ log: WorkoutLog) -> Bool {
        guard log.date == input.date, log.dayNumber == input.dayNumber else { return false }
        if let sent = input.startedAt, let saved = log.startedAt { return instant(sent) == instant(saved) }
        // Uploaded late by an older app version (without its start time), or a session
        // that never had one.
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

    /// Why the server turned a workout down, in the coach's words. A calibration session
    /// may arrive late, but it has to be finished before the first check-in, and the user
    /// still has to be in AI mode. Otherwise it's refused however often it's sent: the user
    /// has to hear that, not "try again".
    public static func refusal(_ reason: String?) -> String {
        reason?.contains("calibration phase") == true
            ? "I can only add a first-week session if you finished it before your first check-in and you're still in AI mode."
            : "I couldn't save this one."
    }

    /// The Review dialog for refused workouts. Its Delete removes every refused one, so
    /// with more than one it says so instead of "the workout".
    public struct ReviewWords: Sendable, Equatable {
        public var title: String
        public var delete: String
        public var keep: String
        public var message: String
    }

    public static func reviewWords(_ pending: [PendingWorkout]) -> ReviewWords {
        let reasons = pending.compactMap(\.rejection)
        guard reasons.count > 1 else {
            return ReviewWords(title: "This workout couldn't be saved", delete: "Delete the workout", keep: "Keep it for later",
                               message: "\(refusal(reasons.first)) It's still on your phone, and it stays there until you delete it.")
        }
        let n = reasons.count
        let why = reasons.contains { $0.contains("calibration phase") }
            ? refusal(reasons.first { $0.contains("calibration phase") })
            : "I couldn't save them."
        return ReviewWords(title: "\(n) workouts couldn't be saved", delete: "Delete all \(n) workouts", keep: "Keep them for later",
                           message: "\(why) They're still on your phone, and they stay there until you delete them.")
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

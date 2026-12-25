import Foundation

// Check-in answers kept on the phone while they're being filled in, so a dropped
// connection, a closed screen or a killed app never costs the user what they typed.
// Cleared once the coach has answered.

/// A half-filled (or sent, not yet confirmed) check-in.
public struct CheckinDraft<Answers: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var answers: Answers
    /// The question the user was on.
    public var step: Int
    /// Epoch ms of the last change.
    public var savedAt: Double
    /// Set before the answers are sent: the newest check-in the server had then (0 = none).
    /// A different one afterwards means the send went through, even if its answer got lost.
    public var sentAfterCheckinId: Int?
    /// The server's review job for these answers, to ask it for the result later on.
    public var jobId: String?

    public init(answers: Answers, step: Int, savedAt: Double, sentAfterCheckinId: Int? = nil, jobId: String? = nil) {
        self.answers = answers; self.step = step; self.savedAt = savedAt
        self.sentAfterCheckinId = sentAfterCheckinId; self.jobId = jobId
    }

    /// Whether the server took the answers this draft was sent with.
    public func hasLanded(latestCheckinId: Int?) -> Bool {
        CheckinSend.hasLanded(latestCheckinId: latestCheckinId, sentAfterCheckinId: sentAfterCheckinId)
    }
}

public enum CheckinSend {
    /// Ids only go up, so a newer one than before sending is the one that was sent. (Newer,
    /// not just different: a saved copy of the latest check-in can be the older one.)
    public static func hasLanded(latestCheckinId: Int?, sentAfterCheckinId: Int?) -> Bool {
        guard let sentAfterCheckinId else { return false }
        return (latestCheckinId ?? 0) > sentAfterCheckinId
    }
}

public struct CheckinDraftStore<Answers: Codable & Sendable & Equatable> {
    public let store: KeyValueStore
    public let key: String
    public var now: () -> Double

    /// A weekly check-in is open for four days, so a draft older than that belongs to a
    /// window that has closed.
    public static var maxAgeMs: Double { 4 * 24 * 60 * 60 * 1000 }

    public init(store: KeyValueStore, kind: CheckinDraftKind, userId: String,
                now: @escaping () -> Double = { (Date().timeIntervalSince1970 * 1000).rounded() }) {
        self.store = store
        self.key = "intent.checkin-draft.\(kind.rawValue).\(userId)"
        self.now = now
    }

    public func load() -> CheckinDraft<Answers>? {
        guard let raw = store.string(forKey: key), let data = raw.data(using: .utf8),
              let draft = try? JSONDecoder().decode(CheckinDraft<Answers>.self, from: data) else { return nil }
        guard now() - draft.savedAt <= Self.maxAgeMs else {
            clear()
            return nil
        }
        return draft
    }

    public func save(_ answers: Answers, step: Int, sentAfterCheckinId: Int? = nil, jobId: String? = nil) {
        let draft = CheckinDraft(answers: answers, step: step, savedAt: now(), sentAfterCheckinId: sentAfterCheckinId, jobId: jobId)
        guard let data = try? JSONEncoder().encode(draft), let json = String(data: data, encoding: .utf8) else { return }
        store.set(json, forKey: key)
    }

    public func clear() { store.removeValue(forKey: key) }
}

/// Which form a draft belongs to.
public enum CheckinDraftKind: String, Sendable { case weekly, first }

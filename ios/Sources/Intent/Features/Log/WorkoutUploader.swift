import Foundation
import IntentAPI
import IntentCore
import Observation
import UIKit

/// Gets finished workouts to the server, however long that takes.
///
/// "Save and finish" stores the workout on the phone (`WorkoutOutbox`) and then sends it
/// from here. Whatever happens next (no signal, a timeout, the app being closed) the
/// workout stays in the outbox until the server has it; it's tried again on launch, on
/// return to the app, when the network comes back, and every few minutes in between.
///
/// It's never saved twice: every try carries the workout's id, and the server saves an id
/// once. Only a workout that an older app version tried to send without one is looked up
/// on the server first (`WorkoutUpload.mustLookFirst`).
@MainActor
@Observable
final class WorkoutUploader {
    enum Outcome: Equatable {
        /// The server has it.
        case uploaded
        /// Safe on the phone; it goes up by itself.
        case waiting
        /// The server turned it down (its reason, for the log only).
        case rejected(String)
    }

    private(set) var pending: [PendingWorkout] = []
    private(set) var isUploading = false
    /// Bumped when a workout that had been waiting reaches the server, so screens reload.
    private(set) var landed = 0

    @ObservationIgnored private let outbox: WorkoutOutbox
    @ObservationIgnored private var api: IntentAPIClient?
    @ObservationIgnored private var userId: String?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// Being waited for by `finish`, which tells the user itself.
    @ObservationIgnored private var awaited: Set<String> = []
    /// While the account is being deleted nothing goes up, not even a planned retry.
    @ObservationIgnored private var paused = false

    init(store: KeyValueStore) {
        outbox = WorkoutOutbox(store: store)
    }

    /// Once the user is known: find what an earlier launch left waiting (`flush` sends it).
    func start(api: IntentAPIClient, userId: String) {
        self.api = api
        self.userId = userId
        reload()
    }

    /// Before the account is deleted: no new try starts, and the one under way (if any)
    /// has ended, so no workout reaches the server after its data was deleted.
    func pause() async {
        paused = true
        retry?.cancel()
        let clock = ContinuousClock()
        // A POST gives up after 30 s, so this never waits longer than one try.
        let deadline = clock.now + .seconds(35)
        while isUploading, clock.now < deadline {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { break }
        }
    }

    /// The deletion didn't go through: the account is still there, and so are its workouts.
    func resume() {
        paused = false
        flush()
    }

    /// Stores a finished workout and gives the upload `patience` to succeed while the
    /// finish sheet shows "Saving". Nil: the phone couldn't store it, so nothing was sent.
    func finish(_ input: WorkoutLogInput, patience: Duration = .seconds(8)) async -> Outcome? {
        guard let userId, let item = outbox.add(input, userId: userId) else { return nil }
        awaited.insert(item.id)
        defer { awaited.remove(item.id) }
        reload()
        flush()
        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while clock.now < deadline {
            guard let current = pending.first(where: { $0.id == item.id }) else { return .uploaded }
            if let reason = current.rejection {
                // Refused on the spot: the session is still open, so it goes back there.
                discard(item.id)
                return .rejected(reason)
            }
            // The try is over and it's still here: no point in holding the user.
            if !isUploading { return .waiting }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { break }
        }
        return pending.contains { $0.id == item.id } ? .waiting : .uploaded
    }

    /// Takes a workout out of the outbox without uploading it.
    func discard(_ id: String) {
        guard let userId else { return }
        outbox.remove(id: id, userId: userId)
        reload()
    }

    /// "Try again": rejected workouts get another go as well.
    func retryAll() {
        guard let userId else { return }
        for var item in pending where item.rejection != nil {
            item.rejection = nil
            outbox.update(item, userId: userId)
        }
        reload()
        flush()
    }

    /// Sends everything that's waiting, one at a time. Safe to call at any moment.
    func flush() {
        guard !isUploading, !paused, let api, let userId, pending.contains(where: { $0.rejection == nil }) else { return }
        retry?.cancel()
        isUploading = true
        Task {
            await BackgroundTime.run("Upload workout") {
                var tried: Set<String> = []
                // Re-read each round: a workout finished meanwhile joins the queue.
                while !self.paused {
                    let queue = self.pending.filter { $0.rejection == nil && !tried.contains($0.id) }
                    // The rest needn't wait behind one that has to be looked up first.
                    guard let item = queue.first(where: { !WorkoutUpload.mustLookFirst($0) }) ?? queue.first else { break }
                    tried.insert(item.id)
                    await self.upload(item, api: api, userId: userId)
                    self.reload()
                }
            }
            isUploading = false
            scheduleRetry()
        }
    }

    // MARK: One upload

    private func upload(_ original: PendingWorkout, api: IntentAPIClient, userId: String) async {
        var item = original
        if WorkoutUpload.mustLookFirst(item), let last = item.lastAttemptAt {
            // That try may have been saved without us hearing about it. Give the server
            // time to finish it, then look before sending again.
            let wait = WorkoutUpload.settleMs - (logNowMs() - last)
            if wait > 0 { try? await Task.sleep(for: .milliseconds(Int(wait))) }
            guard let logs = try? await IntentAPIClient.live({ try await LogAPI.history(api.api, limit: 30) }) else { return }
            if WorkoutUpload.isOnServer(item, logs: logs) {
                await uploaded(item, api: api, userId: userId)
                return
            }
        }
        // Nothing without an id is on the server or on its way there: from here the id
        // is enough.
        item.sentWithId = true
        item.attempts += 1
        // Written down before the request leaves: an app killed half-way still knows the id went along.
        item.lastAttemptAt = logNowMs()
        outbox.update(item, userId: userId)
        do {
            try await LogAPI.saveWorkout(api.api, WorkoutUpload.body(item))
            await uploaded(item, api: api, userId: userId)
        } catch {
            appLog.error("workout upload failed: \(String(describing: error), privacy: .public)")
            if case .http(let status, let message) = IntentAPIError.from(error),
               WorkoutUpload.verdict(status: status) == .rejected {
                item.rejection = message ?? "HTTP \(status)"
            }
            item.lastAttemptAt = IntentAPIError.neverSent(error) ? original.lastAttemptAt : logNowMs()
            outbox.update(item, userId: userId)
        }
    }

    private func uploaded(_ item: PendingWorkout, api: IntentAPIClient, userId: String) async {
        outbox.remove(id: item.id, userId: userId)
        // FEAT-4: today's training reminder goes as soon as the session is saved.
        Task { await Reminders.shared.refreshSessions(api.api) }
        guard !awaited.contains(item.id) else { return }
        await api.invalidateCache()
        landed += 1
    }

    private func reload() {
        let next = userId.map(outbox.pending) ?? []
        if next != pending { pending = next }
    }

    private func scheduleRetry() {
        retry?.cancel()
        guard !paused, let attempts = pending.filter({ $0.rejection == nil }).map(\.attempts).min() else { return }
        retry = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(WorkoutUpload.retryDelay(attempts: attempts)))) != nil else { return }
            self?.flush()
        }
    }
}

/// Asks iOS for the half minute or so it allows after the app leaves the screen, so an
/// upload started by "Save and finish" isn't cut off by locking the phone.
@MainActor
enum BackgroundTime {
    static func run(_ name: String, _ work: () async -> Void) async {
        let token = Token()
        token.id = UIApplication.shared.beginBackgroundTask(withName: name) { token.end() }
        await work()
        token.end()
    }

    @MainActor
    private final class Token {
        var id = UIBackgroundTaskIdentifier.invalid

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
}

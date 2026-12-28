import Foundation
import Testing
@testable import IntentCore

/// What the phone keeps until the server has it: finished workouts and check-in answers.
@Suite struct WorkoutOutboxTests {
    private let started = 1_793_600_000_000.0
    private var finished: Double { started + 3_600_000 }

    private func input(weight: Double = 80, startedAt: Double?) -> WorkoutLogInput {
        let logs = [DraftExercise(name: "Bench Press", muscle: "Chest",
                                  sets: [DraftSet(setNumber: 1, weight: weight, reps: 8, completed: true)],
                                  targetSets: 1, targetReps: "6-8")]
        return SetEditing.buildWorkoutLogInput(logs: logs, activeDay: nil, programWeekNumber: 3, startedAt: startedAt,
                                               now: finished, isCalibration: false, note: "Busy gym")
    }

    /// The server's row for an input: `startedAt` as sent, defaults added.
    private func saved(_ i: WorkoutLogInput) -> WorkoutLog {
        WorkoutLog(id: 9, date: i.date, dayNumber: i.dayNumber, weekNumber: 4, dayLabel: i.dayLabel,
                   exercisesLogged: i.exercisesLogged, notes: i.notes, startedAt: i.startedAt,
                   durationSeconds: i.durationSeconds)
    }

    @Test func aFinishedWorkoutSurvivesARelaunch() {
        let disk = InMemoryKeyValueStore()
        let finished = self.finished
        let outbox = WorkoutOutbox(store: disk, now: { finished })
        let item = outbox.add(input(startedAt: started), userId: "u1", id: "a")
        #expect(item?.finishedAt == finished)
        // A new launch reads it back, whole, however long ago it was.
        let later = WorkoutOutbox(store: disk, now: { finished + 40 * 86_400_000 })
        #expect(later.pending(userId: "u1").first == item)
        #expect(later.pending(userId: "u1").count == 1)
        #expect(later.pending(userId: "someone-else").isEmpty)
        later.remove(id: "a", userId: "u1")
        #expect(later.pending(userId: "u1").isEmpty)
        #expect(disk.allValues.isEmpty)
    }

    @Test func aPhoneThatCannotStoreItSaysSo() {
        let outbox = WorkoutOutbox(store: InMemoryKeyValueStore(refusesWrites: true))
        #expect(outbox.add(input(startedAt: started), userId: "u1") == nil)
    }

    @Test func itemsUpdateInPlace() throws {
        let outbox = WorkoutOutbox(store: InMemoryKeyValueStore())
        var a = try #require(outbox.add(input(startedAt: started), userId: "u", id: "a"))
        _ = outbox.add(input(weight: 90, startedAt: started + 1), userId: "u", id: "b")
        a.attempts = 2
        a.rejection = "no"
        outbox.update(a, userId: "u")
        #expect(outbox.pending(userId: "u").map(\.attempts) == [2, 0])
        // An item already removed stays removed.
        outbox.remove(id: "a", userId: "u")
        outbox.update(a, userId: "u")
        #expect(outbox.pending(userId: "u").map(\.id) == ["b"])
    }

    /// The request timed out after the server saved it: the retry must see it's there.
    @Test func aWorkoutThatLandedIsRecognised() {
        let i = input(startedAt: started)
        let item = PendingWorkout(id: "a", input: i, finishedAt: finished)
        #expect(WorkoutUpload.isOnServer(item, logs: [saved(i)]))
        // Another session of the same program day, the same date.
        var other = saved(i)
        other.startedAt = JSDate.isoString(started - 7_200_000)
        #expect(!WorkoutUpload.isOnServer(item, logs: [other]))
        var otherDay = saved(i)
        otherDay.dayNumber = 3
        #expect(!WorkoutUpload.isOnServer(item, logs: [otherDay]))
        #expect(!WorkoutUpload.isOnServer(item, logs: []))
    }

    /// Uploaded late by an older app version, so without its start time: matched by
    /// duration and what was lifted.
    @Test func anOlderVersionsLateUploadIsRecognisedToo() {
        let item = PendingWorkout(id: "a", input: input(startedAt: started), finishedAt: finished)
        var sent = item.input
        sent.startedAt = nil
        #expect(sent.durationSeconds == 3600)
        #expect(WorkoutUpload.isOnServer(item, logs: [saved(sent)]))
        var heavier = saved(sent)
        heavier.exercisesLogged[0].sets[0].weight = 82.5
        #expect(!WorkoutUpload.isOnServer(item, logs: [heavier]))
        var longer = saved(sent)
        longer.durationSeconds = 3700
        #expect(!WorkoutUpload.isOnServer(item, logs: [longer]))
    }

    /// However late and however often: the same id, the real start and the real finish.
    @Test func everyTrySendsTheSameBody() {
        var item = PendingWorkout(id: "7E0C2B1A-0000-4000-8000-000000000001", input: input(startedAt: started),
                                  finishedAt: finished)
        let first = WorkoutUpload.body(item)
        #expect(first.clientId == item.id)
        #expect(first.finishedAt == JSDate.isoString(finished))
        #expect(first.startedAt == JSDate.isoString(started))
        #expect(first.durationSeconds == 3600)
        #expect(first.date == item.input.date)
        item.attempts = 4
        item.lastAttemptAt = finished + 40 * 86_400_000
        #expect(WorkoutUpload.body(item) == first)
    }

    /// Trained Monday evening, Finish tapped Tuesday evening (a draft with sets is kept a
    /// week): the length goes up as a day, the server's limit, never as 25 hours, which
    /// got the workout refused on every try.
    @Test func aSessionFinishedTheNextDayStillFitsTheServer() {
        let logs = [DraftExercise(name: "Bench Press", muscle: "Chest",
                                  sets: [DraftSet(setNumber: 1, weight: 80, reps: 8, completed: true)],
                                  targetSets: 1, targetReps: "6-8")]
        let late = SetEditing.buildWorkoutLogInput(logs: logs, activeDay: nil, programWeekNumber: 3, startedAt: started,
                                                   now: started + 25 * 3_600_000, isCalibration: false, note: nil)
        #expect(late.durationSeconds == 86_400)
        #expect(late.startedAt == JSDate.isoString(started))
        // A clock set back after the start never sends a negative length either.
        let backwards = SetEditing.buildWorkoutLogInput(logs: logs, activeDay: nil, programWeekNumber: 3, startedAt: started,
                                                        now: started - 60_000, isCalibration: false, note: nil)
        #expect(backwards.durationSeconds == 0)
        // One an older version stored uncapped goes up capped.
        var stored = input(startedAt: started)
        stored.durationSeconds = 90_000
        let item = PendingWorkout(id: "7E0C2B1A-0000-4000-8000-000000000002", input: stored,
                                  finishedAt: started + 25 * 3_600_000)
        #expect(WorkoutUpload.body(item).durationSeconds == 86_400)
    }

    /// The id a workout gets has to pass the server's pattern, `^[A-Za-z0-9-]{8,64}$`.
    @Test func theIdSuitsTheServer() throws {
        let item = try #require(WorkoutOutbox(store: InMemoryKeyValueStore()).add(input(startedAt: started), userId: "u"))
        #expect(item.id.wholeMatch(of: /[A-Za-z0-9-]{8,64}/) != nil)
    }

    @Test func onlyAnOlderVersionsTryIsLookedUpFirst() {
        var item = PendingWorkout(id: "a", input: input(startedAt: started), finishedAt: finished)
        #expect(!WorkoutUpload.mustLookFirst(item))
        item.lastAttemptAt = finished
        #expect(WorkoutUpload.mustLookFirst(item))
        item.sentWithId = true
        #expect(!WorkoutUpload.mustLookFirst(item))
    }

    /// What the previous app version left on the phone still reads, and is looked up first.
    @Test func anOlderVersionsQueueStillReads() throws {
        let disk = InMemoryKeyValueStore()
        disk.set("""
        [{"id":"a","finishedAt":1793603600000,"attempts":1,"lastAttemptAt":1793603601000,
          "input":{"date":"2026-11-02","dayNumber":1,"weekNumber":3,"exercisesLogged":[],"loggingMode":"full",
                   "startedAt":"2026-11-02T07:33:20.000Z","durationSeconds":3600}}]
        """, forKey: WorkoutOutbox.key(userId: "u"))
        let item = try #require(WorkoutOutbox(store: disk).pending(userId: "u").first)
        #expect(WorkoutUpload.mustLookFirst(item))
        #expect(WorkoutUpload.body(item).clientId == "a")
    }

    /// The app was closed between storing the workout and clearing the session.
    @Test func aFinishedSessionIsNotResumed() {
        let pending = [PendingWorkout(id: "a", input: input(startedAt: started), finishedAt: finished)]
        #expect(WorkoutUpload.isFinished(startedAt: started, pending: pending))
        #expect(!WorkoutUpload.isFinished(startedAt: started + 1000, pending: pending))
        #expect(!WorkoutUpload.isFinished(startedAt: nil, pending: pending))
        #expect(!WorkoutUpload.isFinished(startedAt: started, pending: []))
    }

    @Test func onlyARealRefusalStopsTheRetries() {
        #expect(WorkoutUpload.verdict(status: nil) == .retry)
        for status in [401, 403, 408, 429, 500, 502, 503, 504] {
            #expect(WorkoutUpload.verdict(status: status) == .retry, "\(status)")
        }
        for status in [400, 404, 413, 422] {
            #expect(WorkoutUpload.verdict(status: status) == .rejected, "\(status)")
        }
        #expect([0, 1, 2, 3, 4, 5, 9].map(WorkoutUpload.retryDelay) == [15, 15, 30, 60, 120, 300, 300])
    }

    /// A calibration session finished after the first check-in: the server refuses it for
    /// good. It stays on the phone, and the user is told why.
    @Test func aRefusedWorkoutStaysOnThePhone() throws {
        let disk = InMemoryKeyValueStore()
        var item = try #require(WorkoutOutbox(store: disk).add(input(startedAt: started), userId: "u", id: "a"))
        #expect(WorkoutUpload.verdict(status: 400) == .rejected)
        // The server's words (POST /workouts).
        item.rejection = "Calibration sessions can only be logged during the calibration phase"
        WorkoutOutbox(store: disk).update(item, userId: "u")
        let later = WorkoutOutbox(store: disk).pending(userId: "u")
        #expect(later == [item])
        #expect(later.first?.input.exercisesLogged.first?.sets.first?.weight == 80)
        #expect(WorkoutUpload.statusLine(later) == "1 workout couldn't be saved")
        #expect(WorkoutUpload.refusal(later.first?.rejection) == "I can only add a first-week session if you finished it before your first check-in and you're still in AI mode.")
        #expect(WorkoutUpload.refusal("Invalid date") == "I couldn't save this one.")
        #expect(WorkoutUpload.refusal(nil) == "I couldn't save this one.")
    }

    @Test func statusLine() {
        let item = PendingWorkout(id: "a", input: input(startedAt: started), finishedAt: finished)
        var refused = item
        refused.rejection = "Invalid date"
        #expect(WorkoutUpload.statusLine([]) == nil)
        #expect(WorkoutUpload.statusLine([item]) == "1 workout waiting to upload")
        #expect(WorkoutUpload.statusLine([item, item]) == "2 workouts waiting to upload")
        #expect(WorkoutUpload.statusLine([item, refused]) == "1 workout couldn't be saved")
    }

    /// Review's Delete removes every refused workout, so its words count them.
    @Test func reviewSaysHowManyItDeletes() {
        let waiting = PendingWorkout(id: "a", input: input(startedAt: started), finishedAt: finished)
        var refused = waiting
        refused.id = "b"
        refused.rejection = "Invalid date"
        let one = WorkoutUpload.reviewWords([waiting, refused])
        #expect(one.title == "This workout couldn't be saved")
        #expect(one.delete == "Delete the workout")
        #expect(one.message == "I couldn't save this one. It's still on your phone, and it stays there until you delete it.")
        var second = refused
        second.id = "c"
        second.rejection = "Calibration sessions can only be logged during the calibration phase"
        let two = WorkoutUpload.reviewWords([waiting, refused, second])
        #expect(two.title == "2 workouts couldn't be saved")
        #expect(two.delete == "Delete all 2 workouts")
        #expect(two.keep == "Keep them for later")
        #expect(two.message.hasPrefix("I can only add a first-week session"))
        #expect(two.message.hasSuffix("They're still on your phone, and they stay there until you delete them."))
    }
}

@Suite struct CheckinDraftTests {
    @Test func answersSurviveARelaunch() {
        let disk = InMemoryKeyValueStore()
        var answers = CheckinAnswers()
        answers.energy = 4
        answers.notes = "Slept badly on Tuesday"
        CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "u", now: { 1000 }).save(answers, step: 6)
        let later = CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "u", now: { 5000 })
        #expect(later.load()?.answers == answers)
        #expect(later.load()?.step == 6)
        // Neither another account nor the other form sees them.
        #expect(CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "v").load() == nil)
        #expect(CheckinDraftStore<FirstCheckinAnswers>(store: disk, kind: .first, userId: "u").load() == nil)
        later.clear()
        #expect(disk.allValues.isEmpty)
    }

    @Test func aClosedWindowsDraftIsDropped() {
        let disk = InMemoryKeyValueStore()
        let day = 86_400_000.0
        CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "u", now: { 0 }).save(CheckinAnswers(), step: 1)
        #expect(CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "u", now: { 3.9 * day }).load() != nil)
        #expect(CheckinDraftStore<CheckinAnswers>(store: disk, kind: .weekly, userId: "u", now: { 4.1 * day }).load() == nil)
        #expect(disk.allValues.isEmpty)
    }

    @Test func aSendThatLandedIsRecognised() {
        let neverSent = CheckinDraft(answers: CheckinAnswers(), step: 0, savedAt: 0)
        #expect(!neverSent.hasLanded(latestCheckinId: 31))
        let sent = CheckinDraft(answers: CheckinAnswers(), step: 0, savedAt: 0, sentAfterCheckinId: 31)
        #expect(!sent.hasLanded(latestCheckinId: 31))
        #expect(sent.hasLanded(latestCheckinId: 32))
        let first = CheckinDraft(answers: CheckinAnswers(), step: 0, savedAt: 0, sentAfterCheckinId: 0)
        #expect(!first.hasLanded(latestCheckinId: nil))
        #expect(first.hasLanded(latestCheckinId: 1))
    }
}

@Suite struct LocalFileStoreTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("intent-store-\(UUID().uuidString)", isDirectory: true)

    @Test func readsBackWhatItWrote() {
        let store = LocalFileStore(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(store.string(forKey: "a:b/c") == nil)
        store.set("å 1", forKey: "a:b/c")
        #expect(store.string(forKey: "a:b/c") == "å 1")
        store.set("2", forKey: "a:b/c")
        store.set("3", forKey: "other")
        #expect(LocalFileStore(directory: folder).string(forKey: "a:b/c") == "2")
        store.removeValue(forKey: "a:b/c")
        #expect(store.string(forKey: "a:b/c") == nil)
        #expect(store.string(forKey: "other") == "3")
    }

    @Test func deletingAnAccountLeavesOthersAlone() {
        let store = LocalFileStore(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        store.set("1", forKey: WorkoutOutbox.key(userId: "user_1"))
        store.set("2", forKey: "intent.checkin-draft.weekly.user_1")
        store.set("3", forKey: WorkoutOutbox.key(userId: "user_2"))
        store.removeValues(containing: "user_1")
        #expect(store.string(forKey: WorkoutOutbox.key(userId: "user_1")) == nil)
        #expect(store.string(forKey: "intent.checkin-draft.weekly.user_1") == nil)
        #expect(store.string(forKey: WorkoutOutbox.key(userId: "user_2")) == "3")
        store.removeValues(containing: "")
        #expect(store.string(forKey: WorkoutOutbox.key(userId: "user_2")) == "3")
    }
}

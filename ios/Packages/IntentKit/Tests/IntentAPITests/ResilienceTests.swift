import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HTTPTypes
import OpenAPIRuntime
import Testing
@testable import IntentAPI

/// A transport whose answers are scripted per call: a status, an error, or a delay.
final class ScriptedTransport: ClientTransport, @unchecked Sendable {
    enum Step: Sendable {
        case answer(Int, String)
        case fail(URLError.Code)
        case slow(Duration, Int, String)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var _calls: [String] = []
    var calls: [String] { lock.withLock { _calls } }

    /// The last step repeats.
    init(_ steps: [Step]) { self.steps = steps }

    func set(_ steps: [Step]) { lock.withLock { self.steps = steps } }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        let step = lock.withLock {
            _calls.append(operationID)
            return steps.count > 1 ? steps.removeFirst() : steps[0]
        }
        switch step {
        case .fail(let code): throw URLError(code)
        case .answer(let status, let json): return Self.json(status, json)
        case .slow(let wait, let status, let json):
            try await Task.sleep(for: wait)
            return Self.json(status, json)
        }
    }

    private static func json(_ status: Int, _ text: String) -> (HTTPResponse, HTTPBody?) {
        var fields = HTTPFields()
        fields[.contentType] = "application/json"
        return (HTTPResponse(status: .init(code: status), headerFields: fields), HTTPBody(text))
    }
}

/// Slow and dropped connections: what's retried, what's answered from the phone, and what
/// is never repeated.
@Suite struct ResilienceTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("intent-reads-\(UUID().uuidString)", isDirectory: true)

    private static func stats(_ logged: Int) -> String {
        #"{"currentWeek":3,"totalLogged":\#(logged),"lastSessionDate":null,"streakDays":0}"#
    }

    private func client(_ transport: ScriptedTransport, user: String? = "u1", ttl: Duration = .zero,
                        patience: Duration = .seconds(5)) async -> IntentAPIClient {
        let client = IntentAPIClient(tokenProvider: { "tok" }, transport: transport, cacheTTL: ttl,
                                     savedReads: SavedReads(root: folder), patience: patience)
        if let user { await client.useSavedReads(for: user) }
        return client
    }

    private func logged(_ client: IntentAPIClient) async throws -> Int {
        try await client.api.getWorkoutStats().ok.body.json.totalLogged
    }

    // MARK: Timeouts

    @Test func dictationWaitsLongerThanOtherWrites() async throws {
        let reads = ScriptedTransport([.answer(200, "{}")])
        let writes = ScriptedTransport([.answer(200, "{}")])
        let slow = ScriptedTransport([.answer(200, "{}")])
        let split = SplitTransport(reads: reads, writes: writes, slowWrites: slow)
        let url = URL(string: "https://example.com")!
        _ = try await split.send(HTTPRequest(method: .post, scheme: "https", authority: "example.com", path: "/nutrition/dictation"),
                                 body: nil, baseURL: url, operationID: "dictateNutrition")
        _ = try await split.send(HTTPRequest(method: .post, scheme: "https", authority: "example.com", path: "/workouts"),
                                 body: nil, baseURL: url, operationID: "createWorkout")
        _ = try await split.send(HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: "/workouts/stats"),
                                 body: nil, baseURL: url, operationID: "getWorkoutStats")
        #expect(slow.calls == ["dictateNutrition"])
        #expect(writes.calls == ["createWorkout"])
        #expect(reads.calls == ["getWorkoutStats"])
        // The server tries for up to 45 s (DICTATION_PLAN), and the phone must outlast it.
        #expect(IntentAPIClient.slowWriteTimeout >= 55)
    }

    // MARK: Retries

    @Test func aReadThatHitABlipGoesOutAgain() async throws {
        let transport = ScriptedTransport([.fail(.networkConnectionLost), .answer(503, "{}"), .answer(200, Self.stats(4))])
        #expect(try await logged(client(transport)) == 4)
        #expect(transport.calls.count == 3)
    }

    @Test func aWriteIsNeverRepeated() async throws {
        for step in [ScriptedTransport.Step.fail(.networkConnectionLost), .fail(.timedOut), .answer(503, "{}")] {
            let transport = ScriptedTransport([step])
            _ = try? await client(transport).api.updateProfile(body: .json(.init(name: "A")))
            #expect(transport.calls.count == 1)
        }
    }

    @Test func offlineAndTimeoutsAreNotRetried() async throws {
        for code in [URLError.Code.notConnectedToInternet, .timedOut] {
            let transport = ScriptedTransport([.fail(code)])
            _ = try? await client(transport).api.getWorkoutStats()
            #expect(transport.calls.count == 1)
        }
    }

    // MARK: Saved copies

    @Test func offlineShowsTheLastGoodAnswer() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(12))])
        let client = await client(transport)
        #expect(try await logged(client) == 12)
        #expect(await client.connection.savedSince == nil)

        transport.set([.fail(.notConnectedToInternet)])
        #expect(try await logged(client) == 12)
        #expect(await client.connection.savedSince != nil)

        // A new launch reads the same folder.
        let relaunched = await self.client(ScriptedTransport([.answer(500, #"{"error":"boom"}"#)]))
        #expect(try await logged(relaunched) == 12)

        // Back online: live again, and the line goes away.
        transport.set([.answer(200, Self.stats(13))])
        #expect(try await logged(client) == 13)
        #expect(await client.connection.savedSince == nil)
    }

    /// "No program yet" is an answer too: offline it must not turn into an error.
    @Test func anEmptyAnswerIsRemembered() async throws {
        let transport = ScriptedTransport([.answer(404, #"{"error":"No program"}"#)])
        let client = await client(transport)
        guard case .notFound = try await client.api.getCurrentProgram() else { Issue.record("expected 404"); return }
        transport.set([.fail(.notConnectedToInternet)])
        guard case .notFound = try await client.api.getCurrentProgram() else { Issue.record("expected the saved 404"); return }
    }

    @Test func aSavedCopyIsNotMistakenForAFreshOne() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(1))])
        let client = await client(transport, ttl: .seconds(60))
        _ = try await logged(client)
        await client.invalidateCache()
        transport.set([.fail(.notConnectedToInternet)])
        #expect(try await logged(client) == 1)
        // Not kept in memory: the next read goes to the server.
        transport.set([.answer(200, Self.stats(2))])
        #expect(try await logged(client) == 2)
    }

    /// "Did my workout arrive?" can't be answered from this phone.
    @Test func aLiveQuestionIsNeverAnsweredFromThePhone() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(1))])
        let client = await client(transport, ttl: .seconds(60))
        _ = try await logged(client)
        transport.set([.answer(200, Self.stats(2))])
        #expect(try await IntentAPIClient.live { try await client.api.getWorkoutStats().ok.body.json.totalLogged } == 2)
        transport.set([.fail(.notConnectedToInternet)])
        await #expect(throws: (any Error).self) {
            try await IntentAPIClient.live { try await client.api.getWorkoutStats() }
        }
    }

    @Test func aRefusedSignInIsNotPaperedOver() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(1))])
        let client = await client(transport)
        _ = try await logged(client)
        transport.set([.answer(401, #"{"error":"Unauthorized"}"#)])
        #expect(await failure { _ = try await client.api.getWorkoutStats().ok.body.json } == .signedOut)
        #expect(await client.connection.isSessionExpired)
    }

    @Test func anotherUserNeverSeesThem() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(7))])
        let first = await client(transport)
        _ = try await logged(first)
        transport.set([.fail(.notConnectedToInternet)])
        await first.useSavedReads(for: "u2")
        await #expect(throws: (any Error).self) { try await logged(first) }
        // Switching accounts erased the first one's copies.
        await first.useSavedReads(for: "u1")
        await #expect(throws: (any Error).self) { try await logged(first) }
    }

    @Test func signingOutErasesThem() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(7))])
        let client = await client(transport)
        _ = try await logged(client)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        await client.useSavedReads(for: nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        transport.set([.fail(.notConnectedToInternet)])
        await #expect(throws: (any Error).self) { try await logged(client) }
    }

    // MARK: Slow

    @Test func aSlowReadShowsTheSavedCopyThenTheAnswer() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(1))])
        let client = await client(transport, ttl: .seconds(60), patience: .milliseconds(50))
        _ = try await logged(client)
        await client.invalidateCache()

        transport.set([.slow(.milliseconds(400), 200, Self.stats(2))])
        let start = ContinuousClock().now
        #expect(try await logged(client) == 1)
        #expect(ContinuousClock().now - start < .milliseconds(300))
        #expect(await client.connection.refreshToken == 0)

        // The answer lands: screens are told once, and reloading costs no request.
        for _ in 0..<100 where await client.connection.refreshToken == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await client.connection.refreshToken == 1)
        let calls = transport.calls.count
        #expect(try await logged(client) == 2)
        #expect(transport.calls.count == calls)
    }

    /// A write that happened while the slow read was out: its answer may be older.
    @Test func aLateAnswerOlderThanAWriteIsNotKept() async throws {
        let transport = ScriptedTransport([.answer(200, Self.stats(1))])
        let client = await client(transport, ttl: .seconds(60), patience: .milliseconds(20))
        _ = try await logged(client)
        await client.invalidateCache()
        transport.set([.slow(.milliseconds(200), 200, Self.stats(1))])
        _ = try await logged(client)
        await client.invalidateCache()
        try await Task.sleep(for: .milliseconds(400))
        transport.set([.answer(200, Self.stats(2))])
        #expect(try await logged(client) == 2)
        #expect(await client.connection.refreshToken == 0)
    }

    @Test func withNothingSavedItWaits() async throws {
        let transport = ScriptedTransport([.slow(.milliseconds(120), 200, Self.stats(5))])
        #expect(try await logged(client(transport, patience: .milliseconds(20))) == 5)
    }

    // MARK: Status

    @Test @MainActor func screensReloadWhenTheNetworkReturns() {
        let status = ConnectionStatus()
        status.pathChanged(isSatisfied: false)
        #expect(status.isOffline)
        // Nothing failed meanwhile: nothing to reload.
        status.pathChanged(isSatisfied: true)
        #expect(status.refreshToken == 0)
        status.pathChanged(isSatisfied: false)
        status.note(.failed)
        status.pathChanged(isSatisfied: true)
        #expect(status.refreshToken == 1)
        #expect(!status.isOffline)
    }

    // MARK: Words

    @Test func failuresAreSaidInPlainWords() async throws {
        #expect(IntentFailure(URLError(.notConnectedToInternet)).kind == .offline)
        #expect(IntentFailure(URLError(.networkConnectionLost)).kind == .offline)
        #expect(IntentFailure(URLError(.timedOut)).kind == .slow)
        #expect(IntentFailure(IntentAPIError.unauthorized).kind == .signedOut)
        #expect(IntentFailure(IntentAPIError.http(statusCode: 500, message: "TypeError: x is undefined")).kind == .server)
        let limit = IntentFailure(IntentAPIError.http(statusCode: 429, message: "Used up."))
        #expect(limit.kind == .limit && limit.message == "Used up." && !limit.canRetry)
        #expect(IntentFailure(IntentTokenUnavailable(underlying: URLError(.notConnectedToInternet))).kind == .offline)
        #expect(IntentFailure(IntentTokenUnavailable(underlying: CancellationError())).kind == .signedOut)

        // Through the generated client, as screens get them.
        let transport = ScriptedTransport([.fail(.notConnectedToInternet)])
        do {
            _ = try await client(transport, user: nil).api.getWorkoutStats()
            Issue.record("expected a failure")
        } catch {
            #expect(IntentFailure(error).kind == .offline)
            #expect(IntentAPIError.neverSent(error))
        }
        // No code, status or type name ever reaches the user.
        for kind in [IntentFailure.Kind.offline, .slow, .server, .signedOut, .limit] {
            let failure = IntentFailure(kind)
            for text in [failure.title, failure.message, failure.short] {
                #expect(!text.contains("HTTP") && !text.contains("Error") && !text.isEmpty)
            }
        }
    }

    @Test func aTimedOutWriteMayHaveLanded() {
        #expect(!IntentAPIError.neverSent(URLError(.timedOut)))
        #expect(!IntentAPIError.neverSent(URLError(.networkConnectionLost)))
        #expect(IntentAPIError.neverSent(URLError(.cannotFindHost)))
    }

    /// What a screen reading this way would tell its user.
    private func failure(_ read: () async throws -> Void) async -> IntentFailure.Kind? {
        do { try await read(); return nil } catch { return IntentFailure(error).kind }
    }

    // MARK: Mock faults

    @Test func faultScenarios() async throws {
        #expect(MockFault.parse("offline").fault == .offline)
        #expect(MockFault.parse("ai-limit+checkin") == (.aiLimit, "checkin"))
        #expect(MockFault.parse("dashboard-firstvisit") == (nil, "dashboard-firstvisit"))

        func mock(_ scenario: String) -> IntentAPIClient {
            IntentAPIClient(transport: FixtureTransport(scenario: scenario, latency: .zero), savedReads: SavedReads(root: folder))
        }
        await #expect(throws: (any Error).self) { try await mock("offline").api.getProfile() }
        #expect(await mock("offline").connection.isOffline)

        let saved = mock("offline-saved")
        #expect(try await saved.api.getProfile().ok.body.json.name == "Alex")
        #expect(await saved.connection.savedSince != nil)
        await #expect(throws: (any Error).self) { try await saved.api.updateProfile(body: .json(.init(name: "B"))) }

        #expect(await failure { _ = try await mock("server-error").api.getProfile().ok.body.json } == .server)
        #expect(await failure { _ = try await mock("expired").api.getProfile().ok.body.json } == .signedOut)
        #expect(await failure { _ = try await mock("offline").api.getProfile().ok.body.json } == .offline)

        let limited = mock("ai-limit+checkin").api
        #expect(try await limited.listPrograms().ok.body.json.count == 4)
        let input = IntentSchemas.CheckinInput(energy: 4, sleep: 3, soreness: "moderate", hungerAppetite: 4)
        guard case .undocumented(let code, let payload) = try await limited.startCheckinJob(body: .json(input)) else {
            Issue.record("expected 429"); return
        }
        #expect(await IntentAPIError.undocumented(statusCode: code, payload).aiLimitMessage == MockFault.aiLimitMessage)
    }
}

import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing
@testable import IntentAPI

/// A `ClientTransport` that records requests and answers with canned JSON.
final class MockTransport: ClientTransport, @unchecked Sendable {
    struct Recorded: Sendable {
        var request: HTTPRequest
        var baseURL: URL
        var operationID: String
    }

    private let lock = NSLock()
    private var _recorded: [Recorded] = []
    private let respond: @Sendable (String) -> (Int, String)

    var recorded: [Recorded] { lock.withLock { _recorded } }

    init(respond: @escaping @Sendable (_ operationID: String) -> (status: Int, json: String)) {
        self.respond = respond
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        lock.withLock { _recorded.append(.init(request: request, baseURL: baseURL, operationID: operationID)) }
        let (status, json) = respond(operationID)
        var fields = HTTPFields()
        fields[.contentType] = "application/json; charset=utf-8"
        return (HTTPResponse(status: .init(code: status), headerFields: fields), HTTPBody(json))
    }
}

@Suite struct IntentAPITests {
    // MARK: Auth middleware

    @Test func addsBearerTokenToAuthenticatedOperations() async throws {
        let transport = MockTransport { _ in (200, #"{"currentWeek":3,"totalLogged":12,"lastSessionDate":null,"streakDays":0}"#) }
        let client = IntentAPIClient(environment: .production, tokenProvider: { "tok_123" }, transport: transport)

        _ = try await client.api.getWorkoutStats()

        let sent = try #require(transport.recorded.first)
        #expect(sent.operationID == "getWorkoutStats")
        #expect(sent.request.headerFields[.authorization] == "Bearer tok_123")
        #expect(sent.request.path == "/workouts/stats")
        #expect(sent.baseURL.absoluteString == "https://trainient-api-server.vercel.app/api")
        // The server opens check-ins on the user's own day from this.
        #expect(sent.request.headerFields[TimeZoneMiddleware.field] == TimeZone.current.identifier)
    }

    @Test func sendsTheTimeZoneItIsGiven() async throws {
        let middleware = TimeZoneMiddleware(zone: { TimeZone(identifier: "Pacific/Auckland")! })
        let request = HTTPRequest(method: .get, scheme: "https", authority: "x", path: "/checkins/due")
        let seen = try await middleware.intercept(request, body: nil, baseURL: URL(string: "https://x")!,
                                                  operationID: "getCheckinDue") { request, _, _ in
            (HTTPResponse(status: .ok, headerFields: [TimeZoneMiddleware.field: request.headerFields[TimeZoneMiddleware.field] ?? ""]), nil)
        }
        #expect(seen.0.headerFields[TimeZoneMiddleware.field] == "Pacific/Auckland")
    }

    @Test func noHeaderWhenSignedOutOrUnauthenticatedOperation() async throws {
        let transport = MockTransport { op in
            op == "healthCheck"
                ? (200, #"{"status":"ok"}"#)
                : (200, #"{"currentWeek":1,"totalLogged":0,"lastSessionDate":null,"streakDays":0}"#)
        }
        let signedOut = IntentAPIClient(tokenProvider: { nil }, transport: transport)
        _ = try await signedOut.api.getWorkoutStats()

        // healthCheck is `security: []`: the token provider is never consulted.
        let throwing = IntentAPIClient(tokenProvider: { throw CancellationError() }, transport: transport)
        let probe = await throwing.probeHealth()

        #expect(transport.recorded.allSatisfy { $0.request.headerFields[.authorization] == nil })
        #expect(probe.isHealthy)
    }

    // MARK: Decoding real response shapes

    @Test func decodesHealthz() async throws {
        let transport = MockTransport { _ in (200, #"{"status":"ok"}"#) }
        let probe = await IntentAPIClient(transport: transport).probeHealth()
        #expect(probe.statusCode == 200)
        #expect(probe.status == "ok")
        #expect(probe.error == nil)
    }

    @Test func decodesWorkoutStats() async throws {
        let transport = MockTransport { _ in (200, #"{"currentWeek":3,"totalLogged":12,"lastSessionDate":"2026-10-30","streakDays":2}"#) }
        let stats = try await IntentAPIClient(transport: transport).api.getWorkoutStats().ok.body.json
        #expect(stats == IntentSchemas.WorkoutStats(currentWeek: 3, totalLogged: 12, lastSessionDate: "2026-10-30", streakDays: 2))
    }

    /// The server's "not in the first week" payload. `feedbackSummary`, `latest` and
    /// `formContext` are `oneOf [$ref, null]` in the spec, which the generator only
    /// keeps thanks to ios/scripts/openapi-preprocess.py.
    @Test func decodesFirstCheckInStatusWithNullableRefs() async throws {
        let json = """
        {"inFirstWeek":false,"available":false,"blockedReason":"not_in_first_week","startDate":null,
         "dayOfProgram":null,"opensOn":null,"sessions":[],"feedbackSummary":null,"latest":null,"formContext":null}
        """
        let transport = MockTransport { _ in (200, json) }
        let status = try await IntentAPIClient(transport: transport).api.getFirstCheckInStatus().ok.body.json
        #expect(status.inFirstWeek == false)
        #expect(status.blockedReason == .notInFirstWeek)
        #expect(status.formContext == nil)
        #expect(status.latest == nil)
        #expect(status.sessions.isEmpty)
    }

    // MARK: Errors

    @Test func mapsUndocumentedStatuses() async throws {
        // A write hands the status to its caller.
        let transport = MockTransport { _ in (401, #"{"error":"Unauthorized"}"#) }
        let client = IntentAPIClient(transport: transport)
        let output = try await client.api.updateProfile(body: .json(.init(name: "A")))
        guard case .undocumented(let code, let payload) = output else {
            Issue.record("expected undocumented, got \(output)")
            return
        }
        #expect(await IntentAPIError.undocumented(statusCode: code, payload) == .unauthorized)

        // A read throws it, so `getX().ok.body.json` says what went wrong.
        func readError(_ client: IntentAPIClient) async -> IntentAPIError? {
            do { _ = try await client.api.getWorkoutStats().ok.body.json; return nil } catch { return .from(error) }
        }
        #expect(await readError(client) == .unauthorized)

        let failing = MockTransport { _ in (500, #"{"error":"Internal server error"}"#) }
        #expect(await readError(IntentAPIClient(transport: failing))
            == .http(statusCode: 500, message: "Internal server error"))
        let probe = await IntentAPIClient(transport: failing).probeHealth()
        #expect(probe.statusCode == 500)
        #expect(probe.error == .http(statusCode: 500, message: "Internal server error"))
    }

    // MARK: Response cache

    private static let statsJSON = #"{"currentWeek":3,"totalLogged":12,"lastSessionDate":null,"streakDays":0}"#

    @Test func repeatedReadsComeFromTheCache() async throws {
        let transport = MockTransport { _ in (200, Self.statsJSON) }
        let client = IntentAPIClient(tokenProvider: { "tok" }, transport: transport)

        let first = try await client.api.getWorkoutStats().ok.body.json
        let second = try await client.api.getWorkoutStats().ok.body.json

        #expect(first == second)
        #expect(transport.recorded.count == 1)
    }

    @Test func aWriteClearsTheCache() async throws {
        let transport = MockTransport { _ in (200, Self.statsJSON) }
        let client = IntentAPIClient(tokenProvider: { "tok" }, transport: transport)

        _ = try await client.api.getWorkoutStats().ok.body.json
        let before = await client.writeGeneration()
        // The body doesn't decode as a profile; only the request matters here.
        _ = try? await client.api.updateProfile(body: .json(.init(name: "A")))
        _ = try await client.api.getWorkoutStats().ok.body.json

        #expect(transport.recorded.map(\.operationID) == ["getWorkoutStats", "updateProfile", "getWorkoutStats"])
        #expect(await client.writeGeneration() != before)
    }

    @Test func zeroTTLAndErrorsAreNotReused() async throws {
        let transport = MockTransport { _ in (200, Self.statsJSON) }
        let uncached = IntentAPIClient(transport: transport, cacheTTL: .zero)
        _ = try await uncached.api.getWorkoutStats()
        _ = try await uncached.api.getWorkoutStats()
        #expect(transport.recorded.count == 2)

        let failing = MockTransport { _ in (500, #"{"error":"boom"}"#) }
        let client = IntentAPIClient(transport: failing)
        _ = try? await client.api.getWorkoutStats()
        _ = try? await client.api.getWorkoutStats()
        #expect(failing.recorded.count == 2)
    }

    // MARK: Environment + dates

    @Test func environmentBaseURLs() {
        #expect(IntentEnvironment.production.baseURL.absoluteString == "https://trainient-api-server.vercel.app/api")
        #expect(IntentEnvironment.local(URL(string: "http://192.168.1.20:8080")!).baseURL.absoluteString == "http://192.168.1.20:8080/api")
        #expect(IntentEnvironment.custom(URL(string: "https://example.test/api")!).baseURL.absoluteString == "https://example.test/api")
    }

    @Test func datesMatchJavaScriptISOStrings() throws {
        let transcoder = ServerDateTranscoder()
        let date = try transcoder.decode("2026-11-01T20:54:29.123Z")
        #expect(try transcoder.encode(date) == "2026-11-01T20:54:29.123Z")
        #expect(try transcoder.decode("2026-11-01T20:54:29Z").timeIntervalSince1970 == 1_793_566_469)
    }
}

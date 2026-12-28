import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenAPIRuntime
import OpenAPIURLSession

/// Generated schema types, e.g. `IntentSchemas.WorkoutStats`.
public typealias IntentSchemas = Components.Schemas

/// The app's entry point to the Express API.
///
/// `api` is the generated client (one method per operationId in lib/api-spec/openapi.yaml):
///
///     let intent = IntentAPIClient(environment: .production, tokenProvider: { try await auth.sessionToken() })
///     switch try await intent.api.getWorkoutStats() {
///     case .ok(let ok): let stats = try ok.body.json
///     case .undocumented(let code, let payload): throw await IntentAPIError.undocumented(statusCode: code, payload)
///     }
public struct IntentAPIClient: Sendable {
    public let environment: IntentEnvironment
    public let api: Client
    /// Short-lived memory of read answers, shared by every screen (see ResponseCache).
    private let cache: ResponseCache
    /// The last good answers on disk, for when the server can't be reached.
    private let saved: SavedReads
    /// Offline, showing saved data, signed out: for the shell's status line.
    public let connection: ConnectionStatus

    public var baseURL: URL { environment.baseURL }

    @TaskLocal static var wantsLiveAnswer = false

    /// Runs `work` with every read going to the server: no memory, no saved copy. For
    /// questions where an old answer is worse than none ("did my workout arrive?").
    public static func live<T: Sendable>(_ work: @Sendable () async throws -> T) async rethrows -> T {
        try await $wantsLiveAnswer.withValue(true) { try await work() }
    }

    /// - Parameters:
    ///   - tokenProvider: the Clerk session token, nil when signed out.
    ///   - transport: override for tests (a mock `ClientTransport`); defaults to URLSession.
    ///   - timeout: per-request timeout in seconds. AI generation runs as polled jobs, so
    ///     no single request should take long.
    ///   - cacheTTL: how long a read's answer is reused (see ResponseCache). `.zero` turns
    ///     reuse off; identical reads in flight are shared either way. Any write through
    ///     `api` clears the cache.
    ///   - savedReads: where the last good answers are kept for offline use. Off until
    ///     `useSavedReads(for:)` says whose they are.
    ///   - patience: how long a read may take before its saved copy is shown instead.
    ///   - onConsentRequired: called when any answer is the server's 403
    ///     `consent_required` (see ConsentRequiredMiddleware).
    public init(
        environment: IntentEnvironment = .production,
        tokenProvider: @escaping IntentTokenProvider = { nil },
        transport: (any ClientTransport)? = nil,
        timeout: TimeInterval = 30,
        cacheTTL: Duration = .seconds(60),
        savedReads: SavedReads = .standard(),
        patience: Duration = .seconds(5),
        onConsentRequired: (@Sendable () async -> Void)? = nil
    ) {
        self.environment = environment
        let cache = ResponseCache(ttl: cacheTTL)
        self.cache = cache
        self.saved = savedReads
        let isMockOffline = [.offline, .offlineSaved].contains((transport as? FixtureTransport)?.fault)
        let connection = ConnectionStatus(mockOffline: isMockOffline)
        self.connection = connection
        // Reads: 20 s without a byte is a dead connection to someone watching a skeleton.
        // Dictation: the server may ask the AI for 45 s, so the phone waits 60.
        let network = transport ?? SplitTransport(
            reads: Self.urlSessionTransport(timeout: min(timeout, 20)),
            writes: Self.urlSessionTransport(timeout: timeout),
            slowWrites: Self.urlSessionTransport(timeout: max(timeout, Self.slowWriteTimeout)))
        self.api = Client(
            serverURL: environment.baseURL,
            configuration: Configuration(dateTranscoder: ServerDateTranscoder()),
            transport: SavedReadsTransport(
                next: RetryTransport(next: MiddlewareTransport(
                    middleware: BearerTokenMiddleware(tokenProvider: tokenProvider), next: network)),
                saved: savedReads, patience: patience,
                late: LateAnswers(cache: cache, status: connection)),
            // The cache first, so a hit skips the token lookup as well as the network.
            middlewares: [ResponseCacheMiddleware(cache: cache), ConnectionMiddleware(status: connection)]
                + (onConsentRequired.map { [ConsentRequiredMiddleware(onConsentRequired: $0)] } ?? [])
                + [TimeZoneMiddleware()]
        )
    }

    /// Whose reads to keep on this phone for offline use. Nil when signed out or after the
    /// account is deleted: everything saved is erased.
    public func useSavedReads(for userId: String?) async {
        await saved.use(userId: userId)
    }

    /// Drops every cached read, so the next ones go to the server. Writes through `api`
    /// do this themselves; call it after a write made outside the generated client, when
    /// the signed-in user changes, and for an explicit pull-to-refresh.
    public func invalidateCache() async {
        await cache.invalidate()
    }

    /// Changes with every write through this client (and every `invalidateCache`).
    /// A screen that keeps its data across visits compares it with the value from its
    /// last load: unchanged means nothing was written since, so what it shows is still
    /// current enough to show at once while it refreshes.
    public func writeGeneration() async -> Int {
        await cache.generation
    }

    /// How long the phone waits on dictation (see SplitTransport.slowOperations).
    public static let slowWriteTimeout: TimeInterval = 60

    private static func urlSessionTransport(timeout: TimeInterval) -> URLSessionTransport {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSessionTransport(configuration: .init(session: URLSession(configuration: config)))
    }

    // MARK: - Health

    /// Result of `GET /healthz` (no auth). Never throws, so a debug screen can show any outcome.
    public struct HealthProbe: Sendable {
        public var baseURL: URL
        /// HTTP status, nil when there was no response.
        public var statusCode: Int?
        /// `status` from the body (`"ok"`) on a 200.
        public var status: String?
        public var latency: Duration
        public var error: IntentAPIError?

        public var isHealthy: Bool { statusCode == 200 && status == "ok" }
    }

    public func probeHealth() async -> HealthProbe {
        let clock = ContinuousClock()
        let start = clock.now
        var probe = HealthProbe(baseURL: baseURL, latency: .zero)
        do {
            switch try await api.healthCheck() {
            case .ok(let ok):
                probe.statusCode = 200
                probe.status = try ok.body.json.status
            case .undocumented(let code, let payload):
                probe.statusCode = code
                probe.error = await IntentAPIError.undocumented(statusCode: code, payload)
            }
        } catch {
            let mapped = IntentAPIError.from(error)
            if case .http(let code, _) = mapped { probe.statusCode = code }
            probe.error = mapped
        }
        probe.latency = clock.now - start
        return probe
    }
}

/// ISO 8601 dates the way the server reads and writes them: JavaScript's
/// `toISOString()` (`2026-11-01T20:54:29.123Z`). Decoding also accepts no fractional
/// seconds. Only `format: date-time` fields use this (today just
/// `WorkoutLogInput.startedAt`); `format: date` fields stay `String` ("YYYY-MM-DD").
struct ServerDateTranscoder: DateTranscoder {
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()

    func encode(_ date: Date) throws -> String { Self.fractional.format(date) }

    func decode(_ string: String) throws -> Date {
        if let date = try? Self.fractional.parse(string) { return date }
        return try Self.whole.parse(string)
    }
}

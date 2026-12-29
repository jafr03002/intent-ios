import Foundation
import HTTPTypes
import OpenAPIRuntime

/// A short-lived, in-memory cache for the API's read endpoints, shared by every
/// screen through the one `IntentAPIClient`.
///
/// Screens each fetch what they show on appear, so the same reads go out again and
/// again: the launch gate, the dashboard and the Start button all ask for the profile
/// at once; the calendar and the logger re-read the 200 workouts the dashboard just
/// loaded; every tab switch rebuilds its screen and refetches. This answers those
/// from memory:
///
/// - **Coalescing**: identical GETs in flight at the same time share one request.
/// - **Short TTL**: a 200 answer is reused for `ttl` (60s in the app), keyed by method,
///   base URL and path including the query.
/// - **Freshness after writes**: any other operation (POST/PATCH/PUT/DELETE, and the
///   polled job reads, which watch server-side changes land) clears the cache both
///   before it is sent and after it answers, so nothing read after a write can be
///   older than the write. A read that was in flight across a write is never stored.
///   Code that writes outside the generated client calls `IntentAPIClient.invalidateCache()`.
actor ResponseCache {
    /// Read endpoints whose answers only change when this user writes something
    /// (or with the date, which is in the query where it matters).
    /// Not here on purpose: the job polls (`get*Job`), which must always hit the server.
    static let cacheableOperations: Set<String> = [
        "getProfile",
        "getCurrentProgram",
        "listPrograms",
        "listWorkouts",
        "getRecentWorkouts",
        "getWorkoutStats",
        "getSessionDurationStats",
        "getWorkoutsByDayLabel",
        "listCheckins",
        "getLatestCheckin",
        "getCheckinAdherence",
        "getFirstCheckInStatus",
        "getVolumeProgress",
        "getStrengthProgress",
        "getPersonalRecords",
        "getMuscleVolumeBreakdown",
        "listTrackedExercises",
        "listExerciseGuides",
        "getTodaysBodyweight",
        "getBodyweightProgress",
        "getGoalProgress",
        "getDailyLogsWeek",
        "getNutritionDay",
        "getCalendarColors",
        "getSubscription",
    ]

    /// Operations that neither use nor clear the cache.
    static let neutralOperations: Set<String> = ["healthCheck"]

    /// Largest body read into memory (far above any real answer; the generated client
    /// buffers JSON bodies whole anyway).
    static let maxBodyBytes = 16 * 1024 * 1024

    struct Entry: Sendable {
        var response: HTTPResponse
        var body: Data?
        var storedAt: ContinuousClock.Instant

        var output: (HTTPResponse, HTTPBody?) { (response, body.map { HTTPBody($0) }) }
    }

    enum Lookup: Sendable {
        /// A fresh cached answer.
        case hit(Entry)
        /// Another caller fetched it while this one waited; nil when that fetch failed
        /// (or the cache was cleared meanwhile), so this caller must send its own.
        case shared(Entry?)
        /// This caller fetches it and must call `finish` with the flight id, always.
        case lead(Int)
    }

    private struct Flight {
        var id: Int
        var waiters: [CheckedContinuation<Entry?, Never>] = []
    }

    /// Zero: nothing is reused, identical reads in flight are still shared.
    let ttl: Duration
    /// Bumped by every `invalidate`, i.e. every write: lets a screen that keeps its
    /// data across visits tell whether anything was written since it loaded.
    private(set) var generation = 0
    private var entries: [String: Entry] = [:]
    private var inFlight: [String: Flight] = [:]
    private var nextFlightID = 0

    init(ttl: Duration) {
        self.ttl = ttl
    }

    func lookup(_ key: String) async -> Lookup {
        if let entry = entries[key] {
            if ContinuousClock().now - entry.storedAt < ttl { return .hit(entry) }
            entries[key] = nil
        }
        if inFlight[key] != nil {
            let shared = await withCheckedContinuation { (continuation: CheckedContinuation<Entry?, Never>) in
                self.addWaiter(key, continuation)
            }
            return .shared(shared)
        }
        nextFlightID += 1
        inFlight[key] = Flight(id: nextFlightID)
        return .lead(nextFlightID)
    }

    private func addWaiter(_ key: String, _ continuation: CheckedContinuation<Entry?, Never>) {
        if inFlight[key] != nil {
            inFlight[key]?.waiters.append(continuation)
        } else {
            continuation.resume(returning: nil)
        }
    }

    /// Ends a flight: hands the answer to everyone waiting on it, and keeps a 200.
    /// A flight cleared by `invalidate` meanwhile is ignored (its answer may predate a write).
    /// An answer from this phone's saved reads is shared but not kept: the next screen
    /// should try the server again.
    func finish(_ key: String, flight id: Int, entry: Entry?) {
        guard let flight = inFlight[key], flight.id == id else { return }
        inFlight[key] = nil
        if let entry, entry.response.intentSavedAt == nil { keep(key, entry) }
        for waiter in flight.waiters { waiter.resume(returning: entry) }
    }

    /// An answer that arrived after its screen was shown a saved copy. False when a write
    /// happened meanwhile, so it may already be out of date.
    func keepLate(_ key: String, response: HTTPResponse, body: Data?, generation: Int) -> Bool {
        guard generation == self.generation else { return false }
        keep(key, Entry(response: response, body: body, storedAt: ContinuousClock().now))
        return true
    }

    private func keep(_ key: String, _ entry: Entry) {
        guard entry.response.status.code == 200, ttl > .zero else { return }
        if entries.count >= 128 { pruneExpired() }
        entries[key] = entry
    }

    static func key(_ request: HTTPRequest, baseURL: URL, operationID: String) -> String {
        "\(operationID) \(baseURL.absoluteString)\(request.path ?? "")"
    }

    /// Forgets everything. Waiters on an in-flight read are released to send their own.
    func invalidate() {
        generation += 1
        entries.removeAll()
        let flights = inFlight
        inFlight.removeAll()
        for flight in flights.values {
            for waiter in flight.waiters { waiter.resume(returning: nil) }
        }
    }

    private func pruneExpired() {
        let now = ContinuousClock().now
        entries = entries.filter { now - $0.value.storedAt < ttl }
        if entries.count >= 128 { entries.removeAll() }
    }
}

/// Puts `ResponseCache` in front of the transport. Installed first, so a cache hit
/// never waits on the auth token either.
struct ResponseCacheMiddleware: ClientMiddleware {
    let cache: ResponseCache

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if ResponseCache.neutralOperations.contains(operationID) {
            return try await next(request, body, baseURL)
        }
        guard request.method == .get, ResponseCache.cacheableOperations.contains(operationID) else {
            // A write (or a job poll): nothing cached may outlive it.
            await cache.invalidate()
            do {
                let result = try await next(request, body, baseURL)
                await cache.invalidate()
                return result
            } catch {
                await cache.invalidate()
                throw error
            }
        }

        // A caller that has to know what the server holds right now.
        if IntentAPIClient.wantsLiveAnswer { return try await next(request, body, baseURL) }

        let key = ResponseCache.key(request, baseURL: baseURL, operationID: operationID)
        switch await cache.lookup(key) {
        case .hit(let entry):
            return entry.output
        case .shared(let entry):
            if let entry { return entry.output }
            return try await next(request, body, baseURL)
        case .lead(let flight):
            do {
                let (response, responseBody) = try await next(request, body, baseURL)
                var data: Data?
                if let responseBody {
                    data = try await Data(collecting: responseBody, upTo: ResponseCache.maxBodyBytes)
                }
                let entry = ResponseCache.Entry(response: response, body: data, storedAt: ContinuousClock().now)
                await cache.finish(key, flight: flight, entry: entry)
                return entry.output
            } catch {
                await cache.finish(key, flight: flight, entry: nil)
                throw error
            }
        }
    }
}

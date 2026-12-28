import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HTTPTypes
import OpenAPIRuntime

// What happens between a screen's request and URLSession, from the outside in:
//
//   SavedReadsTransport  a read that fails, or takes too long, is answered from this phone
//   RetryTransport       a read that hit a blip goes out again (never a write)
//   MiddlewareTransport  the auth token
//
// They are transports rather than middlewares because a slow read carries on in the
// background after its screen has been answered, and a middleware may not keep `next`.

/// A middleware as a transport, so another transport can wrap it.
struct MiddlewareTransport: ClientTransport {
    let middleware: any ClientMiddleware
    let next: any ClientTransport

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        try await middleware.intercept(request, body: body, baseURL: baseURL, operationID: operationID) { [next] request, body, baseURL in
            try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
    }
}

/// Reads give up sooner than writes: a screen is waiting on them, and asking again is free.
/// A write the server answers only after asking the AI gets longer still.
struct SplitTransport: ClientTransport {
    let reads: any ClientTransport
    let writes: any ClientTransport
    var slowWrites: (any ClientTransport)? = nil

    /// Writes the server answers only after the AI has: dictation tries one model and
    /// then the other for up to 45 seconds (DICTATION_PLAN). Giving up sooner shows an
    /// error for a meal the server then logs, and the user logs it again.
    static let slowOperations: Set<String> = ["dictateNutrition"]

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        let transport = request.method == .get ? reads
            : Self.slowOperations.contains(operationID) ? (slowWrites ?? writes) : writes
        return try await transport.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}

/// Repeats a GET that hit a passing problem. Only GETs: a POST that got no answer may
/// still have been carried out, so those are the caller's to retry, after checking.
struct RetryTransport: ClientTransport {
    let next: any ClientTransport
    var delays: [Duration] = [.milliseconds(400), .milliseconds(1200)]

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        guard request.method == .get else {
            return try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
        for delay in delays {
            do {
                let answer = try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
                guard [502, 503, 504].contains(answer.0.status.code) else { return answer }
            } catch {
                guard Self.isBlip(error) else { throw error }
            }
            try await Task.sleep(for: delay)
        }
        return try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }

    /// The connection dropped or never opened. Not "no network at all" (a second try can't
    /// help) and not a timeout (the user has waited long enough).
    static func isBlip(_ error: any Error) -> Bool {
        switch IntentAPIError.urlErrorCode(error) {
        case .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed: true
        default: false
        }
    }
}

/// Answers a read from its last saved copy when the server can't be reached, answers 5xx,
/// or takes longer than `patience`. The slow request carries on; its answer is saved and
/// handed to `onLate`.
struct SavedReadsTransport: ClientTransport {
    let next: any ClientTransport
    let saved: SavedReads
    var patience: Duration = .seconds(5)
    let late: LateAnswers

    struct Answer: Sendable {
        var response: HTTPResponse
        var body: Data?
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        guard request.method == .get, ResponseCache.cacheableOperations.contains(operationID),
              !IntentAPIClient.wantsLiveAnswer, await saved.isOn else {
            return try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
        }
        let key = ResponseCache.key(request, baseURL: baseURL, operationID: operationID)
        let generation = await late.generation()
        let live = Task { [next] () async throws -> Answer in
            let (response, body) = try await next.send(request, body: body, baseURL: baseURL, operationID: operationID)
            var data: Data?
            if let body { data = try await Data(collecting: body, upTo: ResponseCache.maxBodyBytes) }
            return Answer(response: response, body: data)
        }
        guard let copy = await saved.load(key) else {
            // Nothing to fall back on: wait for the server, however long it takes.
            let answer = try await withTaskCancellationHandler { try await live.value } onCancel: { live.cancel() }
            await keep(answer, key: key)
            return Self.output(answer)
        }
        switch await Self.first(of: live, within: patience) {
        case .success(let answer) where answer.response.status.code < 500:
            await keep(answer, key: key)
            return Self.output(answer)
        case .success, .failure:
            return Self.output(copy)
        case nil:
            await late.began()
            Task {
                var arrived: Answer?
                if let answer = try? await live.value, answer.response.status.code < 500 {
                    await keep(answer, key: key)
                    arrived = answer
                }
                await late.ended(key: key, answer: arrived, generation: generation)
            }
            return Self.output(copy)
        }
    }

    /// 200 is data and 404 is "there is none yet": both are worth repeating offline.
    private func keep(_ answer: Answer, key: String) async {
        let status = answer.response.status.code
        guard status == 200 || status == 404 else { return }
        await saved.save(.init(key: key, status: status, contentType: answer.response.headerFields[.contentType],
                               body: answer.body, savedAt: Date()))
    }

    private static func output(_ answer: Answer) -> (HTTPResponse, HTTPBody?) {
        (answer.response, answer.body.map { HTTPBody($0) })
    }

    private static func output(_ copy: SavedReads.Copy) -> (HTTPResponse, HTTPBody?) {
        var response = HTTPResponse(status: .init(code: copy.status))
        response.headerFields[.contentType] = copy.contentType
        response.headerFields[.intentSavedAt] = String(Int(copy.savedAt.timeIntervalSince1970))
        return (response, copy.body.map { HTTPBody($0) })
    }

    /// The task's result, or nil once `patience` runs out. A task group can't do this: it
    /// waits for all of its children, the slow one included.
    private static func first(of task: Task<Answer, any Error>, within patience: Duration) async -> Result<Answer, any Error>? {
        let once = Once<Result<Answer, any Error>?>()
        return await withCheckedContinuation { continuation in
            once.wait(continuation)
            Task { once.finish(await task.result) }
            Task {
                try? await Task.sleep(for: patience)
                once.finish(nil)
            }
        }
    }

    /// Resumes a continuation with whichever value comes first.
    private final class Once<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Value, Never>?

        func wait(_ continuation: CheckedContinuation<Value, Never>) {
            lock.withLock { self.continuation = continuation }
        }

        func finish(_ value: Value) {
            let waiting = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(returning: value)
        }
    }
}

/// Counts the answers still on their way after their screens were shown a saved copy, puts
/// them in memory as they arrive, and says so once the last one is in.
actor LateAnswers {
    private let cache: ResponseCache
    private let status: ConnectionStatus
    private var waiting = 0
    private var arrived = 0

    init(cache: ResponseCache, status: ConnectionStatus) {
        self.cache = cache
        self.status = status
    }

    func generation() async -> Int { await cache.generation }

    func began() { waiting += 1 }

    func ended(key: String, answer: SavedReadsTransport.Answer?, generation: Int) async {
        if let answer, await cache.keepLate(key, response: answer.response, body: answer.body, generation: generation) {
            arrived += 1
        }
        waiting -= 1
        guard waiting == 0, arrived > 0 else { return }
        arrived = 0
        await status.lateAnswersArrived()
    }
}

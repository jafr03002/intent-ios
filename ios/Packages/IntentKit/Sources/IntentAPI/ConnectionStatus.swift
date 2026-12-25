import Foundation
import HTTPTypes
import Observation
import OpenAPIRuntime
#if canImport(Network)
import Network
#endif

/// How the app is doing with the server, for the one quiet line in the tab shell and for
/// screens that should reload by themselves once the connection is back.
@MainActor
@Observable
public final class ConnectionStatus {
    /// The phone itself says there is no network.
    public var isOffline: Bool { mockOffline || noPath }
    private var noPath = false
    /// The mock backend's offline scenarios: the simulator itself is always online.
    private let mockOffline: Bool
    /// What's on screen was saved earlier: the oldest copy shown since the server last
    /// answered. Nil when everything shown is live.
    public private(set) var savedSince: Date?
    /// The server no longer accepts this sign-in.
    public private(set) var isSessionExpired = false
    /// Bumped when reads that failed (or were answered from a saved copy) are worth
    /// repeating: the network came back, or slow answers have all arrived. Screens reload
    /// on it.
    public private(set) var refreshToken = 0
    /// Bumped every time the network comes back, whether or not a read failed meanwhile.
    public private(set) var restored = 0

    /// A read failed or came from a saved copy since the last bump.
    @ObservationIgnored private var hasStaleScreens = false
    @ObservationIgnored private var lastLateBump: ContinuousClock.Instant?
    #if canImport(Network)
    @ObservationIgnored private var monitor: NWPathMonitor?
    #endif

    public nonisolated init(mockOffline: Bool = false) {
        self.mockOffline = mockOffline
    }

    enum Event: Sendable {
        /// The server answered (anything but a 401).
        case live
        case savedCopy(Date)
        case unauthorized
        case failed
    }

    func note(_ event: Event) {
        switch event {
        case .live:
            if savedSince != nil { savedSince = nil }
            if isSessionExpired { isSessionExpired = false }
        case .savedCopy(let date):
            let oldest = min(savedSince ?? date, date)
            if savedSince != oldest { savedSince = oldest }
            hasStaleScreens = true
        case .unauthorized:
            if !isSessionExpired { isSessionExpired = true }
        case .failed:
            hasStaleScreens = true
        }
    }

    /// Every answer that took too long has arrived and is in memory, so a reload shows it
    /// without asking again. At most one every few seconds: on a connection that is always
    /// slow the reload itself must not become the traffic.
    func lateAnswersArrived() {
        let now = ContinuousClock().now
        if let last = lastLateBump, now - last < .seconds(10) { return }
        lastLateBump = now
        savedSince = nil
        hasStaleScreens = false
        refreshToken += 1
    }

    func pathChanged(isSatisfied: Bool) {
        let wasOffline = noPath
        if noPath == isSatisfied { noPath = !isSatisfied }
        guard isSatisfied, wasOffline else { return }
        restored += 1
        if hasStaleScreens {
            hasStaleScreens = false
            refreshToken += 1
        }
    }

    /// Another account, or none: nothing carries over.
    public func reset() {
        savedSince = nil
        isSessionExpired = false
        hasStaleScreens = false
    }

    #if canImport(Network)
    /// Follow the phone's network, once for the life of the app.
    public func startMonitoring() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor [weak self] in self?.pathChanged(isSatisfied: satisfied) }
        }
        monitor.start(queue: DispatchQueue(label: "intent.network"))
        self.monitor = monitor
    }
    #endif
}

/// Reports every answer that isn't a memory hit to `ConnectionStatus`.
///
/// A read that came back 401 or 5xx is thrown as an `IntentAPIError`: screens read with
/// `getX().ok.body.json`, and that shorthand's own error doesn't say which status it was.
struct ConnectionMiddleware: ClientMiddleware {
    let status: ConnectionStatus


    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        do {
            let result = try await next(request, body, baseURL)
            if let savedAt = result.0.intentSavedAt {
                await status.note(.savedCopy(savedAt))
            } else if result.0.status.code == 401 {
                await status.note(.unauthorized)
                if request.method == .get { throw IntentAPIError.unauthorized }
            } else if result.0.status.code >= 500 {
                await status.note(.failed)
                if request.method == .get {
                    throw await IntentAPIError.undocumented(
                        statusCode: result.0.status.code, .init(headerFields: result.0.headerFields, body: result.1))
                }
            } else {
                await status.note(.live)
            }
            return result
        } catch {
            if !(error is CancellationError) { await status.note(.failed) }
            throw error
        }
    }
}

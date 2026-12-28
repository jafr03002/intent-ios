import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Sends the phone's time zone (`X-Time-Zone: Europe/Stockholm`) with every request.
///
/// The server runs on UTC. With this it works out "today" on the user's own calendar,
/// so the first check-in opens on their day 7 and a "not yet" names their own day and
/// time. Read per request, so a trip abroad counts straight away.
public struct TimeZoneMiddleware: ClientMiddleware {
    public static let field = HTTPField.Name("X-Time-Zone")!

    private let zone: @Sendable () -> TimeZone

    public init(zone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.zone = zone
    }

    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        request.headerFields[Self.field] = zone().identifier
        return try await next(request, body, baseURL)
    }
}

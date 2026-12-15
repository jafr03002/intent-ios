import Foundation
import HTTPTypes
import OpenAPIRuntime

/// LEGAL-1a: the server answers every AI route with 403 `{"code":"consent_required"}`
/// when the user's acceptance is missing or out of date (withdrawn on another device,
/// or new texts). The app has to show the accept screen again, so this spots that
/// answer on any operation and calls `onConsentRequired`. The response itself passes
/// through unchanged, so the screen that made the call still gets its error.
public struct ConsentRequiredMiddleware: ClientMiddleware {
    /// The 403 bodies are tiny; anything bigger is not this answer.
    static let maxBodyBytes = 4096

    private let onConsentRequired: @Sendable () async -> Void

    public init(onConsentRequired: @escaping @Sendable () async -> Void) {
        self.onConsentRequired = onConsentRequired
    }

    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, responseBody) = try await next(request, body, baseURL)
        guard response.status.code == 403, let responseBody else { return (response, responseBody) }
        let bytes: Data
        do {
            bytes = try await Data(collecting: responseBody, upTo: Self.maxBodyBytes)
        } catch {
            return (response, nil)
        }
        if Self.isConsentRequired(bytes) { await onConsentRequired() }
        return (response, HTTPBody(bytes))
    }

    static func isConsentRequired(_ data: Data) -> Bool {
        struct Payload: Decodable { var code: String? }
        return (try? JSONDecoder().decode(Payload.self, from: data))?.code == "consent_required"
    }
}

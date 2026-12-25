import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenAPIRuntime

/// What went wrong with an API call, in terms a screen can act on.
public enum IntentAPIError: Error, Sendable, Equatable {
    /// 401: no or expired Clerk session. The server answers `{ "error": "Unauthorized" }`.
    case unauthorized
    /// Any other status the operation does not document (or a documented non-2xx the
    /// caller chose not to handle). `message` is the server's `{ "error": "..." }`, if any.
    case http(statusCode: Int, message: String?)
    /// No HTTP response at all: offline, DNS, TLS, timeout, or a body that did not decode.
    case transport(String)

    /// Builds the error for a generated `.undocumented(statusCode:_:)` output,
    /// reading the server's `{ "error": "..." }` body when there is one.
    public static func undocumented(statusCode: Int, _ payload: UndocumentedPayload) async -> IntentAPIError {
        if statusCode == 401 { return .unauthorized }
        var message: String?
        if let body = payload.body, let data = try? await Data(collecting: body, upTo: 64 * 1024) {
            message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
                ?? String(data: data, encoding: .utf8).map { String($0.prefix(500)) }
        }
        return .http(statusCode: statusCode, message: message)
    }

    /// The server's own message when it turned the call down for an AI limit (429:
    /// a daily cap or the monthly AI allowance, SEC-3), else nil. Written for people,
    /// so a screen shows it as-is instead of its generic error.
    public var aiLimitMessage: String? {
        if case .http(429, let message?) = self, !message.isEmpty { return message }
        return nil
    }

    /// Maps anything a generated client call throws into an `IntentAPIError`.
    public static func from(_ error: any Error) -> IntentAPIError {
        if let error = error as? IntentAPIError { return error }
        if let error = error as? ClientError {
            // Each middleware wraps the error of the one inside it.
            if let inner = error.underlyingError as? ClientError { return from(inner) }
            if let known = error.underlyingError as? IntentAPIError { return known }
            if let status = error.response?.status.code {
                return status == 401 ? .unauthorized : .http(statusCode: status, message: nil)
            }
            return .transport(String(describing: error.underlyingError))
        }
        return .transport(String(describing: error))
    }

    /// The status of a 2xx response whose body failed to decode, else nil. The
    /// generated client decodes eagerly, so a server reply that drifts from the spec
    /// throws even though the request itself succeeded (the write is done).
    public static func undecodableSuccessStatus(_ error: any Error) -> Int? {
        guard let status = (error as? ClientError)?.response?.status.code, (200..<300).contains(status) else {
            return nil
        }
        return status
    }

    /// The URLSession error behind a failed call, however deep it's wrapped (the client's
    /// error, or a token that couldn't be renewed). Nil when it was something else.
    public static func urlErrorCode(_ error: any Error) -> URLError.Code? {
        if let error = error as? ClientError { return urlErrorCode(error.underlyingError) }
        if let error = error as? IntentTokenUnavailable { return urlErrorCode(error.underlying) }
        if let error = error as? URLError { return error.code }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return URLError.Code(rawValue: ns.code) }
        return (ns.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap {
            $0.domain == NSURLErrorDomain ? URLError.Code(rawValue: $0.code) : nil
        }
    }

    /// The request can't have reached the server, so repeating it can't do anything twice.
    /// False means "don't know": a timeout or a dropped connection may have landed.
    public static func neverSent(_ error: any Error) -> Bool {
        if let error = error as? ClientError { return neverSent(error.underlyingError) }
        if error is IntentTokenUnavailable { return true }
        switch urlErrorCode(error) {
        case .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
             .dataNotAllowed, .internationalRoamingOff: return true
        default: return false
        }
    }

    private struct ErrorBody: Decodable { let error: String }
}

extension IntentAPIError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unauthorized: "Not signed in"
        case .http(let code, let message): message.map { "HTTP \(code): \($0)" } ?? "HTTP \(code)"
        case .transport(let detail): "Network error: \(detail)"
        }
    }
}

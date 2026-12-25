import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenAPIRuntime

/// Why a screen couldn't load or save, in words for the person using it. Screens show this
/// instead of `localizedDescription`, which is for the log.
public struct IntentFailure: Error, Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        /// No network on this phone.
        case offline
        /// There is a network, but no answer came in time.
        case slow
        /// The server answered with an error, or something unreadable.
        case server
        /// The sign-in is no longer valid.
        case signedOut
        /// The month's AI allowance or a daily cap is used up; `serverMessage` says which.
        case limit
    }

    public let kind: Kind
    /// The server's own words, only where they're written for people.
    public let serverMessage: String?

    public init(_ kind: Kind, serverMessage: String? = nil) {
        self.kind = kind
        self.serverMessage = serverMessage
    }

    public init(_ error: any Error) {
        if let failure = error as? IntentFailure { self = failure; return }
        let mapped = IntentAPIError.from(error)
        if let limit = mapped.aiLimitMessage { self.init(.limit, serverMessage: limit); return }
        switch mapped {
        case .unauthorized: self.init(.signedOut)
        case .http(408, _), .http(504, _): self.init(.slow)
        case .http: self.init(.server)
        case .transport:
            switch IntentAPIError.urlErrorCode(error) {
            case .timedOut: self.init(.slow)
            case .badServerResponse, .cannotDecodeRawData, .cannotParseResponse, .cannotDecodeContentData: self.init(.server)
            case .some: self.init(.offline)
            // No URLSession error at all: a reply that didn't decode, or a token refused
            // for a reason other than the network.
            case nil: self.init(Self.isTokenProblem(error) ? .signedOut : .server)
            }
        }
    }

    private static func isTokenProblem(_ error: any Error) -> Bool {
        ((error as? ClientError)?.underlyingError ?? error) is IntentTokenUnavailable
    }

    public var title: String {
        switch kind {
        case .offline: "You're offline"
        case .slow: "Your connection is slow"
        case .server: "I couldn't load this"
        case .signedOut: "You've been signed out"
        case .limit: "That's my limit for now"
        }
    }

    public var message: String {
        switch kind {
        case .offline: "Everything you've logged is safe. Try again when you have a connection."
        case .slow: "I didn't get an answer in time. Try again in a moment."
        case .server: "The problem is on my side, not yours. Try again in a moment."
        case .signedOut: "Sign in again to carry on. Everything you've logged is safe."
        case .limit: serverMessage ?? "Try again later."
        }
    }

    /// One line for places without room for a title: "Couldn't save. You're offline."
    public var short: String {
        switch kind {
        case .offline: "You're offline. Try again when you have a connection."
        case .slow: "Your connection is slow. Try again in a moment."
        case .server: "Something went wrong on my side. Try again in a moment."
        case .signedOut: "You've been signed out. Sign in again to carry on."
        case .limit: serverMessage ?? "Try again later."
        }
    }

    /// Under a button that starts something with its own words for "it failed": those stay,
    /// unless the reason is one the person can do something about.
    public func starting(or message: String) -> String { kind == .server ? message : short }

    /// Why a save failed. The server's reason for refusing what was entered is written for
    /// people ("Goal weight must be ..."); a validator's own dump is not.
    public static func savingLine(_ error: any Error) -> String {
        if case .http(400, let message?) = IntentAPIError.from(error),
           !message.isEmpty, message.count < 200, message.first != "[", message.first != "{" { return message }
        return IntentFailure(error).short
    }

    /// Asking again can help. A used-up allowance is the one that can't be retried away.
    public var canRetry: Bool { kind != .limit }
}

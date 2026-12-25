import Foundation

/// Where events go once someone has said yes. PostHog in the app, a stand-in in tests.
@MainActor
public protocol AnalyticsSink: AnyObject {
    func send(_ name: String, _ properties: [String: String])
    /// Stop for good, and delete everything that hasn't been sent.
    func stop()
}

/// The person's yes or no to usage statistics, and the only way to send an event.
///
/// Until there is a yes there is no sink at all: PostHog isn't started, has written nothing
/// to the phone and has no id for it. Swedish law wants the yes before anything is stored
/// (LEK 9 kap. 28 §), so this isn't only about sending.
@MainActor
public final class AnalyticsConsent {
    public static let answerKey = "analytics.answer"

    private let defaults: UserDefaults
    /// `fresh`: a new yes, so whatever an earlier one left behind has to go first.
    /// Nil when there is nothing to send to (no project key, or mock mode).
    private let makeSink: @MainActor (_ fresh: Bool) -> (any AnalyticsSink)?
    private var sink: (any AnalyticsSink)?

    public init(defaults: UserDefaults, makeSink: @escaping @MainActor (_ fresh: Bool) -> (any AnalyticsSink)?) {
        self.defaults = defaults
        self.makeSink = makeSink
    }

    public var hasAnswered: Bool { defaults.string(forKey: Self.answerKey) != nil }
    public var isOn: Bool { defaults.string(forKey: Self.answerKey) == "yes" }

    /// At launch: carries on from an earlier yes, and does nothing without one.
    public func start() {
        guard isOn, sink == nil else { return }
        sink = makeSink(false)
    }

    /// The question in onboarding, and the switch in Settings.
    public func answer(_ yes: Bool) {
        guard yes != isOn || !hasAnswered else { return }
        // Written down first: if the app dies halfway, a no still counts as a no.
        defaults.set(yes ? "yes" : "no", forKey: Self.answerKey)
        stop()
        if yes { sink = makeSink(true) }
    }

    /// Signed out. The answer belonged to that person, not to the phone.
    public func forget() {
        defaults.removeObject(forKey: Self.answerKey)
        stop()
    }

    public func capture(_ event: AnalyticsEvent) {
        guard isOn else { return }
        sink?.send(event.name, event.properties)
    }

    private func stop() {
        sink?.stop()
        sink = nil
    }
}

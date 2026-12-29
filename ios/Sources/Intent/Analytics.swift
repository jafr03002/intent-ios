import Foundation
import IntentCore
import PostHog

/// Usage statistics, sent to PostHog in the EU for people who said yes. Does nothing if
/// `projectKey` below is nil.
///
/// What leaves the phone: the events listed in `AnalyticsEvent`, the app and iOS version,
/// and a random number made up at the yes. Never who the person is, what they typed or
/// logged, or anything about their health. The rules for when are in `AnalyticsConsent`.
///
/// PostHog collects a lot by itself, so everything it could collect is switched off below,
/// its screen recorder, surveys and crash reporter aren't built into the app at all
/// (`traits` in project.yml), and the version is pinned so an update can't change that.
@MainActor
enum Analytics {
    /// The project API key ("phc_…"): PostHog → Settings → Project. Made to ship inside the
    /// app: it can only send events, not read them. A *personal* API key ("phx_…") is a real
    /// secret and never goes in ios/, which is public.
    private static let projectKey: String? = "phc_seWdYR7X4dxkYFQAQiyQQJtpsHqjABpVjCyrZFJ48eLe"
    private static let host = "https://eu.i.posthog.com"

    private static var isMock = false
    private static let consent = AnalyticsConsent(defaults: .standard) { fresh in
        guard !isMock, let projectKey else { return nil }
        return PostHogSink(key: projectKey, host: host, fresh: fresh)
    }

    /// The switch in Settings has something to switch (mock: for screenshots).
    static func isAvailable(isMock: Bool) -> Bool { projectKey != nil || isMock }
    /// Onboarding asks once, and only when a yes would mean something.
    static var shouldAsk: Bool { projectKey != nil && !isMock && !consent.hasAnswered }
    static var isOn: Bool { consent.isOn }

    /// At launch. Mock mode (CI) never sends anything.
    static func start(isMock: Bool) {
        self.isMock = isMock
        consent.start()
    }

    static func answer(_ yes: Bool) { consent.answer(yes) }
    static func signedOut() { consent.forget() }
    static func capture(_ event: AnalyticsEvent) { consent.capture(event) }
}

private final class PostHogSink: AnalyticsSink {
    /// Where PostHog keeps its random number and the events waiting to be sent.
    private let folder: URL

    init(key: String, host: String, fresh: Bool) {
        folder = URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "com.jakobfreij.Intent")
            .appending(path: key)
        if fresh { deleteFiles() }
        PostHogSDK.shared.setup(Self.config(key: key, host: host))
    }

    func send(_ name: String, _ properties: [String: String]) {
        PostHogSDK.shared.capture(name, properties: properties)
    }

    func stop() {
        // In this order: closing the SDK sends whatever it still finds on disk.
        deleteFiles()
        // A new random number and a new session id for the next yes. Deleting the files
        // drops the number, but the session id is also kept in memory, and it would join
        // the events from after a new yes to the ones from before the no.
        PostHogSDK.shared.reset()
        PostHogSDK.shared.optOut()
        PostHogSDK.shared.close()
        deleteFiles()
    }

    private func deleteFiles() {
        try? FileManager.default.removeItem(at: folder)
    }

    private static func config(key: String, host: String) -> PostHogConfig {
        let config = PostHogConfig(projectToken: key, host: host)

        // Nothing is captured by itself: no app opens, screens, taps or push messages.
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.captureElementInteractions = false
        config.captureSwiftUIElementInteractions = false
        config.rageClickConfig.enabled = false
        config.capturePushNotificationSubscriptions = false
        config.capturePushNotificationOpened = false
        config.enableSwizzling = false

        // No profile of the person, and no looking up where they are.
        config.personProfiles = .never
        config.setDefaultPersonProperties = false
        config.disableGeoIp = true
        config.requestHeaders = ["Accept-Language": "en"] // iOS would fill in the phone's language.

        // Feature flags aren't used.
        config.preloadFeatureFlags = false
        config.sendFeatureFlagEvent = false

        // The last stop: only listed events pass, with only listed properties.
        config.setBeforeSend { event in
            guard let kept = AnalyticsEvent.allowed(name: event.event, properties: event.properties) else { return nil }
            event.properties = kept
            return event
        }
        return config
    }
}

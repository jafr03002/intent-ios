import Foundation
import IntentCore
import Sentry

/// Crash and slowness reports, sent to Sentry. Does nothing until `dsn` below is filled in.
///
/// What leaves the phone: which line of our code crashed or hung, the app version, the
/// iPhone model and the iOS version, and for one launch in ten how long the launch took.
/// What never does: anything the user typed or saw, who they are, screenshots, taps,
/// screens visited, or network requests. There is no id in a report, not even a random
/// one, so two crashes on the same phone can't be told apart.
///
/// Every setting that could collect more is written out below even where it's off by
/// default, and the SDK version is pinned (project.yml), so an update can't turn one on.
enum ErrorReporting {
    /// The iOS project's DSN: Sentry → Settings → Projects → (iOS project) → Client Keys.
    /// Meant to ship inside the app, like RevenueCat's public key in Subscriptions.swift: it
    /// can only send reports, not read them (https://docs.sentry.io/concepts/key-terms/dsn-explainer/).
    /// Sentry's *auth token* is a real secret and never goes in ios/, which is public.
    private static let dsn: String? = nil

    /// Once, first thing at launch, so a crash later in the launch is caught.
    /// Skipped in mock mode: CI runs send nothing.
    static func start(isMock: Bool) {
        guard !isMock, let dsn else { return }
        SentrySDK.start { configure($0, dsn: dsn) }
    }

    static func configure(_ options: Options, dsn: String) {
        options.dsn = dsn
        #if DEBUG
        options.environment = "debug"
        #else
        options.environment = "production"
        #endif

        // Reports: crashes, plus iOS's own hang, CPU and disk diagnostics (MetricKit).
        options.enableCrashHandler = true
        options.enableMetricKit = true
        options.enableMetricKitRawPayload = false
        options.enableAppHangTracking = false // MetricKit covers hangs, with fewer false alarms.
        options.enableMemoryIntrospection = false // Would copy strings out of memory at the crash.

        // How long launching takes, for one launch in ten. Nothing else is timed.
        options.tracesSampleRate = 0.1
        options.enableStandaloneAppStartTracing = true
        options.enableUIViewControllerTracing = false
        options.enableUserInteractionTracing = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false

        // No pictures or descriptions of the screen.
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        options.sessionReplay.sessionSampleRate = 0
        options.sessionReplay.onErrorSampleRate = 0

        // No trail of what the user did before the crash.
        options.maxBreadcrumbs = 0
        options.enableAutoBreadcrumbTracking = false
        options.enableNetworkBreadcrumbs = false
        options.beforeBreadcrumb = { _ in nil }

        // Nothing about network requests, and no Sentry headers added to them.
        options.enableNetworkTracking = false
        options.enableCaptureFailedRequests = false
        options.enableSwizzling = false
        options.tracePropagationTargets = []

        // No personal data, and no "app was opened" pings.
        options.sendDefaultPii = false
        options.enableAutoSessionTracking = false

        options.beforeSend = { scrubbed($0) }
        options.beforeSendTransaction = { transaction, _ in
            _ = scrubbed(transaction)
            return transaction
        }
    }

    /// The last stop before a report is sent: clears every field that could describe a
    /// person or quote the screen, whatever put it there.
    static func scrubbed(_ event: Event) -> Event {
        event.user = nil
        event.breadcrumbs = nil
        event.request = nil
        event.extra = nil
        event.message = nil
        event.tags = nil
        event.serverName = nil
        event.context = event.context?.reduce(into: [:]) { kept, entry in
            guard let fields = keptContext[entry.key] else { return }
            kept[entry.key] = entry.value.filter { fields.contains($0.key) }
        }
        for exception in event.exceptions ?? [] {
            exception.type = CrashText.safeType(exception.type)
            exception.value = CrashText.safe(exception.value)
            exception.mechanism?.desc = nil
            exception.mechanism?.data = nil
        }
        return event
    }

    /// Facts about the phone and the app that help find a bug. Left out on purpose: the
    /// per-device ids, language, time zone, battery, free storage and when the phone was
    /// last started.
    private static let keptContext: [String: Set<String>] = [
        "app": ["app_version", "app_build", "app_identifier", "in_foreground", "build_type"],
        "device": ["family", "model", "model_id", "arch", "simulator", "memory_size", "free_memory", "thermal_state", "low_power_mode"],
        "os": ["name", "version", "build"],
        "trace": ["trace_id", "span_id", "op", "status", "origin", "data"],
    ]
}

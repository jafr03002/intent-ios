import Foundation
import IntentCore
import Sentry

/// Crash and slowness reports, sent to Sentry. Does nothing until `dsn` below is filled in.
///
/// What leaves the phone: which line of our code crashed or hung, the app version, the
/// iPhone model and the iOS version, and for one launch in ten how long the launch took.
/// What never does: anything the user typed or saw, who they are, screenshots, taps,
/// screens visited, or network requests. A report carries no id for the user or the phone,
/// so nobody can tell which crashes came from the same person.
///
/// On unless the person turns it off in Settings → Privacy & data. Off means off: what
/// was waiting to be sent is deleted, and nothing from that time is sent later either.
///
/// Every setting that could collect more is written out below even where it's off by
/// default, and the SDK version is pinned (project.yml), so an update can't turn one on.
enum ErrorReporting {
    /// The iOS project's DSN: Sentry → Settings → Projects → (iOS project) → Client Keys.
    /// Meant to ship inside the app, like RevenueCat's public key in Subscriptions.swift: it
    /// can only send reports, not read them (https://docs.sentry.io/concepts/key-terms/dsn-explainer/).
    /// Sentry's *auth token* is a real secret and never goes in ios/, which is public.
    private static let dsn: String? = "https://6577b21c748279935f234518e479ed9a@o4512664658444288.ingest.de.sentry.io/4512679135543376"

    static var isConfigured: Bool { dsn != nil }

    // MARK: The switch

    private static let offKey = "errorReports.off"
    private static let sinceKey = "errorReports.onSince"

    /// The person's choice, kept on the phone.
    static var isOn: Bool { !UserDefaults.standard.bool(forKey: offKey) }

    @MainActor
    static func setOn(_ on: Bool, isMock: Bool) {
        UserDefaults.standard.set(!on, forKey: offKey)
        if on {
            UserDefaults.standard.set(Date(), forKey: sinceKey)
            deleteStoredReports()
            start(isMock: isMock)
        } else {
            // In this order: closing the SDK sends whatever it still finds on disk.
            deleteStoredReports()
            if SentrySDK.isEnabled { SentrySDK.close() }
            deleteStoredReports()
        }
    }

    /// Everything Sentry writes goes in this one folder, so it can be deleted in one go.
    private static let folder = URL.cachesDirectory.appending(path: "ErrorReports")

    private static func deleteStoredReports() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// iOS hands over hang reports up to a day late, so one from while this was off can
    /// turn up after it's back on.
    private static func maySend(_ event: Event) -> Bool {
        let since = UserDefaults.standard.object(forKey: sinceKey) as? Date ?? .distantPast
        return isOn && (event.timestamp ?? .now) >= since
    }

    // MARK: Sentry

    /// First thing at launch, so a crash later in the launch is caught. Skipped in mock
    /// mode: CI runs send nothing.
    @MainActor
    static func start(isMock: Bool) {
        guard isOn, !isMock, let dsn else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        SentrySDK.start { configure($0, dsn: dsn) }
    }

    private static func configure(_ options: Options, dsn: String) {
        options.dsn = dsn
        options.cacheDirectoryPath = folder.path(percentEncoded: false)
        options.shutdownTimeInterval = 0 // The switch in Settings shouldn't wait for the network.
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
        options.enableWatchdogTerminationTracking = false // Guesses, from a diary of the app's state.
        options.enableMetrics = false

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
        options.enableDataSwizzling = false
        options.enableFileManagerSwizzling = false
        options.tracePropagationTargets = []

        // No personal data, and no "app was opened" pings.
        options.sendDefaultPii = false
        options.enableAutoSessionTracking = false

        // Launch timings pass through here too. From version 10 they get a hook of their own.
        options.beforeSend = { maySend($0) ? scrubbed($0) : nil }
    }

    /// The last stop before a report is sent: clears every field that could describe a
    /// person or quote the screen, whatever put it there.
    private static func scrubbed(_ event: Event) -> Event {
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
            exception.mechanism?.meta?.error = nil
        }
        let stacks = [event.stacktrace] + (event.exceptions ?? []).map(\.stacktrace) + (event.threads ?? []).map(\.stacktrace)
        for stack in stacks.compactMap({ $0 }) {
            // Swift keeps texts of up to 15 letters right in the processor's registers.
            stack.registers = [:]
            for frame in stack.frames {
                frame.package = fileName(frame.package)
                frame.vars = nil
            }
        }
        // Only crashes need the list of loaded libraries: 900 of them, 50 KB.
        if event.type == "transaction" { event.debugMeta = nil }
        for image in event.debugMeta ?? [] { image.codeFile = fileName(image.codeFile) }
        return event
    }

    /// The path to the app holds a code made for this one installation.
    private static func fileName(_ path: String?) -> String? {
        path.map { ($0 as NSString).lastPathComponent }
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

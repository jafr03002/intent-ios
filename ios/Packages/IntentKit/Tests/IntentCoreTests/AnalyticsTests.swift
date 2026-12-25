import Foundation
import Testing
@testable import IntentCore

@MainActor
private final class FakeSink: AnalyticsSink {
    var sent: [String] = []
    var stopped = false
    func send(_ name: String, _ properties: [String: String]) { sent.append(name) }
    func stop() { stopped = true }
}

/// The real consent rules, with a list in place of PostHog.
@MainActor
private final class Phone {
    let defaults: UserDefaults
    var sinks: [FakeSink] = []
    var fresh: [Bool] = []
    private(set) var consent: AnalyticsConsent!

    init() {
        let suite = "analytics-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        launch()
    }

    /// A new launch: same phone, new process.
    func launch() {
        consent = AnalyticsConsent(defaults: defaults) { [unowned self] fresh in
            let sink = FakeSink()
            sinks.append(sink)
            self.fresh.append(fresh)
            return sink
        }
        consent.start()
    }

    /// Everything the app could send, tried once.
    func useTheApp() { AnalyticsEvent.all.forEach(consent.capture) }
    var sent: [String] { sinks.flatMap(\.sent) }
}

@Suite("Analytics consent")
@MainActor
struct AnalyticsConsentTests {
    @Test func nothingBeforeAnAnswer() {
        let phone = Phone()
        phone.useTheApp()
        phone.launch()
        phone.useTheApp()
        #expect(phone.sinks.isEmpty) // PostHog isn't even created.
        #expect(!phone.consent.hasAnswered && !phone.consent.isOn)
    }

    @Test func nothingAfterANo() {
        let phone = Phone()
        phone.consent.answer(false)
        phone.useTheApp()
        phone.launch()
        phone.useTheApp()
        #expect(phone.sinks.isEmpty)
        #expect(phone.consent.hasAnswered && !phone.consent.isOn) // Asked once.
    }

    @Test func eventsAfterAYes() {
        let phone = Phone()
        phone.consent.answer(true)
        phone.useTheApp()
        #expect(phone.sent.count == AnalyticsEvent.all.count)
        phone.launch()
        phone.useTheApp()
        #expect(phone.sent.count == 2 * AnalyticsEvent.all.count)
        #expect(phone.fresh == [true, false]) // Leftovers are only cleared at a new yes.
    }

    @Test func nothingAfterTakingItBack() {
        let phone = Phone()
        phone.consent.answer(true)
        phone.consent.capture(.consentAccepted)
        phone.consent.answer(false)
        phone.useTheApp()
        phone.launch()
        phone.useTheApp()
        #expect(phone.sent == ["consent_accepted"])
        #expect(phone.sinks.count == 1 && phone.sinks[0].stopped)
    }

    @Test func aNewYesStartsOver() {
        let phone = Phone()
        phone.consent.answer(true)
        phone.consent.answer(false)
        phone.consent.answer(true)
        phone.consent.capture(.programFailed)
        #expect(phone.fresh == [true, true])
        #expect(phone.sinks[0].sent.isEmpty && phone.sinks[1].sent == ["program_failed"])
    }

    @Test func theSameAnswerTwiceChangesNothing() {
        let phone = Phone()
        phone.consent.answer(true)
        phone.consent.answer(true)
        #expect(phone.sinks.count == 1 && !phone.sinks[0].stopped)
    }

    @Test func signingOutForgetsTheAnswer() {
        let phone = Phone()
        phone.consent.answer(true)
        phone.consent.forget()
        phone.useTheApp()
        phone.launch()
        phone.useTheApp()
        #expect(phone.sent.isEmpty && phone.sinks.count == 1 && phone.sinks[0].stopped)
        #expect(!phone.consent.hasAnswered) // The next person is asked for themselves.
    }
}

@Suite("Analytics events")
struct AnalyticsEventTests {
    @Test func theTwelveEvents() {
        #expect(Set(AnalyticsEvent.all.map(\.name)) == [
            "onboarding_step_viewed", "onboarding_completed", "consent_accepted", "program_ready", "program_failed",
            "paywall_viewed", "paywall_closed", "subscription_started", "workout_logged", "meal_logged",
            "checkin_opened", "checkin_completed",
        ])
    }

    @Test func theWholeListPassesTheLastCheckUnchanged() {
        for event in AnalyticsEvent.all {
            let kept = AnalyticsEvent.allowed(name: event.name, properties: event.properties)
            #expect(kept as? [String: String] == event.properties)
        }
    }

    @Test func freeTextCannotGetIn() {
        // The right name and property, with something a person wrote as the value.
        #expect(AnalyticsEvent.allowed(name: "meal_logged", properties: ["method": "kebab and fries"])?.isEmpty == true)
        #expect(AnalyticsEvent.allowed(name: "onboarding_step_viewed", properties: ["step": "my knee hurts"])?.isEmpty == true)
        // A property nobody listed, and a number where a listed word belongs.
        #expect(AnalyticsEvent.allowed(name: "workout_logged", properties: ["note": "1", "number": 82.5])?.isEmpty == true)
        // Values belong to their own event.
        #expect(AnalyticsEvent.allowed(name: "checkin_opened", properties: ["kind": "dictated"])?.isEmpty == true)
    }

    @Test func eventsTheSdkMakesByItselfAreDropped() {
        for name in ["$screen", "$autocapture", "Application Opened", "Application Installed", "$identify", "$set",
                     "$exception", "$rageclick", "$feature_flag_called", "survey shown", "My weight is 82"] {
            #expect(AnalyticsEvent.allowed(name: name, properties: [:]) == nil)
        }
    }

    @Test func factsAboutThePhoneAreDropped() {
        let sdk: [String: Any] = [
            "$app_version": "1.0", "$session_id": "x", "$process_person_profile": false, "$geoip_disable": true,
            "$device_id": "x", "$device_model": "iPhone18,1", "$device_name": "Sam's iPhone", "$locale": "sv-SE", "$timezone": "Europe/Stockholm",
            "$screen_width": 402, "$network_wifi": true, "$set": ["email": "a@b.se"], "$screen_name": "Injuries",
        ]
        #expect(Set(AnalyticsEvent.allowed(name: "consent_accepted", properties: sdk)!.keys)
            == ["$app_version", "$session_id", "$process_person_profile", "$geoip_disable"])
    }

    @Test func buckets() {
        #expect([0, 29.9, 30, 60, 119, 120, 400].map { AnalyticsEvent.Wait(seconds: $0) }
            == [.under30s, .under30s, .under1min, .under2min, .under2min, .longer, .longer])
        #expect([nil, 0, 1, 2, 3, 200].map { AnalyticsEvent.WorkoutNumber(earlier: $0) }
            == [.unknown, .first, .second, .third, .later, .later])
    }
}

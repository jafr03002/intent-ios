import Foundation

/// Every event the app can send to PostHog, and everything each one can say.
///
/// All values are cases written here, so nothing a person types, logs or answers can end
/// up in one: there is no way to put text or a number of theirs into an event. Add an
/// event here, to `all`, and to docs/product/analytics-plan.md. Never add one about
/// health (goal, weight, calories, injuries, answers, exercise names): the name alone
/// would tell something about the person.
public enum AnalyticsEvent: Equatable, Sendable {
    /// A question appears. Which question, never the answer.
    case onboardingStepViewed(OnboardingStep)
    case onboardingCompleted(Mode)
    case consentAccepted
    /// The first program appears.
    case programReady(Wait)
    case programFailed
    case paywallViewed(PaywallSource, PaywallLayout)
    case paywallClosed(PaywallSource, PaywallLayout)
    case subscriptionStarted(Plan, trial: Bool)
    case workoutLogged(WorkoutNumber)
    case mealLogged(MealMethod)
    case checkinOpened(CheckinKind)
    case checkinCompleted(CheckinKind)

    public enum Mode: String, CaseIterable, Sendable { case ai, independent }
    public enum PaywallSource: String, CaseIterable, Sendable {
        case firstCheckin = "first_checkin", settings
    }
    /// The app's `PaywallVariant`, by the same names.
    public enum PaywallLayout: String, CaseIterable, Sendable {
        case timeline, yourPlan, compare, compareCards, compareRows, compareToggle, carousel, single, other
    }
    public enum Plan: String, CaseIterable, Sendable { case annual, quarterly, monthly }
    public enum MealMethod: String, CaseIterable, Sendable { case picked, dictated }
    public enum CheckinKind: String, CaseIterable, Sendable { case first, weekly }

    /// How long the first program took to build.
    public enum Wait: String, CaseIterable, Sendable {
        case under30s = "under 30 s", under1min = "30-60 s", under2min = "1-2 min", longer = "over 2 min"

        public init(seconds: TimeInterval) {
            self = switch seconds {
            case ..<30: .under30s
            case ..<60: .under1min
            case ..<120: .under2min
            default: .longer
            }
        }
    }

    /// Whether this was someone's first, second or third workout.
    public enum WorkoutNumber: String, CaseIterable, Sendable {
        case first = "1", second = "2", third = "3", later = "4+", unknown

        /// `earlier`: workouts logged before this one, nil when they didn't load.
        public init(earlier: Int?) {
            self = switch earlier {
            case nil: .unknown
            case 0: .first
            case 1: .second
            case 2: .third
            default: .later
            }
        }
    }

    public var name: String {
        switch self {
        case .onboardingStepViewed: "onboarding_step_viewed"
        case .onboardingCompleted: "onboarding_completed"
        case .consentAccepted: "consent_accepted"
        case .programReady: "program_ready"
        case .programFailed: "program_failed"
        case .paywallViewed: "paywall_viewed"
        case .paywallClosed: "paywall_closed"
        case .subscriptionStarted: "subscription_started"
        case .workoutLogged: "workout_logged"
        case .mealLogged: "meal_logged"
        case .checkinOpened: "checkin_opened"
        case .checkinCompleted: "checkin_completed"
        }
    }

    public var properties: [String: String] {
        switch self {
        case .onboardingStepViewed(let step): ["step": step.rawValue]
        case .onboardingCompleted(let mode): ["mode": mode.rawValue]
        case .programReady(let wait): ["waited": wait.rawValue]
        case .paywallViewed(let source, let layout), .paywallClosed(let source, let layout):
            ["source": source.rawValue, "layout": layout.rawValue]
        case .subscriptionStarted(let plan, let trial): ["plan": plan.rawValue, "trial": trial ? "yes" : "no"]
        case .workoutLogged(let number): ["number": number.rawValue]
        case .mealLogged(let method): ["method": method.rawValue]
        case .checkinOpened(let kind), .checkinCompleted(let kind): ["kind": kind.rawValue]
        case .consentAccepted, .programFailed: [:]
        }
    }

    // MARK: The fixed list

    /// Every event with every value it can have.
    public static let all: [AnalyticsEvent] = {
        var all: [AnalyticsEvent] = [.consentAccepted, .programFailed]
        all += OnboardingStep.allCases.map { .onboardingStepViewed($0) }
        all += Mode.allCases.map { .onboardingCompleted($0) }
        all += Wait.allCases.map { .programReady($0) }
        for source in PaywallSource.allCases {
            for layout in PaywallLayout.allCases {
                all += [.paywallViewed(source, layout), .paywallClosed(source, layout)]
            }
        }
        for plan in Plan.allCases { all += [.subscriptionStarted(plan, trial: true), .subscriptionStarted(plan, trial: false)] }
        all += WorkoutNumber.allCases.map { .workoutLogged($0) }
        all += MealMethod.allCases.map { .mealLogged($0) }
        for kind in CheckinKind.allCases { all += [.checkinOpened(kind), .checkinCompleted(kind)] }
        return all
    }()

    /// Event name → property → the values it may have.
    private static let vocabulary: [String: [String: Set<String>]] = all.reduce(into: [:]) { list, event in
        list[event.name, default: [:]].merge(event.properties.mapValues { [$0] }) { $0.union($1) }
    }

    /// What PostHog's SDK may add by itself. Left out on purpose: iPhone model, screen size,
    /// language, time zone, Wi-Fi or mobile data, and the device id.
    private static let sdkProperties: Set<String> = [
        "$app_version", "$app_build", "$os_name", "$os_version", "$lib", "$lib_version", "$session_id",
        // Instructions to PostHog: keep no profile of the person, don't look up where they are.
        "$process_person_profile", "$geoip_disable",
    ]

    /// The last check before an event leaves the phone, whoever made it. Nil: an event that
    /// isn't on the list, so don't send it. Otherwise only the properties that are.
    public static func allowed(name: String, properties: [String: Any]) -> [String: Any]? {
        guard let own = vocabulary[name] else { return nil }
        return properties.filter { key, value in
            if sdkProperties.contains(key) { return true }
            guard let values = own[key], let value = value as? String else { return false }
            return values.contains(value)
        }
    }
}

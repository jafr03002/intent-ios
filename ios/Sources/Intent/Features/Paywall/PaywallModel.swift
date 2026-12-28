import Foundation
import IntentAPI
import IntentCore
import Observation
import RevenueCat

/// The five paywall layouts (research write-up: Lavish "Intent paywall"). One model and
/// one copy table feed all of them, so swapping the live layout is a one-word change.
enum PaywallVariant: String, CaseIterable, Identifiable, Sendable {
    /// A: benefit rows, annual/monthly cards and a Today / Day 5 / Day 7 trial timeline.
    case timeline
    /// B: opens on the user's own generated plan, then compact benefits and plans.
    case yourPlan
    /// C: Free vs Pro checkmark table.
    case compare
    /// C2: two tier cards side by side, Free muted, Pro outlined ("Everything in Free, plus").
    case compareCards
    /// C3: one row per category, the free way and the Pro way under it.
    case compareRows
    /// C4: a Free | Pro switch over one feature list; Free locks the Pro rows.
    case compareToggle
    /// D: one swipeable card per benefit, price and button pinned below.
    case carousel
    /// E: a short coach's note and the annual plan only, "View all plans" for monthly.
    case single

    var id: String { rawValue }

    /// The layout the app shows. Change here once a winner is picked.
    static let live: PaywallVariant = .compare

    /// Shows the paywall in onboarding, straight after the start day is saved.
    /// Release builds have no RevenueCat key yet, so until App Store products exist the
    /// button there shows "Purchases aren't available yet"; closing carries on.
    static let showInOnboarding = true
}

/// All paywall wording in one place, so copy changes never touch a layout.
enum PaywallCopy {
    struct Benefit: Identifiable, Hashable {
        let id: String
        let symbol: String
        /// Chip label (B, E).
        let short: String
        let title: String
        let line: String
    }

    static let headline = "Your coach, in your pocket"
    static let subhead = "Everything adapts to you, every week."

    /// Value order: the weekly check-in is the core of the product, then the program.
    static let benefits: [Benefit] = [
        Benefit(id: "checkins", symbol: "calendar.badge.checkmark", short: "Weekly check-ins",
                title: "Coached every week", line: "Your plan adapts to your real progress."),
        Benefit(id: "program", symbol: "dumbbell", short: "Your program",
                title: "Built around your body", line: "Your goal, days and gym, planned."),
        Benefit(id: "nutrition", symbol: "fork.knife", short: "Meal plan",
                title: "Eat without guesswork", line: "Meals sized to your target. Log by voice."),
        Benefit(id: "progress", symbol: "chart.line.uptrend.xyaxis", short: "Progress",
                title: "See yourself get stronger", line: "Lifts, weight and records, charted."),
    ]

    /// Free vs Pro rows (variant C). Logging and progress cost nothing to run, so they stay free.
    static let comparison: [(title: String, free: Bool)] = [
        ("Workout logger", true),
        ("Progress charts", true),
        ("Daily tracking", true),
        ("AI-built program", false),
        ("Weekly check-ins", false),
        ("Meal plan", false),
        ("Nutrition logging", false),
    ]

    /// C2's tier cards.
    static let freeTier = ["Workout logger", "Progress charts", "Daily tracking"]
    static let proTier = ["Everything in Free", "AI-built program", "Weekly check-ins", "Meal plan", "Nutrition logging"]

    /// C2 in onboarding, over the graph of their road to the goal.
    static let unlockTitle = "Unlock the full Intent app."
    static func unlockLine(goal: String?) -> String {
        goal.map { "Your road to \($0), coached every week." } ?? "Your plan, coached every week."
    }

    /// C outside onboarding (Settings): one-line title and a plain line under it.
    static let upgradeTitle = "Upgrade to Pro"
    static let upgradeLine = "Your own program and meal plan, updated every week."

    /// Under the 3-month price, only for someone losing weight.
    static let cutLine = "Covers your cut"

    /// C3: the same category, the free way and the Pro way.
    static let twoWays: [(symbol: String, title: String, free: String, pro: String)] = [
        ("dumbbell", "Program", "You build it yourself", "Built around your body and goal"),
        ("calendar.badge.checkmark", "Check-ins", "You adjust on your own", "Your plan adapts every week"),
        ("fork.knife", "Nutrition", "You log calories yourself", "Meal plan, logged by voice"),
        ("chart.line.uptrend.xyaxis", "Progress", "Charts and records", "Charts and records"),
    ]

    /// C4's line under the switch.
    static let freeLine = "Log workouts and see your progress."
    static let proLine = "A coach that plans, checks in and adjusts."

    static let coachNote = "I'll tune your plan every week, so it keeps working after the first month."
    static let reassurance = "No payment now · Cancel anytime"

    // Apple 3.1.2: Terms (EULA) and Privacy must be reachable from the paywall.
    // Terms: Apple's standard EULA until Intent has its own. Privacy: our own page, on the
    // same host as the API (docs/legal); it shows once PUBLISH_LEGAL_PAGES=1 is set.
    // intent.app isn't ours, so it must never be linked.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyURL = IntentEnvironment.productionOrigin.appending(path: "privacy")
}

/// One purchasable plan as the paywall shows it.
struct PaywallPlan: Identifiable, Hashable {
    enum Kind: String, Hashable { case annual, quarterly, monthly }
    let kind: Kind
    /// "$69.99"
    let price: String
    /// "$5.83" for annual, nil for monthly.
    let perMonth: String?
    /// "Save 61%" for annual.
    let badge: String?
    /// Free-trial days, 0 if none.
    let trialDays: Int
    /// The RevenueCat package to buy; nil for the placeholder plans.
    let package: Package?

    var id: Kind { kind }
    var title: String {
        switch kind { case .annual: "Annual"; case .quarterly: "3 months"; case .monthly: "Monthly" }
    }
    /// "then $69.99/year"
    var period: String {
        switch kind { case .annual: "year"; case .quarterly: "3 months"; case .monthly: "month" }
    }
    /// "$69.99/yr" on the cards.
    var shortPeriod: String {
        switch kind { case .annual: "yr"; case .quarterly: "3 mo"; case .monthly: "mo" }
    }
    /// "12 months" on C's plan columns.
    var length: String {
        switch kind { case .annual: "12 months"; case .quarterly: "3 months"; case .monthly: "1 month" }
    }
    /// For the usage statistics.
    var analyticsPlan: AnalyticsEvent.Plan {
        switch kind { case .annual: .annual; case .quarterly: .quarterly; case .monthly: .monthly }
    }
    /// "Billed yearly"
    var billed: String {
        switch kind { case .annual: "Billed yearly"; case .quarterly: "Billed every 3 months"; case .monthly: "Billed monthly" }
    }

    static func == (a: PaywallPlan, b: PaywallPlan) -> Bool { a.kind == b.kind && a.price == b.price }
    func hash(into h: inout Hasher) { h.combine(kind); h.combine(price) }

    // PLACEHOLDER prices until App Store Connect products exist (research range for an
    // AI coaching app: $14.99-24.99/mo, $59.99-79.99/yr). Live prices come from
    // RevenueCat's current offering whenever it loads.
    @MainActor static let placeholders: [PaywallPlan] = [
        PaywallPlan(kind: .annual, price: "$69.99", perMonth: "$5.83", badge: "Save 61%", trialDays: 7, package: nil),
        PaywallPlan(kind: .quarterly, price: "$34.99", perMonth: "$11.66", badge: "Save 22%", trialDays: 0, package: nil),
        PaywallPlan(kind: .monthly, price: "$14.99", perMonth: nil, badge: nil, trialDays: 0, package: nil),
    ]
}

@MainActor @Observable
final class PaywallModel {
    var plans: [PaywallPlan] = PaywallPlan.placeholders
    var selected: PaywallPlan.Kind = .annual
    var isPurchasing = false
    var isRestoring = false
    var error: String?

    /// Where the prices on screen come from. The placeholders are not the store's, so
    /// while the real ones load, or after that failed, no price is shown at all.
    enum Prices: Equatable { case placeholder, loading, live, failed }
    private(set) var prices: Prices

    private let isMock: Bool
    private let onUnlocked: () -> Void

    /// `pricesFail` is for CI's screenshot of the store not answering.
    init(isMock: Bool, pricesFail: Bool = false, onUnlocked: @escaping () -> Void) {
        self.isMock = isMock
        self.onUnlocked = onUnlocked
        prices = pricesFail ? .failed : (!isMock && Subscriptions.isConfigured ? .loading : .placeholder)
    }

    var pricesHidden: Bool { prices == .loading || prices == .failed }

    var selectedPlan: PaywallPlan { plans.first { $0.kind == selected } ?? plans[0] }
    var annual: PaywallPlan? { plans.first { $0.kind == .annual } }
    var monthly: PaywallPlan? { plans.first { $0.kind == .monthly } }

    /// "Start free trial" while the picked plan has one, else "Continue".
    var ctaTitle: String {
        if pricesHidden { return prices == .failed ? "Try again" : "Loading" }
        return selectedPlan.trialDays > 0 ? "Start free trial" : "Continue"
    }

    /// The billed price, at least as prominent as the trial (Apple 3.1.2).
    var termsLine: String {
        if pricesHidden { return prices == .failed ? "I couldn't load the prices. Check your connection." : "Loading the prices" }
        let p = selectedPlan
        return p.trialDays > 0
            ? "\(p.trialDays) days free, then \(p.price)/\(p.period)"
            : "\(p.price)/\(p.period), renews automatically"
    }

    var reassurance: String {
        selectedPlan.trialDays > 0 && !pricesHidden ? PaywallCopy.reassurance : "Cancel anytime"
    }

    /// Swaps the placeholders for the App Store's localized prices, when RevenueCat is up.
    func load() async {
        guard !isMock, Subscriptions.isConfigured else { return }
        if prices != .live { prices = .loading }
        // Whatever goes wrong below, the placeholders never pass for the store's prices.
        defer { if prices == .loading { prices = .failed } }
        do {
            guard let offering = try await Purchases.shared.offerings().current else { return }
            var live: [PaywallPlan] = []
            let monthlyPrice = offering.monthly?.storeProduct.price
            if let a = offering.annual {
                let p = a.storeProduct
                var badge: String?
                if let m = monthlyPrice, m > 0 {
                    let save = 1 - (p.price as NSDecimalNumber).doubleValue / ((m as NSDecimalNumber).doubleValue * 12)
                    if save > 0.05 { badge = "Save \(Int((save * 100).rounded()))%" }
                }
                live.append(PaywallPlan(kind: .annual, price: p.localizedPriceString, perMonth: p.localizedPricePerMonth,
                                        badge: badge, trialDays: Self.trialDays(p), package: a))
            }
            if let q = offering.threeMonth {
                let p = q.storeProduct
                var badge: String?
                if let m = monthlyPrice, m > 0 {
                    let save = 1 - (p.price as NSDecimalNumber).doubleValue / ((m as NSDecimalNumber).doubleValue * 3)
                    if save > 0.05 { badge = "Save \(Int((save * 100).rounded()))%" }
                }
                live.append(PaywallPlan(kind: .quarterly, price: p.localizedPriceString, perMonth: p.localizedPricePerMonth,
                                        badge: badge, trialDays: Self.trialDays(p), package: q))
            }
            if let m = offering.monthly {
                let p = m.storeProduct
                live.append(PaywallPlan(kind: .monthly, price: p.localizedPriceString, perMonth: nil,
                                        badge: nil, trialDays: Self.trialDays(p), package: m))
            }
            if !live.isEmpty {
                plans = live
                prices = .live
                if !live.contains(where: { $0.kind == selected }) { selected = live[0].kind }
            }
        } catch {
            appLog.error("paywall: offerings failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func trialDays(_ product: StoreProduct) -> Int {
        guard let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial else { return 0 }
        let period = intro.subscriptionPeriod
        switch period.unit {
        case .day: return period.value
        case .week: return period.value * 7
        case .month: return period.value * 30
        case .year: return period.value * 365
        @unknown default: return 0
        }
    }

    func purchase() async {
        error = nil
        if prices == .failed { return await load() }
        guard prices != .loading else { return }
        guard let package = selectedPlan.package else {
            // Mock / placeholder plans: nothing to buy yet.
            if isMock { onUnlocked() } else { error = "Purchases aren't available yet." }
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if !result.userCancelled, result.customerInfo.entitlements[Subscriptions.proEntitlement]?.isActive == true {
                Analytics.capture(.subscriptionStarted(selectedPlan.analyticsPlan, trial: selectedPlan.trialDays > 0))
                onUnlocked()
            }
        } catch {
            self.error = "The purchase didn't go through. Try again."
            appLog.error("paywall: purchase failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func restore() async {
        error = nil
        guard Subscriptions.isConfigured else { error = "Nothing to restore."; return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            let info = try await Purchases.shared.restorePurchases()
            if info.entitlements[Subscriptions.proEntitlement]?.isActive == true {
                onUnlocked()
            } else {
                error = "No active subscription found."
            }
        } catch {
            self.error = "Couldn't restore. Try again."
            appLog.error("paywall: restore failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

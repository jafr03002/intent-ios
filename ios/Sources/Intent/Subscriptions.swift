import Foundation
import IntentAPI
import RevenueCat

/// APP-6: RevenueCat, the layer over StoreKit that sells and tracks Intent Pro.
///
/// The keys below are RevenueCat's *public* SDK keys: they are meant to ship inside
/// the app and grant nothing on their own. The secret key (`sk_...`) and the webhook
/// secret never go in this repo (ios/ is mirrored to a public repo); they live only in
/// the API server's environment.
///
/// - Debug (CI simulator, the Sideloadly ipa): the Test Store key. Purchases are fake
///   and need no Apple account. RevenueCat refuses a Test Store key in a release build.
/// - Release (TestFlight, App Store): the App Store key (`appl_...`), which exists once
///   the app is set up in App Store Connect. Until then Release builds don't configure
///   RevenueCat at all.
@MainActor
enum Subscriptions {
    #if DEBUG
    private static let apiKey: String? = "test_XnHCRXioLgKJheBCKTWJnsNbGpF"
    #else
    private static let apiKey: String? = nil
    #endif

    /// The entitlement every Pro product unlocks (RevenueCat dashboard → Entitlements).
    static let proEntitlement = "pro"

    private(set) static var isConfigured = false

    /// Once, at launch. Skipped in mock mode, so CI screenshots never touch RevenueCat.
    static func configure(isMock: Bool) {
        guard !isMock, !isConfigured, let apiKey else { return }
        #if DEBUG
        Purchases.logLevel = .debug
        #endif
        Purchases.configure(withAPIKey: apiKey)
        isConfigured = true
    }

    /// Whether this account already has Pro: bought on this Apple account, or on the
    /// server's record. False when neither answers.
    static func isPro(_ client: IntentAPIClient) async -> Bool {
        if isConfigured, let info = try? await Purchases.shared.customerInfo(),
           info.entitlements[proEntitlement]?.isActive == true { return true }
        return (try? await client.api.getSubscription().ok.body.json)?.plan == "pro"
    }

    /// Ties purchases to the Clerk user id, the same id the API keys `subscriptions` by,
    /// so the server webhook can find the row. Signed out → back to an anonymous id, so
    /// the next account on this phone doesn't inherit Pro.
    static func identify(_ userId: String?) async {
        guard isConfigured else { return }
        do {
            if let userId {
                _ = try await Purchases.shared.logIn(userId)
            } else if !Purchases.shared.isAnonymous {
                _ = try await Purchases.shared.logOut()
            }
        } catch {
            appLog.error("RevenueCat identify failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

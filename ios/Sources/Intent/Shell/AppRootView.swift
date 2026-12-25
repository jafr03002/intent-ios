import IntentAPI
import IntentAuth
import IntentCore
import IntentDesign
import SwiftUI

/// The real app flow: sign-in gate → onboarding gate → tab shell.
/// In mock mode the sign-in gate is skipped.
struct AppRootView: View {
    @Environment(AppServices.self) private var services
    @State private var onboarding: OnboardingGate = .checking
    /// Bumped by "Try again" to re-run the profile check.
    @State private var attempt = 0
    /// The cold-launch splash stays up for a beat even when the gates resolve at once.
    @State private var splashDone = false

    /// `legal`: onboarded, but without a current acceptance of the terms, consents and
    /// health check (LEGAL-1a) - an account from before it existed, someone who left at
    /// the doctor step, withdrawn consent, or updated texts.
    enum OnboardingGate: Equatable { case checking, needed, legal, done, failed(String) }

    /// Identifies who the gate was checked for: a different account (sign out, then a
    /// new sign-up) must be checked from scratch, never inherit the last one's answer.
    private struct CheckKey: Equatable {
        var user: String?
        var attempt: Int
    }

    var body: some View {
        Group {
            if services.isMock || services.auth.state.isSignedIn {
                switch onboarding {
                case .checking: loading
                case .needed: OnboardingScreen(asksAnalytics: Analytics.shouldAsk, onFinished: {
                    if !services.isMock, let id = services.auth.state.user?.id { OnboardingGateCache.markOnboarded(id) }
                    onboarding = .done
                })
                case .done where services.needsLegalAcceptance, .legal:
                    LegalFlowView(onDone: { _ in
                        services.needsLegalAcceptance = false
                        onboarding = .done
                    })
                case .done: MainTabView()
                case .failed(let detail): failed(detail)
                }
            } else if case .signedOut = services.auth.state {
                SignInView(session: services.auth)
            } else {
                loading
            }
        }
        .task(id: CheckKey(user: services.isMock ? "mock" : services.auth.state.user?.id, attempt: attempt)) {
            // A different (or no) account: nothing read for the last one may be reused.
            await services.api.invalidateCache()
            if !services.isMock, case .signedIn(let user) = services.auth.state {
                await Subscriptions.identify(user.id)
            } else if case .signedOut = services.auth.state {
                await Subscriptions.identify(nil)
                Analytics.signedOut()
            }
            guard services.isMock || services.auth.state.isSignedIn else {
                onboarding = .checking
                if case .signedOut = services.auth.state {
                    OnboardingGateCache.clear()
                    // Sign-out and account deletion both end here: no reminders for an
                    // account that is no longer on this phone.
                    await Reminders.shared.clearAll()
                }
                return
            }
            // A returning user this device has already seen through onboarding: open
            // the app at once, so its screens start loading under the launch splash
            // instead of after a profile round trip, and confirm the answer below.
            let userId = services.isMock ? nil : services.auth.state.user?.id
            let assumedDone = userId.map(OnboardingGateCache.isOnboarded) ?? false
            onboarding = assumedDone ? .done : .checking
            let checked = await checkOnboarding()
            guard !Task.isCancelled else { return }
            switch checked {
            case .done, .legal:
                if let userId { OnboardingGateCache.markOnboarded(userId) }
            case .needed:
                OnboardingGateCache.clear()
            case .failed:
                // Known to be onboarded: keep the app up (its screens show their own
                // load state) rather than block it on this check.
                if assumedDone { return }
            case .checking:
                break
            }
            if onboarding != checked { onboarding = checked }
        }
        .overlay {
            if !splashDone {
                IntentSplashView(animated: true)
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation(.easeOut(duration: 0.4)) { splashDone = true }
                    }
            }
        }
    }

    /// Still checking sign-in or the profile: the splash, static, so the launch
    /// overlay fades out onto the same screen when the checks run long.
    private var loading: some View {
        IntentSplashView()
    }

    /// The profile check failed, so we can't tell a new user (onboarding) from an
    /// existing one (the app). Guessing "existing" used to drop brand-new users on an
    /// empty dashboard with no way into onboarding, so ask them to retry instead.
    private func failed(_ detail: String) -> some View {
        ZStack {
            Color.intent.background.ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Couldn't load your profile")
                    .font(.intent(20, .semibold)).foregroundStyle(Color.intent.foreground)
                Text("Check your connection and try again.")
                    .font(.intent(14)).foregroundStyle(Color.intent.mutedForeground)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.intent(12)).foregroundStyle(Color.intent.mutedForeground.opacity(0.7))
                    .multilineTextAlignment(.center)
                Button("Try again") { attempt += 1 }
                    .buttonStyle(.intentPrimary)
                    .padding(.top, 10)
                if !services.isMock {
                    Button("Sign out") { Task { try? await services.auth.signOut() } }
                        .buttonStyle(.intentOutline)
                }
            }
            .padding(.horizontal, 24)
        }
    }

    /// No profile (404) or an unfinished one means onboarding. A profile that exists
    /// but whose body didn't decode still means "onboarded": the server only creates
    /// profiles at the end of onboarding (and stamps them complete).
    private func checkOnboarding() async -> OnboardingGate {
        do {
            switch try await services.api.api.getProfile() {
            case .ok(let ok):
                let profile = try ok.body.json
                guard profile.onboardingComplete else { return .needed }
                return LegalTexts.hasCurrentConsent(version: profile.legalVersion, acceptedAt: profile.legalAcceptedAt) ? .done : .legal
            case .notFound: return .needed
            case .undocumented(let code, let payload):
                let error = await IntentAPIError.undocumented(statusCode: code, payload)
                appLog.error("profile check: \(error.localizedDescription, privacy: .public)")
                return .failed(error.localizedDescription)
            }
        } catch {
            if let status = IntentAPIError.undecodableSuccessStatus(error) {
                appLog.error("profile check: undecodable \(status) body, treating as onboarded: \(String(describing: error), privacy: .public)")
                return .done
            }
            let mapped = IntentAPIError.from(error)
            appLog.error("profile check failed: \(String(describing: error), privacy: .public)")
            return .failed(mapped.localizedDescription)
        }
    }
}

/// Remembers the account this device last saw finish onboarding, so a cold launch
/// can skip waiting on the profile check for it. Only "onboarded" is remembered: the
/// server never un-completes a profile, and the check still runs on every launch, so
/// a deleted profile (404) clears this and routes back to onboarding.
private enum OnboardingGateCache {
    private static let key = "intent.onboardedUserId"

    static func isOnboarded(_ userId: String) -> Bool {
        UserDefaults.standard.string(forKey: key) == userId
    }

    static func markOnboarded(_ userId: String) {
        guard !isOnboarded(userId) else { return }
        UserDefaults.standard.set(userId, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

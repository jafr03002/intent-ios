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
    enum OnboardingGate: Equatable { case checking, needed, legal, done, failed(IntentFailure) }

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
                    // Over the start screen, once its launch animation is through.
                    IntentSplashView()
                        .legalSheet(isPresented: .constant(splashDone)) {
                            LegalFlowView(onDone: { _ in
                                services.needsLegalAcceptance = false
                                onboarding = .done
                            })
                        }
                case .done: MainTabView()
                case .failed(let failure): failed(failure)
                }
            } else if case .signedOut = services.auth.state {
                WelcomeView(session: services.auth)
            } else {
                loading
            }
        }
        .task(id: CheckKey(user: services.isMock ? "mock" : services.auth.state.user?.id, attempt: attempt)) {
            // A different (or no) account: nothing read for the last one may be reused.
            await services.api.invalidateCache()
            if !services.isMock {
                services.api.connection.startMonitoring()
                switch services.auth.state {
                case .signedIn(let user): await services.api.useSavedReads(for: user.id)
                case .signedOut:
                    // Nothing read for an account stays behind when it signs out.
                    await services.api.useSavedReads(for: nil)
                    services.api.connection.reset()
                default: break
                }
            }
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
        // The first check failed with no network: carry on by itself once there is one.
        .onChange(of: services.api.connection.restored) { _, _ in
            if case .failed = onboarding { attempt += 1 }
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
    /// overlay fades out onto the same screen when the checks run long. After a while it
    /// says why: a first launch with no network waits here for the sign-in service.
    private var loading: some View {
        IntentSplashView()
            .overlay(alignment: .bottom) { SlowStartNote(connection: services.api.connection) }
    }

    /// The profile check failed, so we can't tell a new user (onboarding) from an
    /// existing one (the app). Guessing "existing" used to drop brand-new users on an
    /// empty dashboard with no way into onboarding, so ask them to retry instead.
    private func failed(_ failure: IntentFailure) -> some View {
        ZStack {
            Color.intent.background.ignoresSafeArea()
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        LoadFailureView(failure: failure) {
                            let result = await checkOnboarding()
                            if onboarding != result { onboarding = result }
                        }
                        if !services.isMock, failure.kind != .signedOut {
                            Button("Sign out") { Task { try? await services.auth.signOut() } }
                                .font(.intent(14))
                                .foregroundStyle(Color.intent.mutedForeground)
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                                .padding(.top, -64)
                        }
                    }
                    .padding(.horizontal, IntentSpacing.gutter)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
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
                return .failed(IntentFailure(error))
            }
        } catch {
            if let status = IntentAPIError.undecodableSuccessStatus(error) {
                appLog.error("profile check: undecodable \(status) body, treating as onboarded: \(String(describing: error), privacy: .public)")
                return .done
            }
            appLog.error("profile check failed: \(String(describing: error), privacy: .public)")
            return .failed(IntentFailure(error))
        }
    }
}

/// Under the splash when the app has been starting for a while.
private struct SlowStartNote: View {
    let connection: ConnectionStatus
    @State private var visible = false

    var body: some View {
        Text(connection.isOffline
             ? "You're offline. I'll open as soon as you have a connection."
             : "Still starting. This can take a moment on a slow connection.")
            .font(.intent(13))
            .foregroundStyle(Color.intent.mutedForeground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(!visible)
            .task {
                guard (try? await Task.sleep(for: .seconds(6))) != nil else { return }
                withAnimation(.easeOut(duration: 0.4)) { visible = true }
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

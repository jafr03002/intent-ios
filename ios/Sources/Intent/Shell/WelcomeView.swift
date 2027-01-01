import IntentAuth
import IntentDesign
import SwiftUI

/// The first screen a signed-out person sees (IOS-3): graphite liquid metal, the
/// Intent sun, the name, one line, and the sign-in buttons.
///
/// "Continue with Apple" is the native Apple flow through Clerk (one tap, Face ID,
/// "Hide My Email"); it signs in or creates the account, so there's no separate
/// "I already have an account". Email and everything else (Google) stay Clerk's
/// prebuilt `SignInView` in a sheet.
struct WelcomeView: View {
    let session: AuthSession

    @State private var showingAuth = false
    @State private var appleBusy = false
    @State private var appleError: String?
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            WelcomeLiquid()

            // Fills the screen; scrolls only when it can't fit (largest text sizes, landscape).
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)
                        VStack(spacing: 18) {
                            sun
                            Text("Intent")
                                .font(.intent(44, .light, relativeTo: .largeTitle))
                                .foregroundStyle(.white)
                            Text("Live with intention.")
                                .font(.intent(16, .light))
                                .foregroundStyle(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                        }
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared || reduceMotion ? 0 : 12)
                        Spacer(minLength: 32)
                        VStack(spacing: 12) {
                            Button { Task { await continueWithApple() } } label: {
                                HStack(spacing: 8) {
                                    if appleBusy {
                                        ProgressView().tint(.black)
                                    } else {
                                        Image(systemName: "apple.logo")
                                    }
                                    Text("Continue with Apple")
                                }
                            }
                            .buttonStyle(WelcomeButtonStyle(filled: true, font: .system(.body, weight: .medium)))
                            .accessibilityLabel("Continue with Apple")
                            .disabled(appleBusy)

                            Button("Continue with email") { showingAuth = true }
                                .buttonStyle(WelcomeButtonStyle(filled: false, font: .intent(17, .medium)))

                            Button("More options") { showingAuth = true }
                                .font(.intent(14))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(minHeight: 44)

                            if let appleError {
                                Text(appleError)
                                    .font(.intent(13))
                                    .foregroundStyle(Color.intent.mutedForeground)
                                    .multilineTextAlignment(.center)
                                    .transition(.opacity)
                            }
                        }
                        // Phone-wide buttons on an iPad or in landscape too.
                        .frame(maxWidth: 440)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                        .opacity(appeared ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.7)) { appeared = true }
        }
        .sheet(isPresented: $showingAuth) {
            // Clerk's own sign-in / sign-up flow (email, Google); it picks sign-in or
            // sign-up from what the person types.
            SignInView(session: session) { showingAuth = false }
                .presentationDragIndicator(.visible)
        }
    }

    /// The HD sun: the 96px mark is soft at this size.
    @ViewBuilder private var sun: some View {
        if let image = IntentBrand.sunImageHD {
            image.resizable().interpolation(.high).scaledToFit().frame(width: 64, height: 64).accessibilityHidden(true)
        } else {
            IntentSunMark(size: 64)
        }
    }

    private func continueWithApple() async {
        appleBusy = true
        defer { appleBusy = false }
        withAnimation { appleError = nil }
        do {
            try await session.signInWithApple()
            // AuthSession turns signed in; AppRootView moves on by itself.
        } catch AppleSignInError.cancelled {
            // They closed Apple's sheet: nothing to say.
        } catch {
            appLog.error("apple sign-in failed: \(String(describing: error), privacy: .public)")
            withAnimation { appleError = "Sign in with Apple didn't work. Try again, or continue with email." }
        }
    }
}

/// The two sign-in pills, in sentence case as Apple's button guidelines ask (the app's
/// own pills are in capitals): white for Apple with the system font, outlined for email.
private struct WelcomeButtonStyle: ButtonStyle {
    let filled: Bool
    let font: Font
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: IntentMetrics.controlHeight)
            .foregroundStyle(filled ? .black : .white)
            .background(Capsule().fill(.white.opacity(filled ? (configuration.isPressed ? 0.85 : 1) : (configuration.isPressed ? 0.15 : 0))))
            .overlay {
                if !filled { Capsule().strokeBorder(.white.opacity(0.9), lineWidth: IntentMetrics.hairline) }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.7)
    }
}

/// `-IntentScreen welcome`: the welcome screen with the real auth session, so the
/// sheet behind its buttons is the real Clerk one.
struct WelcomeDebugView: View {
    @Environment(AppServices.self) private var services
    var body: some View { WelcomeView(session: services.auth) }
}

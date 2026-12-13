import IntentAuth
import IntentDesign
import SwiftUI

/// The first screen a signed-out person sees (IOS-3): the Intent sun, the name, one
/// line, and two native-looking buttons. Sign-in itself stays Clerk's prebuilt
/// `SignInView` in a sheet, so every method enabled in Clerk (email, Google, and
/// Apple once it's switched on - APP-2) keeps working without our own auth code.
struct WelcomeView: View {
    let session: AuthSession

    @State private var showingAuth = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            IntentEclipseBackdrop().opacity(0.55)

            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 18) {
                    IntentSunMark(size: 64)
                    Text("Intent")
                        .font(.intent(44, .light, relativeTo: .largeTitle))
                        .foregroundStyle(.white)
                    Text("Your AI strength and nutrition coach.")
                        .font(.intent(16, .light))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .multilineTextAlignment(.center)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared || reduceMotion ? 0 : 12)
                Spacer()
                VStack(spacing: 12) {
                    Button("Get started") { showingAuth = true }
                        .buttonStyle(.intentPrimary)
                    Button("I already have an account") { showingAuth = true }
                        .buttonStyle(.intentOutline)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .opacity(appeared ? 1 : 0)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.7)) { appeared = true }
        }
        .sheet(isPresented: $showingAuth) {
            // Clerk's own sign-in / sign-up flow; it picks sign-in or sign-up from
            // what the person types, so both buttons open the same sheet.
            SignInView(session: session) { showingAuth = false }
                .presentationDragIndicator(.visible)
        }
    }
}

/// `-IntentScreen welcome`: the welcome screen with the real auth session, so the
/// sheet behind its buttons is the real Clerk one.
struct WelcomeDebugView: View {
    @Environment(AppServices.self) private var services
    var body: some View { WelcomeView(session: services.auth) }
}

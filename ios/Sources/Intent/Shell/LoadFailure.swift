import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

// What the app says when it can't reach the server. Every screen that loads something
// uses these, so "offline", "my side", "signed out" and "limit reached" look and read the
// same everywhere, and none of them can be mistaken for "you have nothing here yet".

/// The page a screen shows when its first load failed: what happened, and a way on.
struct LoadFailureView: View {
    let failure: IntentFailure
    /// Runs the load again; the button spins until it's done.
    let retry: () async -> Void

    @Environment(AppServices.self) private var services
    @State private var working = false
    @State private var signOutFailed = false

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.intent.card))
                .padding(.bottom, 20)
                .accessibilityHidden(true)
            Text(failure.title)
                .font(.intent(28, .light)).tracking(-0.56)
                .foregroundStyle(Color.intent.foreground)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(signOutFailed ? "I couldn't reach the sign-in service. Try again in a moment." : failure.message)
                .intentText(.lede)
                .foregroundStyle(Color.intent.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.top, 10)
                .padding(.bottom, 28)
            if failure.canRetry {
                Button(action: act) {
                    HStack(spacing: 8) {
                        if working { ProgressView().tint(.black) }
                        Text(failure.kind == .signedOut ? "Sign in again" : "Try again").intentText(.button)
                    }
                    .padding(.horizontal, 32)
                    .frame(minHeight: IntentMetrics.controlHeight)
                    .foregroundStyle(Color.intent.primaryForeground)
                    .background(Capsule().fill(Color.intent.primary))
                }
                .buttonStyle(.plain)
                .disabled(working)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var symbol: String {
        switch failure.kind {
        case .offline: "wifi.slash"
        case .slow, .limit: "clock"
        case .server: "exclamationmark.circle"
        case .signedOut: "person.crop.circle"
        }
    }

    private func act() {
        guard !working else { return }
        working = true
        Task {
            if failure.kind == .signedOut {
                do { try await services.auth.signOut() } catch { signOutFailed = true }
            } else {
                await retry()
            }
            working = false
        }
    }
}

/// The same for one part of a page that otherwise loaded: a line and a "Try again".
struct LoadFailureRow: View {
    let text: String
    let retry: () async -> Void
    @State private var working = false

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .intentText(.caption)
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard !working else { return }
                working = true
                Task { await retry(); working = false }
            } label: {
                Text("Try again")
                    .font(.intent(13, .medium))
                    .foregroundStyle(Color.intent.foreground)
                    .opacity(working ? 0 : 1)
                    .overlay { if working { ProgressView().controlSize(.small) } }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(working)
        }
        .padding(.horizontal, IntentSpacing.rowInset)
        .padding(.vertical, 4)
        .intentSurface(radius: IntentRadius.notice)
    }
}

extension View {
    /// Loads again when the connection is back, or when answers that were too slow to wait
    /// for have arrived. Only fires if something on screen was missing or out of date.
    func reloadsWhenBackOnline(_ reload: @escaping () async -> Void) -> some View {
        modifier(ReloadWhenBackOnline(reload: reload))
    }
}

private struct ReloadWhenBackOnline: ViewModifier {
    let reload: () async -> Void
    @Environment(AppServices.self) private var services

    func body(content: Content) -> some View {
        content.onChange(of: services.api.connection.refreshToken) { _, _ in Task { await reload() } }
    }
}

/// `try await`, as a value: several loads can run side by side and still each say why
/// they failed.
func loadResult<Value: Sendable>(_ work: @Sendable () async throws -> Value) async -> Result<Value, any Error> {
    do { return .success(try await work()) } catch { return .failure(error) }
}

extension Result where Failure == any Error {
    var value: Success? { try? get() }
    var failure: IntentFailure? {
        if case .failure(let error) = self { return IntentFailure(error) }
        return nil
    }
}

// MARK: - Status line

/// One quiet line above the tab bar while the app isn't up to date with the server:
/// workouts still to upload, or saved data on screen. Nothing there means all is well.
struct ShellStatusLine: View {
    let uploads: WorkoutUploader
    let connection: ConnectionStatus
    @State private var reviewing = false

    private struct Line: Equatable {
        var symbol: String
        var text: String
        var action: String?
    }

    private var line: Line? {
        if let text = WorkoutUpload.statusLine(uploads.pending) {
            let refused = uploads.pending.contains { $0.rejection != nil }
            return Line(symbol: refused ? "exclamationmark.circle" : "arrow.up.circle", text: text,
                        action: uploads.isUploading ? nil : (refused ? "Review" : (connection.isOffline ? nil : "Upload now")))
        }
        if connection.isOffline { return Line(symbol: "wifi.slash", text: "You're offline. Your sets are saved on this phone.") }
        if connection.savedSince != nil { return Line(symbol: "clock", text: "Slow connection. Showing what's saved on this phone.") }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let line {
                Button(action: act) {
                    HStack(spacing: 8) {
                        if uploads.isUploading {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: line.symbol).font(.system(size: 12, weight: .regular))
                        }
                        Text(line.text)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if let action = line.action {
                            Text(action).foregroundStyle(Color.intent.foreground)
                        }
                    }
                    .font(.intent(12.5))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.intent.card))
                    .frame(minHeight: line.action == nil ? 36 : 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(line.action != nil)
                .accessibilityRemoveTraits(line.action == nil ? .isButton : [])
                .padding(.horizontal, 16)
                .padding(.bottom, 6) // clear of the floating tab bar
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.2), value: line)
        .announces(line?.text)
        .confirmationDialog(review.title, isPresented: $reviewing, titleVisibility: .visible) {
            Button("Try again") { uploads.retryAll() }
            // Every refused workout goes, so the button says how many.
            Button(review.delete, role: .destructive) {
                for item in uploads.pending where item.rejection != nil { uploads.discard(item.id) }
            }
            Button(review.keep, role: .cancel) {}
        } message: {
            Text(review.message)
        }
    }

    private var review: WorkoutUpload.ReviewWords { WorkoutUpload.reviewWords(uploads.pending) }

    private func act() {
        if uploads.pending.contains(where: { $0.rejection != nil }) { reviewing = true } else { uploads.flush() }
    }
}

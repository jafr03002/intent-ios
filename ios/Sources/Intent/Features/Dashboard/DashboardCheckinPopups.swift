import IntentCore
import IntentDesign
import SwiftUI

// The one-off moments around the check-in card (design review 2026-12-19,
// .lavish/checkin-popups.html): which one shows, and when, is `CheckinPopups`.
//
// - Ready (option C): a centered card over the blurred dashboard, Genie waving.
// - First week done (option A): full screen over the wash, Genie cheering, three
//   numbers from the week.
// - Last day (option B): no overlay. Genie peeks out under the card with one line.
//
// Quiet on purpose, like the card: no red, no countdown, and dismissing any of
// them leaves the card where it is.

/// Remembers which popups were shown, per check-in (`CheckinPopups.seenKey`).
enum CheckinPopupStore {
    static func seen(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static func markSeen(_ popup: CheckinPopup, dueOn: String) {
        UserDefaults.standard.set(true, forKey: CheckinPopups.seenKey(popup, dueOn: dueOn))
    }
}

// MARK: - Ready (C)

/// "Your check-in is ready": a centered card on the dimmed, blurred dashboard.
struct CheckinReadyPopup: View {
    var onStart: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.45))
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            // Scrolls only when large text makes the card taller than the screen.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }.scrollIndicators(.hidden)
            }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            GenieView(size: 76, mood: .wave)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text("Your check-in is ready")
                .font(.intent(22, .light))
                .accessibilityAddTraits(.isHeader)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.intent.foreground)
            Text("How the week went, in two minutes.")
                .font(.intent(14))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.intent.mutedForeground)
                .padding(.top, 6)
                .padding(.bottom, 20)
            Button("Start", action: onStart)
                .buttonStyle(IntentPrimaryButtonStyle())
            Button("Not now", action: onDismiss)
                .font(.intent(14))
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.top, 4)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .intentSurface(radius: IntentRadius.hero)
        .padding(.horizontal, 22)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - First week done (A)

/// The first check-in's moment: full screen, the first week's numbers, one action.
struct FirstWeekDonePopup: View {
    /// Days with a logged session in the last 7 days, and sessions per week planned.
    var sessions: Int
    var planned: Int?
    /// Days with food logged in the same 7; nil when it couldn't be read (left out then).
    /// Not records: the first week logs no weights, so that was always 0.
    var foodDays: Int?
    var onStart: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.intent.background.ignoresSafeArea()
            DashboardWash()
                .frame(height: 520)
                .ignoresSafeArea(edges: [.top, .horizontal])
            VStack(spacing: 0) {
                // Centred when it fits, scrolls when the text is large; the buttons stay put.
                GeometryReader { geo in
                    ScrollView {
                        week.frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
                Button("Start first check-in", action: onStart)
                    .buttonStyle(IntentPrimaryButtonStyle())
                    .padding(.top, 12)
                Button("Later today", action: onDismiss)
                    .font(.intent(14))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 4)
            }
            .padding(.horizontal, IntentSpacing.gutter)
            .padding(.bottom, 12)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var week: some View {
        VStack(spacing: 0) {
            GenieView(size: 108, mood: .cheer)
                .accessibilityHidden(true)
            Text("DAY 7")
                .font(.intent(11, .medium))
                .tracking(1.6)
                .foregroundStyle(Color.intent.mutedForeground)
                .padding(.top, 18)
            (Text("Your first week\n") + Text("is done.").foregroundStyle(Color.intent.mutedForeground))
                .font(.intent(32, .light))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.intent.foreground)
                .padding(.top, 6)
            AdaptiveRow(spacing: 8) {
                stat(planned.map { "\(sessions)/\($0)" } ?? "\(sessions)", "sessions")
                if let foodDays { stat("\(foodDays)/7", "food days") }
                stat("7", "days in")
            }
            .padding(.top, 22)
            Text("Tell me how it felt, and I'll set up your next phase.")
                .font(.intent(15))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.intent.mutedForeground)
                .padding(.top, 18)
        }
        .padding(.vertical, 24)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.intent(24, .light)).foregroundStyle(Color.intent.foreground)
            Text(label).font(.intent(11)).foregroundStyle(Color.intent.mutedForeground)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .intentSurface(Color.intent.secondary, radius: IntentRadius.xl)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Last day (B)

/// Genie under the check-in card on the weekly window's last day. Tapping it (or
/// the ✕) puts it away for this check-in.
struct CheckinLastDayNote: View {
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            GenieView(size: 40, mood: .idle, onTap: onDismiss)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Last day for this one. After today we just keep going.")
                    .font(.intent(14))
                    .foregroundStyle(Color.intent.foreground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .frame(width: 28, height: 28)
                        .touchTarget(visible: 28)
                }
                .accessibilityLabel("Dismiss")
            }
            .padding(.vertical, 10)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .intentSurface(Color.intent.secondary, radius: IntentRadius.xl)
            .padding(.top, 10)
            .contentShape(Rectangle())
            .onTapGesture(perform: onDismiss)
        }
        .transition(.slideFade(.top))
    }
}

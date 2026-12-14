import IntentDesign
import SwiftUI

/// FEAT-4's main ask, right after a start day is confirmed: a plain yes/no card in our
/// own words. The iOS prompt shows only after "Remind me", so a "Not now" keeps it for
/// the one later chance (after the first check-in). No time question: until three
/// sessions are logged reminders go at 17:00, then just before the person's usual time.
struct ReminderAskView: View {
    let startDate: Date
    let onDone: () -> Void
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 40)
            Image(systemName: "bell")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.intent.sessionsCyan)
                .padding(.bottom, 22)
                .accessibilityHidden(true)
            Text("Want a reminder on training days?")
                .intentText(.screenTitle)
                .fixedSize(horizontal: false, vertical: true)
            Text("You start \(startPhrase). We'll nudge you before each session and learn when you usually train. Never at night, at most one a day.")
                .intentText(.lede)
                .foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            Spacer(minLength: 40)
            VStack(spacing: 10) {
                Button {
                    Task { await remindMe() }
                } label: {
                    HStack(spacing: 8) {
                        if isAsking { ProgressView().controlSize(.small).tint(Color.intent.primaryForeground) }
                        Text("Remind me")
                    }
                }
                .buttonStyle(.intentPrimary)
                .disabled(isAsking)
                Button("Not now") {
                    Reminders.shared.markAsked(.startDay)
                    onDone()
                }
                .font(.intent(15))
                .foregroundStyle(Color.intent.mutedForeground)
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(isAsking)
            }
        }
        .padding(.horizontal, IntentSpacing.gutter)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.intent.background.ignoresSafeArea())
    }

    /// "on Thursday", "today", "tomorrow".
    private var startPhrase: String {
        let cal = Calendar.current
        if cal.isDateInToday(startDate) { return "today" }
        if cal.isDateInTomorrow(startDate) { return "tomorrow" }
        return "on \(startDate.formatted(.dateTime.weekday(.wide)))"
    }

    private func remindMe() async {
        isAsking = true
        Reminders.shared.markAsked(.startDay)
        await Reminders.shared.requestPermission()
        isAsking = false
        onDone()
    }
}

/// The only second chance: under the first check-in result, for people who said
/// "Not now" at the start day (or onboarded before reminders existed). Shown once.
struct ReminderCheckinCard: View {
    @State private var visible = false
    @State private var isAsking = false

    var body: some View {
        Group {
            if visible {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Want a nudge next time?")
                        .font(.intent(17))
                    Text("When your check-in opens, and just before your usual training time. At most one a day.")
                        .font(.intent(13.5))
                        .lineSpacing(4)
                        .foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                    HStack(spacing: 10) {
                        Button("Not now") { withAnimation { visible = false } }
                            .buttonStyle(.intentOutline)
                        Button {
                            Task {
                                isAsking = true
                                await Reminders.shared.requestPermission()
                                isAsking = false
                                withAnimation { visible = false }
                            }
                        } label: { Text("Turn on") }
                            .buttonStyle(.intentPrimary)
                            .disabled(isAsking)
                    }
                    .padding(.top, 16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .intentSurface(radius: IntentRadius.groupedList)
                .transition(.opacity)
            }
        }
        .task {
            guard await Reminders.shared.shouldAsk(.checkin) else { return }
            Reminders.shared.markAsked(.checkin)
            withAnimation { visible = true }
        }
    }
}

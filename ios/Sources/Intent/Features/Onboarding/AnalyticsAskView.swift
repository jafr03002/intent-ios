import IntentDesign
import SwiftUI

/// The usage-statistics question, asked once: before the first onboarding question for a new
/// account, and as a sheet on Home for one with no answer on this phone. Consent
/// only counts when a no is as easy as a yes, so the two buttons are the same, neither is
/// picked beforehand, and nothing nudges.
struct AnalyticsAskView: View {
    let onAnswer: (Bool) -> Void

    var body: some View {
        // Scrolls only when large text doesn't fit.
        ViewThatFits(in: .vertical) {
            question
                .padding(.vertical, 40)
                .frame(maxHeight: .infinity)
            ScrollView { question.padding(.vertical, 40) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Button("No") { onAnswer(false) }
                    .buttonStyle(.intentOutline)
                Button("Yes") { onAnswer(true) }
                    .buttonStyle(.intentOutline)
            }
            .padding(.vertical, 16)
            .background(Color.intent.background)
        }
        .padding(.horizontal, IntentSpacing.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.intent.background.ignoresSafeArea())
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "chart.bar")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.intent.sessionsCyan)
                .padding(.bottom, 22)
                .accessibilityHidden(true)
            Text("Can we count which parts of Intent you use?")
                .intentText(.screenTitle)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            Text("It shows us where people get stuck, so we can fix it. We count things like reaching a question, picking the AI coach or saving a workout. Never your goal or weight, what you write, eat or lift, or anything about your health.")
                .intentText(.lede)
                .foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            Text("The counts go to PostHog, in the EU, under a random number instead of your name. You can change your answer in Settings.")
                .font(.intent(13))
                .lineSpacing(4)
                .foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

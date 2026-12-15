import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// LEGAL-1a (web: components/onboarding/LegalFlow.tsx). Three screens in the
/// onboarding style:
///   1. Before you start: terms + disclaimer, health-data consent, AI consent.
///      Every box starts unticked; Continue stays grey until all three are ticked.
///   2. A quick health check: one general Yes/No question (legal 1.1), and only
///      after a Yes a follow-up: pregnancy, a recent birth or an eating disorder?
///   3. Only after a Yes: talk to your doctor first, with a required
///      "my doctor has cleared me" tick (Jakob's decision on LEGAL-1).
/// Saves through POST /profile/legal, then calls `onDone` with the updated profile.
/// Used by onboarding (after the profile is saved, before generating) and by
/// `AppRootView` for any account without a current acceptance.
struct LegalFlowView: View {
    enum Step: Equatable { case accept, screening, clearance }

    var onDone: (Components.Schemas.UserProfile?) -> Void
    var onBack: (() -> Void)?
    /// Debug screens open a given step with sample answers.
    var initialStep: Step = .accept
    var initialYes: [Int] = []

    @Environment(AppServices.self) private var services
    @State private var step: Step = .accept
    @State private var ticked: Set<String> = []
    @State private var healthYes = false
    @State private var followUpYes = false
    @State private var cleared = false
    @State private var saving = false
    @State private var error: String?
    @State private var seeded = false

    private var yesNumbers: [Int] { LegalTexts.yesNumbers(healthYes: healthYes, followUpYes: followUpYes) }
    private var allTicked: Bool { LegalTexts.consents.allSatisfy { ticked.contains($0.key) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch step {
                case .accept: acceptStep
                case .screening: screeningStep
                case .clearance: clearanceStep
                }
            }
            .id(step)
            .transition(.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 40)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Color.intent.background.ignoresSafeArea())
        .foregroundStyle(Color.intent.foreground)
        .animation(.easeOut(duration: 0.2), value: step)
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .hidesIntentTabBar()
        .onAppear {
            guard !seeded else { return }
            seeded = true
            step = initialStep
            healthYes = initialYes.contains(1)
            followUpYes = healthYes && initialYes.contains(2)
            if initialStep != .accept { ticked = Set(LegalTexts.consents.map(\.key)) }
        }
    }

    // MARK: Steps

    private var acceptStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Before you start").onboardingTitle()
            Text("Intent is an AI coach. It gives general fitness guidance, not medical advice. Check with a doctor before starting a new plan.")
                .onboardingLede()
            // The disclaimer is always shown in full, above the boxes that accept it:
            // nobody can tick "I accept" without it having been on screen.
            Text("Health disclaimer")
                .font(.intent(13, .semibold)).foregroundStyle(Color.intent.foreground)
                .padding(.leading, 4).padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(LegalTexts.disclaimerPoints, id: \.self) { p in
                    Text(p).font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
            .padding(.bottom, 16)
            VStack(spacing: 0) {
                ForEach(Array(LegalTexts.consents.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Divider().overlay(Color.intent.border) }
                    LegalTickRow(on: ticked.contains(c.key), label: c.label, sub: c.sub) {
                        if ticked.contains(c.key) { ticked.remove(c.key) } else { ticked.insert(c.key) }
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))

            Text("Terms and privacy policy version \(LegalTexts.version). You can withdraw consent, export your data or delete your account in Settings.")
                .font(.intent(12)).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16).padding(.leading, 4)
        }
    }

    private var screeningStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("A quick health check").onboardingTitle()
            Text("A “Yes” doesn't stop you: it means checking with your doctor first.").onboardingLede()
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(LegalTexts.screeningQuestion)
                        .font(.intent(16))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LegalTexts.screeningExamples)
                        .font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    LegalYesNo(yes: $healthYes, label: LegalTexts.screeningQuestion)
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                // The follow-up only exists after a Yes; a No clears it.
                if healthYes {
                    Divider().overlay(Color.intent.border)
                    VStack(alignment: .leading, spacing: 14) {
                        Text(LegalTexts.screeningFollowUp)
                            .font(.intent(15))
                            .fixedSize(horizontal: false, vertical: true)
                        LegalYesNo(yes: $followUpYes, label: LegalTexts.screeningFollowUp)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 18)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
            .animation(.easeOut(duration: 0.2), value: healthYes)
            .onChange(of: healthYes) { _, yes in if !yes { followUpYes = false } }
        }
    }

    private var clearanceStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "stethoscope")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Color.intent.chart3)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.intent.chart3.opacity(0.14)))
                .padding(.bottom, 18)
            Text("Talk to your doctor first").onboardingTitle()
            (Text("You told us there's a medical reason to be careful. Tell your doctor what you're planning: strength training several days a week, with calorie targets. Continue once they've cleared you.")
             + Text(yesNumbers.contains(where: LegalTexts.noDeficitQuestions.contains)
                    ? " Because of what you told us, Intent will keep your calories at maintenance and never set a deficit." : ""))
                .onboardingLede()
            LegalTickRow(on: cleared, label: "My doctor has cleared me for this kind of training.", sub: nil) { cleared.toggle() }
                .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
            Text("Not cleared yet? Close Intent and come back after seeing your doctor. Your profile is saved, and this check is where you pick up.")
                .font(.intent(12)).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16).padding(.leading, 4)
        }
    }

    // MARK: Dock + saving

    private var dock: some View {
        OnboardingLetterDock(
            label: saving ? "Saving…" : "Continue",
            disabled: saving || (step == .accept && !allTicked) || (step == .clearance && !cleared),
            onNext: next,
            onBack: backAction
        ) {
            if let error { OnboardingErrorText(text: error) }
        }
    }

    private var backAction: (() -> Void)? {
        switch step {
        case .accept: onBack
        case .screening: { step = .accept }
        case .clearance: { step = .screening }
        }
    }

    private func next() {
        error = nil
        switch step {
        case .accept: step = .screening
        case .screening:
            if yesNumbers.isEmpty { Task { await save(doctorCleared: false) } } else { step = .clearance }
        case .clearance: Task { await save(doctorCleared: true) }
        }
    }

    private func save(doctorCleared: Bool) async {
        saving = true
        defer { saving = false }
        let body = Components.Schemas.LegalAcceptanceInput(
            version: LegalTexts.version, screeningYes: yesNumbers, doctorCleared: doctorCleared)
        do {
            switch try await services.api.api.acceptLegal(body: .json(body)) {
            case .ok(let ok):
                await services.api.invalidateCache()
                onDone(try? ok.body.json)
            case .undocumented(let code, let payload):
                throw await IntentAPIError.undocumented(statusCode: code, payload)
            }
        } catch {
            appLog.error("acceptLegal failed: \(String(describing: error), privacy: .public)")
            self.error = "Couldn't save your answers. \(IntentAPIError.from(error).localizedDescription)"
        }
    }
}

/// A row with a 22pt rounded checkbox: grey outline at rest, white when ticked.
struct LegalTickRow: View {
    let on: Bool
    let label: String
    let sub: String?
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top, spacing: 14) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(on ? Color.intent.foreground : Color.intent.mutedForeground.opacity(0.6), lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.intent.foreground : .clear))
                    .overlay {
                        if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.intent.background) }
                    }
                    .frame(width: 22, height: 22)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.intent(14)).foregroundStyle(Color.intent.foreground)
                    if let sub { Text(sub).font(.intent(12)).foregroundStyle(Color.intent.mutedForeground) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// No / Yes segmented pill; Yes picked turns amber.
private struct LegalYesNo: View {
    @Binding var yes: Bool
    let label: String

    var body: some View {
        HStack(spacing: 0) {
            segment("No", picked: !yes) { yes = false }
            segment("Yes", picked: yes, amber: true) { yes = true }
        }
        .padding(2)
        .background(Capsule().fill(Color.intent.secondary))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segment(_ title: String, picked: Bool, amber: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.intent(12, .medium))
                .foregroundStyle(picked ? Color.black : Color.intent.mutedForeground)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(picked ? (amber ? Color.intent.chart3 : Color.intent.foreground) : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? [.isSelected] : [])
    }
}

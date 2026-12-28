import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// LEGAL-1a: "Before you start", one tall pop-up you scroll through (it used to be three
/// pages). Top to bottom:
///   1. The health disclaimer, always in full.
///   2. A quick health check: one general Yes/No question (legal 1.1). A Yes opens the
///      follow-up (pregnancy, a recent birth or an eating disorder?) and "Talk to your
///      doctor first", with a required "my doctor has cleared me" tick, in place.
///   3. The terms + disclaimer, health-data and AI consents. Every box starts unticked.
/// Continue stays grey, and says what's left, until it's all answered.
/// Saves through POST /profile/legal, then calls `onDone` with the updated profile.
/// Present it with `legalSheet`: onboarding does, over the review step (after the
/// profile is saved, before generating), and so does `AppRootView` for any account
/// without a current acceptance.
struct LegalFlowView: View {
    enum Section: Hashable { case disclaimer, health, doctor }

    var onDone: (Components.Schemas.UserProfile?) -> Void
    /// Nil when there is nothing behind it to go back to: no close button, no pull-down.
    var onClose: (() -> Void)?
    /// Debug screens open scrolled to a given part with sample answers.
    var initialSection: Section = .disclaimer
    var initialYes: [Int] = []

    @Environment(AppServices.self) private var services
    @State private var ticked: Set<String> = []
    @State private var healthYes = false
    @State private var followUpYes = false
    @State private var cleared = false
    @State private var saving = false
    @State private var error: String?
    @State private var seeded = false

    private var yesNumbers: [Int] { LegalTexts.yesNumbers(healthYes: healthYes, followUpYes: followUpYes) }
    private var allTicked: Bool { LegalTexts.consents.allSatisfy { ticked.contains($0.key) } }
    private var needsClearance: Bool { healthYes && !cleared }

    /// What Continue is waiting for, in the order it comes on the page.
    private var hint: String? {
        if needsClearance { return "Your doctor's go-ahead comes first." }
        if !allTicked { return "Tick the boxes at the end to continue." }
        return nil
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    disclaimer.id(Section.disclaimer)
                    healthCheck.id(Section.health).padding(.top, 36)
                    if healthYes {
                        doctor.id(Section.doctor).padding(.top, 36).transition(.opacity)
                    }
                    consents.padding(.top, 36)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 24)
                .animation(.easeOut(duration: 0.2), value: healthYes)
            }
            .scrollIndicators(.hidden)
            .task {
                guard !seeded else { return }
                seeded = true
                healthYes = initialYes.contains(1)
                followUpYes = healthYes && initialYes.contains(2)
                guard initialSection != .disclaimer else { return }
                try? await Task.sleep(for: .milliseconds(300))
                proxy.scrollTo(initialSection, anchor: .top)
            }
        }
        .background { OnboardingBackground() }
        .foregroundStyle(Color.intent.foreground)
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .interactiveDismissDisabled(onClose == nil || saving)
        .presentationDetents([.large])
        .presentationDragIndicator(onClose == nil ? .hidden : .visible)
        .presentationCornerRadius(IntentRadius.hero)
        .presentationBackground(Color.intent.background)
    }

    // MARK: Parts

    private var disclaimer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text("Before you start").onboardingTitle()
                Spacer(minLength: 0)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .light))
                            .foregroundStyle(Color.intent.foreground)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.intent.card))
                            .touchTarget(visible: 40)
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityLabel("Close")
                }
            }
            Text("Intent is an AI coach. It gives general fitness guidance, not medical advice.")
                .onboardingLede()
            // The disclaimer is always shown in full, above the boxes that accept it:
            // nobody can tick "I accept" without it having been on the page.
            Text("Health disclaimer")
                .font(.intent(13, .semibold)).foregroundStyle(Color.intent.foreground)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 4).padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(LegalTexts.disclaimerPoints, id: \.self) { p in
                    Text(p).font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(card)
        }
    }

    private var healthCheck: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("A quick health check", "A “Yes” doesn't stop you: it means checking with your doctor first.")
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
            .background(card)
            .onChange(of: healthYes) { _, yes in
                guard !yes else { return }
                followUpYes = false
                cleared = false
            }
        }
    }

    private var doctor: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "stethoscope")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(Color.intent.chart3)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.intent.chart3.opacity(0.14)))
                .padding(.bottom, 14)
                .accessibilityHidden(true)
            heading("Talk to your doctor first",
                    "You told us there's a medical reason to be careful. Tell your doctor what you're planning: strength training several days a week, with calorie targets. Continue once they've cleared you."
                        + (yesNumbers.contains(where: LegalTexts.noDeficitQuestions.contains)
                            ? " Because of what you told us, Intent will keep your calories at maintenance and never set a deficit." : ""))
            LegalTickRow(on: cleared, label: "My doctor has cleared me for this kind of training.", sub: nil) { cleared.toggle() }
                .background(card)
            footnote("Not cleared yet? Close Intent and come back after seeing your doctor. Your profile is saved, and this check is where you pick up.")
        }
    }

    private var consents: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(LegalTexts.consents.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Divider().overlay(Color.intent.border) }
                    LegalTickRow(on: ticked.contains(c.key), label: c.label, sub: c.sub) {
                        if ticked.contains(c.key) { ticked.remove(c.key) } else { ticked.insert(c.key) }
                    }
                }
            }
            .background(card)
            footnote("Terms and privacy policy version \(LegalTexts.version). You can withdraw consent, export your data or delete your account in Settings.")
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.intent(22, .light)).tracking(-0.44).accessibilityAddTraits(.isHeader)
            Text(text).font(.intent(14)).lineSpacing(3).foregroundStyle(Color.white.opacity(0.7))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 16)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.intent(12)).foregroundStyle(Color.intent.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 16).padding(.leading, 4)
    }

    // MARK: Dock + saving

    private var dock: some View {
        OnboardingLetterDock(
            label: saving ? "Saving…" : "Continue",
            disabled: saving || hint != nil,
            onNext: {
                error = nil
                Task { await save() }
            }
        ) {
            if let error {
                OnboardingErrorText(text: error)
            } else if let hint {
                Text(hint).font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let body = Components.Schemas.LegalAcceptanceInput(
            version: LegalTexts.version, screeningYes: yesNumbers, doctorCleared: healthYes && cleared)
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
            self.error = "Couldn't save your answers. \(IntentFailure(error).short)"
        }
    }
}

extension View {
    /// The "Before you start" pop-up over this view.
    func legalSheet(isPresented: Binding<Bool>, content: @escaping () -> LegalFlowView) -> some View {
        sheet(isPresented: isPresented, content: content)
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
                .touchTarget(visible: 44, vertical: 28)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? [.isSelected] : [])
    }
}

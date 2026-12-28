import IntentCore
import IntentDesign
import SwiftUI

/// "Change", the second step of "Tweak something": the onboarding answers behind the
/// program in a card like the Start-workout menu's. Tapping a row turns the card to that
/// answer's choices; Done turns it back. Rebuild sends this and the note together.
struct ProgramChangePopup: View {
    typealias Answer = ProgramTweak.Answer

    @Binding var tweak: ProgramTweak
    let onRebuild: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open: Answer?
    @State private var shown = false

    init(tweak: Binding<ProgramTweak>, initialAnswer: Answer? = nil, onRebuild: @escaping () -> Void, onClose: @escaping () -> Void) {
        _tweak = tweak
        self.onRebuild = onRebuild
        self.onClose = onClose
        _open = State(initialValue: initialAnswer)
    }

    private var spring: Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(shown ? 0.6 : 0)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
                .accessibilityHidden(true)
            card
                .scaleEffect(shown || reduceMotion ? 1 : 0.9, anchor: .bottom)
                .offset(y: shown || reduceMotion ? 0 : 12)
                .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(spring) { shown = true } }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let open {
                choices(open).transition(turn(from: 24))
            } else {
                list.transition(turn(from: -24))
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .frame(maxWidth: 440) // wide enough to cover the page's own buttons under it
        .background(Color.intent.card)
        .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { if open == nil { onClose() } else { turnTo(nil) } }
    }

    private func turn(from x: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: x)), removal: .identity)
    }

    private func turnTo(_ answer: Answer?) { withAnimation(spring) { open = answer } }

    private func eyebrow(_ text: String) -> some View {
        Text(text)
            .font(.intent(11, .medium)).tracking(1.32).textCase(.uppercase)
            .foregroundStyle(Color.intent.mutedForeground)
            .accessibilityAddTraits(.isHeader)
    }

    private func scroller<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { content() }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The list

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Change").padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)
            scroller {
                VStack(spacing: 0) {
                    ForEach(Answer.allCases, id: \.self) { row($0) }
                }
            }
            Button("Rebuild my program", action: onRebuild)
                .buttonStyle(.intentPrimary)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 16)
        }
    }

    private func row(_ answer: Answer) -> some View {
        Button { turnTo(answer) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(answer.title).intentText(.rowTitle).foregroundStyle(Color.intent.foreground)
                    Text(tweak.value(answer)).intentText(.caption)
                        .foregroundStyle(tweak.isChanged(answer) ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
                        .lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 13)
            .padding(.trailing, 20)
            .overlay(alignment: .top) { IntentDivider() }
            .padding(.leading, 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChangeRowStyle())
        .accessibilityHint(tweak.isChanged(answer) ? "Changed" : "")
    }

    private struct ChangeRowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.background(configuration.isPressed ? Color.intent.secondary : Color.clear)
        }
    }

    // MARK: One answer's choices

    private func choices(_ answer: Answer) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow(answer.title).padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
            scroller {
                VStack(alignment: .leading, spacing: 12) {
                    OnboardingWrap { chips(answer) }
                    if let caption = caption(answer) {
                        Text(caption).intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
            }
            Button("Done") { turnTo(nil) }
                .buttonStyle(.intentPrimary)
                .disabled(!tweak.isValid(answer))
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 16)
        }
    }

    @ViewBuilder private func chips(_ answer: Answer) -> some View {
        switch answer {
        case .trainingDays:
            ForEach(OnboardingOptions.weekdays, id: \.value) { d in
                let selected = tweak.form.trainingWeekdays.contains(d.value)
                OnboardingChip(title: d.label, selected: selected, onCard: true) { tweak.form.toggleTrainingDay(d.value) }
                    .opacity(!selected && tweak.form.atTrainingDayCap ? 0.4 : 1)
            }
        case .equipment:
            ForEach(OnboardingOptions.equipment, id: \.self) { item in
                OnboardingChip(title: item, selected: tweak.form.equipment.contains(item), onCard: true) {
                    tweak.form.toggleEquipment(item)
                }
            }
        case .priorityMuscles:
            ForEach(OnboardingOptions.muscles, id: \.self) { item in
                let selected = tweak.form.priorityMuscles.contains(item)
                OnboardingChip(title: item, selected: selected, onCard: true) { tweak.form.toggleMuscle(item) }
                    .opacity(!selected && item != OnboardingOptions.noPreference && tweak.form.selectedMuscleCount >= 3 ? 0.4 : 1)
            }
        case .experience:
            ForEach(OnboardingOptions.experience, id: \.value) { e in
                OnboardingChip(title: e.label, selected: tweak.form.experience == e.value, onCard: true) {
                    tweak.form.experience = e.value
                }
            }
        }
    }

    private func caption(_ answer: Answer) -> String? {
        switch answer {
        case .trainingDays:
            if !tweak.isValid(answer) || tweak.form.trainingWeekdays.isEmpty { return "Pick two to six days." }
            return tweak.form.atTrainingDayCap ? "Six is the most I'll plan, so one day stays for rest." : nil
        case .equipment: return tweak.isValid(answer) ? nil : "Pick at least one."
        case .priorityMuscles: return "Up to three."
        case .experience: return OnboardingOptions.experience.first { $0.value == tweak.form.experience }?.sub
        }
    }
}

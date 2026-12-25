import IntentCore
import IntentDesign
import SwiftUI

/// The stepped form (onboarding.tsx's "form" phase), direction A "Stacked cards":
/// a thin progress bar, one question per screen, and the deck's bottom dock (round
/// Back + white Continue) so every onboarding screen keeps its controls in one place.
/// The review's dock reads "Build my program" with a quiet "Not now" under it.
struct OnboardingFormView: View {
    @Bindable var model: OnboardingModel
    @Environment(\.dynamicTypeSize) private var typeSize

    /// True while the injuries note is still being typed: Continue waits a beat after
    /// the last keystroke so the severity cards that appear under it get seen before
    /// the user can skip past them.
    @State private var injuryHold = false
    private static let injuryHoldDelay: Duration = .milliseconds(1200)

    var body: some View {
        VStack(spacing: 0) {
            progressBar
            ScrollView {
                stepContent
                    .id(model.currentStep)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 12)),
                                            removal: .opacity.combined(with: .offset(x: -12))))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 40)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background {
            ZStack(alignment: .top) {
                Color.intent.background
                OnboardingDawnWash(progress: model.progress)
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Color.intent.foreground)
        .tint(Color.intent.sessionsCyan) // the text caret
        .animation(.easeOut(duration: 0.2), value: model.step)
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .sheet(isPresented: $model.showGoalWeight) {
            OnboardingGoalWeightSheet(model: model)
        }
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(Color.intent.sessionsCyan).frame(width: geo.size.width * model.progress)
            }
        }
        .frame(height: 3)
        .clipShape(Capsule())
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .animation(.easeOut(duration: 0.3), value: model.progress)
    }

    @ViewBuilder private var stepContent: some View {
        switch model.currentStep {
        case .mode: modeStep
        case .name: nameStep
        case .bodyStats: bodyStatsStep
        case .goal: goalStep
        case .experience: experienceStep
        case .activity: activityStep
        case .trainingDays: trainingDaysStep
        case .equipment: equipmentStep
        case .details: detailsStep
        case .priorityMuscles: musclesStep
        case .targets: targetsStep
        case .review: reviewStep
        }
    }

    // MARK: Dock

    private var isAI: Bool { model.form.mode == "ai" }

    /// The deck's dock: Continue (or the review's finish) with a round Back beside it.
    private var dock: some View {
        OnboardingLetterDock(
            label: dockLabel,
            disabled: !model.isLastStep && (!model.canAdvance || (injuryHold && model.currentStep == .details)),
            onNext: {
                if model.isLastStep {
                    Task { await model.finish(generateNow: isAI) }
                } else {
                    model.next()
                }
            },
            onBack: model.step > 0 ? { model.back() } : nil
        ) {
            if model.isLastStep && isAI {
                Button { Task { await model.finish(generateNow: false) } } label: {
                    Text(model.isPending && model.finishAction == .later ? "Saving your profile…" : "Not now")
                        .font(.intent(13))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
        .disabled(model.isPending)
    }

    private var dockLabel: String {
        guard model.isLastStep else { return "Continue" }
        guard isAI else { return model.isPending ? "Saving your profile…" : "Get started" }
        guard model.isPending && model.finishAction == .generate else { return "Build my program" }
        return model.createPending ? "Saving your profile…" : "Building your program…"
    }

    private func header(_ title: String, _ lede: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).onboardingTitle()
            Text(lede).onboardingLede()
        }
    }

    // MARK: Steps

    private var modeStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("How do you want to train?", "You can switch any time in Settings.")
            VStack(spacing: IntentSpacing.stack) {
                ForEach(OnboardingOptions.modes, id: \.value) { option in
                    OnboardingChoiceCard(title: option.label, sub: option.sub, selected: model.form.mode == option.value,
                                         systemImage: option.value == "ai" ? "brain" : "person",
                                         accentIcon: option.value == "ai") {
                        model.form.mode = option.value
                    }
                }
            }
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("What should I call you?", "Optional. You can change it in Settings.")
            OnboardingPillField(placeholder: "Your name", text: $model.form.name, maxLength: FieldLimits.maxProfileName,
                                rule: .name(max: FieldLimits.maxProfileName))
        }
    }

    private var bodyStatsStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Body stats", "Optional. They help me set your starting targets.")
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Age")
                    OnboardingPillField(placeholder: "e.g. 28", text: $model.form.age, label: "Age", invalid: model.form.ageError != nil,
                                        keyboard: .numberPad, rule: .number(FieldLimits.age))
                    if let error = model.form.ageError { OnboardingErrorText(text: error) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Weight")
                    HStack(spacing: 8) {
                        OnboardingPillField(placeholder: "e.g. 80", text: $model.form.weight, label: "Weight",
                                            invalid: model.form.weightError != nil, keyboard: .decimalPad)
                        OnboardingUnitToggle(unit: $model.form.weightUnit)
                    }
                    if let error = model.form.weightError { OnboardingErrorText(text: error) }
                }
            }
        }
    }

    private var goalStep: some View {
        let goalWeightError = model.form.goalWeightError
        return VStack(alignment: .leading, spacing: 0) {
            header("What's your main goal?", model.form.mode == "ai"
                   ? "I'll shape your program and targets around it. Every option builds or keeps muscle."
                   : "Your dashboard tracks against it. Every option builds or keeps muscle.")
            VStack(spacing: IntentSpacing.stack) {
                ForEach(OnboardingOptions.goals, id: \.value) { goal in
                    let selected = model.form.goal == goal.value
                    OnboardingChoiceCard(title: goal.label, sub: goal.sub, selected: selected,
                                         action: { model.selectGoal(goal.value) }) {
                        if selected && OnboardingOptions.weightGoals.contains(goal.value) {
                            HStack(spacing: 8) {
                                Text("Goal weight:").foregroundStyle(Color.black.opacity(0.6))
                                Text(model.form.goalWeight.isEmpty ? "Not set" : "\(model.form.goalWeight) \(model.form.weightUnit)")
                                    .font(.intent(13, .medium))
                                    .foregroundStyle(goalWeightError != nil ? Color.intent.destructiveText : Color.black)
                                Text("Edit").underline().foregroundStyle(Color.black)
                                    .touchTarget(visible: 28, vertical: 18)
                                    .onTapGesture { model.editGoalWeight() }
                                    .accessibilityLabel("Edit goal weight")
                                    .accessibilityAddTraits(.isButton)
                            }
                            .font(.intent(13))
                            .padding(.top, 10)
                        }
                    }
                }
            }
            if let goalWeightError {
                Text(goalWeightError).font(.intent(13, .medium)).foregroundStyle(Color.intent.destructiveText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
        }
    }

    private var experienceStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Your experience level", "An honest answer gets you a better program.")
            VStack(spacing: IntentSpacing.stack) {
                ForEach(OnboardingOptions.experience, id: \.value) { e in
                    OnboardingChoiceCard(title: e.label, sub: e.sub, selected: model.form.experience == e.value) {
                        model.form.experience = e.value
                    }
                }
            }
        }
    }

    private var activityStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("How active are your days?", "Outside of training. It tells me how much you burn and recover.")
            VStack(spacing: IntentSpacing.stack) {
                ForEach(OnboardingOptions.activity, id: \.value) { a in
                    OnboardingChoiceCard(title: a.label, sub: a.sub, selected: model.form.activityLevel == a.value) {
                        model.form.toggleActivity(a.value)
                    }
                }
            }
            OnboardingNotice(text: "Not sure? Apple Health shows your daily step average.")
                .padding(.top, 16)
        }
    }

    /// Training days and rest days in one: pick the weekdays you can train, the rest
    /// are rest days. The count above follows the pick.
    private var trainingDaysStep: some View {
        let f = model.form
        let count = f.trainingWeekdays.count
        return VStack(alignment: .leading, spacing: 0) {
            header("Which days can you train?", "Pick the days that suit your week. I'll keep the others for rest.")
            HStack(alignment: .lastTextBaseline) {
                Text("\(count)")
                    .font(.intent(88, .light))
                    .tracking(-3.5)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: count)
                Spacer()
                Text("days / week").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.bottom, 20)
            OnboardingWrap {
                ForEach(OnboardingOptions.weekdays, id: \.value) { d in
                    let selected = f.trainingWeekdays.contains(d.value)
                    OnboardingChip(title: d.label, selected: selected) { model.form.toggleTrainingDay(d.value) }
                        .opacity(!selected && f.atTrainingDayCap ? 0.4 : 1)
                }
            }
            .padding(.bottom, 16)
            Group {
                if count < OnboardingOptions.trainingDayRange.lowerBound {
                    caption("Two to six days works. Pick at least two.")
                } else if f.atTrainingDayCap {
                    caption("Six is the most I'll plan, so one day stays for rest.")
                } else {
                    caption("Rest on " + PresentationDeck.joinWithAnd(f.preferredRestDays.map { d in
                        OnboardingOptions.weekdays.first { $0.value == d }?.label ?? d
                    }) + ".")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var equipmentStep: some View {
        let f = model.form
        return VStack(alignment: .leading, spacing: 0) {
            header("Available equipment",
                   "Pick everything you have, or just \"Full gym\" if that covers it.")
            OnboardingWrap {
                ForEach(OnboardingOptions.equipment, id: \.self) { item in
                    OnboardingChip(title: item, selected: f.equipment.contains(item)) { model.form.toggleEquipment(item) }
                }
            }
            .padding(.bottom, 16)
            if f.equipment.contains("Full gym") {
                caption("Full gym selected - covers everything")
            } else if !f.equipment.isEmpty {
                caption("\(f.equipment.count) selected")
            }
        }
    }

    private var detailsStep: some View {
        let f = model.form
        return VStack(alignment: .leading, spacing: 0) {
            header("A bit more about you", "Optional. It helps me tailor your program.")
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Sex", optional: true)
                    HStack(spacing: 8) {
                        ForEach(["Male", "Female"], id: \.self) { s in
                            OnboardingChip(title: s, selected: f.sex == s.lowercased(), height: 52) {
                                model.form.toggleSex(s.lowercased())
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Injuries or limitations")
                    TextField("", text: $model.form.injuries,
                              prompt: Text("e.g. bad lower back, knee pain").foregroundStyle(Color.intent.mutedForeground.opacity(0.6)),
                              axis: .vertical)
                        .lineLimit(3, reservesSpace: true)
                        .font(.intent(16))
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
                        .inputRule($model.form.injuries, .text(max: FieldLimits.maxInjuries))
                        .onChange(of: f.injuries) { _, text in
                            injuryHold = !text.isEmpty
                            // Clearing the injury text clears its severity too.
                            if text.isEmpty { model.form.setInjuries("") }
                        }
                        // Restarts on every keystroke, so the hold lifts only once typing pauses.
                        .task(id: f.injuries) {
                            try? await Task.sleep(for: Self.injuryHoldDelay)
                            if !Task.isCancelled { injuryHold = false }
                        }
                    IntentCharacterCount(f.injuries, max: FieldLimits.maxInjuries)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 12).padding(.top, 6)
                }
                if !f.injuries.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        OnboardingLabel(text: "How bad is it?", optional: true)
                        VStack(spacing: IntentSpacing.stack) {
                            ForEach(OnboardingOptions.injurySeverity, id: \.value) { s in
                                OnboardingChoiceCard(title: s.label, sub: s.sub, selected: f.injurySeverity == s.value) {
                                    model.form.toggleInjurySeverity(s.value)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var musclesStep: some View {
        let f = model.form
        return VStack(alignment: .leading, spacing: 0) {
            header("Priority muscle groups", "Pick up to 3. I'll give them extra volume.")
            OnboardingWrap {
                ForEach(OnboardingOptions.muscles, id: \.self) { m in
                    OnboardingChip(title: m, selected: f.priorityMuscles.contains(m)) { model.form.toggleMuscle(m) }
                }
            }
            .padding(.bottom, 16)
            caption(f.priorityMuscles.contains(OnboardingOptions.noPreference)
                    ? "No preference selected" : "\(f.selectedMuscleCount) / 3 selected")
        }
    }

    private var targetsStep: some View {
        let f = model.form
        let hasCardio = !f.cardioDays.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header("Set your targets",
                   "I've suggested a starting point. Adjust anything, or set it later.")
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Calorie target")
                    OnboardingPillField(placeholder: "e.g. 2200", text: $model.form.dailyCalorieTarget, label: "Daily calories",
                                        invalid: f.calorieTargetError != nil, keyboard: .numberPad, suffix: "kcal / day", rule: .number(FieldLimits.dailyCalorieTarget))
                    if let e = f.calorieTargetError { OnboardingErrorText(text: e) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Step target")
                    OnboardingPillField(placeholder: "e.g. 8000", text: $model.form.dailyStepTarget, label: "Daily steps",
                                        invalid: f.stepTargetError != nil, keyboard: .numberPad, suffix: "steps / day", rule: .number(FieldLimits.dailyStepTarget))
                    if let e = f.stepTargetError { OnboardingErrorText(text: e) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    OnboardingLabel(text: "Cardio", optional: true)
                    OnboardingWrap {
                        ForEach(IndependentTargets.cardioDays, id: \.self) { d in
                            OnboardingChip(title: d, selected: f.cardioDays.contains(d)) { model.form.toggleCardioDay(d) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        AdaptiveRow(spacing: 12) {
                            Text("Minutes each day:").font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                            OnboardingPillField(placeholder: "e.g. 25", text: $model.form.cardioMinutes, label: "Cardio minutes",
                                                invalid: f.cardioMinutesError != nil, keyboard: .numberPad, suffix: "min", rule: .number(FieldLimits.cardioMinutes))
                                .frame(width: typeSize.isAccessibilitySize ? nil : 128)
                                .disabled(!hasCardio)
                        }
                        if let e = f.cardioMinutesError { OnboardingErrorText(text: e) }
                    }
                    .padding(.top, 12)
                    .opacity(hasCardio ? 1 : 0.4)
                }
            }
            OnboardingNotice(text: "You can change these any time from your dashboard.").padding(.top, 24)
        }
    }

    /// The answers, read back. Its buttons live in the dock.
    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            header(isAI ? "Ready to build your program" : "You're all set",
                   isAI ? "Here's what I'll build from." : "Your profile's ready. Build your first program from My Program.")
            VStack(spacing: 0) {
                let rows = model.form.reviewRows
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    AdaptiveRow(alignment: .top, spacing: 16) {
                        Text(row.label).foregroundStyle(Color.intent.mutedForeground).hugsText()
                        Text(row.value).foregroundStyle(Color.intent.foreground)
                            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                            .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
                    }
                    .font(.intent(14))
                    .padding(.vertical, 14)
                    .padding(.trailing, 20)
                    .overlay(alignment: .bottom) { if i < rows.count - 1 { IntentDivider() } }
                    .padding(.leading, 20)
                }
            }
            .background(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous).fill(Color.intent.card))
            .padding(.bottom, 24)

            if let error = model.finishError {
                Text(error)
                    .font(.intent(12.5)).foregroundStyle(Color.intent.destructiveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: IntentRadius.notice, style: .continuous)
                        .fill(Color.intent.destructive.opacity(0.1)))
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.intent(12.5)).foregroundStyle(Color.intent.mutedForeground)
    }
}

/// The "What weight do you want to reach?" bottom sheet.
struct OnboardingGoalWeightSheet: View {
    @Bindable var model: OnboardingModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What weight do you want to reach?")
                .font(.intent(22)).tracking(-0.22)
                .fixedSize(horizontal: false, vertical: true)
            Text("I'll keep it as your long-term goal\(model.form.weight.isEmpty ? "" : " (now: \(model.form.weight) \(model.form.weightUnit))"). Skip it if you'd rather not say.")
                .intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            AdaptiveRow(spacing: 8) {
                OnboardingPillField(placeholder: "Target \(model.form.weightUnit)",
                                    text: Binding(get: { model.goalWeightDraft },
                                                  set: { model.goalWeightDraft = $0; model.goalWeightSaveError = nil }),
                                    invalid: model.goalWeightSaveError != nil, keyboard: .decimalPad,
                                    fill: Color.intent.secondary, onSubmit: { model.saveGoalWeight() })
                OnboardingUnitToggle(unit: $model.form.weightUnit, fill: Color.intent.secondary,
                                     onChange: { model.goalWeightSaveError = nil })
            }
            .padding(.top, 20)
            if let error = model.goalWeightSaveError {
                Text(error).font(.intent(13, .medium)).foregroundStyle(Color.intent.destructiveText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            if typeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    Button("Save target") { model.saveGoalWeight() }
                        .buttonStyle(.intentPrimary)
                    Button("Skip") { model.skipGoalWeight() }
                        .buttonStyle(.intentOutline)
                }
                .padding(.top, 24)
            } else {
                GeometryReader { geo in
                    HStack(spacing: 10) {
                        Button("Skip") { model.skipGoalWeight() }
                            .buttonStyle(.intentOutline)
                            .frame(width: (geo.size.width - 10) / 2.4)
                        Button("Save target") { model.saveGoalWeight() }
                            .buttonStyle(.intentPrimary)
                    }
                }
                .frame(height: IntentMetrics.controlHeight)
                .padding(.top, 24)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .tint(Color.intent.sessionsCyan)
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .sheetHeight(model.goalWeightSaveError == nil ? 300 : 360)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.intent.card)
        .presentationCornerRadius(30)
    }
}

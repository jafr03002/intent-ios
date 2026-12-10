import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The first check-in: the check-in after week one (ai-skills/
/// i-first-check-in-engine.md). One question per screen in the weekly check-in's
/// form (onboarding's stacked cards), opening on what the week measured, then the
/// coach's answer and what it changed. Full screen with its own close button.
struct FirstCheckinScreen: View {
    private let debug: FirstCheckinDebug

    init(debug: FirstCheckinDebug = .none) { self.debug = debug }

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    @State private var model: FirstCheckinModel?

    var body: some View {
        ZStack {
            Color.intent.background.ignoresSafeArea()
            if let model {
                FirstCheckinContent(model: model, close: { dismiss() }, seeProgram: seeProgram)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .tint(Color.intent.sessionsCyan) // the text caret
        .toolbar(.hidden, for: .navigationBar)
        .hidesIntentTabBar()
        .task { await start() }
    }

    private func seeProgram() {
        dismiss()
        launcher?.selectTab?(.program)
    }

    private func start() async {
        guard model == nil else { return }
        var client = services.api
        if services.isMock, let scenario = debug.pinnedScenario {
            client = IntentAPIClient(environment: .production, transport: FixtureTransport(scenario: scenario))
        }
        let service = LiveFirstCheckinService(client: client,
                                              pollInterval: debug == .none ? AiJobPolicy.pollInterval : .milliseconds(300))
        let model = FirstCheckinModel(service: service)
        self.model = model
        await model.load()
        await debug.apply(to: model)
    }
}

// MARK: - Content

private struct FirstCheckinContent: View {
    @Bindable var model: FirstCheckinModel
    let close: () -> Void
    let seeProgram: () -> Void

    var body: some View {
        if let outcome = model.outcome {
            FirstCheckinResultView(outcome: outcome, close: close, seeProgram: seeProgram)
        } else if let context = model.context {
            form(context)
        } else {
            VStack(spacing: 12) {
                if model.loadFailed {
                    Text("I couldn't load your first week. Close and try again in a moment.")
                        .font(.intent(14)).multilineTextAlignment(.center)
                } else {
                    ProgressView().tint(Color.intent.mutedForeground)
                }
            }
            .foregroundStyle(Color.intent.mutedForeground)
            .padding(IntentSpacing.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func form(_ context: FirstCheckinContext) -> some View {
        VStack(spacing: 0) {
            HStack {
                CheckinCloseButton(action: close)
                Spacer()
                Text("\(model.safeStep + 1) of \(model.steps.count)")
                    .intentText(.eyebrow)
                    .foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.horizontal, IntentSpacing.gutter)
            .padding(.top, 16)

            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        question(context)
                            .id(model.currentStep)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 12)),
                                                    removal: .opacity.combined(with: .offset(x: -12))))
                        if let error = model.error {
                            Text(error)
                                .font(.intent(13, .medium))
                                .foregroundStyle(Color.intent.destructive)
                                .padding(.leading, 4)
                                .padding(.top, 24)
                        }
                        dock.padding(.top, 40)
                    }
                    .padding(.horizontal, IntentSpacing.gutter)
                    .padding(.vertical, 40)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var dock: some View {
        HStack(spacing: 12) {
            if model.safeStep > 0 {
                Button { go(to: model.safeStep - 1) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium))
                        Text("Back")
                    }
                }
                .buttonStyle(.intentOutline)
                .fixedSize(horizontal: true, vertical: false)
            }
            if model.isLastStep {
                Button { Task { await model.submit() } } label: {
                    if model.isSubmitting {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Color.intent.mutedForeground)
                            Text(model.answers.illOrInjured == true ? "Sending..." : "Reviewing your week...")
                                .truncationMode(.tail)
                        }
                    } else {
                        Text(model.answers.illOrInjured == true ? "Let my coach know" : "Submit check-in")
                    }
                }
                .buttonStyle(.intentPrimary)
                .disabled(model.isSubmitting || !model.canAdvance)
            } else {
                Button(model.currentStep == .week ? "Start" : "Continue") { go(to: model.safeStep + 1) }
                    .buttonStyle(.intentPrimary)
                    .disabled(!model.canAdvance)
            }
        }
    }

    private func go(to step: Int) {
        withAnimation(.easeOut(duration: 0.2)) { model.step = step }
    }

    // MARK: Questions

    @ViewBuilder private func question(_ context: FirstCheckinContext) -> some View {
        switch model.currentStep {
        case .week:
            CheckinQuestion("Your first week", hint: "Here's what you logged. Your coach reads it alongside your answers.") {
                FirstCheckinWeekSummary(measured: context.measured)
            }
        case .ill:
            CheckinQuestion("Are you ill, or injured to the point where you can't train?") {
                VStack(alignment: .leading, spacing: 16) {
                    CheckinYesNo(value: $model.answers.illOrInjured)
                    if model.answers.illOrInjured == true {
                        OnboardingNotice(text: "Then rest comes first. Your program stays as it is, and this check-in waits for you until you can train again.")
                            .transition(.opacity)
                    }
                }
            }
        case .pain:
            CheckinQuestion("Did any exercise cause pain, not just soreness?",
                            hint: "Feeling unfamiliar is normal in week one. Pain isn't.") {
                VStack(alignment: .leading, spacing: 16) {
                    CheckinYesNo(value: $model.answers.hadPain)
                    if model.answers.hadPain == true {
                        CheckinTextArea(text: $model.answers.painDescription,
                                        placeholder: "Which exercise, and where did you feel it?")
                            .transition(.opacity)
                    }
                }
            }
        case .problemExercises:
            CheckinQuestion("Did any exercise give you trouble?",
                            hint: "Tap any that didn't work. I'll swap them for one that trains the same thing.") {
                FirstCheckinProblemPicker(days: context.programDays, problems: $model.answers.problems)
            }
        case .technique:
            CheckinQuestion("How confident do you feel in your technique?") {
                CheckinScale(value: $model.answers.techniqueConfidence, labels: FirstCheckinFlow.confidenceLabels)
            }
        case .trainingDays:
            CheckinQuestion("Did your training days fit your week?") {
                VStack(alignment: .leading, spacing: 24) {
                    CheckinYesNo(value: $model.answers.scheduleFits)
                    if model.answers.scheduleFits == false {
                        FirstCheckinDayPicker(days: $model.answers.trainingWeekdays,
                                              programDays: context.programDays.count)
                            .transition(.opacity)
                    }
                }
            }
        case .sessionLength:
            CheckinQuestion("Did the sessions fit the time you have?") {
                VStack(alignment: .leading, spacing: 24) {
                    CheckinYesNo(value: $model.answers.sessionLengthFits)
                    if model.answers.sessionLengthFits == false {
                        FirstCheckinCutPicker(length: context.sessionLength, minutes: $model.answers.minutesToCut)
                            .transition(.opacity)
                    }
                }
            }
        case .mealSchedule:
            CheckinQuestion("Did the meals fit your day?") {
                VStack(alignment: .leading, spacing: 24) {
                    CheckinYesNo(value: $model.answers.nutritionFitsSchedule)
                    if model.answers.nutritionFitsSchedule == false {
                        FirstCheckinMealOrder(meals: context.meals, order: $model.answers.mealOrder)
                            .transition(.opacity)
                    }
                }
            }
        case .foodPreferences:
            CheckinQuestion("Anything you'd change about the food?",
                            hint: "Foods you'd swap, skip or want more of.") {
                VStack(alignment: .leading, spacing: 16) {
                    CheckinYesNo(value: $model.answers.hasNutritionPreferences)
                    if model.answers.hasNutritionPreferences == true {
                        VStack(alignment: .leading, spacing: 12) {
                            CheckinTextArea(text: $model.answers.nutritionPreferences,
                                            placeholder: "e.g. no fish, more rice at dinner")
                            Text("I'll work it into your meal options when it fits your calories and macros.")
                                .font(.intent(12.5)).foregroundStyle(Color.intent.mutedForeground)
                                .padding(.leading, 4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .transition(.opacity)
                    }
                }
            }
        case .trackingEase:
            CheckinQuestion("How easy was it to track your food?") {
                CheckinScale(value: $model.answers.trackingEase, labels: FirstCheckinFlow.trackingLabels)
            }
        case .hunger:
            CheckinQuestion("How was your hunger and appetite?") {
                CheckinScale(value: $model.answers.hunger, labels: FirstCheckinFlow.hungerLabels)
            }
        case .notes:
            CheckinQuestion("Anything else your coach should know?") {
                CheckinTextArea(text: $model.answers.notes, placeholder: "Work, sleep, how the week felt...")
            }
        }
    }
}

// MARK: - Week summary (measured, not asked)

private struct FirstCheckinWeekSummary: View {
    let measured: FirstCheckinContext.Measured

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(measured.loggedSessions)\(Text(" / \(measured.plannedSessions)").foregroundStyle(Color.intent.mutedForeground))")
                    .font(.intent(34, .light))
                    .tracking(-0.68)
                    .monospacedDigit()
                Text("sessions logged")
                    .intentText(.eyebrow)
                    .foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.bottom, 12)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 12) {
                        Text(row.label).font(.intent(15)).foregroundStyle(Color.intent.foreground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.value).font(.intent(14)).foregroundStyle(Color.intent.mutedForeground)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 15)
                    .padding(.trailing, 20)
                    .overlay(alignment: .bottom) { if i < rows.count - 1 { IntentDivider() } }
                    .padding(.leading, 20)
                }
            }
            .background(Color.intent.card)
            .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))

            if !measured.missedDays.isEmpty {
                Text("Not logged: \(PresentationDeck.joinWithAnd(measured.missedDays)). If you trained and forgot, say so at the end.")
                    .font(.intent(12.5))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                    .padding(.leading, 4)
            }
        }
    }

    private var rows: [(label: String, value: String)] {
        var rows: [(String, String)] = [("Weigh-ins", "\(measured.weighIns)")]
        if let w = measured.averageWeight {
            rows.append(("Average weight", "\(w.formatted(.number.precision(.fractionLength(1)))) \(measured.weightUnit)"))
        }
        rows.append(("Days of food logged", "\(measured.nutritionDaysLogged) of 7"))
        if let kcal = measured.averageCalories {
            let target = measured.calorieTarget.map { " / \($0.formatted())" } ?? ""
            rows.append(("Average calories", "\(kcal.formatted())\(target) kcal"))
        }
        return rows
    }
}

// MARK: - Problem exercises

/// The program's days as inset grouped lists. A tapped exercise turns white and
/// opens its three reasons as chips.
private struct FirstCheckinProblemPicker: View {
    let days: [FirstCheckinContext.ProgramDay]
    @Binding var problems: [ProgramExerciseRef: ProblemReason?]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(days, id: \.dayNumber) { day in
                VStack(alignment: .leading, spacing: 8) {
                    Text(day.label).intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
                        .padding(.leading, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(day.exercises.enumerated()), id: \.offset) { i, name in
                            row(ProgramExerciseRef(dayNumber: day.dayNumber, name: name),
                                isLast: i == day.exercises.count - 1)
                        }
                    }
                    .background(Color.intent.card)
                    .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))
                }
            }
            Text(problems.isEmpty ? "Nothing picked means everything worked." : "\(problems.count) picked")
                .font(.intent(12.5)).foregroundStyle(Color.intent.mutedForeground)
                .padding(.leading, 4)
        }
    }

    private func row(_ ref: ProgramExerciseRef, isLast: Bool) -> some View {
        let picked = problems.keys.contains(ref)
        let reason = problems[ref] ?? nil
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { problems = FirstCheckinFlow.toggleProblem(ref, in: problems) }
            } label: {
                HStack(spacing: 12) {
                    Text(ref.name).font(.intent(15))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(picked ? Color.black : Color.intent.mutedForeground)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])

            if picked {
                OnboardingWrap {
                    ForEach(ProblemReason.allCases, id: \.self) { r in
                        let on = reason == r
                        // The row is white once picked, so its chips invert: black when
                        // chosen, light grey otherwise.
                        Button { problems[ref] = .some(r) } label: {
                            Text(r.label)
                                .font(.intent(14, on ? .medium : .regular))
                                .lineLimit(1)
                                .padding(.horizontal, 17)
                                .padding(.vertical, 10)
                                .foregroundStyle(on ? Color.white : Color.black.opacity(0.6))
                                .background(Capsule().fill(on ? Color.black : Color.black.opacity(0.07)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .foregroundStyle(picked ? Color.black : Color.intent.foreground)
        .padding(.vertical, 15)
        .padding(.horizontal, 20)
        .background(picked ? Color.white : Color.clear)
        .overlay(alignment: .bottom) { if !isLast && !picked { IntentDivider().padding(.leading, 20) } }
    }
}

// MARK: - Training days (onboarding's day step)

private struct FirstCheckinDayPicker: View {
    @Binding var days: [String]
    let programDays: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Which days can you train?").font(.intent(15, .medium))
            HStack(alignment: .lastTextBaseline) {
                Text("\(days.count)")
                    .font(.intent(88, .light))
                    .tracking(-3.5)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: days.count)
                Spacer()
                Text("days / week").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.bottom, 20)
            OnboardingWrap {
                ForEach(OnboardingOptions.weekdays, id: \.value) { d in
                    let selected = days.contains(d.value)
                    let atCap = days.count >= FirstCheckinFlow.trainingDayRange.upperBound
                    OnboardingChip(title: d.label, selected: selected) {
                        days = FirstCheckinFlow.toggleWeekday(d.value, in: days)
                    }
                    .opacity(!selected && atCap ? 0.4 : 1)
                }
            }
            .padding(.bottom, 16)
            Text(FirstCheckinFlow.trainingDaysCaption(picked: days, programDays: programDays))
                .font(.intent(12.5)).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Session length

private struct FirstCheckinCutPicker: View {
    let length: FirstCheckinContext.SessionLength
    @Binding var minutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("How much shorter?").font(.intent(15, .medium))
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("−\(minutes)")
                    .font(.intent(88, .light))
                    .tracking(-3.5)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: minutes)
                Spacer()
                Text("min / session").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.bottom, 20)
            CheckinStepSlider(value: $minutes, range: length.minCut...length.maxCut, step: length.step,
                              label: "Minutes to cut from each session")
            HStack {
                Text("\(length.minCut) min")
                Spacer()
                Text("\(length.maxCut) min")
            }
            .font(.intent(11)).foregroundStyle(Color.intent.mutedForeground)
            .padding(.top, 10)
            Text(FirstCheckinFlow.cutLine(length, cut: minutes) + " I'll trim rest and the least important sets first.")
                .font(.intent(12.5)).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
    }
}

// MARK: - Meal order

/// Tap the meals in the order you'd eat them: each gets its number in a white disc.
private struct FirstCheckinMealOrder: View {
    let meals: [FirstCheckinContext.Meal]
    @Binding var order: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tap them in the order you'd eat them").font(.intent(15, .medium))
                Spacer(minLength: 8)
                if !order.isEmpty {
                    Button("Start over") { withAnimation(.easeOut(duration: 0.15)) { order = [] } }
                        .font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                        .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 16)
            VStack(spacing: IntentSpacing.stack) {
                ForEach(meals) { meal in
                    let place = order.firstIndex(of: meal.mealIndex).map { $0 + 1 }
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { order = FirstCheckinFlow.toggleMeal(meal.mealIndex, in: order) }
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(place == nil ? Color.intent.secondary : Color.white)
                                if let place {
                                    Text("\(place)").font(.intent(15, .medium)).foregroundStyle(Color.black)
                                }
                            }
                            .frame(width: 32, height: 32)
                            Text(meal.label).font(.intent(16))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // The tag only where the name doesn't already say it.
                            if meal.preWorkout && !meal.label.localizedCaseInsensitiveContains("workout") {
                                Text("Pre-workout").intentText(.caption).foregroundStyle(Color.intent.mutedForeground)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.card))
                        .contentShape(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(place.map { "\(meal.label), meal \($0)" } ?? meal.label)
                }
            }
            if let problem = FirstCheckinFlow.mealOrderProblem(order, meals) {
                OnboardingErrorText(text: problem)
            }
        }
    }
}

// MARK: - Result

private struct FirstCheckinResultView: View {
    let outcome: FirstCheckinOutcome
    let close: () -> Void
    let seeProgram: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IntentSpacing.section) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(outcome.ill ? "Rest up" : "Week one, done").intentText(.screenTitle)
                    Text(outcome.ill ? "Get well first."
                                        : "Your coach has tuned your program from your first week.")
                        .intentText(.lede)
                        .foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Coach message").intentText(.eyebrow).foregroundStyle(Color.intent.sessionsCyan)
                    Text(outcome.message)
                        .font(.intent(15))
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .intentSurface(radius: IntentRadius.groupedList)

                if !changes.isEmpty {
                    section("What changed") {
                        ForEach(Array(changes.enumerated()), id: \.offset) { i, change in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(change.title).font(.intent(15)).foregroundStyle(Color.intent.foreground)
                                Text(change.detail).font(.intent(13)).lineSpacing(3)
                                    .foregroundStyle(Color.intent.mutedForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 14)
                            .padding(.trailing, 20)
                            .overlay(alignment: .bottom) { if i < changes.count - 1 { IntentDivider() } }
                            .padding(.leading, 20)
                        }
                    }
                }

                if let declined = outcome.declinedPreference {
                    OnboardingNotice(text: declined)
                }

                if !outcome.workOn.isEmpty {
                    section("Keep working on") {
                        ForEach(Array(outcome.workOn.enumerated()), id: \.offset) { i, item in
                            Text(item).font(.intent(15))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 14)
                                .padding(.trailing, 20)
                                .overlay(alignment: .bottom) { if i < outcome.workOn.count - 1 { IntentDivider() } }
                                .padding(.leading, 20)
                        }
                    }
                }

                if outcome.ill {
                    Button("Back to home", action: close).buttonStyle(.intentPrimary)
                } else {
                    Button(action: seeProgram) {
                        HStack(spacing: 8) {
                            Text("See your new program")
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(.intentPrimary)
                }
            }
            .padding(IntentSpacing.gutter)
            .padding(.top, 24)
        }
        .scrollIndicators(.hidden)
        .transition(.opacity.combined(with: .offset(y: 12)))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground).padding(.leading, 4)
            VStack(spacing: 0) { content() }
                .background(Color.intent.card)
                .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))
        }
    }

    private var changes: [(title: String, detail: String)] {
        var rows: [(String, String)] = outcome.swaps.map { s in
            ("\(s.replaced) → \(s.replacement)", "\(s.dayLabel). \(s.why)")
        }
        if let schedule = outcome.schedule {
            let after = schedule.after.joined(separator: " · ")
            let detail = schedule.before.map { "Was \($0.joined(separator: " · "))." } ?? "Your sessions now land on set days."
            rows.append(("Training on \(after)", schedule.restructured ? "\(detail) Your program was rebuilt for the new count." : detail))
        }
        if let trim = outcome.sessionTrim {
            let detail = (trim.before != nil && trim.after != nil)
                ? "About \(trim.before!) → \(trim.after!) minutes a session." : "Rest and the least important sets trimmed."
            rows.append(("Sessions \(trim.requested) min shorter", detail))
        }
        if let order = outcome.mealOrder {
            rows.append(("New meal order", order.joined(separator: " → ")))
        }
        rows += outcome.mealChanges.map { c in ("\(c.mealLabel): \(c.to)", "Replaces \(c.from). \(c.why)") }
        return rows
    }
}

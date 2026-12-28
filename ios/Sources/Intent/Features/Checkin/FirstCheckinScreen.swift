import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The first check-in: the check-in after week one (ai-skills/
/// i-first-check-in-engine.md). It wears onboarding's light: the opener sits on the
/// deck's storm wash and teal sun, every question on the dawn wash whose cyan grows
/// with the progress bar, and the controls live in onboarding's dock (round Back +
/// one white pill). Answers float in the lower-middle, a thumb's length above the
/// dock. Then the coach's answer and what it changed. Full screen; the dock's round
/// button closes it on the opener.
struct FirstCheckinScreen: View {
    private let debug: FirstCheckinDebug

    init(debug: FirstCheckinDebug = .none) { self.debug = debug }

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    @State private var model: FirstCheckinModel?
    @State private var showPaywall = false
    @State private var isPro = false

    var body: some View {
        ZStack {
            Color.intent.background.ignoresSafeArea()
            if let model {
                FirstCheckinContent(model: model, close: { dismiss() }, seeProgram: finish)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .tint(Color.intent.sessionsCyan) // the text caret
        .toolbar(.hidden, for: .navigationBar)
        .hidesIntentTabBar()
        .task { await start() }
        .onChange(of: model?.outcome == nil) { _, open in
            if !open { Analytics.capture(.checkinCompleted(.first)) }
        }
        // Looked up while the coach's answer is being read.
        .task(id: model?.outcome == nil) {
            if model?.outcome != nil { isPro = await Subscriptions.isPro(services.api) }
        }
        // The program waits until the paywall has slid away.
        .fullScreenCover(isPresented: $showPaywall, onDismiss: seeProgram) {
            PaywallScreen(onClose: { showPaywall = false }, onUnlocked: { showPaywall = false },
                          afterFirstCheckin: true, goalText: goalText)
                .environment(services)
        }
    }

    /// "See your new program": the coach has just tuned the plan, which is the moment to
    /// offer Pro (it used to be in onboarding). Closing it carries on to the program. An
    /// "ill" answer never gets here, and neither does someone who already has Pro.
    private func finish() {
        if isPro { seeProgram() } else { showPaywall = true }
    }

    /// "80 kg", when the goal moves the scale.
    private var goalText: String? {
        guard let weight = launcher?.program?.longTermGoalWeight else { return nil }
        return "\(OnboardingDeckFormat.number(weight)) \(launcher?.profile?.weightUnit ?? "kg")"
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
        let model = FirstCheckinModel(service: service, drafts: drafts)
        self.model = model
        await model.load()
        if model.context != nil, model.outcome == nil { Analytics.capture(.checkinOpened(.first)) }
        await debug.apply(to: model)
    }

    /// Half-filled answers, per account. Mock runs keep none.
    private var drafts: CheckinDraftStore<FirstCheckinAnswers>? {
        guard !services.isMock, let userId = services.auth.state.user?.id else { return nil }
        return CheckinDraftStore(store: LocalFileStore.standard(), kind: .first, userId: userId)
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
        } else if let failure = model.loadFailure {
            CheckinLoadFailure(failure: failure, close: close) { await model.load() }
        } else if model.isClosed || model.resuming {
            VStack(spacing: 12) {
                if model.resuming { ProgressView().tint(Color.intent.mutedForeground) }
                Text(model.resuming ? "Your AI coach is reviewing your week..." : "Your first check-in isn't open right now.")
                    .font(.intent(14)).multilineTextAlignment(.center)
                Button("Close", action: close).buttonStyle(.intentOutline).hugsText()
            }
            .foregroundStyle(Color.intent.mutedForeground)
            .padding(IntentSpacing.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            FirstCheckinSkeleton()
        }
    }

    // MARK: Form

    private var onOpener: Bool { model.currentStep == .week }

    private func form(_ context: FirstCheckinContext) -> some View {
        ZStack(alignment: .top) {
            // The bookend light on the opener, the dawn on every question.
            if onOpener {
                IntentEclipseBackdrop().transition(.opacity)
            } else {
                OnboardingDawnWash(progress: model.progress).transition(.opacity)
            }

            VStack(spacing: 0) {
                progressBar
                GeometryReader { geo in
                    ScrollView {
                        page(context)
                            .id(model.currentStep)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 12)),
                                                    removal: .opacity.combined(with: .offset(x: -12))))
                            .padding(.horizontal, IntentSpacing.gutter)
                            .padding(.top, 40)
                            // A thumb's length of air between the answer and the dock.
                            .padding(.bottom, 64)
                            .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        }
        .animation(.easeOut(duration: 0.5), value: onOpener)
    }

    /// Onboarding's form bar: 3pt, cyan over a faint white track.
    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(Color.intent.sessionsCyan).frame(width: geo.size.width * model.progress)
            }
        }
        .frame(height: 3)
        .clipShape(Capsule())
        .padding(.horizontal, IntentSpacing.gutter)
        .padding(.top, 16)
        .animation(.easeOut(duration: 0.3), value: model.progress)
        .accessibilityElement()
        .accessibilityLabel("Step \(model.safeStep + 1) of \(model.steps.count)")
    }

    /// Onboarding's letter dock: a round button (close on the opener, back after)
    /// and one white pill, over a fade to black.
    private var dock: some View {
        VStack(spacing: 0) {
            if let error = model.error {
                Text(error)
                    .font(.intent(13, .medium))
                    .foregroundStyle(Color.intent.destructiveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
            }
            HStack(spacing: 10) {
                Button {
                    if onOpener { close() } else { go(to: model.safeStep - 1) }
                } label: {
                    Image(systemName: onOpener ? "xmark" : "chevron.left")
                        .font(.system(size: 17, weight: .light))
                        .frame(width: 52, height: 52)
                        .foregroundStyle(Color.intent.foreground)
                        .background(Circle().fill(Color.intent.card))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.isSubmitting)
                .accessibilityLabel(onOpener ? "Close check-in" : "Back")

                if model.isLastStep {
                    Button { Task { await model.submit() } } label: {
                        if model.isSubmitting {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small).tint(Color.black.opacity(0.5))
                                Text("Reviewing your week…").truncationMode(.tail)
                            }
                        } else {
                            Text("Send to my coach")
                        }
                    }
                    .buttonStyle(.intentPrimary)
                    .disabled(model.isSubmitting || !model.canAdvance)
                } else {
                    Button(onOpener ? "Start" : "Continue") {
                        if model.validateContinue() { go(to: model.safeStep + 1) }
                    }
                    .buttonStyle(.intentPrimary)
                    .disabled(!model.continueTappable)
                }
            }
        }
        .padding(.horizontal, IntentSpacing.gutter)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .background(
            LinearGradient(stops: [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black.opacity(0.9), location: 0.5),
                .init(color: .black, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        )
    }

    private func go(to step: Int) {
        withAnimation(.easeOut(duration: 0.25)) { model.step = step }
    }

    // MARK: Pages

    /// The question reads at the top; its answer sits in the lower-middle, so the
    /// thumb finds it without reaching. A follow-up opens above its Yes/No, which
    /// never moves.
    @ViewBuilder private func page(_ context: FirstCheckinContext) -> some View {
        switch model.currentStep {
        case .week:
            FirstCheckinPage {
                FirstCheckinOpenerSentence(measured: context.measured)
            } answer: {
                FirstCheckinHandoff(measured: context.measured)
            }
        case .technique:
            FirstCheckinPage("How confident do you feel in your technique?") {
                FirstCheckinLevelSlider(value: $model.answers.techniqueConfidence, scale: FirstCheckinFlow.technique,
                                        label: "Technique confidence")
            }
        case .trainingDays:
            FirstCheckinPage("Did your training days fit your week?") {
                VStack(alignment: .leading, spacing: 24) {
                    if model.answers.scheduleFits == false {
                        FirstCheckinDayPicker(days: $model.answers.trainingWeekdays,
                                              error: $model.trainingDaysError)
                            .transition(.opacity)
                    }
                    FirstCheckinYesNo(value: $model.answers.scheduleFits)
                }
                // Any change to the answer takes the red line back to the hint.
                .onChange(of: model.answers.trainingWeekdays) { _, _ in model.trainingDaysError = nil }
                .onChange(of: model.answers.scheduleFits) { _, _ in model.trainingDaysError = nil }
            }
        case .sessionLength:
            FirstCheckinPage("Did the sessions fit your time?") {
                VStack(alignment: .leading, spacing: 24) {
                    if model.answers.sessionLengthFits == false {
                        FirstCheckinCutPicker(length: context.sessionLength, minutes: $model.answers.minutesToCut)
                            .transition(.opacity)
                    }
                    FirstCheckinYesNo(value: $model.answers.sessionLengthFits)
                }
            }
        case .foodPreferences:
            FirstCheckinPage("Anything you'd change about the food?", hint: "Tell me what to swap or skip.") {
                VStack(alignment: .leading, spacing: 12) {
                    if model.answers.hasNutritionPreferences == true {
                        VStack(alignment: .leading, spacing: 12) {
                            CheckinTextArea(text: $model.answers.nutritionPreferences,
                                            placeholder: "e.g. no fish, more rice at dinner", cyanFocus: true, lines: 3)
                            OnboardingNotice(text: "I'll work it into your meal options when it fits your calories and macros.")
                        }
                        .padding(.bottom, 12)
                        .transition(.opacity)
                    }
                    FirstCheckinYesNo(value: $model.answers.hasNutritionPreferences)
                }
            }
        case .trackingEase:
            FirstCheckinPage("How easy was logging your food?", hint: "This tells me how simple to keep it.") {
                FirstCheckinLevelSlider(value: $model.answers.trackingEase, scale: FirstCheckinFlow.tracking,
                                        label: "How easy food logging was")
            }
        case .hunger:
            FirstCheckinPage("How was your hunger this week?", hint: "Helps me set your calories right.") {
                FirstCheckinLevelSlider(value: $model.answers.hunger, scale: FirstCheckinFlow.hunger,
                                        label: "Hunger")
            }
        case .notes:
            FirstCheckinPage("Anything else your coach should know?", hint: "Optional.") {
                CheckinTextArea(text: $model.answers.notes, placeholder: "Work, sleep, how the week felt…",
                                cyanFocus: true, lines: 5)
            }
        }
    }
}

// MARK: - Page frame

/// A step: the head at the top, the answer pushed to the lower-middle by the
/// space between them.
private struct FirstCheckinPage<Head: View, Answer: View>: View {
    let head: Head
    let answer: Answer

    init(@ViewBuilder head: () -> Head, @ViewBuilder answer: () -> Answer) {
        self.head = head()
        self.answer = answer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            Spacer(minLength: 32)
            answer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension FirstCheckinPage where Head == FirstCheckinQuestionHead {
    init(_ title: String, hint: String? = nil, @ViewBuilder answer: () -> Answer) {
        self.init(head: { FirstCheckinQuestionHead(title: title, hint: hint) }, answer: answer)
    }
}

/// Onboarding's title and lede.
private struct FirstCheckinQuestionHead: View {
    let title: String
    let hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).onboardingTitle()
            if let hint {
                Text(hint).intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Opener (measured, not asked)

/// The coach's letter sentence: facts white, the words between them grey. No
/// missed-session callout - whatever the client logged in week one is good.
private struct FirstCheckinOpenerSentence: View {
    let measured: FirstCheckinContext.Measured

    var body: some View {
        OnboardingSay(parts, size: 26, lineHeight: 1.3)
    }

    private var parts: [OnboardingSayPart] {
        var parts: [OnboardingSayPart] = []
        if let s = FirstCheckinFlow.openerSessions(measured) {
            parts += [.plain("You trained "), .fact("\(s.logged) of \(s.planned) sessions"),
                      .plain(" in your first week. ")]
        }
        parts += [.plain("Here's what I'm reading, along with "), .fact("your answers"),
                  .plain(" to the next few questions, before I tune your program.")]
        return parts
    }
}

/// "Going to your coach": what the engine reads, in a grouped list.
private struct FirstCheckinHandoff: View {
    let measured: FirstCheckinContext.Measured

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Going to your coach")
                .intentText(.eyebrow)
                .foregroundStyle(Color.intent.mutedForeground)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 12) {
                        Text(row.label).font(.intent(15)).foregroundStyle(Color.intent.foreground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.value).font(.intent(14)).foregroundStyle(Color.intent.mutedForeground)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 15)
                    .padding(.trailing, 20)
                    .overlay(alignment: .bottom) { if i < rows.count - 1 { IntentDivider() } }
                    .padding(.leading, 20)
                }
            }
            .background(Color.intent.card.opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    private var rows: [(label: String, value: String)] {
        var rows: [(String, String)] = [("Sessions logged", "\(measured.loggedSessions) of \(measured.plannedSessions)")]
        if let w = measured.averageWeight {
            rows.append(("Average weight", "\(w.formatted(.number.precision(.fractionLength(1)))) \(measured.weightUnit)"))
        }
        rows.append(("Food logged", "\(measured.nutritionDaysLogged) of 7 days"))
        if measured.postSessionNotes > 0 {
            rows.append(("Post-session notes", "\(measured.postSessionNotes) read"))
        }
        return rows
    }
}

// MARK: - Answers

/// Yes / No as onboarding's answer cards: 56pt, white when picked.
private struct FirstCheckinYesNo: View {
    @Binding var value: Bool?

    var body: some View {
        HStack(spacing: 10) {
            ForEach([true, false], id: \.self) { option in
                let picked = value == option
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { value = option }
                } label: {
                    Text(option ? "Yes" : "No")
                        .font(.intent(16, .medium))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(picked ? Color.black : Color.intent.foreground)
                        .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous)
                            .fill(picked ? Color.white : Color.intent.card))
                        .contentShape(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous))
                }
                .buttonStyle(.plain)
                .animation(.easeOut(duration: 0.15), value: picked)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// The 1-5 answer: a name and what it means above a five-stop slider. The thumb
/// waits dimmed in the middle until the client touches it, so an untouched
/// slider never counts as an answer. 44pt touch strip, 32pt thumb; a tap jumps
/// to the nearest stop.
private struct FirstCheckinLevelSlider: View {
    @Binding var value: Int
    let scale: FirstCheckinLevelScale
    let label: String

    private let stops = 5
    private let thumb: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(scale.label(value) ?? "Slide to answer")
                    .font(.intent(32, .light))
                    .tracking(-0.64)
                    .foregroundStyle(value > 0 ? Color.intent.foreground : Color.intent.mutedForeground)
                    .contentTransition(.opacity)
                if value > 0 {
                    Text("\(value) / \(stops)").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
                }
            }
            Text(scale.hint(value) ?? " ")
                .font(.intent(14))
                .lineSpacing(3)
                .foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                .padding(.top, 6)
                .padding(.bottom, 14)
            track
            HStack {
                Text(scale.lowEnd)
                Spacer()
                Text(scale.highEnd)
            }
            .font(.intent(12))
            .foregroundStyle(Color.intent.mutedForeground)
            .padding(.top, 8)
        }
        .animation(.easeOut(duration: 0.15), value: value)
        .sensoryFeedback(.selection, trigger: value)
    }

    private var track: some View {
        GeometryReader { geo in
            let usable = geo.size.width - thumb
            let fraction = CGFloat(max(value, 1) - 1) / CGFloat(stops - 1)
            let at = value > 0 ? fraction : 0.5
            ZStack(alignment: .leading) {
                Capsule().fill(Color.intent.accent).frame(height: 4).padding(.horizontal, thumb / 2)
                if value > 0 {
                    Capsule().fill(Color.white.opacity(0.55))
                        .frame(width: usable * fraction, height: 4)
                        .offset(x: thumb / 2)
                }
                ForEach(0..<stops, id: \.self) { i in
                    Circle().fill(Color.white.opacity(0.22)).frame(width: 6, height: 6)
                        .offset(x: thumb / 2 - 3 + usable * CGFloat(i) / CGFloat(stops - 1))
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
                    .opacity(value > 0 ? 1 : 0.35)
                    .offset(x: usable * at)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = min(max((g.location.x - thumb / 2) / max(usable, 1), 0), 1)
                let next = Int((f * CGFloat(stops - 1)).rounded()) + 1
                if next != value { value = next }
            })
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(scale.label(value) ?? "Not answered")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = value == 0 ? 3 : min(value + 1, stops)
            case .decrement: value = value == 0 ? 3 : max(value - 1, 1)
            @unknown default: break
            }
        }
    }
}

// MARK: - Training days (onboarding's day step)

/// The chips, the count, and one line under them: the coach's hint, or in its
/// place in red why Continue can't go on yet (`error`, set by the model on a
/// Continue tap or here on a seventh-day tap).
private struct FirstCheckinDayPicker: View {
    @Binding var days: [String]
    @Binding var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline) {
                Text("\(days.count)")
                    .font(.intent(72, .light))
                    .gridTextSize()
                    .tracking(-2.8)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: days.count)
                Spacer()
                Text("days / week").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.bottom, 16)
            OnboardingWrap {
                ForEach(OnboardingOptions.weekdays, id: \.value) { d in
                    let selected = days.contains(d.value)
                    let atCap = days.count >= FirstCheckinFlow.trainingDayRange.upperBound
                    OnboardingChip(title: d.label, selected: selected) {
                        if !selected && atCap {
                            error = FirstCheckinFlow.tooManyDaysMessage
                        } else {
                            days = FirstCheckinFlow.toggleWeekday(d.value, in: days)
                        }
                    }
                    .opacity(!selected && atCap ? 0.4 : 1)
                }
            }
            .padding(.bottom, 14)
            Text(error ?? FirstCheckinFlow.trainingDaysHint)
                .font(.intent(13))
                .foregroundStyle(error == nil ? Color.intent.mutedForeground : Color.intent.destructiveText)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.15), value: error)
        }
        .sensoryFeedback(trigger: error) { _, new in new == nil ? nil : SensoryFeedback.error }
    }
}

// MARK: - Session length

private struct FirstCheckinCutPicker: View {
    let length: FirstCheckinContext.SessionLength
    @Binding var minutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("−\(minutes)")
                    .font(.intent(72, .light))
                    .gridTextSize()
                    .lineLimit(1).minimumScaleFactor(0.6) // "−1" over "0" reads as another number
                    .tracking(-2.8)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: minutes)
                Spacer()
                // The cut is the coach's estimate, not a stopwatch: said once, quietly.
                VStack(alignment: .trailing, spacing: 4) {
                    Text("min / session").intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
                    Text("estimated").font(.intent(12)).foregroundStyle(Color.intent.mutedForeground)
                }
            }
            .padding(.bottom, 6)
            Text("Drag the slider to adjust.")
                .font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                .padding(.bottom, 12)
            CheckinStepSlider(value: $minutes, range: length.minCut...length.maxCut, step: length.step,
                              label: "Minutes to cut from each session")
                .frame(height: 44)
            HStack {
                Text("\(length.minCut) min")
                Spacer()
                Text("\(length.maxCut) min")
            }
            .font(.intent(12)).foregroundStyle(Color.intent.mutedForeground)
            .padding(.top, 6)
            Text(FirstCheckinFlow.cutLine(length, cut: minutes) + " I'll trim rest and the least important sets first.")
                .font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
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
                    Text(outcome.ill ? "Rest up" : "Week one, done").intentText(.screenTitle).accessibilityAddTraits(.isHeader)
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

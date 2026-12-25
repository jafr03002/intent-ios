import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The weekly check-in (web: pages/checkin.tsx): the AI coach's weekly review. One
/// question per screen in onboarding's stacked-card kit, then the coach's message.
/// Pushed from the dashboard banner; runs full screen and carries its own close button.
///
/// Closed during calibration and until a week after the calibration review
/// (`Calibration.checkinGate`); the server refuses a submission then too. The
/// first check-in after week one is FirstCheckinScreen.
struct CheckinScreen: View {
    private let debug: CheckinDebug

    init(debug: CheckinDebug = .none) {
        self.debug = debug
    }

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// The tab shell's launcher, for "See updated program" (absent in debug hosts).
    @Environment(WorkoutLauncher.self) private var launcher: WorkoutLauncher?
    @State private var model: CheckinModel?

    var body: some View {
        ZStack {
            Color.intent.background.ignoresSafeArea()
            if let model {
                CheckinContent(model: model, close: close, seeProgram: seeProgram)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .toolbar(.hidden, for: .navigationBar)
        .hidesIntentTabBar() // the web hides the bottom nav on the check-in
        .task { await start() }
        .onChange(of: model?.gate?.isOpen) { _, open in
            guard open == true, model?.resultMessage == nil, model?.resuming == false else { return }
            Analytics.capture(.checkinOpened(.weekly))
        }
        .onChange(of: model?.resultMessage) { before, now in
            if before == nil, now != nil { Analytics.capture(.checkinCompleted(.weekly)) }
        }
        .onChange(of: scenePhase) { _, phase in
            // Timers freeze while the phone is locked: ask the moment it's back.
            if phase == .active { model?.job.wake() }
        }
    }

    private func close() { dismiss() }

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
        let job = CheckinJobRunner(
            client: client,
            pollInterval: debug == .result ? .milliseconds(300) : AiJobPolicy.pollInterval,
            // Mock mode keeps no job between launches, so one CI screenshot can't
            // leave a review running for the next.
            defaults: services.isMock ? nil : .standard
        )
        let model = CheckinModel(client: client, job: job, drafts: drafts)
        self.model = model
        Task { await model.resumeIfNeeded() }
        await model.load()
        await debug.apply(to: model)
    }

    /// Half-filled answers, per account. Mock runs keep none.
    private var drafts: CheckinDraftStore<CheckinAnswers>? {
        guard !services.isMock, let userId = services.auth.state.user?.id else { return nil }
        return CheckinDraftStore(store: LocalFileStore.standard(), kind: .weekly, userId: userId)
    }
}

// MARK: - Content

private struct CheckinContent: View {
    @Bindable var model: CheckinModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let close: () -> Void
    let seeProgram: () -> Void

    var body: some View {
        if let message = model.resultMessage {
            CheckinResultView(message: message, seeProgram: seeProgram)
        } else if model.resuming {
            VStack(spacing: 12) {
                ProgressView().tint(Color.intent.mutedForeground)
                Text("Your AI coach is reviewing your week...").font(.intent(14))
            }
            .foregroundStyle(Color.intent.mutedForeground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let gate = model.gate, !gate.isOpen {
            CheckinClosedView(gate: gate, close: close)
        } else if let failure = model.loadFailure {
            CheckinLoadFailure(failure: failure, close: close) { await model.load() }
        } else {
            form
        }
    }

    private var form: some View {
        VStack(spacing: 0) {
            HStack {
                CheckinCloseButton(action: close)
                Spacer()
                // Progress is the caps count only - no bar (TrainientAppDesign.md).
                Text("\(model.safeStep + 1) of \(model.steps.count)")
                    .intentText(.eyebrow)
                    .foregroundStyle(Color.intent.mutedForeground)
            }
            .padding(.horizontal, IntentSpacing.gutter)
            .padding(.top, 16)

            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        question
                            .id(model.currentStep)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 12)),
                                                    removal: .opacity.combined(with: .offset(x: -12))))

                        if let error = model.sendError {
                            Text(error)
                                .font(.intent(13, .medium))
                                .foregroundStyle(Color.intent.destructiveText)
                                .fixedSize(horizontal: false, vertical: true)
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
        AdaptiveRow(spacing: 12) {
            if model.safeStep > 0 {
                Button { go(to: model.safeStep - 1) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium))
                        Text("Back")
                    }
                }
                .buttonStyle(.intentOutline)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
            if model.isLastStep {
                Button { Task { await model.submit() } } label: {
                    if model.isSending {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Color.intent.mutedForeground)
                            Text("Reviewing your week...").truncationMode(.tail)
                        }
                    } else {
                        Text("Submit check-in")
                    }
                }
                .buttonStyle(.intentPrimary)
                .disabled(model.isSending)
            } else {
                Button("Continue") { go(to: model.safeStep + 1) }
                    .buttonStyle(.intentPrimary)
                    .disabled(!model.canAdvance)
            }
        }
    }

    private func go(to step: Int) {
        withAnimation(.easeOut(duration: 0.2)) { model.step = step }
    }

    @ViewBuilder private var question: some View {
        switch model.currentStep {
        case .energy:
            CheckinQuestion("How was your energy this week?") {
                CheckinScale(value: $model.answers.energy, labels: CheckinFlow.energyLabels)
            }
        case .sleep:
            CheckinQuestion("How was your sleep quality?") {
                CheckinScale(value: $model.answers.sleep, labels: CheckinFlow.sleepLabels)
            }
        case .sleepDecline:
            CheckinQuestion("Was there a decline in sleep duration or quality?",
                            hint: "If so, what caused it? Leave blank if nothing changed.") {
                CheckinTextArea(text: $model.answers.sleepDecline, placeholder: "Late nights, stress, travel...")
            }
        case .soreness:
            CheckinQuestion("How sore were you going into sessions?",
                            hint: "Your coach reads this as the fatigue signal when deciding whether to add or pull back volume.") {
                HStack(spacing: IntentSpacing.stack) {
                    ForEach(CheckinFlow.sorenessOptions, id: \.self) { option in
                        CheckinChoiceCard(option, isSelected: model.answers.soreness == option.lowercased(),
                                          font: .intent(15, .medium), centered: true, horizontalPadding: 8) {
                            model.answers.soreness = option.lowercased()
                        }
                    }
                }
            }
        case .sessions:
            CheckinQuestion("Your training week") {
                if model.adherenceFailed {
                    LoadFailureRow(text: "I couldn't load your sessions.") { await model.reloadAdherence() }
                } else {
                    CheckinSessionsSummary(isLoading: model.adherenceLoading, adherence: model.adherence)
                }
            }
        case .missedReason:
            if let adherence = model.adherence {
                CheckinQuestion(CheckinFlow.missedReasonTitle(missingDayLabels: adherence.missingDays.map(\.label)),
                                hint: "If you trained it and just didn't log it, say so - your coach won't cut your training for a logging gap.") {
                    VStack(spacing: IntentSpacing.stack) {
                        ForEach(CheckinFlow.missedReasons, id: \.value) { reason in
                            CheckinChoiceCard(reason.label, isSelected: model.answers.missedReason == reason.value,
                                              font: .intent(15)) {
                                model.answers.missedReason = reason.value
                            }
                        }
                    }
                }
            }
        case .exerciseIssues:
            CheckinQuestion("Any issues with exercises?",
                            hint: "Mind-muscle connection, joint or muscle pain - name the exercise and what you felt.") {
                CheckinTextArea(text: $model.answers.exerciseIssues, placeholder: "Which exercise, and what you felt...")
            }
        case .hunger:
            CheckinQuestion("How was your hunger and appetite?") {
                CheckinScale(value: $model.answers.hungerAppetite, labels: CheckinFlow.hungerLabels)
            }
        case .digestion:
            CheckinQuestion("Any issues with digestion?") {
                CheckinTextArea(text: $model.answers.digestionIssues, placeholder: "Bloating, discomfort...")
            }
        case .wentWell:
            CheckinQuestion("What went well this week?") {
                CheckinTextArea(text: $model.answers.wentWell, placeholder: "Wins worth repeating...")
            }
        case .didntGoWell:
            CheckinQuestion("What didn't go well, and can be improved?") {
                CheckinTextArea(text: $model.answers.didntGoWell, placeholder: "What you'd like your coach to help resolve...")
            }
        case .notes:
            CheckinQuestion("Anything else for your coach?") {
                CheckinTextArea(text: $model.answers.notes, placeholder: "Anything else that affected your training...")
            }
        }
    }
}

// MARK: - Result / closed

private struct CheckinResultView: View {
    let message: String
    let seeProgram: () -> Void
    @State private var offerReminders = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IntentSpacing.section) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Check-in submitted").intentText(.screenTitle).accessibilityAddTraits(.isHeader)
                    Text("Your AI coach has reviewed your week.")
                        .intentText(.lede)
                        .foregroundStyle(Color.intent.mutedForeground)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Coach message")
                        .intentText(.eyebrow)
                        .foregroundStyle(Color.intent.sessionsCyan)
                    Text(message)
                        .font(.intent(15))
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .intentSurface(radius: IntentRadius.groupedList)

                // FEAT-4: the one later chance to turn reminders on.
                if offerReminders { ReminderCheckinCard().transition(.opacity) }

                Button(action: seeProgram) {
                    HStack(spacing: 8) {
                        Text("See updated program")
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.intentPrimary)
            }
            .padding(IntentSpacing.gutter)
            .padding(.top, 24)
        }
        .scrollIndicators(.hidden)
        .transition(.opacity.combined(with: .offset(y: 12)))
        // A modifier on the (still empty) card would never run, so the result asks.
        .task {
            guard await Reminders.shared.shouldAsk(.checkin) else { return }
            Reminders.shared.markAsked(.checkin)
            withAnimation { offerReminders = true }
        }
    }
}

private struct CheckinClosedView: View {
    let gate: CheckinGate
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The web puts this close button on the right (the form's is on the left).
            HStack {
                Spacer()
                CheckinCloseButton(action: close)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Not yet").intentText(.screenTitle).accessibilityAddTraits(.isHeader)
                Text(lede)
                    .intentText(.lede)
                    .foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IntentSpacing.gutter)
    }

    private var lede: String {
        if case .closedUntil(let opensAt) = gate {
            // `toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long" })`.
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_GB")
            f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
            return "Your weekly check-ins start on \(f.string(from: opensAt)), a week after your first check-in."
        }
        return "There are no weekly check-ins during calibration. They start a week after your first check-in."
    }
}

/// Read-only: adherence is derived from what was logged, not asked for. The server
/// recomputes it on submit, so this previews what the coach sees.
private struct CheckinSessionsSummary: View {
    let isLoading: Bool
    let adherence: IntentSchemas.SessionAdherence?

    var body: some View {
        if isLoading {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    IntentSkeletonBlock(width: 72, height: 30, radius: 8)
                    IntentSkeletonBlock(width: 110, height: 10)
                }
                IntentSkeletonBlock(height: 6, radius: 3)
            }
            .intentSkeleton("Checking what you logged")
        } else if let a = adherence {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(a.loggedSessions)\(Text(" / \(a.plannedSessions)").foregroundStyle(Color.intent.mutedForeground))")
                        .font(.intent(34, .light))
                        .tracking(-0.68)
                        .monospacedDigit()
                    Text("sessions logged")
                        .intentText(.eyebrow)
                        .foregroundStyle(Color.intent.mutedForeground)
                }
                .padding(.bottom, 12)

                // Inset grouped list, as on the program page.
                VStack(spacing: 0) {
                    let rows = a.loggedDays.map { (day: $0, logged: true) } + a.missingDays.map { (day: $0, logged: false) }
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        SummaryRow(label: row.day.label,
                                   trailing: row.logged ? (row.day.date ?? "") : "not logged",
                                   logged: row.logged, isLast: i == rows.count - 1)
                    }
                }
                .background(Color.intent.card)
                .clipShape(RoundedRectangle(cornerRadius: IntentRadius.groupedList, style: .continuous))

                if let extra = CheckinFlow.extraSessionsLine(a.extraSessions) {
                    Text(extra)
                        .font(.intent(12.5))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .padding(.top, 12)
                        .padding(.leading, 4)
                }
            }
        } else {
            Text("We couldn't read your training week - your coach will work from your answers alone.")
                .font(.intent(14))
                .foregroundStyle(Color.intent.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct SummaryRow: View {
        let label: String
        let trailing: String
        let logged: Bool
        let isLast: Bool

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: logged ? "checkmark" : "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(logged ? Color.intent.sessionsCyan : Color.intent.mutedForeground)
                    .frame(width: 16)
                AdaptiveRow(spacing: 12) {
                    Text(label)
                        .font(.intent(15))
                        .foregroundStyle(logged ? Color.intent.foreground : Color.intent.mutedForeground)
                        .oneLine()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(trailing)
                        .font(.intent(13))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .hugsText()
                }
            }
            .padding(.vertical, 15)
            .padding(.trailing, 20)
            .overlay(alignment: .bottom) { if !isLast { IntentDivider() } }
            .padding(.leading, 20)
        }
    }
}

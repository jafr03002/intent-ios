import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The AI Coach program page (pages/program/ai.tsx). Reads the AI lineage only.
/// Generation and feedback regeneration run as polled jobs; a job left running by an
/// earlier visit reopens straight onto the loading screen.
struct AiProgramView: View {
    @Environment(AppServices.self) private var services

    let profile: ProgramAPI.Profile?
    var debug: ProgramDebug = .none
    var reloadProfile: () async -> Void

    /// `startDay` follows the deck's "Yes, let's go" when the new program has no start
    /// date yet (generated later, after onboarding), as it does in onboarding.
    /// `reminders`: FEAT-4's reminder ask, right after that start day is saved.
    private enum Phase { case idle, generating, presentation, startDay, reminders }

    @State private var program: Program?
    @State private var loading = true
    @State private var loadFailure: IntentFailure?
    @State private var durationStats: [DayDurationStat] = []
    @State private var phase: Phase = .idle
    @State private var freshProgram: Program?
    @State private var regenerateCount = 0
    @State private var poller: ProgramGenerationPoller?
    @State private var updateProfileFailed = false
    @State private var openSettings = false
    @State private var openOnboarding = false
    @State private var didStart = false
    @State private var savingStartDate = false
    @State private var startDateError: String?
    @State private var reminderStartDate: Date?

    private var isAiModeActive: Bool { profile?.isIndependent != true }
    private var aiProfileReady: Bool { profile?.aiProfileReady ?? false }

    var body: some View {
        content
            .navigationDestination(isPresented: $openSettings) { SettingsScreen() }
            .navigationDestination(isPresented: $openOnboarding) { OnboardingScreen() }
            .task { await start() }
            .onDisappear { poller?.abandon() }
    }

    @ViewBuilder private var content: some View {
        if phase == .generating {
            OnboardingGeneratingView()
        } else if phase == .reminders, let reminderStartDate {
            ReminderAskView(startDate: reminderStartDate) { phase = .idle }
                .hidesIntentTabBar()
        } else if phase == .startDay, let freshProgram {
            // Onboarding's start-day screen, reused rather than copied.
            OnboardingCommitmentView(program: freshProgram, isSaving: savingStartDate, error: startDateError) { date in
                Task { await saveStartDate(date, programId: freshProgram.id) }
            }
            .hidesIntentTabBar()
        } else if phase == .presentation, let freshProgram {
            // The same deck onboarding shows, so the two can't drift apart again.
            OnboardingDeckView(
                program: freshProgram,
                goal: profile?.goal ?? "",
                weightUnit: profile?.weightUnit ?? "kg",
                name: profile?.name.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                priorityMuscles: profile?.priorityMuscles ?? [],
                startWeight: profile?.weight,
                injuries: profile?.injuries,
                answers: ProgramTweak(trainingDays: profile?.trainingDays ?? freshProgram.days.count,
                                      restDays: profile?.restDays ?? [], equipment: profile?.equipment ?? [],
                                      priorityMuscles: profile?.priorityMuscles ?? [],
                                      experience: profile?.experience ?? ""),
                showRegenerateNudge: regenerateCount >= 3,
                error: poller?.error ?? (updateProfileFailed ? OnboardingDeckView.rebuildFailed : nil),
                initialPage: debugDeckPage,
                initialTweaking: debug == .feedback,
                onSatisfied: {
                    // A program without a start date picks one first, as onboarding
                    // does. Then (the web goes to /dashboard; the tab shell can't
                    // switch tabs from here) back to the program page.
                    if freshProgram.startDate == nil {
                        startDateError = nil
                        phase = .startDay
                    } else {
                        phase = .idle
                    }
                },
                onSubmitFeedback: { tweak in Task { await regenerate(tweak) } }
            )
            .id(freshProgram.generatedAt) // a rebuilt program starts the deck over on page one
            .hidesIntentTabBar()
        } else if loading {
            IntentPage { ProgramLoading() }
        } else if let program {
            ScrollViewReader { proxy in
                IntentPage {
                    if !isAiModeActive {
                        inactiveNotice
                    }
                    ProgramWeekView(
                        program: program,
                        canStartWorkout: isAiModeActive,
                        durationStats: durationStats,
                        onProgramChanged: { Task { await loadProgram() } },
                        initialDay: debug == .day ? 1 : 0
                    )
                }
                .onAppear {
                    if debug == .day {
                        Task {
                            try? await Task.sleep(for: .milliseconds(300))
                            proxy.scrollTo("program-roster", anchor: .bottom)
                        }
                    }
                }
                .modifier(ProgramTourScroll(proxy: proxy))
            }
        } else if let loadFailure {
            // Not "No AI program yet": there may well be one.
            IntentPage {
                LoadFailureView(failure: loadFailure) { await loadProgram() }
            }
            .reloadsWhenBackOnline { await loadProgram() }
        } else {
            IntentPage { emptyState }
        }
    }

    private var debugDeckPage: Int {
        switch debug {
        case .deck(let page): page
        case .feedback: PresentationDeck.Page.allCases.count - 1
        default: 0
        }
    }

    private var inactiveNotice: some View {
        Button { openSettings = true } label: {
            ProgramNotice {
                Text("This is your AI Coach program, kept exactly as it was. You're training in Independent mode right now, so workouts log against your own program. ")
                    + Text("Switch mode in Settings").foregroundColor(Color.intent.foreground).underline()
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var emptyState: some View {
        if !aiProfileReady {
            ProgramCenteredMessage(
                title: "A few answers before I build your program",
                message: "I need your goal, experience and equipment to write it."
            ) {
                Button("Set up AI coaching") { openOnboarding = true }
                    .buttonStyle(.intentPrimary)
                    .hugsText()
            }
        } else if isAiModeActive {
            ProgramCenteredMessage(
                title: "No AI program yet",
                message: "I have what I need. I'll build it whenever you're ready."
            ) {
                VStack(spacing: 16) {
                    Button("Build my program") { handleGenerate() }
                        .buttonStyle(.intentPrimary)
                        .hugsText()
                    if let error = poller?.error {
                        Text(error)
                            .font(.intent(14, .regular))
                            .foregroundStyle(Color.intent.destructiveText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } else {
            ProgramCenteredMessage(
                title: "No AI program yet",
                message: "You're in Independent mode. Switch to AI Coach mode in Settings to have a program generated for you - your own program stays untouched either way."
            ) {
                Button("Open Settings") { openSettings = true }
                    .buttonStyle(.intentOutline)
                    .hugsText()
            }
        }
    }

    // MARK: Loading + generation

    private func start() async {
        guard !didStart else { return }
        didStart = true
        let poller = ProgramGenerationPoller.programGeneration(services.api)
        self.poller = poller
        if debug == .generating {
            phase = .generating
            return
        }
        if poller.resumable {
            phase = .generating
            Task { await follow { try await poller.resume() } }
        }
        let api = services.api
        async let stats = ProgramAPI.durationStats(api)
        await loadProgram()
        durationStats = await stats
        if case .deck = debug, let program { freshProgram = program; phase = .presentation }
        if debug == .feedback, let program { freshProgram = program; phase = .presentation }
    }

    private func loadProgram() async {
        do {
            program = try await ProgramAPI.currentProgram(services.api, lineage: .ai)
            loadFailure = nil
        } catch {
            appLog.error("program: AI program load failed: \(String(describing: error), privacy: .public)")
            if program == nil { loadFailure = IntentFailure(error) }
        }
        loading = false
    }

    private func follow(_ job: @escaping () async throws -> Program) async {
        let started = Date()
        do {
            let result = try await job()
            if program == nil { Analytics.capture(.programReady(.init(seconds: Date().timeIntervalSince(started)))) }
            await loadProgram()
            freshProgram = result
            phase = .presentation
        } catch is ProgramGenerationPoller.Abandoned {
            return
        } catch {
            if program == nil { Analytics.capture(.programFailed) }
            phase = .idle
        }
    }

    private func handleGenerate() {
        guard let poller else { return }
        phase = .generating
        Task { await follow { try await poller.run(nil) } }
    }

    /// The start-day screen's confirm: saves the local calendar day (never a UTC
    /// midnight), then back to the program page with the dated program.
    private func saveStartDate(_ date: Date, programId: Int) async {
        savingStartDate = true
        defer { savingStartDate = false }
        let body = Components.Schemas.ProgramStartDateUpdate(startDate: Calibration.localDateString(date))
        do {
            switch try await services.api.api.setProgramStartDate(path: .init(id: programId), body: .json(body)) {
            case .ok: break
            default: throw IntentAPIError.http(statusCode: 0, message: nil)
            }
        } catch {
            appLog.error("program: start date save failed: \(String(describing: error), privacy: .public)")
            startDateError = "Couldn't save your start date. Please try again."
            return
        }
        await loadProgram()
        if await Reminders.shared.shouldAsk(.startDay) {
            reminderStartDate = date
            phase = .reminders
        } else {
            phase = .idle
        }
    }

    private func regenerate(_ tweak: ProgramTweak) async {
        guard let poller else { return }
        phase = .generating
        regenerateCount += 1
        updateProfileFailed = false
        do {
            // Changed answers are saved first: the generator reads them from the
            // profile, not from the feedback.
            if !tweak.changed.isEmpty {
                do {
                    try await ProgramAPI.saveAnswers(services.api, tweak)
                } catch {
                    updateProfileFailed = true
                    throw error
                }
                await reloadProfile()
            }
            let result = try await poller.run(ProgramAPI.feedbackInput(tweak))
            await loadProgram()
            freshProgram = result
        } catch is ProgramGenerationPoller.Abandoned {
            return
        } catch {
            // Keep the previous program on screen; the deck's banner reports it.
        }
        phase = .presentation
    }
}

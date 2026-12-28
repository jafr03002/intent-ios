import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// The post-generation deck (PresentationDeck.tsx, direction C "Coach's letter",
/// reworked in the Nov 2026 review): letter -> program -> journey -> volume ->
/// "Happy with it?". The letter sits on the Eclipse half sun; Sessions and the week
/// grid now live on the Program page. The last page's "Tweak something" opens the
/// feedback sheet that rebuilds the program. Shown after onboarding and after a
/// regeneration on the AI program page.
struct OnboardingDeckView: View {
    typealias Page = PresentationDeck.Page

    let program: IntentCore.Program
    let goal: String
    let weightUnit: String
    let name: String?
    let priorityMuscles: [String]
    /// Today's bodyweight and the injuries note, for the journey estimates and the
    /// Program page's third sentence. Nil hides what they feed.
    let startWeight: Double?
    let injuries: String?
    let showRegenerateNudge: Bool
    /// Why the last rebuild failed; nil when it didn't.
    let error: String?
    static let rebuildFailed = "I couldn't rebuild your program just now. Try again?"
    let onSatisfied: () -> Void
    let onSubmitFeedback: (OnboardingFeedback) -> Void

    @State private var page: Int
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tweaking: Bool

    init(program: IntentCore.Program, goal: String, weightUnit: String, name: String?, priorityMuscles: [String],
         startWeight: Double? = nil, injuries: String? = nil,
         showRegenerateNudge: Bool, error: String?, initialPage: Int = 0, initialTweaking: Bool = false,
         onSatisfied: @escaping () -> Void, onSubmitFeedback: @escaping (OnboardingFeedback) -> Void) {
        self.program = program; self.goal = goal; self.weightUnit = weightUnit; self.name = name
        self.priorityMuscles = priorityMuscles; self.startWeight = startWeight; self.injuries = injuries
        self.showRegenerateNudge = showRegenerateNudge; self.error = error
        self.onSatisfied = onSatisfied; self.onSubmitFeedback = onSubmitFeedback
        _page = State(initialValue: min(max(0, initialPage), Page.allCases.count - 1))
        _tweaking = State(initialValue: initialTweaking)
    }

    private var pages: [Page] { Page.allCases }
    private var current: Page { pages[page] }
    private var isLast: Bool { page == pages.count - 1 }
    private var days: [ProgramDay] { program.days }
    private var focus: [String] { PresentationDeck.focus(priorityMuscles) }
    private var focusText: String { PresentationDeck.joinWithAnd(focus.map(PresentationDeck.muscleKey)) }
    private var goalWeightText: String? {
        program.longTermGoalWeight.map { "\(OnboardingDeckFormat.number($0)) \(weightUnit)" }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.intent.background.ignoresSafeArea()
            if current == .letter {
                IntentEclipseBackdrop().transition(.opacity)
            } else {
                OnboardingLetterWash(bookend: current == .happy).transition(.opacity)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        OnboardingPageDots(count: pages.count, index: page) { page = $0 }
                    }
                    .padding(.top, 16)
                    pageContent
                        .id(current)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 20)),
                                                removal: .opacity.combined(with: .offset(x: -20))))
                        .padding(.top, 28)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 200)
            }
            .scrollIndicators(.hidden)
            .id(page) // each page starts at the top (window.scrollTo(0, 0))
        }
        .foregroundStyle(Color.intent.foreground)
        .animation(.easeOut(duration: 0.22), value: page)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            OnboardingLetterDock(
                label: current == .letter ? "Show me" : isLast ? "Yes, let's go" : "Next",
                onNext: { if isLast { onSatisfied() } else { page = min(pages.count - 1, page + 1) } },
                onBack: page > 0 ? { page = max(0, page - 1) } : nil
            ) {
                if isLast {
                    HStack(spacing: 4) {
                        Text("Not quite?").foregroundStyle(Color.intent.mutedForeground)
                        Button { tweaking = true } label: {
                            Text("Tweak something").underline().foregroundStyle(Color.intent.foreground)
                        }
                        .buttonStyle(.plain)
                    }
                    .font(.intent(13))
                    .padding(.top, 14)
                }
            }
        }
        .sheet(isPresented: $tweaking) {
            OnboardingFeedbackSheet(currentTrainingDays: days.count, showRegenerateNudge: showRegenerateNudge) { feedback in
                tweaking = false
                onSubmitFeedback(feedback)
            }
        }
    }

    @ViewBuilder private var pageContent: some View {
        switch current {
        case .letter: letterPage
        case .program: programPage
        case .journey: journeyPage
        case .volume: volumePage
        case .happy: happyPage
        }
    }

    // MARK: Pages

    private var letterPage: some View {
        let longTerm = PresentationDeck.longTerm(goal: goal)
        // One line in the coach's voice: days, goal, focus. The split is on the
        // Program page, so it isn't said twice.
        var parts: [OnboardingSayPart] = [
            .plain("I've built you "),
            .fact("\(PresentationDeck.numberWord(days.count)) days a week"),
        ]
        if let longTerm {
            parts += [.plain(" to "), .fact(longTerm + (goalWeightText.map { " toward \($0)" } ?? ""))]
        } else {
            parts += [.plain(" at "), .fact("maintenance")]
        }
        parts += focus.isEmpty ? [.plain(".")] : [.plain(", with extra for your "), .fact(focusText), .plain(".")]
        // The half sun behind the page is the only image now; the small sun is gone.
        return VStack(alignment: .leading, spacing: 0) {
            OnboardingSay([.fact(name.map { "\($0), your plan is ready." } ?? "Your plan is ready.")], size: 32, lineHeight: 1.2)
            OnboardingSay(parts, size: 22, lineHeight: 1.38).padding(.top, 16)
        }
        .padding(.top, 40)
    }

    /// Program: at most three sentences, then the sessions (tap to see the
    /// exercises) and the week they fall on.
    private var programPage: some View {
        let sentences = PresentationDeck.programSentences(program, focus: focus, injuries: injuries)
            .map { $0.fact ? OnboardingSayPart.fact($0.text) : .plain($0.text) }
        let week = PresentationDeck.week(program)
        return VStack(alignment: .leading, spacing: 0) {
            OnboardingPageHead(title: "Program", parts: sentences)

            sectionLabel("Sessions", trailing: PresentationDeck.durationText(days).map { "about \($0) each" })
                .padding(.top, 32)
            VStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    OnboardingSessionRow(day: day, isLast: i == days.count - 1)
                }
            }

            sectionLabel("Your week", trailing: nil).padding(.top, 28).padding(.bottom, 6)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(ProgramScheduleReader.weekdayLabels, id: \.self) { wd in
                    Text(wd).font(.intent(10, .medium)).foregroundStyle(Color.intent.mutedForeground)
                }
                ForEach(0..<7, id: \.self) { i in
                    if let day = week[i] {
                        Text(day.label).font(.intent(9.5, .medium)).foregroundStyle(Color.intent.foreground)
                            .lineLimit(3).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                            .padding(.horizontal, 4).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.intent.card))
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.intent.border, lineWidth: 1)
                            .frame(minHeight: 68)
                    }
                }
            }
            Text(PresentationDeck.isRealSchedule(program)
                 ? "On the days you kept free."
                 : "I've spread rest days in between.")
                .font(.intent(11)).foregroundStyle(Color.intent.mutedForeground)
                .padding(.top, 8)
        }
    }

    private func sectionLabel(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).intentText(.eyebrow).foregroundStyle(Color.intent.mutedForeground)
            Spacer()
            if let trailing { Text(trailing).font(.intent(12)).foregroundStyle(Color.intent.mutedForeground) }
        }
    }

    private var journeyPage: some View {
        // The one place the deck explains calibration: what it's for, in a clause.
        // The session rules wait for the briefing before the first session.
        var parts: [OnboardingSayPart] = [.fact("A week of calibration"), .plain(" so I can learn how you train, ")]
        switch goal {
        case "gain_weight":
            parts += goalWeightText.map { [.plain("then a "), .fact("bulk"), .plain(" to "), .fact($0), .plain(".")] }
                ?? [.plain("then a "), .fact("bulk"), .plain(" to build size.")]
        case "lose_weight":
            parts += goalWeightText.map { [.plain("then "), .fact("step by step"), .plain(" down to "), .fact($0), .plain(".")] }
                ?? [.plain("then "), .fact("step by step"), .plain(" down.")]
        default:
            parts += [.plain("then "), .fact("steady training"), .plain(" at maintenance.")]
        }
        return VStack(alignment: .leading, spacing: 0) {
            OnboardingPageHead(title: "Your journey", parts: parts)
            OnboardingJourneyRail(items: PresentationDeck.journey(goal: goal, start: startWeight, goalWeight: program.longTermGoalWeight),
                                  unit: weightUnit, goalWeek: PresentationDeck.goalWeek(goal))
                .padding(.top, 40)
        }
    }

    private var volumePage: some View {
        let volume = PresentationDeck.weeklyVolume(days)
        let total = volume.reduce(0) { $0 + $1.sets }
        let maxSets = max(1, volume.map(\.sets).max() ?? 1)
        let focusKeys = Set(focus.map(PresentationDeck.muscleKey))
        return VStack(alignment: .leading, spacing: 0) {
            // Only claim "extra" for the focus muscles when the sets back it up.
            OnboardingPageHead(title: "Volume", parts: !PresentationDeck.focusGetsExtra(volume, focus: focus)
                ? [.plain("I've spread "), .fact("\(total) hard sets"), .plain(" a week across every muscle.")]
                : [.plain("I've planned "), .fact("\(total) hard sets"), .plain(" a week, with extra for your "), .fact(focusText), .plain(".")])
            VStack(spacing: 0) {
                ForEach(Array(volume.enumerated()), id: \.offset) { i, row in
                    let prioritised = focusKeys.contains(row.muscle)
                    HStack(spacing: 12) {
                        (Text(PresentationDeck.muscleLabel(row.muscle))
                            .foregroundStyle(prioritised ? Color.intent.foreground : Color.intent.foreground.opacity(0.8))
                         + Text(prioritised ? " ·" : "").foregroundStyle(Color.intent.sessionsCyan))
                            .font(.intent(13.5)).oneLine()
                            .frame(minWidth: 104, maxWidth: typeSize.isAccessibilitySize ? .infinity : 104, alignment: .leading)
                        if !typeSize.isAccessibilitySize {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.intent.card)
                                    Capsule().fill(prioritised ? Color.white : Color.intent.mutedForeground)
                                        .frame(width: geo.size.width * CGFloat(row.sets) / CGFloat(maxSets))
                                }
                            }
                            .frame(height: 3)
                        }
                        Text("\(row.sets)").font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                            .frame(minWidth: 24, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { if i < volume.count - 1 { IntentDivider() } }
                }
            }
            .padding(.top, 20)
        }
    }

    private var happyPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingSun(size: 64)
            OnboardingSay([.fact("Happy with it?")], size: 32, lineHeight: 1.2).padding(.top, 24)
            OnboardingSay([.plain("Once you're training, I'll keep tuning it from your real sessions.")],
                          size: 20, lineHeight: 1.4)
                .padding(.top, 16)
            if let error {
                Text(error)
                    .font(.intent(13)).foregroundStyle(Color.intent.destructiveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: IntentRadius.notice, style: .continuous).fill(Color.intent.card))
                    .padding(.top, 24)
            }
        }
        .padding(.top, 64)
    }
}

enum OnboardingDeckFormat {
    /// JS `${n}`: 80 not 80.0.
    static func number(_ n: Double) -> String {
        n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
    }
}

/// The journey as weights on one white line (the Nov 2026 review): the weights you
/// pass through are big numbers on the line, the phases are the stretches between
/// them, each as long as the phase lasts. Dots and line are plain solid white;
/// only the "EST" tags are blue.
struct OnboardingJourneyRail: View {
    let items: [PresentationDeck.JourneyItem]
    let unit: String
    let goalWeek: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                switch item {
                case let .node(weight, kind): node(i, weight: weight, kind: kind)
                case let .span(title, weeks, _, deloadEvery): span(i, title: title, weeks: weeks, deloadEvery: deloadEvery)
                }
            }
        }
    }

    private var lastIndex: Int { items.count - 1 }

    private func node(_ i: Int, weight: Double, kind: PresentationDeck.NodeKind) -> some View {
        let goal = kind == .goal
        return HStack(spacing: 16) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(i > 0 ? Color.white : .clear)
                    Rectangle().fill(i < lastIndex ? Color.white : .clear)
                }
                .frame(width: 2)
                Circle().fill(Color.white).frame(width: goal ? 22 : 16, height: goal ? 22 : 16)
            }
            .frame(width: 30)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(OnboardingDeckFormat.number(weight)) \(unit)")
                    .font(.intent(goal ? 64 : 46, .light)).tracking(goal ? -2.6 : -1.6)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .gridTextSize()
                switch kind {
                case .start:
                    Text("now").font(.intent(15, .light)).foregroundStyle(Color.intent.mutedForeground)
                case .estimate:
                    Text("EST").font(.intent(10, .semibold)).tracking(1.2).foregroundStyle(Color.intent.sessionsCyan)
                case .goal:
                    if let goalWeek {
                        Text("week \(goalWeek)").font(.intent(15, .light)).foregroundStyle(Color.intent.mutedForeground)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: goal ? 76 : 58)
        .accessibilityElement(children: .combine)
    }

    private func span(_ i: Int, title: String, weeks: Int?, deloadEvery: Int?) -> some View {
        let afterSpan: Bool = {
            guard i > 0, case .span = items[i - 1] else { return false }
            return true
        }()
        // A stretch grows with the phase, but gently, so a 26-week bulk still fits.
        let height: CGFloat = weeks.map { 38 + 24 * sqrt(CGFloat($0)) } ?? 80
        return HStack(spacing: 16) {
            ZStack(alignment: .top) {
                Group {
                    if i < lastIndex {
                        Rectangle().fill(Color.white)
                    } else {
                        LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .frame(width: 2)
                if afterSpan {
                    Circle().fill(Color.white).frame(width: 8, height: 8).offset(y: -4)
                }
                if let deloadEvery, let weeks {
                    GeometryReader { geo in
                        ForEach(Array(stride(from: deloadEvery, to: weeks, by: deloadEvery)), id: \.self) { w in
                            Capsule().fill(Color.white).frame(width: 14, height: 2)
                                .position(x: geo.size.width / 2, y: geo.size.height * CGFloat(w) / CGFloat(weeks))
                        }
                    }
                }
            }
            .frame(width: 30)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.intent(17, .light)).foregroundStyle(Color.intent.foreground.opacity(0.75))
                    .lineLimit(1).minimumScaleFactor(0.6)
                // A one-week phase reads "a week", so calibration never shows a count.
                Text(weeks.map { $0 == 1 ? "a week" : "\($0) wk" } ?? "ongoing").font(.intent(15, .light)).foregroundStyle(Color.intent.mutedForeground)
            }
            Spacer(minLength: 0)
        }
        .frame(height: height)
        .accessibilityElement(children: .combine)
    }
}

/// A session with its exercises folded away (SessionRow).
private struct OnboardingSessionRow: View {
    let day: ProgramDay
    let isLast: Bool
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    AdaptiveRow(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.label).font(.intent(21, .light)).tracking(-0.21).oneLine()
                                .foregroundStyle(Color.intent.foreground)
                            Text(day.focus).font(.intent(13)).oneLine().foregroundStyle(Color.intent.mutedForeground)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(day.exercises.count) exercises").font(.intent(13)).foregroundStyle(Color.intent.mutedForeground)
                            .hugsText()
                    }
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(open ? .isSelected : [])
            if open {
                VStack(spacing: 2) {
                    ForEach(Array(day.exercises.enumerated()), id: \.offset) { _, ex in
                        AdaptiveRow(spacing: 12) {
                            Text(ex.name).oneLine().foregroundStyle(Color.intent.foreground.opacity(0.85))
                            Spacer()
                            Text("\(ex.sets) × \(ex.reps)").foregroundStyle(Color.intent.mutedForeground).hugsText()
                        }
                        .font(.intent(13.5))
                        .padding(.vertical, 4)
                    }
                }
                .padding(.top, 12)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { if !isLast { IntentDivider() } }
    }
}

/// "What would you change?" (SatisfactionGate's ProgramFeedbackSheet).
struct OnboardingFeedbackSheet: View {
    typealias Category = Components.Schemas.ProgramFeedback.CategoriesPayloadPayload

    static let labels: [(Category, String)] = [
        (.trainingDays, "Training days"), (.exercises, "Exercises"), (.sets, "Sets"), (.split, "Split"),
        (.order, "Exercise order"), (.sessionLength, "Session length"), (.equipment, "Equipment"),
        (.priorityMuscles, "Priority muscles"), (.overallVolume, "Overall volume"),
    ]

    let currentTrainingDays: Int
    let showRegenerateNudge: Bool
    var isSubmitting = false
    let onSubmit: (OnboardingFeedback) -> Void

    @State private var categories: [Category] = []
    @State private var note = ""
    @State private var trainingDays: Int?

    var body: some View {
        let changingDays = categories.contains(.trainingDays)
        let days = trainingDays ?? currentTrainingDays
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("What would you change?").font(.intent(22)).tracking(-0.22)
                Text("Pick anything, or leave a note. I'll rebuild it.")
                    .intentText(.lede).foregroundStyle(Color.intent.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                OnboardingWrap {
                    ForEach(Self.labels.indices, id: \.self) { i in
                        let (category, label) = Self.labels[i]
                        OnboardingChip(title: label, selected: categories.contains(category), onCard: true) {
                            if categories.contains(category) { categories.removeAll { $0 == category } } else { categories.append(category) }
                        }
                    }
                }
                .padding(.top, 20)
                if changingDays {
                    Text("Days per week").font(.intent(13.5)).foregroundStyle(Color.intent.mutedForeground)
                        .padding(.top, 16).padding(.bottom, 8)
                    HStack(spacing: 8) {
                        ForEach(Array(OnboardingOptions.trainingDayRange), id: \.self) { n in
                            OnboardingChip(title: "\(n)", selected: days == n, onCard: true) { trainingDays = n }
                        }
                    }
                }
                TextField("", text: $note, prompt: Text("Anything specific? (optional)")
                    .foregroundStyle(Color.intent.mutedForeground.opacity(0.6)), axis: .vertical)
                    .lineLimit(3, reservesSpace: true)
                    .inputRule($note, .text(max: FieldLimits.maxProgramFeedback))
                    .font(.intent(16))
                    .padding(.horizontal, 20).padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: IntentRadius.card, style: .continuous).fill(Color.intent.secondary))
                    .padding(.top, 16)
                IntentCharacterCount(note, max: FieldLimits.maxProgramFeedback)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 12).padding(.top, 6)
                if showRegenerateNudge {
                    Text("I tune it from your real sessions, so starting now often beats another rebuild.")
                        .font(.intent(12.5)).lineSpacing(3).foregroundStyle(Color.intent.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                Button(isSubmitting ? "Rebuilding…" : "Rebuild my program") {
                    onSubmit(OnboardingFeedback(categories: categories, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                                trainingDays: changingDays ? days : nil))
                }
                .buttonStyle(.intentPrimary)
                .disabled(isSubmitting)
                .padding(.top, 20)
            }
            .foregroundStyle(Color.intent.foreground)
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.height(changingDays ? 560 : 480), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.intent.card)
        .presentationCornerRadius(30)
        .interactiveDismissDisabled(isSubmitting)
    }
}

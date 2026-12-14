import IntentAPI
import IntentCore
import IntentDesign
import SwiftUI

/// Debug states CI screenshots (see DebugScreen). In mock mode every state but
/// `.none` reads its own fixture scenario so it renders the same in any run.
enum NutritionDebug: Equatable {
    case none
    /// The first option of the first meal opened (foods, grams, macros).
    case open
    /// Breakfast picked with dictated changes, the calorie card opened to its macros.
    case logged
    /// Lunch, which was dictated ("Kebab & fries") instead of picked.
    case custom
    /// The confirmation pill after a log, with Undo.
    case toast
    /// The calendar sheet (a placeholder for other days).
    case calendar

    var pinnedScenario: String? {
        switch self {
        case .none: nil
        case .open, .calendar: "default"
        case .logged, .custom, .toast: "nutrition-logged"
        }
    }
}

/// The Nutrition tab: the day's calories (macros behind a tap), the meal on screen
/// with its three options (‹ › to move between meals), anything eaten outside the
/// meals, and one dictation box pinned to the bottom for whatever didn't go to plan.
///
/// Decisions behind it (Dec 2026 sketch rounds): a picked option turns white and the
/// others fade; collapsed options show no calories, so nobody just picks the lowest
/// number; options are sized to what's left today (a setting, day-specific); a
/// dictated meal gets a short AI title; confirmations are a one-line pill with Undo.
struct NutritionScreen: View {
    @Environment(AppServices.self) private var services
    @State private var model = NutritionModel()
    @State private var speech = NutritionSpeech()
    @State private var note = ""
    @State private var showCalendar = false
    @FocusState private var noteFocused: Bool
    /// Nil outside the tab shell (standalone debug hosts): no tour then.
    @Environment(DashboardTourController.self) private var tour: DashboardTourController?
    /// Genie "speaking" into the dictation box during the tour's demo: the same
    /// states a real dictation shows (Listening…, the stop button, the spinner).
    @State private var demoListening = false
    @State private var demoSending = false
    @State private var demoSample: NutritionModel.Day?
    private let debug: NutritionDebug

    init(debug: NutritionDebug = .none) {
        self.debug = debug
    }

    private var client: IntentAPIClient {
        if services.isMock, let scenario = debug.pinnedScenario {
            return IntentAPIClient(environment: .production, transport: FixtureTransport(scenario: scenario))
        }
        return services.api
    }

    var body: some View {
        IntentPage {
            header
            if model.day != nil {
                calorieCard
                mealSection
                if !model.extras.isEmpty { extrasSection }
            } else if model.loadFailed {
                loadError
            } else {
                ProgressView().tint(Color.intent.mutedForeground).frame(maxWidth: .infinity).padding(.top, 40)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomDock }
        .task {
            await model.load(client)
            applyDebug()
            await presentTourChapterIfPending()
        }
        .onChange(of: tour?.actionToken ?? 0) { _, _ in handleTourAction() }
        .task(id: tourStepID) { await runTourStep(tourStepID) }
        .sheet(isPresented: $showCalendar) { NutritionCalendarSheet(today: model.date) }
        .onChange(of: speech.transcript) { _, heard in note = heard }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            Color.intent.background.ignoresSafeArea(edges: .top).frame(height: 0)
        }
    }

    private func applyDebug() {
        switch debug {
        case .none: break
        case .open:
            model.currentMeal = 0
            if let first = model.meals.first?.options.first { model.expanded = [first.id] }
        case .logged:
            model.currentMeal = 0
            model.bandOpen = true
        case .custom:
            model.currentMeal = 1
        case .toast:
            model.currentMeal = 0
            model.toast = .init(text: "Oats and berries logged", opId: "debug")
        case .calendar:
            showCalendar = true
        }
    }

    // MARK: Header

    private var header: some View {
        IntentPageHeader("Nutrition", meta: { EmptyView() }, trailing: {
            IntentIconButton("Other days", systemImage: "calendar") { showCalendar = true }
        })
    }

    // MARK: Calories

    private var calorieCard: some View {
        let eaten = model.totals?.kcal ?? 0
        let target = model.targets?.kcal
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { model.bandOpen.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Calories today")
                            .intentText(.caps)
                            .foregroundStyle(Color.intent.mutedForeground)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.intent.mutedForeground)
                            .rotationEffect(.degrees(model.bandOpen ? 180 : 0))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(NutritionFormat.grouped(eaten))
                            .font(.intent(40, .light))
                            .tracking(-1.2)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        if let target {
                            Text("/ \(NutritionFormat.grouped(target))")
                                .font(.intent(14))
                                .foregroundStyle(Color.intent.mutedForeground)
                        }
                        Spacer(minLength: 8)
                        if let target {
                            let left = target - eaten
                            Text(left >= 0 ? "\(NutritionFormat.grouped(left)) left" : "\(NutritionFormat.grouped(-left)) over")
                                .font(.intent(13))
                                .foregroundStyle(Color.intent.mutedForeground)
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 6)
                    NutritionProgressBar(fraction: target.map { $0 > 0 ? eaten / $0 : 0 } ?? 0)
                        .padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(model.bandOpen ? "Showing protein, carbs and fat" : "")

            if model.bandOpen {
                IntentDivider()
                NutritionMacroRow(cells: [
                    ("Protein", model.totals?.protein ?? 0, model.targets?.protein, " g"),
                    ("Carbs", model.totals?.carbs ?? 0, model.targets?.carbs, " g"),
                    ("Fat", model.totals?.fat ?? 0, model.targets?.fat, " g"),
                ])
                .transition(.opacity)
            }
            if let litres = model.waterLitres {
                IntentDivider()
                HStack(spacing: 8) {
                    Image(systemName: "drop")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.intent.mutedForeground)
                    Text("Water")
                        .intentText(.caps)
                        .foregroundStyle(Color.intent.mutedForeground)
                    Spacer()
                    Text("≈ \(litres.formatted(.number.precision(.fractionLength(1)))) L a day")
                        .font(.intent(13))
                        .monospacedDigit()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Drink about \(litres.formatted(.number.precision(.fractionLength(1)))) litres of water a day")
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .intentSurface(radius: IntentRadius.groupedList)
        .tourAnchor(.caloriesCard)
    }

    // MARK: Meal

    @ViewBuilder
    private var mealSection: some View {
        let index = min(model.currentMeal, max(0, model.meals.count - 1))
        if let meal = model.meals[safe: index] {
            VStack(alignment: .leading, spacing: 10) {
                mealHeader(meal, index: index)
                NutritionMealDots(count: model.meals.count, current: index) { model.isLogged(meal: $0) }
                if let pct = model.resizePercent(meal: index) {
                    Label("Resized \(pct > 0 ? "+" : "")\(pct)% for earlier meals\(pct <= -35 ? " · lighter today" : "")",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.intent(12))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .labelStyle(.titleAndIcon)
                }
                if let custom = model.custom(meal: index) {
                    customCard(custom, meal: meal, index: index)
                } else {
                    let hasPick = model.pick(meal: index) != nil
                    VStack(spacing: 9) {
                        ForEach(meal.options, id: \.id) { option in
                            optionCard(option, meal: meal, index: index)
                                .opacity(hasPick && model.pick(meal: index)?.optionId != option.id ? 0.42 : 1)
                                .modifier(NutritionTourAnchor(id: option.id == meal.options.first?.id ? .nutritionFirstOption : nil))
                        }
                    }
                }
            }
            .tourAnchor(.nutritionMeals)
        }
    }

    private func mealHeader(_ meal: NutritionModel.Meal, index: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Meal \(index + 1)")
                    .font(.intent(20, .light))
                Text(meal.label)
                    .font(.intent(12))
                    .foregroundStyle(Color.intent.mutedForeground)
            }
            Spacer()
            NutritionPagerButton(systemImage: "chevron.left", label: "Previous meal", enabled: index > 0) {
                withAnimation(.easeOut(duration: 0.2)) { model.currentMeal = index - 1 }
            }
            NutritionPagerButton(systemImage: "chevron.right", label: "Next meal", enabled: index < model.meals.count - 1) {
                withAnimation(.easeOut(duration: 0.2)) { model.currentMeal = index + 1 }
            }
            .tourAnchor(.nutritionNextMeal)
        }
        .padding(.top, 4)
    }

    private func optionCard(_ option: NutritionModel.Option, meal: NutritionModel.Meal, index: Int) -> some View {
        let picked = model.pick(meal: index)?.optionId == option.id
        let open = model.expanded.contains(option.id)
        let foods = model.shownFoods(meal: index, option: option)
        let adjustments = picked ? model.adjustments(meal: index) : []
        var total = NutritionScaling.Macros()
        for food in foods { total = total + food.macros }
        for change in adjustments {
            total = total + NutritionScaling.Macros(kcal: change.kcal, protein: change.protein, carbs: change.carbs, fat: change.fat)
        }
        let ink = picked ? Color.black : Color.intent.foreground
        let muted = picked ? Color(white: 0.36) : Color.intent.mutedForeground
        let rule = picked ? Color(white: 0.86) : Color.intent.border

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    Task { await model.tap(option: option, meal: index, client) }
                } label: {
                    HStack(spacing: 12) {
                        NutritionMealIcon(icon: meal.icon, picked: picked)
                        Text(option.name)
                            .font(.intent(15))
                            .lineLimit(1)
                        if model.isYesterdayPick(meal: index, option: option) {
                            NutritionTag(text: "Yesterday", picked: picked)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.sending)
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityHint(picked ? "Tap again to unlog" : "Logs this option")

                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        // One option open at a time, so the other two stay on screen to compare.
                        model.expanded = open ? [] : [option.id]
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Hide foods" : "Show foods")
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(minHeight: 66)

            if open {
                // The totals as one caption line under the name (lined up with it, past the
                // 40pt icon), then one line per food: name, portion, kcal. Per-food macros
                // live in the total, so the open card stays short enough to keep the other
                // options on screen.
                let estimated = !adjustments.isEmpty
                HStack(spacing: 12) {
                    Text("\(estimated ? "~" : "")\(NutritionFormat.grouped(total.kcal)) kcal").foregroundStyle(ink)
                    Text("P \(NutritionFormat.grouped(total.protein))")
                    Text("C \(NutritionFormat.grouped(total.carbs))")
                    Text("F \(NutritionFormat.grouped(total.fat))")
                    Spacer(minLength: 0)
                }
                .font(.intent(12.5))
                .foregroundStyle(muted)
                .monospacedDigit()
                .lineLimit(1)
                .padding(.leading, 66)
                .padding(.trailing, 18)
                .padding(.bottom, 12)
                .transition(.opacity)
                .accessibilityElement(children: .combine)

                Rectangle().fill(rule).frame(height: IntentMetrics.hairline)
                VStack(spacing: 8) {
                    ForEach(foods) { food in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(food.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(NutritionFormat.grouped(food.grams)) \(food.unit)")
                                .foregroundStyle(muted)
                            Text(NutritionFormat.grouped(food.macros.kcal))
                                .frame(minWidth: 40, alignment: .trailing)
                        }
                        .font(.intent(14))
                        .monospacedDigit()
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .transition(.opacity)
            }

            ForEach(adjustments, id: \.id) { change in
                Rectangle().fill(rule).frame(height: IntentMetrics.hairline)
                HStack {
                    Text(change.label).foregroundStyle(ink)
                    Spacer()
                    Text("\(change.kcal >= 0 ? "+" : "−")~\(NutritionFormat.grouped(abs(change.kcal))) kcal")
                        .foregroundStyle(muted)
                        .monospacedDigit()
                }
                .font(.intent(13.5))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
            }
        }
        .foregroundStyle(ink)
        .background(picked ? Color.intent.foreground : Color.intent.card,
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.easeOut(duration: 0.25), value: picked)
    }

    private func customCard(_ entry: NutritionModel.Entry, meal: NutritionModel.Meal, index: Int) -> some View {
        let adjustments = model.adjustments(meal: index)
        let total = entry.kcal + adjustments.map(\.kcal).reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 16, weight: .light))
                        .foregroundStyle(Color.intent.foreground)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black))
                    Text(entry.label).font(.intent(15)).lineLimit(1)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("~\(NutritionFormat.grouped(total))").font(.intent(23, .light)).monospacedDigit()
                        Text("kcal").font(.intent(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(white: 0.36))
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 18)
                .frame(minHeight: 66)
                ForEach(adjustments, id: \.id) { change in
                    Rectangle().fill(Color(white: 0.86)).frame(height: IntentMetrics.hairline)
                    HStack {
                        Text(change.label)
                        Spacer()
                        Text("\(change.kcal >= 0 ? "+" : "−")~\(NutritionFormat.grouped(abs(change.kcal))) kcal")
                            .foregroundStyle(Color(white: 0.36))
                    }
                    .font(.intent(13.5))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
            }
            .foregroundStyle(Color.black)
            .background(Color.intent.foreground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Button {
                Task { await model.clear(meal: index, client) }
            } label: {
                Text("← Back to the 3 options")
                    .font(.intent(13))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .disabled(model.sending)
        }
    }

    // MARK: Outside meals

    private var extrasSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Outside meals")
                .intentText(.caps)
                .foregroundStyle(Color.intent.mutedForeground)
                .padding(.horizontal, 4)
                .padding(.bottom, 2)
            ForEach(model.extras, id: \.id) { extra in
                HStack {
                    Text(extra.label).font(.intent(14))
                    Spacer()
                    Text("~\(NutritionFormat.grouped(extra.kcal)) kcal")
                        .font(.intent(14))
                        .foregroundStyle(Color.intent.mutedForeground)
                        .monospacedDigit()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .intentSurface(radius: 18)
            }
        }
    }

    private var loadError: some View {
        VStack(spacing: 12) {
            Text("Couldn't load today's meals.")
                .font(.intent(14))
                .foregroundStyle(Color.intent.mutedForeground)
            Button("Try again") { Task { await model.load(client) } }
                .buttonStyle(.intentSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    // MARK: Dictation dock

    private var bottomDock: some View {
        VStack(spacing: 10) {
            if let toast = model.toast {
                NutritionToast(toast: toast) {
                    Task { await model.undo(client) }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(4.2))
                    if model.toast?.id == toast.id {
                        withAnimation(.easeOut(duration: 0.25)) { model.toast = nil }
                    }
                }
            } else if let problem = speech.problem {
                Text(problem)
                    .font(.intent(12))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .multilineTextAlignment(.center)
            }
            dictationBox
        }
        .animation(.easeOut(duration: 0.25), value: model.toast)
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .background(
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black, location: 0.35)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var dictationBox: some View {
        let hasText = !note.trimmingCharacters(in: .whitespaces).isEmpty
        let recording = speech.isRecording || demoListening
        return HStack(spacing: 8) {
            TextField("", text: $note,
                      prompt: Text(recording ? "Listening…" : "Ate something different? Just tell me")
                        .foregroundStyle(Color.intent.mutedForeground))
                .font(.intent(15))
                .foregroundStyle(Color.intent.foreground)
                .focused($noteFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .disabled(model.sending || model.day == nil)
            Button {
                if speech.isRecording {
                    speech.stop()
                    send()
                } else if hasText {
                    send()
                } else {
                    noteFocused = false
                    let words = NutritionVocabulary.words(for: model.day)
                    Task { await speech.start(vocabulary: words) }
                }
            } label: {
                ZStack {
                    Circle().fill(Color.intent.foreground)
                    if model.sending || demoSending {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: recording ? "stop.fill" : (hasText ? "arrow.up" : "mic"))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.black)
                    }
                }
                .frame(width: 40, height: 40)
                .overlay {
                    if recording {
                        Circle().stroke(Color.intent.foreground.opacity(0.35), lineWidth: 6).scaleEffect(1.15)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(model.sending || model.day == nil)
            .accessibilityLabel(speech.isRecording ? "Stop and send" : (hasText ? "Send" : "Dictate"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.intent.card))
        .overlay(Capsule().stroke(Color.intent.border, lineWidth: 1))
        .tourAnchor(.nutritionDictation)
    }

    private func send() {
        let text = note
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        noteFocused = false
        Task {
            if await model.dictate(text, client) { note = "" }
        }
    }
}

// MARK: - Pieces

/// `toLocaleString()` in en-US ("3,100"), whole numbers.
enum NutritionFormat {
    static func grouped(_ value: Double) -> String {
        let whole = Int(value.rounded())
        let digits = String(abs(whole))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (whole < 0 ? "-" : "") + out
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Tags one option card for the tour (the first of the meal on screen).
private struct NutritionTourAnchor: ViewModifier {
    let id: TourAnchorID?
    @ViewBuilder func body(content: Content) -> some View {
        if let id { content.tourAnchor(id) } else { content }
    }
}

// MARK: - Navigation tour (Nutrition chapter)

extension NutritionScreen {
    typealias TourSteps = TourPlanner.NutritionStep

    /// The step showing, while the tour's Nutrition chapter runs.
    var tourStepID: String? {
        guard let tour, tour.chapter == .nutrition, tour.isPresented else { return nil }
        return tour.driver.currentStepID
    }

    /// Home → Program → Nutrition: the Program chapter's last step handed off here.
    func presentTourChapterIfPending() async {
        guard let tour, tour.pendingChapter == .nutrition, model.day != nil else { return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        tour.presentPendingChapter(.nutrition)
    }

    /// The calorie card was tapped through the spotlight: it's opening (or, if it was
    /// open already, closing: open it again), then the macros step.
    func handleTourAction() {
        guard let tour, tour.chapter == .nutrition, tour.lastActionStepID == TourSteps.calories else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !model.bandOpen { withAnimation(.easeOut(duration: 0.2)) { model.bandOpen = true } }
            try? await Task.sleep(for: .milliseconds(250))
            if tour.driver.currentStepID == TourSteps.calories { tour.driver.advance() }
        }
    }

    /// Genie's script for each step. Runs in a task tied to the step, so a step change
    /// (Next, Skip) cancels whatever was still playing.
    func runTourStep(_ stepID: String?) async {
        guard let tour, let stepID else {
            // The tour closed (finished or skipped): never leave the example day up.
            demoListening = false
            demoSending = false
            if model.demoActive { model.endDemo(announce: false) }
            return
        }
        let driver = tour.driver
        func wait(_ ms: Int) async -> Bool {
            try? await Task.sleep(for: .milliseconds(ms))
            return !Task.isCancelled
        }

        switch stepID {
        case TourSteps.intro, TourSteps.calories:
            withAnimation(.easeOut(duration: 0.2)) { model.bandOpen = false }
        case TourSteps.meals:
            withAnimation(.easeOut(duration: 0.2)) {
                model.bandOpen = false
                model.expanded = []
                if !model.demoActive { model.currentMeal = 0 }
            }
            if demoSample == nil { demoSample = await Self.loadSampleDay(date: model.date) }

        case TourSteps.demoBreakfast:
            if demoSample == nil { demoSample = await Self.loadSampleDay(date: model.date) }
            guard let sample = demoSample else { driver.demoReady = true; return }
            withAnimation(.easeOut(duration: 0.3)) { model.beginDemo(sample: sample) }
            guard await wait(1000) else { return }
            driver.tapMarker = .nutritionFirstOption
            guard await wait(700) else { return }
            if let oats = model.demoOption(meal: 0, named: "Oats and berries") {
                withAnimation(.easeOut(duration: 0.25)) { model.demoPick(meal: 0, option: oats) }
            }
            guard await wait(450) else { return }
            driver.tapMarker = nil
            guard await wait(400) else { return }
            driver.demoReady = true

        case TourSteps.demoNextMeal:
            guard await wait(500) else { return }
            await tapNextMeal(driver)
            guard await wait(900) else { return }
            driver.advance()

        case TourSteps.demoLunch:
            guard await wait(700) else { return }
            guard await speak("Only had half the chicken and a Coke") else { return }
            if let option = model.demoOption(meal: 1, named: "Chicken and rice") {
                withAnimation(.easeOut(duration: 0.25)) {
                    model.demoAdjust(meal: 1, option: option)
                    model.expanded = [option.id]
                }
            }
            guard await wait(900) else { return }
            driver.advance()

        case TourSteps.demoDinner:
            guard await wait(600) else { return }
            await tapNextMeal(driver)
            guard await wait(700) else { return }
            guard await speak("Had a kebab and fries instead") else { return }
            withAnimation(.easeOut(duration: 0.25)) { model.demoCustom(meal: model.currentMeal) }
            guard await wait(900) else { return }
            driver.advance()

        case TourSteps.demoReset:
            // Take Genie's logs off one by one, in reverse, where they were made, so
            // the user sees every one go, then put the real day back.
            guard await wait(900) else { return }
            while model.demoHasEntries {
                if let meal = model.day?.entries.last?.mealIndex, meal != model.currentMeal {
                    withAnimation(.easeOut(duration: 0.25)) { model.currentMeal = meal }
                    guard await wait(450) else { return }
                }
                withAnimation(.easeOut(duration: 0.3)) { _ = model.demoUndoLast() }
                guard await wait(650) else { return }
            }
            withAnimation(.easeOut(duration: 0.3)) { model.endDemo(announce: true) }
            guard await wait(500) else { return }
            driver.demoReady = true

        default:
            break
        }
    }

    /// Genie presses › itself: the tap marker lands on it and the next meal slides in.
    private func tapNextMeal(_ driver: TourDriver) async {
        driver.tapMarker = .nutritionNextMeal
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { model.currentMeal = min(model.currentMeal + 1, max(0, model.meals.count - 1)) }
        try? await Task.sleep(for: .milliseconds(350))
        driver.tapMarker = nil
    }

    /// Genie dictates through the real box: Listening…, the words arriving as speech
    /// recognition writes them, stop, the spinner while it "sends". False if cancelled.
    private func speak(_ sentence: String) async -> Bool {
        noteFocused = false
        note = ""
        demoListening = true
        defer { demoListening = false; demoSending = false }
        try? await Task.sleep(for: .milliseconds(600))
        for word in sentence.split(separator: " ") {
            guard !Task.isCancelled else { note = ""; return false }
            note += (note.isEmpty ? "" : " ") + word
            try? await Task.sleep(for: .milliseconds(260))
        }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { note = ""; return false }
        demoListening = false
        demoSending = true
        try? await Task.sleep(for: .milliseconds(900))
        note = ""
        return !Task.isCancelled
    }

    /// The bundled sample plan's day (breakfast "Oats and berries", lunch "Chicken and
    /// rice"), read from the app's own fixtures: no network, nothing stored.
    static func loadSampleDay(date: String) async -> NutritionModel.Day? {
        let sample = IntentAPIClient(environment: .production, transport: FixtureTransport(scenario: "default"))
        return try? await sample.api.getNutritionDay(query: .init(date: date)).ok.body.json
    }
}

private struct NutritionProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.intent.secondary)
                Capsule()
                    .fill(fraction > 1 ? Color.intent.mutedForeground : Color.intent.foreground)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 4)
        .animation(.easeOut(duration: 0.5), value: fraction)
    }
}

/// A row of big light numbers over caps labels (the log page's stat band), e.g.
/// "110 / 170 g · PROTEIN". `target` adds the "/ 170" part.
private struct NutritionMacroRow: View {
    let cells: [(String, Double, Double?, String)]
    var ink = Color.intent.foreground
    var muted = Color.intent.mutedForeground
    var rule = Color.intent.border
    var estimated = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                HStack(spacing: 0) {
                    if i > 0 { Rectangle().fill(rule).frame(width: IntentMetrics.hairline) }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text("\(estimated ? "~" : "")\(NutritionFormat.grouped(cell.1))")
                                .font(.intent(cell.2 == nil ? 19 : 22, .light))
                                .monospacedDigit()
                                .foregroundStyle(ink)
                            Text(cell.2.map { " / \(NutritionFormat.grouped($0))\(cell.3)" } ?? cell.3)
                                .font(.intent(12))
                                .foregroundStyle(muted)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        Text(cell.0)
                            .font(.intent(10))
                            .tracking(1.2)
                            .textCase(.uppercase)
                            .foregroundStyle(muted)
                    }
                    .padding(.leading, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NutritionMealDots: View {
    let count: Int
    let current: Int
    let isLogged: (Int) -> Bool

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(isLogged(i) ? Color.intent.foreground : (i == current ? Color(white: 0.3) : Color.intent.secondary))
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct NutritionPagerButton: View {
    let systemImage: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.intent.card))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.intent.foreground)
        .opacity(enabled ? 1 : 0.3)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct NutritionMealIcon: View {
    let icon: IntentSchemas.NutritionMeal.IconPayload
    let picked: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .light))
            .foregroundStyle(picked ? Color.intent.foreground : Color.intent.foreground)
            .frame(width: 40, height: 40)
            .background(Circle().fill(picked ? Color.black : Color.intent.secondary))
    }

    /// lucide Sunrise / Sandwich / Zap / Moon. SF Symbols has no sandwich, so lunch gets the fork and knife.
    private var symbol: String {
        switch icon {
        case .breakfast: "sunrise"
        case .lunch: "fork.knife"
        case .snack: "bolt"
        case .dinner: "moon"
        }
    }
}

private struct NutritionTag: View {
    let text: String
    let picked: Bool

    var body: some View {
        Text(text)
            .font(.intent(10, .medium))
            .tracking(0.8)
            .textCase(.uppercase)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(picked ? Color(white: 0.89) : Color.intent.secondary))
            .foregroundStyle(picked ? Color(white: 0.36) : Color.intent.mutedForeground)
            .fixedSize()
    }
}

/// The one-line confirmation: a check, what was understood, Undo.
private struct NutritionToast: View {
    let toast: NutritionModel.Toast
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.opId == nil && !toast.confirmation ? "exclamationmark" : "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.black)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.intent.foreground))
            Text(toast.text)
                .font(.intent(14))
                .lineLimit(1)
                .truncationMode(.tail)
            if toast.opId != nil {
                Button("Undo", action: onUndo)
                    .font(.intent(13, .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.intent.secondary))
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .padding(6)
        .padding(.trailing, toast.opId == nil ? 10 : 0)
        .background(Capsule().fill(.ultraThinMaterial))
        .background(Capsule().fill(Color(white: 0.12).opacity(0.9)))
        .overlay(Capsule().stroke(Color.intent.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Other days: a placeholder until history is built.
private struct NutritionCalendarSheet: View {
    let today: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Other days")
                .font(.intent(20, .light))
            HStack(spacing: 6) {
                ForEach(week, id: \.date) { day in
                    VStack(spacing: 2) {
                        Text(day.letter).font(.intent(11))
                        Text(day.number).font(.intent(17, .light))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(day.date == today ? Color.intent.foreground : Color.intent.secondary))
                    .foregroundStyle(day.date == today ? Color.black : Color.intent.foreground)
                }
            }
            Text("Coming soon: pick a day to see what you logged.")
                .font(.intent(13))
                .foregroundStyle(Color.intent.mutedForeground)
            Spacer(minLength: 0)
        }
        .padding(24)
        .presentationDetents([.height(250)])
        .presentationBackground(Color.intent.card)
    }

    private struct WeekDay { let date: String; let letter: String; let number: String }

    /// Monday-start week around today.
    private var week: [WeekDay] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return [] }
        let weekday = (calendar.component(.weekday, from: date) + 5) % 7
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return (0..<7).compactMap { i in
            guard let d = calendar.date(byAdding: .day, value: i - weekday, to: date) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            return WeekDay(date: String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0),
                           letter: letters[i], number: String(c.day ?? 0))
        }
    }
}

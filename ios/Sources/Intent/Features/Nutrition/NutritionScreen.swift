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
    /// The error toast with the server's monthly AI-limit text (SEC-3), wrapped.
    case toastLimit
    /// The dictation box listening (the ribbon), sending, and just logged (the check).
    case listening, sending, heard
    /// The calendar sheet (a placeholder for other days).
    case calendar
    /// Lunch with the Basics card opened.
    case basics
    /// Pre-workout with "View more alternatives" opened.
    case more

    var pinnedScenario: String? {
        switch self {
        case .none: nil
        case .open, .calendar, .basics, .more, .listening, .sending, .heard: "default"
        case .logged, .custom, .toast, .toastLimit: "nutrition-logged"
        }
    }
}

/// The Nutrition tab: the day's calories (macros behind a tap), the meal on screen
/// with its three options, the plain Basics and "View more alternatives" under them
/// (‹ › to move between meals), anything eaten outside the meals, and one dictation box pinned to the bottom for whatever didn't go to plan.
///
/// Decisions behind it (Dec 2026 sketch rounds): a picked option turns white and the
/// others fade; collapsed options show no calories, so nobody just picks the lowest
/// number; options are sized to what's left today (a setting, day-specific); a
/// dictated meal gets a short AI title; confirmations are a one-line pill with Undo.
struct NutritionScreen: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model = NutritionModel()
    @State private var speech = NutritionSpeech()
    @State private var note = ""
    @State private var showCalendar = false
    /// The card to bring on screen next; every request is new, so the same card can be asked for twice.
    @State private var reveal: Reveal?
    /// The page's readable height (above the dictation box).
    @State private var pageHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var noteFocused: Bool
    /// Nil outside the tab shell (standalone debug hosts): no tour then.
    @Environment(DashboardTourController.self) private var tour: DashboardTourController?
    /// Genie "speaking" into the dictation box during the tour's demo: the same
    /// states a real dictation shows (the ribbon, the stop button, the turning ring).
    @State private var demoListening = false
    @State private var demoSending = false
    @State private var demoStart = Date()
    /// The check on the button, for a moment after a dictation was logged.
    @State private var justLogged = false
    @State private var demoSample: NutritionModel.Day?
    /// The option Genie is about to touch: its name row and chevron carry the tour's
    /// tap anchors (the meal's first option when nil).
    @State private var tourOptionID: String?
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

    private struct Reveal: Equatable {
        let id: String
        /// Nil moves the page only as far as needed.
        let anchor: UnitPoint?
        let token = UUID()
    }

    /// Cards open, close and scroll on one curve, so a card doesn't wobble on its way.
    private var cardMotion: Animation { .easeInOut(duration: 0.3) }

    var body: some View {
        ScrollViewReader { proxy in
            page
                .task(id: reveal) {
                    guard let target = reveal else { return }
                    // A scroll can't go past the page's end as it was before the card grew:
                    // wait for the new height, and settle once more when the card is done.
                    for wait in [30, 330] {
                        try? await Task.sleep(for: .milliseconds(wait))
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : cardMotion) { proxy.scrollTo(target.id, anchor: target.anchor) }
                    }
                }
        }
    }

    /// Opens an option's foods (shutting any other) with the card in the middle of the
    /// page, or shuts it where it is.
    private func toggle(_ option: NutritionModel.Option) {
        let opening = !model.expanded.contains(option.id)
        withAnimation(cardMotion) { model.expanded = opening ? [option.id] : [] }
        if opening { reveal = Reveal(id: option.id, anchor: openAnchor) }
    }

    /// Too tall for the middle: start at its name instead of somewhere in the foods.
    private var openAnchor: UnitPoint { typeSize.isAccessibilitySize || pageHeight < 380 ? .top : .center }

    private func toggleBasics(_ meal: NutritionModel.Meal, index: Int) {
        let opening = !model.basicsOpen.contains(index)
        withAnimation(cardMotion) {
            model.basicsOpen.formSymmetricDifference([index])
            if !opening { shut(model.basics(meal)) }
        }
        if opening { reveal = Reveal(id: Self.basicsID, anchor: openAnchor) }
    }

    /// The list can be longer than the page: its first meal goes where an opened card does.
    private func toggleMore(_ meal: NutritionModel.Meal, index: Int) {
        let opening = !model.moreOpen.contains(index)
        withAnimation(cardMotion) {
            model.moreOpen.formSymmetricDifference([index])
            if !opening { shut(model.more(meal)) }
        }
        if opening, let first = model.more(meal).first { reveal = Reveal(id: first.id, anchor: openAnchor) }
    }

    /// Options folded away don't come back with their foods open.
    private func shut(_ options: [NutritionModel.Option]) {
        model.expanded.subtract(options.map(\.id))
    }

    private func pick(_ option: NutritionModel.Option, meal index: Int) {
        guard !model.sending else { return }
        // Another card's foods left open would read as the meal that was logged.
        if !model.expanded.isEmpty, !model.expanded.contains(option.id) {
            withAnimation(cardMotion) { model.expanded = [] }
            reveal = Reveal(id: option.id, anchor: nil)
        }
        Task { await model.tap(option: option, meal: index, client) }
    }

    private func turn(to index: Int) {
        withAnimation(.easeOut(duration: 0.2)) {
            model.currentMeal = index
            model.expanded = []
        }
    }

    private var page: some View {
        IntentPage {
            header
            if model.day != nil {
                calorieCard
                mealSection
                if !model.extras.isEmpty { extrasSection }
            } else if let failure = model.loadFailure {
                LoadFailureView(failure: failure) { await model.load(client) }
            } else {
                NutritionSkeleton()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomDock }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 - 76 }
        .task {
            await model.load(client)
            applyDebug()
            await presentTourChapterIfPending()
        }
        .onNewDay { await model.moveToToday(client) }
        .reloadsWhenBackOnline { await model.load(client) }
        .onChange(of: tour?.actionToken ?? 0) { _, _ in handleTourAction() }
        .task(id: tourStepID) { await runTourStep(tourStepID) }
        // Genie's example day never outlives the tour: wiped when the tour ends any
        // way at all (Done, Skip, replay, a detour left through the tab bar) and when
        // this screen goes (tab switch); it only ever lived in memory.
        .onChange(of: tour?.endToken ?? 0) { _, _ in wipeTourDemo() }
        .onDisappear { wipeTourDemo() }
        .sheet(isPresented: $showCalendar) { NutritionCalendarSheet(today: model.date) }
        .onChange(of: speech.transcript) { _, heard in note = heard }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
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
        case .toastLimit:
            model.currentMeal = 0
            model.toast = .init(text: "You've used this month's AI allowance. It frees up gradually over the next few days; your check-ins keep working.", opId: nil)
        case .listening:
            demoListening = true
        case .sending:
            note = "Had a kebab and fries instead"
            demoSending = true
        case .heard:
            justLogged = true
        case .calendar:
            showCalendar = true
        case .basics:
            model.currentMeal = 1
            model.basicsOpen = [1]
        case .more:
            model.currentMeal = 2
            model.moreOpen = [2]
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
                    AdaptiveRow(alignment: .firstTextBaseline, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(NutritionFormat.grouped(eaten))
                                .font(.intent(40, .light))
                                .tracking(-1.2)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .gridTextSize()
                            if let target {
                                Text("/ \(NutritionFormat.grouped(target))")
                                    .font(.intent(14))
                                    .foregroundStyle(Color.intent.mutedForeground)
                            }
                        }
                        Spacer(minLength: 8)
                        if let target {
                            let left = target - eaten
                            Text(left >= 0 ? "\(NutritionFormat.grouped(left)) left" : "\(NutritionFormat.grouped(-left)) over")
                                .font(.intent(13))
                                .foregroundStyle(Color.intent.mutedForeground)
                                .oneLine()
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
                AdaptiveRow(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "drop")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.intent.mutedForeground)
                        Text("Water")
                            .intentText(.caps)
                            .foregroundStyle(Color.intent.mutedForeground)
                    }
                    Spacer()
                    Text("≈ \(litres.formatted(.number.precision(.fractionLength(1)))) L a day")
                        .font(.intent(13))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    customCard(custom, meal: meal, index: index).id(Self.customID)
                } else {
                    let pickedID = model.pickedOption(meal: index)
                    let tourTarget: String? = meal.options.contains(where: { $0.id == tourOptionID })
                        ? tourOptionID : meal.options.first?.id
                    VStack(spacing: 9) {
                        ForEach(meal.options, id: \.id) { option in
                            optionCard(option, meal: meal, index: index, tourTarget: option.id == tourTarget)
                                .id(option.id)
                                .opacity(pickedID != nil && pickedID != option.id ? 0.42 : 1)
                                .modifier(NutritionTourAnchor(id: option.id == meal.options.first?.id ? .nutritionFirstOption : nil))
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: pickedID)
                    .tourAnchor(.nutritionOptions)
                    if !model.basics(meal).isEmpty { basicsCard(meal, index: index).id(Self.basicsID) }
                    if !model.more(meal).isEmpty { moreOptions(meal, index: index) }
                }
            }
            .tourAnchor(.nutritionMeals)
        }
    }

    /// The plain meals to fall back on, folded into one card. Stays open while one is logged.
    private func basicsCard(_ meal: NutritionModel.Meal, index: Int) -> some View {
        let basics = model.basics(meal)
        let pickedID = model.pickedOption(meal: index)
        let holdsPick = basics.contains { $0.id == pickedID }
        let open = holdsPick || model.basicsOpen.contains(index)
        return VStack(spacing: 0) {
            Button {
                toggleBasics(meal, index: index)
            } label: {
                HStack(spacing: 12) {
                    NutritionMealIcon(icon: meal.icon, picked: false)
                    Text("Basics").font(.intent(15))
                    Spacer(minLength: 0)
                    if !holdsPick {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.intent.mutedForeground)
                            .rotationEffect(.degrees(open ? 180 : 0))
                            .frame(width: 34, height: 34)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 66)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(holdsPick)
            .accessibilityLabel("Basics")
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityHint("Plain meals that are always here")
            .opacity(pickedID != nil ? 0.42 : 1)

            if open {
                ForEach(basics, id: \.id) { option in
                    IntentDivider()
                    optionCard(option, meal: meal, index: index, inCard: true)
                        .id(option.id)
                        .opacity(pickedID != nil && pickedID != option.id ? 0.42 : 1)
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .background(Color.intent.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// "View more alternatives" and what's behind it. Closed, it still shows a logged one.
    private func moreOptions(_ meal: NutritionModel.Meal, index: Int) -> some View {
        let open = model.moreOpen.contains(index)
        let pickedID = model.pickedOption(meal: index)
        let shown = model.more(meal).filter { open || $0.id == pickedID }
        return VStack(spacing: 9) {
            ForEach(shown, id: \.id) { option in
                optionCard(option, meal: meal, index: index)
                    .id(option.id)
                    .opacity(pickedID != nil && pickedID != option.id ? 0.42 : 1)
                    .transition(.opacity)
            }
            Button {
                toggleMore(meal, index: index)
            } label: {
                Text(open ? "Show fewer" : "View more alternatives")
                    .font(.intent(13))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
                turn(to: index - 1)
            }
            .tourAnchor(.nutritionPrevMeal)
            NutritionPagerButton(systemImage: "chevron.right", label: "Next meal", enabled: index < model.meals.count - 1) {
                turn(to: index + 1)
            }
            .tourAnchor(.nutritionNextMeal)
        }
        .padding(.top, 4)
    }

    private func optionCard(_ option: NutritionModel.Option, meal: NutritionModel.Meal, index: Int,
                            tourTarget: Bool = false, inCard: Bool = false) -> some View {
        let picked = model.pickedOption(meal: index) == option.id
        let open = model.expanded.contains(option.id)
        let foods = model.shownFoods(meal: index, option: option)
        let adjustments = picked && model.pick(meal: index)?.optionId == option.id ? model.adjustments(meal: index) : []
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
                    pick(option, meal: index)
                } label: {
                    HStack(spacing: 12) {
                        // The Basics card already carries the icon.
                        if !inCard { NutritionMealIcon(icon: meal.icon, picked: picked) }
                        AdaptiveRow(spacing: 12) {
                            Text(option.name)
                                .font(.intent(15))
                                .multilineTextAlignment(.leading)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            if model.isYesterdayPick(meal: index, option: option) {
                                NutritionTag(text: "Yesterday", picked: picked)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityHint(picked ? "Tap again to unlog" : "Logs this option")
                .modifier(NutritionTourAnchor(id: tourTarget ? .nutritionOptionRow : nil))

                Button {
                    toggle(option)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .frame(width: 34, height: 34)
                        // The whole end of the row: a near miss would log the meal instead.
                        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, inCard ? 9 : 16)
                        .contentShape(Rectangle())
                        .padding(.leading, -12).padding(.trailing, -8).padding(.vertical, inCard ? -9 : -16)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(open ? "Hide" : "Show") foods in \(option.name)")
                .modifier(NutritionTourAnchor(id: tourTarget ? .nutritionOptionToggle : nil))
            }
            .padding(.leading, inCard ? 18 : 14)
            .padding(.trailing, 8)
            .padding(.vertical, inCard ? 4 : 8)
            .frame(minHeight: inCard ? 52 : 66)

            if open {
                // The totals as one caption line under the name (lined up with it, past the
                // 40pt icon), then one line per food: name, portion, kcal. Per-food macros
                // live in the total, so the open card stays short enough to keep the other
                // options on screen.
                let estimated = !adjustments.isEmpty
                let line = typeSize.isAccessibilitySize ? AnyLayout(ProgressFlowRow(spacing: 14, lineSpacing: 2))
                    : AnyLayout(HStackLayout(spacing: 12))
                line {
                    Text("\(estimated ? "~" : "")\(NutritionFormat.grouped(total.kcal)) kcal").foregroundStyle(ink)
                    Text("P \(NutritionFormat.grouped(total.protein))")
                    Text("C \(NutritionFormat.grouped(total.carbs))")
                    Text("F \(NutritionFormat.grouped(total.fat))")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.intent(12.5))
                .foregroundStyle(muted)
                .monospacedDigit()
                .oneLine()
                .padding(.leading, typeSize.isAccessibilitySize || inCard ? 18 : 66)
                .padding(.trailing, 18)
                .padding(.bottom, 12)
                .transition(.opacity)
                .accessibilityElement(children: .combine)

                Rectangle().fill(rule).frame(height: IntentMetrics.hairline)
                VStack(spacing: 8) {
                    ForEach(foods) { food in
                        AdaptiveRow(alignment: .firstTextBaseline, spacing: 10) {
                            Text(food.name).oneLine()
                            Spacer(minLength: typeSize.isAccessibilitySize ? 0 : 8)
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(NutritionFormat.grouped(food.grams)) \(food.unit)")
                                    .foregroundStyle(muted)
                                Text(NutritionFormat.grouped(food.macros.kcal))
                                    .frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                        .font(.intent(14))
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                AdaptiveRow(spacing: 8) {
                    Text(change.label).foregroundStyle(ink)
                    Spacer(minLength: 0)
                    Text("\(change.kcal >= 0 ? "+" : "−")~\(NutritionFormat.grouped(abs(change.kcal))) kcal")
                        .foregroundStyle(muted)
                        .monospacedDigit()
                }
                .font(.intent(13.5))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
            }
        }
        .foregroundStyle(ink)
        .background(picked ? Color.intent.foreground : Color.intent.card,
                    in: RoundedRectangle(cornerRadius: inCard ? 0 : 22, style: .continuous))
        // Foods coming or going stay inside the card instead of showing over the next one.
        .clipShape(RoundedRectangle(cornerRadius: inCard ? 0 : 22, style: .continuous))
        .animation(.easeOut(duration: 0.25), value: picked)
    }

    private func customCard(_ entry: NutritionModel.Entry, meal: NutritionModel.Meal, index: Int) -> some View {
        let adjustments = model.adjustments(meal: index)
        let total = entry.kcal + adjustments.map(\.kcal).reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                AdaptiveRow(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(Color.intent.foreground)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.black))
                        Text(entry.label).font(.intent(15)).oneLine()
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("~\(NutritionFormat.grouped(total))").font(.intent(23, .light)).monospacedDigit()
                        Text("kcal").font(.intent(10)).tracking(1.2).textCase(.uppercase).foregroundStyle(Color(white: 0.36))
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 18)
                .padding(.vertical, 8)
                .frame(minHeight: 66)
                ForEach(adjustments, id: \.id) { change in
                    Rectangle().fill(Color(white: 0.86)).frame(height: IntentMetrics.hairline)
                    AdaptiveRow(spacing: 8) {
                        Text(change.label)
                        Spacer(minLength: 0)
                        Text("\(change.kcal >= 0 ? "+" : "−")~\(NutritionFormat.grouped(abs(change.kcal))) kcal")
                            .foregroundStyle(Color(white: 0.36))
                    }
                    .font(.intent(13.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
            }
            .foregroundStyle(Color.black)
            .background(Color.intent.foreground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Button {
                Task { await model.clear(meal: index, client) }
            } label: {
                Text("← Back to the options")
                    .font(.intent(13))
                    .foregroundStyle(Color.intent.mutedForeground)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .disabled(model.sending)
            .tourAnchor(.nutritionCustomBack)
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
                .id(Self.extraID(extra))
            }
        }
    }

    private static let customID = "custom-meal"
    private static let basicsID = "basics-card"
    private static func extraID(_ entry: NutritionModel.Entry) -> String { "extra-\(entry.id)" }

    /// After a dictated note: whatever it changed, on screen.
    private func revealDictated(meal index: Int, extrasBefore: Set<Int>) {
        if let extra = model.extras.last(where: { !extrasBefore.contains($0.id) }) {
            reveal = Reveal(id: Self.extraID(extra), anchor: nil)
        } else if index == model.currentMeal {
            let id = model.custom(meal: index) != nil ? Self.customID : model.pickedOption(meal: index)
            if let id { reveal = Reveal(id: id, anchor: nil) }
        }
    }


    // MARK: Dictation dock

    private var bottomDock: some View {
        VStack(spacing: 10) {
            if let toast = model.toast {
                NutritionToast(toast: toast) {
                    Task { await model.undo(client) }
                }
                .transition(.slideFade(.bottom))
                .task(id: toast.id) {
                    // A long message (an AI limit's explanation) needs time to be read.
                    try? await Task.sleep(for: .seconds(NutritionToast.isLong(toast.text) ? 8 : 4.2))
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
        .announces(model.toast?.text)
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .background(
            // Not to full black: the page still shows through the glass tab bar below.
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(0.6), location: 0.5)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var dictationBox: some View {
        let hasText = !note.trimmingCharacters(in: .whitespaces).isEmpty
        let recording = speech.isRecording || demoListening
        let sending = model.sending || demoSending
        let phase: DictationShutter.Phase = sending ? .sending : recording ? .listening : hasText ? .arrow : justLogged ? .logged : .mic
        let voice: VoiceSource = demoListening ? .sample(start: demoStart) : .microphone(speech.meter)
        return HStack(spacing: 8) {
            TextField("", text: $note,
                      prompt: Text("Ate something different? Just tell me")
                        .foregroundStyle(Color.intent.mutedForeground))
                .font(.intent(15))
                .foregroundStyle(Color.intent.foreground)
                .inputRule($note, .text(max: FieldLimits.maxDictation))
                .focused($noteFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .disabled(model.sending || model.day == nil)
                // While listening the voice is the picture; the words are in the box
                // again the moment it stops.
                .opacity(recording ? 0 : 1)
                .allowsHitTesting(!recording)
                .accessibilityHidden(recording)
                .overlay {
                    if recording {
                        DictationRibbon(source: voice)
                            .frame(height: 40)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: recording)
            // Inside the one-line pill a counter at rest would squeeze the placeholder,
            // so it shows while typing (focused or text in the box), not while listening.
            if (noteFocused || hasText) && !recording {
                IntentCharacterCount(note, max: FieldLimits.maxDictation).hugsText()
            }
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
                DictationShutter(phase: phase, source: voice)
                    .touchTarget(visible: 40)
            }
            .buttonStyle(.plain)
            .disabled(model.sending || model.day == nil)
            .accessibilityLabel(speech.isRecording ? "Stop and send" : (hasText ? "Send" : "Dictate"))
            .tourAnchor(.nutritionMic)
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
            let meal = model.currentMeal, extras = Set(model.extras.map(\.id))
            if await model.dictate(text, client) {
                note = ""
                showLogged()
                revealDictated(meal: meal, extrasBefore: extras)
            }
        }
    }

    private func showLogged() {
        justLogged = true
        Task {
            try? await Task.sleep(for: .seconds(1.1))
            justLogged = false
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

/// Tags a view for the tour only when `id` is set (the first option, the option Genie
/// is about to touch). Always the same view either way, so moving the tag from one
/// option to another never rebuilds the buttons under it.
private struct NutritionTourAnchor: ViewModifier {
    let id: TourAnchorID?
    func body(content: Content) -> some View {
        content.anchorPreference(key: TourAnchorKey.self, value: .bounds) { bounds in
            guard let id else { return [:] }
            return [id: bounds]
        }
    }
}

// MARK: - Navigation tour (Nutrition chapter)

/// How fast Genie's demo plays: slow enough to follow every tap and read every
/// result. Genie's finger (`TourDriver.tap(at:)`) presses ~0.22s after it lands and
/// is gone after ~1.1s.
private enum GeniePace {
    /// After a step's card appears, before Genie moves: time to read the card.
    static let read: Duration = .milliseconds(1800)
    /// Between two of Genie's taps in a row.
    static let between: Duration = .milliseconds(1500)
    /// After opening something (an option's foods): time to read what opened.
    static let look: Duration = .milliseconds(2200)
    /// After a result appears (a log, a page turn), before moving on.
    static let result: Duration = .milliseconds(1800)
    /// The finger lifting off after the change, before the next thing happens.
    static let release: Duration = .milliseconds(650)
    /// The ribbon alone, before the first word arrives.
    static let listen: Duration = .milliseconds(1000)
    /// Between dictated words (a calm speaking pace).
    static let word: Duration = .milliseconds(420)
    /// The spinner while the note "sends".
    static let sending: Duration = .milliseconds(1400)
}

extension NutritionScreen {
    typealias TourSteps = TourPlanner.NutritionStep

    /// The step showing, while the tour's Nutrition chapter runs.
    var tourStepID: String? {
        guard let tour, tour.chapter == .nutrition, tour.isPresented else { return nil }
        return tour.driver.currentStepID
    }

    /// Home → Program → Nutrition: the Program chapter's last step handed off here.
    /// The page is tidied first (macros shut, nothing open, a meal with its options on
    /// screen) and the example day is fetched from the app's own fixtures, so every
    /// step's target is in place when the overlay checks for it.
    func presentTourChapterIfPending() async {
        guard let tour, tour.pendingChapter == .nutrition, model.day != nil else { return }
        if demoSample == nil { demoSample = await Self.loadSampleDay(date: model.date) }
        guard !Task.isCancelled, tour.pendingChapter == .nutrition else { return }
        model.bandOpen = false
        model.expanded = []
        model.toast = nil
        tourOptionID = nil
        func showsOptions(_ i: Int) -> Bool {
            model.custom(meal: i) == nil && !(model.meals[safe: i]?.options.isEmpty ?? true)
        }
        if !showsOptions(model.currentMeal) {
            if let open = model.meals.indices.first(where: { showsOptions($0) }) {
                model.currentMeal = open
            } else {
                // No plan options to show (no meals yet, or every meal dictated): the
                // chapter runs on the example day from the start.
                model.beginDemo(sample: demoSample)
            }
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, tour.pendingChapter == .nutrition else {
            wipeTourDemo()
            return
        }
        tour.nutritionNames = model.demoNames(sample: demoSample)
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

    /// Takes Genie's example day down and puts the user's real day back. Runs when the
    /// tour closes (any way), when its end hook fires, and when the screen goes, so no
    /// example log is ever left on screen. Nothing to do if it isn't up.
    func wipeTourDemo() {
        demoListening = false
        demoSending = false
        tourOptionID = nil
        guard model.demoActive else { return }
        note = ""
        model.endDemo(announce: false)
    }

    /// Genie's script for each step. Runs in a task tied to the step, so a step change
    /// (Next, Skip) cancels whatever was still playing; every change Genie makes is
    /// checked against that first, so nothing happens after the step is gone.
    func runTourStep(_ stepID: String?) async {
        guard let tour, let stepID else {
            // The tour closed (finished, skipped, replayed): never leave the example day up.
            wipeTourDemo()
            return
        }
        let driver = tour.driver
        func animate(_ change: () -> Void) {
            withAnimation(.easeOut(duration: 0.3)) { change() }
        }
        // A demo step always ends with a way on: if Genie's script stops short (no
        // example day, nothing to tap), its Next shows anyway. Not after the script
        // moved the tour on itself, and not once the step is gone.
        var handedOn = false
        defer {
            if !handedOn, !Task.isCancelled, driver.currentStepID == stepID { driver.demoReady = true }
        }

        switch stepID {
        case TourSteps.intro, TourSteps.calories:
            animate { model.bandOpen = false }

        case TourSteps.meals:
            // The options, side by side: macros shut so they're all on screen.
            animate {
                model.bandOpen = false
                model.expanded = []
            }
            if demoSample == nil { demoSample = await Self.loadSampleDay(date: model.date) }

        case TourSteps.demoIntro:
            // "I'll use an example day": it swaps in behind the card as Genie says so.
            if demoSample == nil { demoSample = await Self.loadSampleDay(date: model.date) }
            guard !Task.isCancelled else { return }
            startTourDemo()

        case TourSteps.demoBreakfast:
            // "I'd like to have <meal 1's first option>": open it to see what's in it,
            // then tap it to log it. Meal 1 is the example day's first page.
            guard startTourDemo() else { driver.demoReady = true; return }
            let meal = 0
            guard let oats = model.meals[safe: meal]?.options.first else { driver.demoReady = true; return }
            animate {
                model.currentMeal = meal
                model.expanded = []
            }
            tourOptionID = oats.id
            guard await geniePause(GeniePace.read) else { return }
            guard await genieTap(.nutritionOptionToggle, driver, { model.expanded = [oats.id] }) else { return }
            guard await geniePause(GeniePace.look) else { return }
            guard await genieTap(.nutritionOptionRow, driver, { model.demoTap(option: oats, meal: meal) }) else { return }
            guard await geniePause(GeniePace.result) else { return }
            driver.demoReady = true

        case TourSteps.demoNextMeal:
            // Shut breakfast's foods, then › to lunch.
            guard startTourDemo() else { driver.demoReady = true; return }
            guard await geniePause(GeniePace.read) else { return }
            if !model.expanded.isEmpty {
                guard await genieTap(.nutritionOptionToggle, driver, { model.expanded = [] }) else { return }
                guard await geniePause(GeniePace.between) else { return }
            }
            guard await genieTurnPage(to: min(1, max(0, model.meals.count - 1)), driver) else { return }
            guard await geniePause(GeniePace.result) else { return }
            driver.demoReady = true

        case TourSteps.demoLunch:
            // "I had <meal 2's first option>, but only half the <its first food>": pick
            // it, then tell the box what was different. The change lands on that option.
            guard startTourDemo() else { driver.demoReady = true; return }
            let lunch = min(1, max(0, model.meals.count - 1))
            if model.currentMeal != lunch { animate { model.currentMeal = lunch } }
            guard let option = model.meals[safe: lunch]?.options.first else { driver.demoReady = true; return }
            tourOptionID = option.id
            guard await geniePause(GeniePace.read) else { return }
            if model.pick(meal: lunch)?.optionId != option.id {
                guard await genieTap(.nutritionOptionRow, driver, { model.demoTap(option: option, meal: lunch) }) else { return }
                guard await geniePause(GeniePace.result) else { return }
            }
            let food = option.foods.first?.name.lowercased() ?? "portion"
            guard await genieDictate("Only had half the \(food)", driver) else { return }
            guard await geniePause(GeniePace.result) else { return }
            handedOn = true
            driver.advance()

        case TourSteps.demoLunchResult:
            // Genie opens the logged option so its foods and the two changes show.
            guard model.demoActive else { return }
            let lunch = min(1, max(0, model.meals.count - 1))
            guard let picked = model.pick(meal: lunch)?.optionId else { return }
            tourOptionID = picked
            guard await geniePause(GeniePace.between) else { return }
            if !model.expanded.contains(picked) {
                _ = await genieTap(.nutritionOptionToggle, driver, { model.expanded = [picked] })
            }

        case TourSteps.demoToDinner:
            // Shut lunch, then › to dinner.
            guard startTourDemo() else { driver.demoReady = true; return }
            guard await geniePause(GeniePace.read) else { return }
            if !model.expanded.isEmpty {
                guard await genieTap(.nutritionOptionToggle, driver, { model.expanded = [] }) else { return }
                guard await geniePause(GeniePace.between) else { return }
            }
            let dinner = model.demoMealIndex(.dinner, fallback: model.meals.count - 1)
            guard await genieTurnPage(to: dinner, driver) else { return }
            guard await geniePause(GeniePace.result) else { return }
            driver.demoReady = true

        case TourSteps.demoDinner:
            // Off-plan: dictated on dinner, which then shows "Kebab and fries" with its
            // calories in place of the options, and the day's totals take it in.
            guard startTourDemo() else { driver.demoReady = true; return }
            let dinner = model.demoMealIndex(.dinner, fallback: model.meals.count - 1)
            if model.currentMeal != dinner { animate { model.currentMeal = dinner } }
            guard await geniePause(GeniePace.read) else { return }
            guard await genieDictate("Had a kebab and fries instead", driver) else { return }
            guard await geniePause(GeniePace.result) else { return }
            handedOn = true
            driver.advance()

        case TourSteps.demoDayTotal:
            // Genie opens the macros: the whole example day, added up.
            guard model.demoActive else { driver.demoReady = true; return }
            guard await geniePause(GeniePace.read) else { return }
            if !model.bandOpen {
                guard await genieTap(.caloriesCard, driver, { model.bandOpen = true }) else { return }
            }
            guard await geniePause(GeniePace.result) else { return }
            driver.demoReady = true

        case TourSteps.demoReset:
            // Genie undoes its day the way the user would, where each log was made,
            // last first: "Back to the 3 options" on dinner, ‹, tap the logged lunch
            // again, ‹, tap the oats again. Then the real day comes back.
            guard model.demoActive else { return }
            guard await geniePause(GeniePace.read) else { return }
            if model.bandOpen {
                guard await genieTap(.caloriesCard, driver, { model.bandOpen = false }) else { return }
                guard await geniePause(GeniePace.between) else { return }
            }
            while model.demoHasEntries {
                guard let meal = model.day?.entries.compactMap(\.mealIndex).max() else { break }
                guard await genieTurnPage(to: meal, driver) else { return }
                guard await geniePause(GeniePace.between) else { return }
                if model.custom(meal: meal) != nil {
                    guard await genieTap(.nutritionCustomBack, driver, { model.demoClear(meal: meal) }) else { return }
                } else if let pickID = model.pick(meal: meal)?.optionId,
                          let option = model.meals[safe: meal]?.options.first(where: { $0.id == pickID }) {
                    if !model.expanded.isEmpty { animate { model.expanded = [] } }
                    tourOptionID = option.id
                    // Let the tag move to that option before the finger lands on it.
                    guard await geniePause(.milliseconds(350)) else { return }
                    guard await genieTap(.nutritionOptionRow, driver, { model.demoTap(option: option, meal: meal) }) else { return }
                } else {
                    animate { model.demoClear(meal: meal) }
                }
                guard await geniePause(GeniePace.between) else { return }
            }
            // Back to the real day (anything left, e.g. outside the meals, goes with it).
            tourOptionID = nil
            animate { model.endDemo(announce: true) }
            guard await geniePause(GeniePace.result) else { return }
            driver.demoReady = true

        default:
            break
        }
    }

    /// Puts the example day up (if it isn't already) while the Nutrition chapter is
    /// showing. False if it can't be: the tour is gone, or there are no meals at all.
    @discardableResult
    private func startTourDemo() -> Bool {
        if model.demoActive { return true }
        guard let tour, tour.isPresented, tour.chapter == .nutrition, !Task.isCancelled else { return false }
        var started = false
        withAnimation(.easeOut(duration: 0.3)) { started = model.beginDemo(sample: demoSample) }
        return started
    }

    /// Genie taps `anchor` itself: the finger lands on it and presses, the change
    /// happens as it presses, the finger lifts. Nothing changes if the step was left
    /// (or the example day went) before the press landed. False when cancelled.
    private func genieTap(_ anchor: TourAnchorID, _ driver: TourDriver, _ change: () -> Void) async -> Bool {
        guard !Task.isCancelled, model.demoActive else { return false }
        driver.tap(at: anchor)
        try? await Task.sleep(for: TourDriver.tapLandsAfter)
        guard !Task.isCancelled, model.demoActive else { return false }
        withAnimation(.easeOut(duration: 0.3)) { change() }
        try? await Task.sleep(for: GeniePace.release)
        return !Task.isCancelled
    }

    /// Genie pages to `meal` with the ‹ › arrows, one tap per meal, so every page
    /// turn shows.
    private func genieTurnPage(to meal: Int, _ driver: TourDriver) async -> Bool {
        guard model.meals.indices.contains(meal) else { return !Task.isCancelled }
        var first = true
        while model.currentMeal != meal {
            if !first {
                guard await geniePause(GeniePace.between) else { return false }
            }
            first = false
            let forward = model.currentMeal < meal
            let ok = await genieTap(forward ? .nutritionNextMeal : .nutritionPrevMeal, driver) {
                let last = max(0, model.meals.count - 1)
                model.currentMeal = min(max(0, model.currentMeal + (forward ? 1 : -1)), last)
            }
            guard ok else { return false }
        }
        return true
    }

    private func geniePause(_ pause: Duration) async -> Bool {
        try? await Task.sleep(for: pause)
        return !Task.isCancelled
    }

    /// Genie dictates through the real box, the way the user would: taps the mic
    /// (the ribbon), speaks at a calm pace, taps stop (the words, the turning ring), and
    /// the note goes through the screen's own dictation path, which on the example day
    /// is answered in the sandbox and logged on the meal on screen. False if cancelled
    /// or nothing was logged.
    private func genieDictate(_ sentence: String, _ driver: TourDriver) async -> Bool {
        noteFocused = false
        note = ""
        defer {
            demoListening = false
            demoSending = false
        }
        guard await genieTap(.nutritionMic, driver, {
            demoStart = Date()
            demoListening = true
        }) else { return false }
        guard await geniePause(GeniePace.listen) else { note = ""; return false }
        for word in sentence.split(separator: " ") {
            guard !Task.isCancelled else { note = ""; return false }
            note += (note.isEmpty ? "" : " ") + word
            try? await Task.sleep(for: GeniePace.word)
        }
        guard await geniePause(GeniePace.between) else { note = ""; return false }
        guard await genieTap(.nutritionMic, driver, {
            demoListening = false
            demoSending = true
        }) else { note = ""; return false }
        guard await geniePause(GeniePace.sending) else { note = ""; return false }
        guard model.demoActive else { note = ""; return false }
        demoSending = false
        let text = note
        note = ""
        var logged = false
        withAnimation(.easeOut(duration: 0.3)) { logged = model.demoDictate(text, meal: model.currentMeal) }
        if logged { showLogged() }
        return logged && !Task.isCancelled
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
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveRow(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                HStack(spacing: 0) {
                    if i > 0, !typeSize.isAccessibilitySize { Rectangle().fill(rule).frame(width: IntentMetrics.hairline) }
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
                .touchTarget(visible: 34)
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
            .hugsText()
    }
}

/// The one-line confirmation: a check, what was understood, Undo. A long message (the
/// server's AI-limit text, which says when it frees up) wraps instead of being cut.
private struct NutritionToast: View {
    let toast: NutritionModel.Toast
    let onUndo: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    static func isLong(_ text: String) -> Bool { text.count > 40 }

    var body: some View {
        let long = Self.isLong(toast.text) || typeSize.isAccessibilitySize
        let shape = long ? AnyShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) : AnyShape(Capsule())
        return HStack(spacing: 10) {
            Image(systemName: toast.opId == nil && !toast.confirmation ? "exclamationmark" : "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.black)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.intent.foreground))
            Text(toast.text)
                .font(.intent(14))
                .lineLimit(typeSize.isAccessibilitySize ? nil : long ? 5 : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: long)
                .padding(.vertical, long ? 6 : 0)
            if toast.opId != nil {
                Button(action: onUndo) {
                    Text("Undo")
                        .font(.intent(13, .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.intent.secondary))
                        .touchTarget(visible: 44, vertical: 28)
                }
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Color.intent.foreground)
        .padding(6)
        .padding(.trailing, toast.opId == nil ? 10 : 0)
        .background(shape.fill(.ultraThinMaterial))
        .background(shape.fill(Color(white: 0.12).opacity(0.9)))
        .overlay(shape.stroke(Color.intent.border, lineWidth: 1))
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
            .gridTextSize()
            Text("Coming soon: pick a day to see what you logged.")
                .font(.intent(13))
                .foregroundStyle(Color.intent.mutedForeground)
            Spacer(minLength: 0)
        }
        .padding(24)
        .sheetHeight(250)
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

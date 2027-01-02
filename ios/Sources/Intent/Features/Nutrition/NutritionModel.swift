import Foundation
import IntentAPI
import IntentCore

/// The Nutrition tab's state: one day from `GET /nutrition/day`, and the writes
/// (pick, clear, dictation, undo). Every write answers the whole day, so the screen
/// just swaps `day` and never merges anything itself.
///
/// Portions are sized here (IntentCore's `NutritionScaling`) and the pick sends the
/// grams that were on screen; the server recomputes every number from its own
/// ingredient table.
@MainActor
@Observable
final class NutritionModel {
    typealias Day = IntentSchemas.NutritionDay
    typealias Meal = IntentSchemas.NutritionMeal
    typealias Option = IntentSchemas.NutritionOption
    typealias Entry = IntentSchemas.NutritionEntry

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        /// The op to reverse; nil for an error message (or a plain confirmation).
        let opId: String?
        /// A confirmation with nothing to undo (a check, no Undo).
        var confirmation = false
    }

    /// One food as the screen shows it: name, portion, macros for that portion.
    struct ShownFood: Identifiable {
        let id: Int
        let name: String
        let grams: Double
        let unit: String
        let macros: NutritionScaling.Macros
    }

    static let resizeKey = "nutrition.resizeRemainingMeals"

    private(set) var day: Day?
    /// The day couldn't be read and there's none on screen.
    private(set) var loadFailure: IntentFailure?
    /// Recommended litres of water a day, from the profile (nil without a body weight).
    private(set) var waterLitres: Double?
    private(set) var sending = false
    /// An option tapped and still on its way to the server: shown as picked (nil = as
    /// unlogged) right away, and put back if the server turns it down.
    private var pending: (meal: Int, optionID: String?)?
    var currentMeal = 0
    var bandOpen = false
    var expanded: Set<String> = []
    /// Meals with "View more alternatives" / the Basics card opened.
    var moreOpen: Set<Int> = []
    var basicsOpen: Set<Int> = []
    var toast: Toast?
    /// "Resize remaining meals" (on by default). A device setting for now.
    var resize: Bool {
        didSet { UserDefaults.standard.set(resize, forKey: Self.resizeKey) }
    }

    private(set) var date: String
    private var placedOnFirstMeal = false

    init(date: String = DashboardLogic.todayDateString()) {
        self.date = date
        resize = UserDefaults.standard.object(forKey: Self.resizeKey) as? Bool ?? true
    }

    // MARK: Reading the day

    var meals: [Meal] { day?.meals ?? [] }
    var targets: IntentSchemas.NutritionMacros? { day?.targets }
    var totals: IntentSchemas.NutritionMacros? { day?.totals }

    func more(_ meal: Meal) -> [Option] { meal.more ?? [] }
    func basics(_ meal: Meal) -> [Option] { meal.basics ?? [] }

    func entries(meal index: Int) -> [Entry] {
        (day?.entries ?? []).filter { $0.mealIndex == index }
    }

    var extras: [Entry] { (day?.entries ?? []).filter { $0.mealIndex == nil } }

    func pick(meal index: Int) -> Entry? { entries(meal: index).first { $0.kind == .pick } }
    /// The option shown as picked: the one just tapped, else the one logged.
    func pickedOption(meal index: Int) -> String? {
        if let pending, pending.meal == index { return pending.optionID }
        return pick(meal: index)?.optionId
    }
    func custom(meal index: Int) -> Entry? { entries(meal: index).first { $0.kind == .custom } }
    func adjustments(meal index: Int) -> [Entry] { entries(meal: index).filter { $0.kind == .adjustment } }
    func isLogged(meal index: Int) -> Bool { !entries(meal: index).isEmpty }

    func loggedKcal(meal index: Int) -> Double { entries(meal: index).map(\.kcal).reduce(0, +) }

    func isYesterdayPick(meal index: Int, option: Option) -> Bool {
        (day?.yesterdayPicks ?? []).contains { $0.mealIndex == index && $0.optionId == option.id }
    }

    private func coreFoods(_ option: Option) -> [NutritionScaling.Food] {
        option.foods.map { .init(grams: $0.grams, protein: $0.per100.protein, carbs: $0.per100.carbs, fat: $0.per100.fat) }
    }

    private var mealBases: [Double] {
        meals.map { NutritionScaling.baseKcal(ofMeal: $0.options.map(coreFoods)) }
    }

    private var proteinBases: [Double] {
        meals.map { NutritionScaling.baseProtein(ofMeal: $0.options.map(coreFoods)) }
    }

    private var loggedSet: Set<Int> { Set(meals.indices.filter { isLogged(meal: $0) }) }

    /// The kcal an unlogged meal is sized to (nil without a target).
    func budget(meal index: Int) -> Double? {
        NutritionScaling.budget(
            index: index,
            target: targets?.kcal,
            eaten: totals?.kcal ?? 0,
            mealBases: mealBases,
            logged: loggedSet,
            resize: resize
        )
    }

    /// The protein an unlogged meal's protein foods are sized to (nil without a target, and
    /// for the pre-workout meal: its carbs never make room for protein).
    private func proteinBudget(meal index: Int) -> Double? {
        var preWorkout: [Int: Double] = [:]
        for i in meals.indices where meals[i].preWorkout == true {
            preWorkout[i] = proteinBases[i] * NutritionScaling.factor(budget: budget(meal: i), base: mealBases[i])
        }
        return NutritionScaling.proteinBudget(
            index: index,
            target: targets?.protein,
            eaten: totals?.protein ?? 0,
            mealBases: proteinBases,
            preWorkout: preWorkout,
            logged: loggedSet,
            resize: resize
        )
    }

    /// "Resized −14% for earlier meals", only while resizing is on and the meal is open.
    func resizePercent(meal index: Int) -> Int? {
        guard resize, !isLogged(meal: index), let target = targets?.kcal else { return nil }
        let initial = NutritionScaling.initialBudget(index: index, target: target, mealBases: mealBases)
        return NutritionScaling.resizePercent(budget: budget(meal: index), initial: initial)
    }

    /// The option's foods at the portion shown: a picked option as it was logged, the
    /// others of a logged meal at the logged size, an open meal's at its budget.
    func shownFoods(meal index: Int, option: Option) -> [ShownFood] {
        if let pick = pick(meal: index), pick.optionId == option.id {
            return pick.foods.enumerated().map { i, f in
                ShownFood(id: i, name: f.name, grams: f.grams ?? 0, unit: f.unit ?? "g",
                          macros: .init(kcal: f.kcal, protein: f.protein, carbs: f.carbs, fat: f.fat))
            }
        }
        let logged = isLogged(meal: index)
        let size = logged ? loggedKcal(meal: index) : budget(meal: index)
        let protein = logged ? entries(meal: index).map(\.protein).reduce(0, +) : proteinBudget(meal: index)
        let scaled = NutritionScaling.scaled(coreFoods(option), toKcal: size, protein: protein).foods
        return zip(option.foods, scaled).enumerated().map { i, pair in
            ShownFood(id: i, name: pair.0.name, grams: pair.1.grams, unit: pair.0.unit.rawValue,
                      macros: NutritionScaling.macros(of: pair.1))
        }
    }

    // MARK: Writing

    /// Left open past midnight: what's eaten now belongs to the new day.
    func moveToToday(_ client: IntentAPIClient) async {
        let today = DashboardLogic.todayDateString()
        guard date != today, !demoActive else { return }
        date = today
        day = nil
        expanded = []
        moreOpen = []
        basicsOpen = []
        toast = nil
        placedOnFirstMeal = false
        await load(client)
    }

    func load(_ client: IntentAPIClient) async {
        // Genie's example day is on screen: the real day comes back when it ends.
        guard !demoActive else { return }
        if waterLitres == nil, let profile = try? await client.api.getProfile().ok.body.json {
            waterLitres = WaterRecommendation.dailyLitres(weight: profile.weight, unit: profile.weightUnit,
                                                          trainingDaysPerWeek: profile.trainingDays)
        }
        do {
            let fetched = try await client.api.getNutritionDay(query: .init(date: date)).ok.body.json
            // The example day went up while this was in flight: it stays (endDemo puts
            // the real day back), or Genie's logs would land on the real meals.
            guard !demoActive else { return }
            day = fetched
            loadFailure = nil
            if !placedOnFirstMeal {
                placedOnFirstMeal = true
                // Open on the first meal not logged yet (people eat out of order, so it's only a start).
                currentMeal = meals.indices.first { !isLogged(meal: $0) } ?? 0
            }
        } catch {
            // Left mid-way: a cancelled read says nothing about the day.
            if Task.isCancelled { return }
            loadFailure = day == nil ? IntentFailure(error) : nil
        }
    }

    /// Tapping an option logs it; tapping the logged one again unlogs the meal.
    func tap(option: Option, meal index: Int, _ client: IntentAPIClient) async {
        // The example day is up: every write stays in the sandbox, never the API.
        if demoActive {
            demoTap(option: option, meal: index)
            return
        }
        guard !sending else { return }
        defer { pending = nil }
        if pick(meal: index)?.optionId == option.id {
            pending = (index, nil)
            await clear(meal: index, client)
            return
        }
        pending = (index, option.id)
        let foods = shownFoods(meal: index, option: option)
        let input = IntentSchemas.NutritionPickInput(
            date: date,
            mealIndex: index,
            optionId: option.id,
            foods: zip(option.foods, foods).map { .init(ingredientId: $0.0.ingredientId, grams: $0.1.grams) }
        )
        let logged = await run { try await client.api.pickNutritionOption(body: .json(input)).ok.body.json }
        if logged { Analytics.capture(.mealLogged(.picked)) }
    }

    func clear(meal index: Int, _ client: IntentAPIClient) async {
        if demoActive {
            demoClear(meal: index)
            return
        }
        await run { try await client.api.clearNutritionMeal(body: .json(.init(date: self.date, mealIndex: index))).ok.body.json }
    }

    /// Sends a typed or spoken note for the meal on screen. Returns false if it failed
    /// (the text stays in the box so nothing typed is lost).
    @discardableResult
    func dictate(_ text: String, _ client: IntentAPIClient) async -> Bool {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return false }
        if demoActive { return demoDictate(note, meal: currentMeal) }
        let input = IntentSchemas.NutritionDictationInput(date: date, mealIndex: currentMeal, text: InputRule.capUTF16(note, max: FieldLimits.maxDictation))
        let logged = await run {
            switch try await client.api.dictateNutrition(body: .json(input)) {
            case .ok(let ok): return try ok.body.json
            case .undocumented(let code, let payload):
                // 429 = an AI limit (SEC-3); its message goes in the toast below.
                throw await IntentAPIError.undocumented(statusCode: code, payload)
            default: throw IntentAPIError.http(statusCode: 0, message: nil)
            }
        }
        if logged { Analytics.capture(.mealLogged(.dictated)) }
        return logged
    }

    func undo(_ client: IntentAPIClient) async {
        guard let opId = toast?.opId else { return }
        if demoActive {
            toast = nil
            demoUndoLast()
            return
        }
        toast = nil
        do {
            day = try await client.api.undoNutritionOp(body: .json(.init(opId: opId))).ok.body.json
        } catch {
            toast = Toast(text: "Couldn't undo that. \(IntentFailure(error).short)", opId: nil)
        }
    }

    @discardableResult
    private func run(_ call: () async throws -> IntentSchemas.NutritionOpResult) async -> Bool {
        // Belt and braces: nothing reaches the server while the example day is up.
        guard !demoActive else { return false }
        sending = true
        defer { sending = false }
        do {
            let result = try await call()
            day = result.day
            toast = Toast(text: result.summary, opId: result.opId)
            return true
        } catch {
            let failure = IntentFailure(error)
            toast = Toast(text: failure.kind == .limit ? failure.short : "Couldn't log that. \(failure.short)", opId: nil)
            return false
        }
    }

    // MARK: Tour demo (sandbox)
    //
    // The navigation tour's Nutrition chapter has Genie log an example day. It runs on
    // a sample day (the bundled sample plan, with the user's own targets) held only in
    // memory, here: nothing is sent to the server or stored on the device. While it is
    // up, every write the screen can make (tap an option, clear a meal, dictate, undo)
    // is answered here instead of by the API, so Genie and the user go through the very
    // same paths and the result shows exactly as a real log would. `endDemo()` puts
    // the real day back as it was; a relaunch starts from the server's day anyway.

    private(set) var demoActive = false
    private var realDay: Day?
    private var realMeal = 0
    private var demoSeq = 0
    private var demoEntrySeq = 0

    /// The meals the example day shows: breakfast, lunch and dinner (else the first three).
    static func demoMeals(from source: [Meal]) -> [Meal] {
        let keep: [Meal.IconPayload] = [.breakfast, .lunch, .dinner]
        let meals = source.filter { keep.contains($0.icon) }
        return meals.count < 2 ? Array(source.prefix(3)) : meals
    }

    /// The names Genie's lines use, read off the example day `beginDemo` would put up:
    /// meal 1's first option, meal 2's first option and that option's first food. So
    /// the tour talks about the options actually on screen.
    func demoNames(sample: Day?) -> TourPlanner.NutritionNames {
        let source = (sample?.meals.isEmpty == false ? sample?.meals : day?.meals) ?? []
        let meals = Self.demoMeals(from: source)
        var names = TourPlanner.NutritionNames()
        if let first = meals.first?.options.first { names.firstOption = first.name }
        if meals.count > 1, let second = meals[1].options.first {
            names.secondOption = second.name
            if let food = second.foods.first { names.secondFood = Self.spoken(food) }
        }
        return names
    }

    /// "Chicken breast, raw" as Genie says it: "chicken breast".
    private static func spoken(_ food: IntentSchemas.NutritionLibraryFood) -> String {
        food.name.components(separatedBy: ",")[0]
    }

    /// Swaps in the example day: breakfast, lunch and dinner, nothing logged. Takes
    /// the sample plan's meals, else (no sample) the real day's own meals with nothing
    /// logged, so the demo can always run. False if there are no meals at all.
    @discardableResult
    func beginDemo(sample: Day?) -> Bool {
        guard !demoActive else { return true }
        let source: [Meal]
        if let sample, !sample.meals.isEmpty {
            source = sample.meals
        } else {
            source = day?.meals ?? []
        }
        var demoMeals = Self.demoMeals(from: source)
        guard !demoMeals.isEmpty else { return false }
        for i in demoMeals.indices {
            demoMeals[i].index = i
            // Genie only needs the three: nothing extra between them and the dictation box.
            demoMeals[i].more = nil
            demoMeals[i].basics = nil
        }

        realDay = day
        realMeal = currentMeal
        demoActive = true
        demoSeq = 0
        demoEntrySeq = 0
        day = Day(date: date, targets: day?.targets ?? sample?.targets, meals: demoMeals, entries: [],
                  yesterdayPicks: [], totals: .init(kcal: 0, protein: 0, carbs: 0, fat: 0))
        currentMeal = 0
        expanded = []
        bandOpen = false
        toast = nil
        return true
    }

    /// The example day's meal with `icon` (breakfast, lunch, dinner), else `fallback`
    /// clamped to the meals there are.
    func demoMealIndex(_ icon: Meal.IconPayload, fallback: Int) -> Int {
        if let i = meals.firstIndex(where: { $0.icon == icon }) { return i }
        return min(max(0, fallback), max(0, meals.count - 1))
    }

    /// The option of `meal` called `name` (else its first), for the demo's script.
    func demoOption(meal index: Int, named name: String) -> Option? {
        guard meals.indices.contains(index) else { return nil }
        let meal = meals[index]
        return meal.options.first { $0.name == name } ?? meal.options.first
    }

    /// An option tapped on the example day: logs it (in place of whatever the meal
    /// had), or unlogs the meal if it was the one logged, as the server would.
    func demoTap(option: Option, meal index: Int) {
        guard demoActive else { return }
        if pick(meal: index)?.optionId == option.id {
            demoClear(meal: index)
        } else {
            demoPick(meal: index, option: option)
        }
    }

    /// Logs an option as a pick, sized as it is on screen.
    func demoPick(meal index: Int, option: Option) {
        guard demoActive, meals.indices.contains(index) else { return }
        let opId = nextDemoOp()
        addDemo([pickEntry(meal: index, option: option, opId: opId, estimated: false)], replacingMeal: index,
                toast: "\(option.name) logged", opId: opId)
    }

    /// Clears a meal of the example day (the option tapped again, or a dictated meal's
    /// "Back to the options").
    func demoClear(meal index: Int) {
        guard demoActive, var current = day else { return }
        current.entries.removeAll { $0.mealIndex == index }
        current.totals = Self.sum(current.entries)
        day = current
        expanded = []
        let label = meals.indices.contains(index) ? meals[index].label : "Meal"
        toast = Toast(text: "\(label) cleared", opId: nil, confirmation: true)
    }

    /// What the dictation endpoint would make of a note on the example day, logged on
    /// `meal` (the one on screen): "kebab and fries" replaces the meal with a dictated
    /// one, "half the chicken and a Coke" keeps the option with two changes, anything
    /// else becomes a dictated meal with a rough estimate. Returns false only when the
    /// example day isn't up.
    @discardableResult
    func demoDictate(_ text: String, meal index: Int) -> Bool {
        guard demoActive, meals.indices.contains(index) else { return false }
        let said = text.lowercased()
        if said.contains("kebab") {
            demoCustom(meal: index, label: "Kebab and fries",
                       macros: .init(kcal: 1050, protein: 45, carbs: 95, fat: 52))
        } else if said.contains("half") || said.contains("coke") {
            let picked = pick(meal: index).flatMap { p in meals[index].options.first { $0.id == p.optionId } }
            guard let option = picked ?? demoOption(meal: index, named: "Chicken and rice") else {
                demoCustom(meal: index, label: Self.title(text), macros: .init(kcal: 600, protein: 35, carbs: 60, fat: 20))
                return true
            }
            demoAdjust(meal: index, option: option, addsCoke: said.contains("coke"))
        } else {
            demoCustom(meal: index, label: Self.title(text), macros: .init(kcal: 600, protein: 35, carbs: 60, fat: 20))
        }
        return true
    }

    /// "Only had half the chicken and a Coke": the option picked, half its first
    /// food taken off, a Coke added (as the dictation endpoint would answer).
    func demoAdjust(meal index: Int, option: Option, addsCoke: Bool = false) {
        guard demoActive, meals.indices.contains(index) else { return }
        let opId = nextDemoOp()
        var entries = [pickEntry(meal: index, option: option, opId: opId, estimated: true)]
        let main = shownFoods(meal: index, option: option).first
        let name = (option.foods.first.map(Self.spoken) ?? "").lowercased()
        if let main {
            let half = main.macros
            entries.append(Entry(
                id: nextEntryID(), mealIndex: index, kind: .adjustment, label: "Half the \(name)",
                foods: [], kcal: -half.kcal / 2, protein: -half.protein / 2, carbs: -half.carbs / 2, fat: -half.fat / 2,
                estimated: true, opId: opId, createdAt: ""))
        }
        if addsCoke {
            entries.append(Entry(
                id: nextEntryID(), mealIndex: index, kind: .adjustment, label: "Coke, 330 ml",
                foods: [], kcal: 139, protein: 0, carbs: 35, fat: 0, estimated: true, opId: opId, createdAt: ""))
        }
        let half = main.map { _ in "half the \(name)" } ?? "a smaller portion"
        addDemo(entries, replacingMeal: index,
                toast: "\(meals[index].label) updated: \(half)\(addsCoke ? ", plus a Coke" : "")", opId: opId)
    }

    /// A dictated meal in place of the options, with the AI's estimate.
    func demoCustom(meal index: Int, label: String, macros: NutritionScaling.Macros) {
        guard demoActive, meals.indices.contains(index) else { return }
        let opId = nextDemoOp()
        let entry = Entry(
            id: nextEntryID(), mealIndex: index, kind: .custom, label: label,
            foods: [], kcal: macros.kcal, protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
            estimated: true, opId: opId, createdAt: "")
        addDemo([entry], replacingMeal: index, toast: "\(label) logged", opId: opId)
    }

    /// Takes off the latest demo log (all its entries). Returns the meal it was on.
    @discardableResult
    func demoUndoLast() -> Int? {
        guard demoActive, var current = day, let last = current.entries.last else { return nil }
        current.entries.removeAll { $0.opId == last.opId }
        current.totals = Self.sum(current.entries)
        day = current
        expanded = []
        return last.mealIndex
    }

    /// Whether the example day still has logs on it.
    var demoHasEntries: Bool { demoActive && !(day?.entries.isEmpty ?? true) }

    /// Puts the real day back as it was. `announce` shows "Example cleared". Safe to
    /// call any number of times, from anywhere (tour end, skip, the screen leaving).
    func endDemo(announce: Bool) {
        guard demoActive else { return }
        demoActive = false
        day = realDay
        realDay = nil
        demoSeq = 0
        demoEntrySeq = 0
        currentMeal = min(realMeal, max(0, meals.count - 1))
        expanded = []
        bandOpen = false
        toast = announce ? Toast(text: "Example cleared", opId: nil, confirmation: true) : nil
    }

    private func pickEntry(meal index: Int, option: Option, opId: String, estimated: Bool) -> Entry {
        let foods = shownFoods(meal: index, option: option)
        return Entry(
            id: nextEntryID(), mealIndex: index, kind: .pick, optionId: option.id, label: option.name,
            foods: foods.map { IntentSchemas.NutritionEntryFood(name: $0.name, grams: $0.grams, unit: $0.unit, kcal: $0.macros.kcal,
                                     protein: $0.macros.protein, carbs: $0.macros.carbs, fat: $0.macros.fat) },
            kcal: foods.map(\.macros.kcal).reduce(0, +), protein: foods.map(\.macros.protein).reduce(0, +),
            carbs: foods.map(\.macros.carbs).reduce(0, +), fat: foods.map(\.macros.fat).reduce(0, +),
            estimated: estimated, opId: opId, createdAt: "")
    }

    private func nextDemoOp() -> String {
        demoSeq += 1
        return "tour-demo-\(demoSeq)"
    }

    /// Negative, so an example entry can never share an id with a real one.
    private func nextEntryID() -> Int {
        demoEntrySeq -= 1
        return demoEntrySeq
    }

    /// One demo op: the meal's old entries go (a meal holds one log at a time), the
    /// new ones go on, totals are summed again, and the toast says what happened.
    private func addDemo(_ entries: [Entry], replacingMeal index: Int?, toast text: String, opId: String) {
        guard demoActive, var current = day else { return }
        if let index { current.entries.removeAll { $0.mealIndex == index } }
        current.entries.append(contentsOf: entries)
        current.totals = Self.sum(current.entries)
        day = current
        toast = Toast(text: text, opId: opId)
    }

    /// A short title for a dictated note ("Had a burrito" → "Had a burrito").
    private static func title(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let short = trimmed.count > 32 ? String(trimmed.prefix(31)) + "…" : trimmed
        return short.prefix(1).uppercased() + short.dropFirst()
    }

    private static func sum(_ entries: [Entry]) -> IntentSchemas.NutritionMacros {
        .init(kcal: entries.map(\.kcal).reduce(0, +), protein: entries.map(\.protein).reduce(0, +),
              carbs: entries.map(\.carbs).reduce(0, +), fat: entries.map(\.fat).reduce(0, +))
    }
}

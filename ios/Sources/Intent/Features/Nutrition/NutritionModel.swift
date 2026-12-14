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
    private(set) var loadFailed = false
    /// Recommended litres of water a day, from the profile (nil without a body weight).
    private(set) var waterLitres: Double?
    private(set) var sending = false
    var currentMeal = 0
    var bandOpen = false
    var expanded: Set<String> = []
    var toast: Toast?
    /// "Resize remaining meals" (on by default). A device setting for now.
    var resize: Bool {
        didSet { UserDefaults.standard.set(resize, forKey: Self.resizeKey) }
    }

    let date: String
    private var placedOnFirstMeal = false

    init(date: String = DashboardLogic.todayDateString()) {
        self.date = date
        resize = UserDefaults.standard.object(forKey: Self.resizeKey) as? Bool ?? true
    }

    // MARK: Reading the day

    var meals: [Meal] { day?.meals ?? [] }
    var targets: IntentSchemas.NutritionMacros? { day?.targets }
    var totals: IntentSchemas.NutritionMacros? { day?.totals }

    func entries(meal index: Int) -> [Entry] {
        (day?.entries ?? []).filter { $0.mealIndex == index }
    }

    var extras: [Entry] { (day?.entries ?? []).filter { $0.mealIndex == nil } }

    func pick(meal index: Int) -> Entry? { entries(meal: index).first { $0.kind == .pick } }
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

    private var loggedSet: Set<Int> { Set(meals.indices.filter { isLogged(meal: $0) }) }

    /// The kcal an unlogged meal is sized to (nil without a target).
    func budget(meal index: Int) -> Double? {
        NutritionScaling.budget(
            index: index,
            targetKcal: targets?.kcal,
            eatenKcal: totals?.kcal ?? 0,
            mealBases: mealBases,
            logged: loggedSet,
            resize: resize
        )
    }

    /// "Resized −14% for earlier meals", only while resizing is on and the meal is open.
    func resizePercent(meal index: Int) -> Int? {
        guard resize, !isLogged(meal: index), let target = targets?.kcal else { return nil }
        let initial = NutritionScaling.initialBudget(index: index, targetKcal: target, mealBases: mealBases)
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
        let size = isLogged(meal: index) ? loggedKcal(meal: index) : budget(meal: index)
        let scaled = NutritionScaling.scaled(coreFoods(option), toKcal: size).foods
        return zip(option.foods, scaled).enumerated().map { i, pair in
            ShownFood(id: i, name: pair.0.name, grams: pair.1.grams, unit: pair.0.unit.rawValue,
                      macros: NutritionScaling.macros(of: pair.1))
        }
    }

    // MARK: Writing

    func load(_ client: IntentAPIClient) async {
        // Genie's example day is on screen: the real day comes back when it ends.
        guard !demoActive else { return }
        if waterLitres == nil, let profile = try? await client.api.getProfile().ok.body.json {
            waterLitres = WaterRecommendation.dailyLitres(weight: profile.weight, unit: profile.weightUnit,
                                                          trainingDaysPerWeek: profile.trainingDays)
        }
        do {
            day = try await client.api.getNutritionDay(query: .init(date: date)).ok.body.json
            loadFailed = false
            if !placedOnFirstMeal {
                placedOnFirstMeal = true
                // Open on the first meal not logged yet (people eat out of order, so it's only a start).
                currentMeal = meals.indices.first { !isLogged(meal: $0) } ?? 0
            }
        } catch {
            loadFailed = day == nil
        }
    }

    /// Tapping an option logs it; tapping the logged one again unlogs the meal.
    func tap(option: Option, meal index: Int, _ client: IntentAPIClient) async {
        if pick(meal: index)?.optionId == option.id {
            await clear(meal: index, client)
            return
        }
        let foods = shownFoods(meal: index, option: option)
        let input = IntentSchemas.NutritionPickInput(
            date: date,
            mealIndex: index,
            optionId: option.id,
            foods: zip(option.foods, foods).map { .init(ingredientId: $0.0.ingredientId, grams: $0.1.grams) }
        )
        await run { try await client.api.pickNutritionOption(body: .json(input)).ok.body.json }
    }

    func clear(meal index: Int, _ client: IntentAPIClient) async {
        await run { try await client.api.clearNutritionMeal(body: .json(.init(date: self.date, mealIndex: index))).ok.body.json }
    }

    /// Sends a typed or spoken note for the meal on screen. Returns false if it failed
    /// (the text stays in the box so nothing typed is lost).
    @discardableResult
    func dictate(_ text: String, _ client: IntentAPIClient) async -> Bool {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return false }
        let input = IntentSchemas.NutritionDictationInput(date: date, mealIndex: currentMeal, text: String(note.prefix(300)))
        return await run { try await client.api.dictateNutrition(body: .json(input)).ok.body.json }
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
            toast = Toast(text: "Couldn't undo that", opId: nil)
        }
    }

    @discardableResult
    private func run(_ call: () async throws -> IntentSchemas.NutritionOpResult) async -> Bool {
        sending = true
        defer { sending = false }
        do {
            let result = try await call()
            day = result.day
            toast = Toast(text: result.summary, opId: result.opId)
            return true
        } catch {
            toast = Toast(text: "Couldn't log that. Try again.", opId: nil)
            return false
        }
    }

    // MARK: Tour demo (sandbox)
    //
    // The navigation tour's Nutrition chapter has Genie log an example day. It runs on
    // a sample day (the bundled sample plan, with the user's own targets) held only
    // here: nothing is sent to the server, and `endDemo()` puts the real day back
    // exactly as it was.

    private(set) var demoActive = false
    private var realDay: Day?
    private var realMeal = 0
    private var demoSeq = 0

    /// Swaps in the sample day: breakfast, lunch and dinner, nothing logged.
    func beginDemo(sample: Day) {
        guard !demoActive else { return }
        realDay = day
        realMeal = currentMeal
        demoActive = true
        demoSeq = 0
        let keep: [IntentSchemas.NutritionMeal.IconPayload] = [.breakfast, .lunch, .dinner]
        var meals = sample.meals.filter { keep.contains($0.icon) }
        for i in meals.indices { meals[i].index = i }
        day = Day(date: date, targets: day?.targets ?? sample.targets, meals: meals, entries: [],
                  yesterdayPicks: [], totals: .init(kcal: 0, protein: 0, carbs: 0, fat: 0))
        currentMeal = 0
        expanded = []
        toast = nil
    }

    /// The option of `meal` called `name` (else its first), for the demo's script.
    func demoOption(meal index: Int, named name: String) -> Option? {
        guard meals.indices.contains(index) else { return nil }
        let meal = meals[index]
        return meal.options.first { $0.name == name } ?? meal.options.first
    }

    /// Logs an option as a pick, sized as it is on screen.
    func demoPick(meal index: Int, option: Option) {
        let foods = shownFoods(meal: index, option: option)
        let opId = nextDemoOp()
        let entry = Entry(
            id: -demoSeq, mealIndex: index, kind: .pick, optionId: option.id, label: option.name,
            foods: foods.map { IntentSchemas.NutritionEntryFood(name: $0.name, grams: $0.grams, unit: $0.unit, kcal: $0.macros.kcal,
                                     protein: $0.macros.protein, carbs: $0.macros.carbs, fat: $0.macros.fat) },
            kcal: foods.map(\.macros.kcal).reduce(0, +), protein: foods.map(\.macros.protein).reduce(0, +),
            carbs: foods.map(\.macros.carbs).reduce(0, +), fat: foods.map(\.macros.fat).reduce(0, +),
            estimated: false, opId: opId, createdAt: "")
        addDemo([entry], toast: "\(option.name) logged", opId: opId)
    }

    /// "Only had half the chicken and a Coke": the option picked, half its first
    /// food taken off, a Coke added (as the dictation endpoint would answer).
    func demoAdjust(meal index: Int, option: Option) {
        let foods = shownFoods(meal: index, option: option)
        let opId = nextDemoOp()
        var entries: [Entry] = []
        let pickKcal = foods.map(\.macros.kcal).reduce(0, +)
        entries.append(Entry(
            id: -demoSeq * 10, mealIndex: index, kind: .pick, optionId: option.id, label: option.name,
            foods: foods.map { IntentSchemas.NutritionEntryFood(name: $0.name, grams: $0.grams, unit: $0.unit, kcal: $0.macros.kcal,
                                     protein: $0.macros.protein, carbs: $0.macros.carbs, fat: $0.macros.fat) },
            kcal: pickKcal, protein: foods.map(\.macros.protein).reduce(0, +),
            carbs: foods.map(\.macros.carbs).reduce(0, +), fat: foods.map(\.macros.fat).reduce(0, +),
            estimated: true, opId: opId, createdAt: ""))
        if let main = foods.first {
            let half = main.macros
            entries.append(Entry(
                id: -demoSeq * 10 - 1, mealIndex: index, kind: .adjustment, label: "Half the \(main.name.lowercased())",
                foods: [], kcal: -half.kcal / 2, protein: -half.protein / 2, carbs: -half.carbs / 2, fat: -half.fat / 2,
                estimated: true, opId: opId, createdAt: ""))
        }
        entries.append(Entry(
            id: -demoSeq * 10 - 2, mealIndex: index, kind: .adjustment, label: "Coke, 330 ml",
            foods: [], kcal: 139, protein: 0, carbs: 35, fat: 0, estimated: true, opId: opId, createdAt: ""))
        addDemo(entries, toast: "Lunch updated: half the chicken, plus a Coke", opId: opId)
    }

    /// "Had a kebab and fries instead": a dictated meal in place of the options.
    func demoCustom(meal index: Int) {
        let opId = nextDemoOp()
        let entry = Entry(
            id: -demoSeq, mealIndex: index, kind: .custom, label: "Kebab & fries",
            foods: [], kcal: 1050, protein: 45, carbs: 95, fat: 52, estimated: true, opId: opId, createdAt: "")
        addDemo([entry], toast: "Kebab & fries logged", opId: opId)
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

    /// Puts the real day back as it was. `announce` shows "Example cleared".
    func endDemo(announce: Bool) {
        guard demoActive else { return }
        demoActive = false
        day = realDay
        realDay = nil
        currentMeal = min(realMeal, max(0, meals.count - 1))
        expanded = []
        toast = announce ? Toast(text: "Example cleared", opId: nil, confirmation: true) : nil
    }

    private func nextDemoOp() -> String {
        demoSeq += 1
        return "tour-demo-\(demoSeq)"
    }

    private func addDemo(_ entries: [Entry], toast text: String, opId: String) {
        guard demoActive, var current = day else { return }
        current.entries.append(contentsOf: entries)
        current.totals = Self.sum(current.entries)
        day = current
        toast = Toast(text: text, opId: opId)
    }

    private static func sum(_ entries: [Entry]) -> IntentSchemas.NutritionMacros {
        .init(kcal: entries.map(\.kcal).reduce(0, +), protein: entries.map(\.protein).reduce(0, +),
              carbs: entries.map(\.carbs).reduce(0, +), fat: entries.map(\.fat).reduce(0, +))
    }
}

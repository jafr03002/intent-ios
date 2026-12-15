import Foundation

/// What the first-visit navigation tour knows about the user, gathered by the
/// dashboard from the profile, the program and its schedule.
public struct TourContext: Equatable, Sendable {
    public enum Mode: String, Sendable { case ai, independent }

    public var mode: Mode
    public var hasProgram: Bool
    public var isCalibrating: Bool
    /// Today resolves to a program day (not a rest day). False without a program.
    public var todayIsTraining: Bool
    /// The next date with a session after today, if known.
    public var nextSessionDate: Date?
    public var firstName: String?
    /// "Today", for telling a next session tomorrow from one later in the week.
    public var now: Date
    /// Today's session ("Upper A") on a training day.
    public var todayLabel: String?
    /// The next session's name ("Lower A") on a rest day.
    public var nextSessionLabel: String?

    public init(
        mode: Mode,
        hasProgram: Bool,
        isCalibrating: Bool,
        todayIsTraining: Bool,
        nextSessionDate: Date? = nil,
        firstName: String? = nil,
        now: Date = Date(),
        todayLabel: String? = nil,
        nextSessionLabel: String? = nil
    ) {
        self.mode = mode
        self.hasProgram = hasProgram
        self.isCalibrating = isCalibrating
        self.todayIsTraining = todayIsTraining
        self.nextSessionDate = nextSessionDate
        self.firstName = firstName
        self.now = now
        self.todayLabel = todayLabel
        self.nextSessionLabel = nextSessionLabel
    }
}

/// One tour step. `anchor` is the raw value of `IntentDesign.TourAnchorID`
/// (IntentCore stays UI-free); nil means a centred Genie card.
public struct TourStep: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        /// Spotlight + bubble with a Next button.
        case info
        /// Centred card, no spotlight.
        case center
        /// The user taps the highlighted tab to continue; the tour carries on in the
        /// tab it opens (the next chapter), or ends if there is none.
        case handOff
        /// The user taps the real highlighted element (no Next); the screen that owns
        /// it moves the tour on once its change has happened.
        case action
        /// Next, or tap the highlighted element for a detour (the tour hides until the
        /// user comes back).
        case optionalAction
        /// Genie is doing something on screen: no Next until the screen says it's done.
        case demo
    }

    public var id: String
    public var kind: Kind
    public var anchor: String?
    public var text: String

    public init(id: String, kind: Kind, anchor: String?, text: String) {
        self.id = id
        self.kind = kind
        self.anchor = anchor
        self.text = text
    }
}

/// The three chapters of the first-visit tour. Home runs first; its last step hands
/// off to the Program tab, which runs the Program chapter, whose last step hands off
/// to Nutrition. Skipping anywhere ends the whole tour.
public enum TourChapter: String, Sendable, CaseIterable {
    case home, program, nutrition
}

/// Builds the adaptive first-visit tour.
///
/// Home: `intro` → `today` → `dailyCheckin` (AI) → `goalProgress` → `programTab` (with a program).
/// Program: `programOverview` → `exerciseList` → `startWorkout` → `progressButton` → `nutritionTab`.
/// Nutrition: its own intro, the calorie card, the meals, then Genie's demo day.
///
/// Anchor strings are `TourAnchorID` raw values. The overlay drops any info step
/// whose anchor isn't on the page, so planning one here is never a dead end.
public enum TourPlanner {
    /// `TourAnchorID` raw values (IntentCore can't import IntentDesign).
    public enum Anchor {
        public static let todayHero = "todayHero"
        public static let weekStrip = "weekStrip"
        public static let dailyCheckin = "dailyCheckin"
        public static let goalProgress = "goalProgress"
        public static let programTab = "programTab"
        public static let dayPills = "dayPills"
        public static let exerciseList = "exerciseList"
        public static let progressButton = "progressButton"
        public static let nutritionTab = "nutritionTab"
        public static let caloriesCard = "caloriesCard"
        public static let nutritionMeals = "nutritionMeals"
        public static let nutritionFirstOption = "nutritionFirstOption"
        public static let nutritionDictation = "nutritionDictation"
        public static let nutritionOptions = "nutritionOptions"
        public static let dashboardTop = "dashboardTop"
        public static let programHero = "programHero"
    }

    /// Home's longest chapter (intro + four).
    public static let maxSteps = 5

    // MARK: Home

    /// The Home chapter (kept as `steps(for:)` for the existing callers).
    public static func steps(for context: TourContext, calendar: Calendar = .current) -> [TourStep] {
        homeSteps(for: context, calendar: calendar)
    }

    public static func homeSteps(for context: TourContext, calendar: Calendar = .current) -> [TourStep] {
        var steps: [TourStep] = []

        steps.append(TourStep(id: "intro", kind: .center, anchor: nil, text: introText(context)))
        steps.append(todayStep(context, calendar: calendar))

        if context.mode == .ai {
            steps.append(TourStep(
                id: "dailyCheckin", kind: .info, anchor: Anchor.dailyCheckin,
                text: "Log your weight and steps here each day. I'll use them to fine-tune your plan."
            ))
        }

        steps.append(TourStep(
            id: "goalProgress", kind: .info, anchor: Anchor.goalProgress,
            text: "Here you can see your progress toward your goal. Watch it fill up week by week."
        ))

        if context.hasProgram {
            steps.append(TourStep(
                id: "programTab", kind: .handOff, anchor: Anchor.programTab,
                text: context.mode == .ai
                    ? "Here's the program I built for you. Start workouts and see your full plan here."
                    : "Your program lives here. Tap to have a look."
            ))
        }
        return steps
    }

    static func introText(_ context: TourContext) -> String {
        if context.mode == .independent { return "You're set up. Quick look around?" }
        if context.isCalibrating { return "I've set up your first week. Quick look around?" }
        // AI without a program yet: nothing's been built, so don't claim a plan.
        if !context.hasProgram { return "You're set up. Quick look around?" }
        return "Your plan is set up. Quick look around?"
    }

    /// The first counted Home step: the whole top block (the "Full month" row, the
    /// week, the greeting and today's hero) in one spotlight, plus a line about today.
    static func todayStep(_ context: TourContext, calendar: Calendar) -> TourStep {
        var text = "Here's your dashboard with the general details."
        if context.hasProgram && context.todayIsTraining {
            if let label = context.todayLabel?.trimmingCharacters(in: .whitespaces), !label.isEmpty {
                text += " Today it's \(label)."
            }
        } else if context.hasProgram {
            text += " Today's a rest day."
            let when = nextSessionPhrase(context, calendar: calendar)
            if let label = context.nextSessionLabel?.trimmingCharacters(in: .whitespaces), !label.isEmpty, let when {
                text += " Next up: \(label), \(when)."
            } else if let when {
                text += " Your next session is \(when)."
            }
        } else {
            text += context.mode == .independent
                ? " Your plan shows up here once you set it up."
                : " Your program shows up here once I've built it."
        }
        return TourStep(id: "today", kind: .info, anchor: Anchor.dashboardTop, text: text)
    }

    /// "tomorrow", a weekday name ("Thursday"), or nil when unknown or not after today.
    /// Compares calendar days in `calendar`'s time zone, not 24-hour spans.
    static func nextSessionPhrase(_ context: TourContext, calendar: Calendar) -> String? {
        guard let next = context.nextSessionDate else { return nil }
        let today = calendar.startOfDay(for: context.now)
        let day = calendar.startOfDay(for: next)
        guard let diff = calendar.dateComponents([.day], from: today, to: day).day, diff >= 1 else { return nil }
        if diff == 1 { return "tomorrow" }
        var cal = calendar
        if cal.locale == nil { cal.locale = Locale(identifier: "en_US_POSIX") }
        let weekday = cal.component(.weekday, from: next)
        let symbols = cal.weekdaySymbols
        guard (1...symbols.count).contains(weekday) else { return nil }
        return symbols[weekday - 1]
    }

    // MARK: Program

    /// The Program chapter, run on the Program tab after Home's hand-off.
    public static func programSteps(mode: TourContext.Mode) -> [TourStep] {
        [
            TourStep(id: "programOverview", kind: .center, anchor: nil,
                     text: "This is your program page: your training days, every exercise, and your progress, all in one place."),
            // Whatever day is already selected; no tap needed.
            TourStep(id: "exerciseList", kind: .info, anchor: Anchor.exerciseList,
                     text: "Here you can see the exercises for each day, with your sets and reps."),
            TourStep(id: "startWorkout", kind: .info, anchor: Anchor.programHero,
                     text: "When you're at the gym and ready for a session, start your workout from here. The list below is just for looking."),
            TourStep(id: "progressButton", kind: .optionalAction, anchor: Anchor.progressButton,
                     text: "Your progress charts live here. Have a peek, or carry on."),
            TourStep(id: "nutritionTab", kind: .handOff, anchor: Anchor.nutritionTab,
                     text: "Next up: your meals. Tap Nutrition."),
        ]
    }

    // MARK: Nutrition

    /// Step ids the Nutrition screen choreographs (Genie's demo day).
    public enum NutritionStep {
        public static let intro = "nutritionIntro"
        public static let calories = "nutritionCalories"
        public static let macros = "nutritionMacros"
        public static let meals = "nutritionMeals"
        public static let demoIntro = "demoIntro"
        public static let demoBreakfast = "demoBreakfast"
        public static let demoNextMeal = "demoNextMeal"
        public static let demoLunch = "demoLunch"
        public static let demoLunchResult = "demoLunchResult"
        public static let demoToDinner = "demoToDinner"
        public static let demoDinner = "demoDinner"
        public static let demoDinnerResult = "demoDinnerResult"
        public static let demoDayTotal = "demoDayTotal"
        public static let demoReset = "demoReset"
    }

    /// The Nutrition chapter: what the page is for (the calorie card, the meal
    /// options), then Genie logs an example day in a sandbox, never the user's real
    /// log, tapping everything itself at a pace the user can follow, and clears it.
    ///
    /// `demo` steps show Next once Genie is done; the ones that end on a dictation
    /// move on by themselves to an `info` step that shows the result and waits.
    /// The example day's names Genie talks about, read off the meals on screen so the
    /// lines match whatever options the day has (defaults: the app's sample day).
    public struct NutritionNames: Equatable, Sendable {
        /// Meal 1's first option, the one Genie logs as it is.
        public var firstOption: String
        /// Meal 2's first option, the one Genie logs with a change.
        public var secondOption: String
        /// The first food of `secondOption`, the one Genie only had half of.
        public var secondFood: String

        public init(firstOption: String = "Oats and berries", secondOption: String = "Chicken and rice",
                    secondFood: String = "chicken") {
            self.firstOption = firstOption
            self.secondOption = secondOption
            self.secondFood = secondFood
        }
    }

    public static func nutritionSteps(names: NutritionNames = NutritionNames()) -> [TourStep] {
        typealias S = NutritionStep
        let first = names.firstOption, second = names.secondOption
        let food = names.secondFood.lowercased()
        return [
            TourStep(id: S.intro, kind: .center, anchor: nil,
                     text: "Here's the Nutrition page. This is where you'll keep track of what you eat."),
            TourStep(id: S.calories, kind: .action, anchor: Anchor.caloriesCard,
                     text: "These are today's calories: what you've eaten and what's left. Tap the card to see the details."),
            TourStep(id: S.macros, kind: .info, anchor: Anchor.caloriesCard,
                     text: "And here are your macros: protein, carbs and fat for the day."),
            TourStep(id: S.meals, kind: .info, anchor: Anchor.nutritionOptions,
                     text: "These are the meals I've lined up for you, with a few options for each. No need to do anything now. Just pop back here after you've eaten."),
            TourStep(id: S.demoIntro, kind: .info, anchor: Anchor.nutritionMeals,
                     text: "Let me show you how I'd log a meal, so you get the idea. I'll use an example day, so your own log stays untouched."),
            TourStep(id: S.demoBreakfast, kind: .demo, anchor: Anchor.nutritionMeals,
                     text: "Say I'd like to have \(first) for meal 1. I'll open it to see what's in it, then tap it to log it."),
            TourStep(id: S.demoNextMeal, kind: .demo, anchor: Anchor.nutritionMeals,
                     text: "Done! On to meal 2."),
            TourStep(id: S.demoLunch, kind: .demo, anchor: Anchor.nutritionDictation,
                     text: "I had \(second) here too, but only half the \(food). So I pick it, then tell you what was different down here."),
            TourStep(id: S.demoLunchResult, kind: .info, anchor: Anchor.nutritionMeals,
                     text: "There it is: \(second), with half the \(food) taken off."),
            TourStep(id: S.demoToDinner, kind: .demo, anchor: Anchor.nutritionMeals,
                     text: "Done! On to meal 3. Sometimes life happens, and tonight I went off-plan."),
            TourStep(id: S.demoDinner, kind: .demo, anchor: Anchor.nutritionDictation,
                     text: "None of the options fit, so I'll just say what I had."),
            TourStep(id: S.demoDinnerResult, kind: .info, anchor: Anchor.nutritionMeals,
                     text: "Kebab and fries, logged on dinner with its calories. Whatever you eat, just tell me."),
            TourStep(id: S.demoDayTotal, kind: .demo, anchor: Anchor.caloriesCard,
                     text: "And here's my whole day added up: calories, protein, carbs and fat, kebab included."),
            TourStep(id: S.demoReset, kind: .demo, anchor: Anchor.nutritionMeals,
                     text: "That was just my example. I'm clearing it now, so your own log starts empty."),
        ]
    }
}

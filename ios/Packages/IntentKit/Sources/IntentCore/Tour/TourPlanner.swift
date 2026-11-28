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

    public init(
        mode: Mode,
        hasProgram: Bool,
        isCalibrating: Bool,
        todayIsTraining: Bool,
        nextSessionDate: Date? = nil,
        firstName: String? = nil,
        now: Date = Date()
    ) {
        self.mode = mode
        self.hasProgram = hasProgram
        self.isCalibrating = isCalibrating
        self.todayIsTraining = todayIsTraining
        self.nextSessionDate = nextSessionDate
        self.firstName = firstName
        self.now = now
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
        /// The user taps the real highlighted element to continue (ends the tour).
        case handOff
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

/// Builds the adaptive first-visit tour (at most 5 steps):
///
/// 1. `intro`        centred card; tone set by mode / calibration.
/// 2. `today`        today's session, the rest day + next session, or the build shortcut.
/// 3. `dailyCheckin` AI mode only.
/// 4. `calibration`  calibration only: what this week is.
/// 5. `programTab`   hand-off to the Program tab, only with a program.
///
/// Anchor strings are `TourAnchorID` raw values. The overlay drops any step
/// whose anchor isn't on screen, so planning one here is never a dead end.
public enum TourPlanner {
    public static let maxSteps = 5

    /// `TourAnchorID` raw values (IntentCore can't import IntentDesign).
    public enum Anchor {
        public static let todayHero = "todayHero"
        public static let weekStrip = "weekStrip"
        public static let dailyCheckin = "dailyCheckin"
        public static let programTab = "programTab"
    }

    public static func steps(for context: TourContext, calendar: Calendar = .current) -> [TourStep] {
        var steps: [TourStep] = []

        steps.append(TourStep(id: "intro", kind: .center, anchor: nil, text: introText(context)))
        steps.append(todayStep(context, calendar: calendar))

        if context.mode == .ai {
            steps.append(TourStep(
                id: "dailyCheckin", kind: .info, anchor: Anchor.dailyCheckin,
                text: "One tap a day keeps your plan tuned to you."
            ))
        }

        if context.isCalibrating {
            steps.append(TourStep(
                id: "calibration", kind: .center, anchor: nil,
                text: "This week I'm just watching how you train. I'll prep a quick briefing before each session, and after a week you can ask me for your review."
            ))
        }

        if context.hasProgram {
            steps.append(TourStep(
                id: "programTab", kind: .handOff, anchor: Anchor.programTab,
                text: "Your whole week lives here. Tap to have a look."
            ))
        }

        return Array(steps.prefix(maxSteps))
    }

    static func introText(_ context: TourContext) -> String {
        if context.mode == .independent { return "You're set up. Quick look around?" }
        if context.isCalibrating { return "I've set up your first week. Quick look around?" }
        // AI without a program yet: nothing's been built, so don't claim a plan.
        if !context.hasProgram { return "You're set up. Quick look around?" }
        return "Your plan is set up. Quick look around?"
    }

    static func todayStep(_ context: TourContext, calendar: Calendar) -> TourStep {
        if context.hasProgram && context.todayIsTraining {
            return TourStep(
                id: "today", kind: .info, anchor: Anchor.todayHero,
                text: "Today's session is ready. Tap Start when you're at the gym."
            )
        }
        if context.hasProgram {
            var text = "Today's a rest day."
            if let next = nextSessionPhrase(context, calendar: calendar) {
                text += " Your next session is \(next)."
            }
            return TourStep(id: "today", kind: .info, anchor: Anchor.weekStrip, text: text)
        }
        let text = context.mode == .independent
            ? "Your plan lives here once you set it up."
            : "Tap here and I'll build your program."
        return TourStep(id: "today", kind: .info, anchor: Anchor.todayHero, text: text)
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
}

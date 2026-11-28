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

    public init(
        mode: Mode,
        hasProgram: Bool,
        isCalibrating: Bool,
        todayIsTraining: Bool,
        nextSessionDate: Date? = nil,
        firstName: String? = nil
    ) {
        self.mode = mode
        self.hasProgram = hasProgram
        self.isCalibrating = isCalibrating
        self.todayIsTraining = todayIsTraining
        self.nextSessionDate = nextSessionDate
        self.firstName = firstName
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

/// Builds the adaptive first-visit tour (at most 5 steps).
///
/// STUB: the tour agent implements the real rules + tests. Signature is a
/// shared contract with the dashboard.
public enum TourPlanner {
    public static func steps(for context: TourContext, calendar: Calendar = .current) -> [TourStep] {
        [TourStep(id: "intro", kind: .center, anchor: nil, text: "I've set up your first week. Quick look around?")]
    }
}

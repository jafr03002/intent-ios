import Foundation

/// "Tweak something" on the post-generation deck: a note in the client's own words, then
/// their onboarding answers with the option to change them. Both go into one rebuild.
/// The generator reads the answers from the profile, so changed ones are saved there first.
public struct ProgramTweak: Sendable, Equatable {
    /// The onboarding answers that shape a program and are quick to change.
    public enum Answer: String, Sendable, CaseIterable {
        case trainingDays, equipment, priorityMuscles, experience

        public var title: String {
            switch self {
            case .trainingDays: "Training days"
            case .equipment: "Equipment"
            case .priorityMuscles: "Priority muscles"
            case .experience: "Experience"
            }
        }
    }

    public var note = ""
    /// The answers as they stand in the pop-up. A whole form, for its toggle rules.
    public var form: OnboardingForm
    private let before: OnboardingForm
    /// What was saved, word for word: older profiles hold values the pop-up doesn't offer.
    private let savedEquipment: [String]
    private let savedMuscles: [String]

    public init(trainingDays: Int, restDays: [String], equipment: [String], priorityMuscles: [String], experience: String) {
        var form = OnboardingForm()
        form.trainingDays = trainingDays
        form.preferredRestDays = restDays
        // Saved as "wed" by the app, "wednesday" or "Wed" by older versions.
        let rest = Set(restDays.map { $0.lowercased().prefix(3) })
        let picked = OnboardingOptions.weekdays.map(\.value).filter { !rest.contains($0.prefix(3)) }
        // Rest days that don't add up to the count can't say which days they train.
        if picked.count == trainingDays { form.trainingWeekdays = picked }
        form.equipment = equipment.filter(OnboardingOptions.equipment.contains)
        form.priorityMuscles = priorityMuscles.filter(OnboardingOptions.muscles.contains)
        form.experience = experience
        self.form = form
        before = form
        savedEquipment = equipment
        savedMuscles = priorityMuscles
    }

    public func isChanged(_ answer: Answer) -> Bool {
        switch answer {
        case .trainingDays: form.trainingWeekdays != before.trainingWeekdays
        case .equipment: Set(form.equipment) != Set(before.equipment)
        case .priorityMuscles: Set(form.priorityMuscles) != Set(before.priorityMuscles)
        case .experience: form.experience != before.experience
        }
    }

    public var changed: [Answer] { Answer.allCases.filter(isChanged) }

    /// Onboarding's own rules, only for what they changed.
    public func isValid(_ answer: Answer) -> Bool {
        guard isChanged(answer) else { return true }
        return switch answer {
        case .trainingDays: form.trainingWeekdaysValid
        case .equipment: !form.equipment.isEmpty
        case .priorityMuscles, .experience: true
        }
    }

    public var isValid: Bool { Answer.allCases.allSatisfy(isValid) }

    /// The row's second line: "Mon, Tue, Thu, Fri".
    public func value(_ answer: Answer) -> String {
        func list(_ items: [String]) -> String { items.isEmpty ? "Not set" : items.joined(separator: ", ") }
        switch answer {
        case .trainingDays:
            if form.trainingWeekdays.isEmpty { return "\(before.trainingDays) days a week" }
            return list(form.trainingWeekdays.map { d in OnboardingOptions.weekdays.first { $0.value == d }?.label ?? d })
        case .equipment: return list(isChanged(answer) ? form.equipment : savedEquipment)
        case .priorityMuscles: return list(isChanged(answer) ? form.priorityMuscles : savedMuscles)
        case .experience: return OnboardingOptions.experience.first { $0.value == form.experience }?.label ?? "Not set"
        }
    }

    public var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What the generator is told to revisit.
    public var categories: [ProgramFeedbackCategory] {
        changed.map {
            switch $0 {
            case .trainingDays: .trainingDays
            case .equipment: .equipment
            case .priorityMuscles: .priorityMuscles
            case .experience: .overallVolume
            }
        }
    }

    /// Writes the changed answers into the onboarding form; the rest stays as it is.
    public func apply(to other: inout OnboardingForm) {
        if isChanged(.trainingDays) {
            other.trainingWeekdays = form.trainingWeekdays
            other.trainingDays = form.trainingDays
            other.preferredRestDays = form.preferredRestDays
        }
        if isChanged(.equipment) { other.equipment = form.equipment }
        if isChanged(.priorityMuscles) { other.priorityMuscles = form.priorityMuscles }
        if isChanged(.experience) { other.experience = form.experience }
    }
}

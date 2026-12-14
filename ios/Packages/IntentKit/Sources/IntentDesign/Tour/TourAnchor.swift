#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

/// Elements the navigation tour can spotlight. Screens tag a view with
/// `.tourAnchor(.todayHero)`; `TourOverlay` (same folder) reads the collected
/// bounds through `TourAnchorKey` and cuts a hole in the scrim around it.
///
/// Shared contract between the dashboard/tab bar (which place anchors) and the
/// tour engine (which reads them). Add cases here rather than inventing strings.
public enum TourAnchorID: String, Hashable, Sendable, CaseIterable {
    case todayHero
    case weekStrip
    case startDisc
    case dailyCheckin
    case programTab
    case nutritionTab
    case youTab
    /// Home: the "Progress toward goal" section.
    case goalProgress
    /// Program: the training-day pills, the exercise roster, the Progress button.
    case dayPills
    case exerciseList
    case progressButton
    /// Nutrition: the calorie card, the meal section, its first option, the next-meal
    /// arrow and the dictation box.
    case caloriesCard
    case nutritionMeals
    case nutritionFirstOption
    case nutritionNextMeal
    case nutritionDictation
    /// Home: the whole top block, from the "Full month" row down to the bottom of
    /// today's hero (week strip, greeting, hero).
    case dashboardTop
    /// Program: the day hero card with Start workout.
    case programHero
    /// Nutrition: the meal's option cards together; on the option Genie is about to
    /// touch, its name row (tap logs it) and its open/close chevron; the previous-meal
    /// arrow; the mic button; a dictated meal's "Back to the 3 options".
    case nutritionOptions
    case nutritionOptionRow
    case nutritionOptionToggle
    case nutritionPrevMeal
    case nutritionMic
    case nutritionCustomBack
}

/// Collects anchor bounds up the view tree. Read with
/// `.overlayPreferenceValue(TourAnchorKey.self) { anchors in ... }` and resolve each
/// `Anchor<CGRect>` with a `GeometryProxy`.
public struct TourAnchorKey: PreferenceKey {
    public static let defaultValue: [TourAnchorID: Anchor<CGRect>] = [:]
    public static func reduce(
        value: inout [TourAnchorID: Anchor<CGRect>],
        nextValue: () -> [TourAnchorID: Anchor<CGRect>]
    ) {
        value.merge(nextValue()) { $1 }
    }
}

public extension View {
    /// Marks this view as a spotlight target for the navigation tour.
    func tourAnchor(_ id: TourAnchorID) -> some View {
        // Adds to the anchors marked inside this view instead of replacing them: a
        // plain `anchorPreference` on a container (e.g. the Nutrition meal section)
        // hides every anchor below it, so Genie's finger had nowhere to land on the
        // meal arrows.
        transformAnchorPreference(key: TourAnchorKey.self, value: .bounds) { anchors, bounds in
            anchors[id] = bounds
        }
    }
}
#endif

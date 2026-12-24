import Testing
@testable import IntentCore

// The first check-in's pure rules (FirstCheckinFlow): which steps show, when
// Continue opens, the pickers' toggles and what gets sent.

private let context = FirstCheckinContext(
    programDays: [.init(dayNumber: 1, label: "Upper", estimatedMinutes: 70, exercises: ["Bench", "Row"]),
                  .init(dayNumber: 2, label: "Lower", estimatedMinutes: 60, exercises: ["Squat"])],
    trainingWeekdays: ["mon", "thu"],
    meals: [.init(mealIndex: 0, label: "Breakfast", preWorkout: false),
            .init(mealIndex: 1, label: "Snack", preWorkout: true),
            .init(mealIndex: 2, label: "Dinner", preWorkout: false)],
    sessionLength: .init(averageMinutes: 65, minCut: 5, maxCut: 30, step: 5),
    measured: .init(averageWeight: 80, weightUnit: "kg", weighIns: 4, nutritionDaysLogged: 5, averageCalories: 2200,
                    calorieTarget: 2300, loggedSessions: 2, plannedSessions: 2, missedDays: [], postSessionNotes: 3)
)

@Test func eightStepsWithoutTheRemovedQuestions() {
    #expect(FirstCheckinFlow.steps == [.week, .technique, .trainingDays, .sessionLength,
                                       .foodPreferences, .trackingEase, .hunger, .notes])
}

@Test func progressRunsFromOpenerToLastQuestion() {
    #expect(FirstCheckinFlow.progress(step: 0) == 0)
    #expect(FirstCheckinFlow.progress(step: 7) == 1)
    #expect(FirstCheckinFlow.progress(step: 99) == 1)
}

@Test func startingAnswersComeFromContext() {
    let a = FirstCheckinAnswers(context: context)
    #expect(a.trainingWeekdays == ["mon", "thu"])
    #expect(a.minutesToCut == 5)
    #expect(a.techniqueConfidence == 0 && a.trackingEase == 0 && a.hunger == 0)
}

@Test func slidersGateContinueUntilMoved() {
    var a = FirstCheckinAnswers(context: context)
    for step in [FirstCheckinStep.technique, .trackingEase, .hunger] {
        #expect(!FirstCheckinFlow.canAdvance(step, a, context: context))
    }
    a.techniqueConfidence = 2
    a.trackingEase = 5
    a.hunger = 1
    for step in [FirstCheckinStep.technique, .trackingEase, .hunger] {
        #expect(FirstCheckinFlow.canAdvance(step, a, context: context))
    }
}

@Test func levelScalesNameEveryStop() {
    for scale in [FirstCheckinFlow.technique, FirstCheckinFlow.tracking, FirstCheckinFlow.hunger] {
        #expect(scale.labels.count == 5 && scale.hints.count == 5)
        #expect(scale.label(0) == nil && scale.label(6) == nil)
    }
    #expect(FirstCheckinFlow.hunger.highEnd == "Hearty")
    #expect(FirstCheckinFlow.hunger.label(3) == "Normal")
}

@Test func yesNoFollowUpsGateContinue() {
    var a = FirstCheckinAnswers(context: context)
    #expect(!FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
    a.scheduleFits = false
    a.trainingWeekdays = ["mon"]
    #expect(!FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
    a.trainingWeekdays = ["mon", "wed", "fri"]
    #expect(FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))

    #expect(!FirstCheckinFlow.canAdvance(.foodPreferences, a, context: context))
    a.hasNutritionPreferences = true
    a.nutritionPreferences = "   "
    #expect(!FirstCheckinFlow.canAdvance(.foodPreferences, a, context: context))
    a.nutritionPreferences = "No fish"
    #expect(FirstCheckinFlow.canAdvance(.foodPreferences, a, context: context))
}

@Test func daysProblemExplainsABadPick() {
    var a = FirstCheckinAnswers(context: context)
    a.scheduleFits = true
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context) == nil)
    a.scheduleFits = false
    // Pre-picked with today's days: unchanged after a "No" can't go on.
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context)?.contains("Yes") == true)
    #expect(!FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
    a.trainingWeekdays = ["thu", "mon"]
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context)?.contains("Yes") == true)
    a.trainingWeekdays = []
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context) == "Pick at least two days to continue.")
    a.trainingWeekdays = ["mon"]
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context)?.contains("one more") == true)
    a.trainingWeekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context) == FirstCheckinFlow.tooManyDaysMessage)
    a.trainingWeekdays = ["mon", "fri"]
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: context) == nil)
    #expect(FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
    // A rotating program has no days to repeat.
    var rotating = context
    rotating.trainingWeekdays = nil
    a.trainingWeekdays = ["mon", "thu"]
    #expect(FirstCheckinFlow.trainingDaysProblem(a, context: rotating) == nil)
}

@Test func weekdayToggleSortsAndCapsAtSix() {
    #expect(FirstCheckinFlow.toggleWeekday("mon", in: ["thu"]) == ["mon", "thu"])
    #expect(FirstCheckinFlow.toggleWeekday("thu", in: ["mon", "thu"]) == ["mon"])
    let six = ["mon", "tue", "wed", "thu", "fri", "sat"]
    #expect(FirstCheckinFlow.toggleWeekday("sun", in: six) == six)
}

@Test func daysCaptionCallsOutARebuild() {
    #expect(FirstCheckinFlow.trainingDaysCaption(picked: ["mon"], programDays: 2) == "Pick at least two days.")
    #expect(FirstCheckinFlow.trainingDaysCaption(picked: ["mon", "thu"], programDays: 2) == "Rest on Tue, Wed, Fri, Sat and Sun.")
    #expect(FirstCheckinFlow.trainingDaysCaption(picked: ["mon", "wed", "fri"], programDays: 2).contains("rebuild"))
}

@Test func openerSkipsTheSessionCountWhenNothingWasLogged() {
    #expect(FirstCheckinFlow.openerSessions(context.measured)?.logged == 2)
    var none = context.measured
    none.loggedSessions = 0
    #expect(FirstCheckinFlow.openerSessions(none) == nil)
}

@Test func submissionSendsOnlyOpenedFollowUpsAndNotAskedDefaults() {
    var a = FirstCheckinAnswers(context: context)
    a.scheduleFits = true
    a.sessionLengthFits = false
    a.minutesToCut = 15
    a.hasNutritionPreferences = false
    a.nutritionPreferences = "left over from a changed answer"
    a.techniqueConfidence = 4
    a.trackingEase = 3
    a.hunger = 2
    let s = FirstCheckinFlow.submission(a)
    #expect(s.illOrInjured == false)
    #expect(s.painDescription == nil && s.problemExercises.isEmpty)
    #expect(s.nutritionFitsSchedule == nil && s.mealOrder == nil)
    #expect(s.trainingWeekdays == nil)
    #expect(s.minutesToCut == 15)
    #expect(s.nutritionPreferences == nil)
    #expect(s.techniqueConfidence == 4 && s.trackingEase == 3 && s.hunger == 2)
    #expect(s.notes == nil)
}

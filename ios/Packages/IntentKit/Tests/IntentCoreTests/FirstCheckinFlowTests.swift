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
                    calorieTarget: 2300, loggedSessions: 2, plannedSessions: 2, missedDays: [])
)

@Test func illCollapsesTheForm() {
    #expect(FirstCheckinFlow.steps(illOrInjured: true) == [.week, .ill])
    #expect(FirstCheckinFlow.steps(illOrInjured: false).count == FirstCheckinStep.allCases.count)
    #expect(FirstCheckinFlow.steps(illOrInjured: nil).count == FirstCheckinStep.allCases.count)
}

@Test func startingAnswersComeFromContext() {
    let a = FirstCheckinAnswers(context: context)
    #expect(a.trainingWeekdays == ["mon", "thu"])
    #expect(a.minutesToCut == 5)
}

@Test func yesNoFollowUpsGateContinue() {
    var a = FirstCheckinAnswers(context: context)
    #expect(!FirstCheckinFlow.canAdvance(.pain, a, context: context))
    a.hadPain = true
    #expect(!FirstCheckinFlow.canAdvance(.pain, a, context: context))
    a.painDescription = "  "
    #expect(!FirstCheckinFlow.canAdvance(.pain, a, context: context))
    a.painDescription = "Left knee on squats"
    #expect(FirstCheckinFlow.canAdvance(.pain, a, context: context))
    a.hadPain = false
    #expect(FirstCheckinFlow.canAdvance(.pain, a, context: context))

    a.scheduleFits = false
    a.trainingWeekdays = ["mon"]
    #expect(!FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
    a.trainingWeekdays = ["mon", "wed", "fri"]
    #expect(FirstCheckinFlow.canAdvance(.trainingDays, a, context: context))
}

@Test func problemPicksNeedAReason() {
    var a = FirstCheckinAnswers(context: context)
    #expect(FirstCheckinFlow.canAdvance(.problemExercises, a, context: context))
    let bench = ProgramExerciseRef(dayNumber: 1, name: "Bench")
    a.problems = FirstCheckinFlow.toggleProblem(bench, in: a.problems)
    #expect(!FirstCheckinFlow.canAdvance(.problemExercises, a, context: context))
    a.problems[bench] = .some(.noSetup)
    #expect(FirstCheckinFlow.canAdvance(.problemExercises, a, context: context))
    a.problems = FirstCheckinFlow.toggleProblem(bench, in: a.problems)
    #expect(a.problems.isEmpty)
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

@Test func mealOrderTapsAndPreWorkoutRule() {
    var order = FirstCheckinFlow.toggleMeal(2, in: [])
    order = FirstCheckinFlow.toggleMeal(0, in: order)
    #expect(order == [2, 0])
    #expect(FirstCheckinFlow.toggleMeal(2, in: order) == []) // takes it and everything after
    #expect(FirstCheckinFlow.mealOrderProblem([0, 2, 1], context.meals) != nil)
    #expect(FirstCheckinFlow.mealOrderProblem([0, 1], context.meals) == nil) // not finished yet
    #expect(FirstCheckinFlow.mealOrderProblem([1, 0, 2], context.meals) == nil)

    var a = FirstCheckinAnswers(context: context)
    a.nutritionFitsSchedule = false
    a.mealOrder = [0, 2]
    #expect(!FirstCheckinFlow.canAdvance(.mealSchedule, a, context: context))
    a.mealOrder = [0, 2, 1]
    #expect(!FirstCheckinFlow.canAdvance(.mealSchedule, a, context: context))
    a.mealOrder = [2, 1, 0]
    #expect(FirstCheckinFlow.canAdvance(.mealSchedule, a, context: context))
}

@Test func submissionSendsOnlyOpenedFollowUps() {
    var a = FirstCheckinAnswers(context: context)
    a.illOrInjured = false
    a.hadPain = false
    a.painDescription = "left over from a changed answer"
    a.scheduleFits = true
    a.sessionLengthFits = false
    a.minutesToCut = 15
    a.nutritionFitsSchedule = true
    a.mealOrder = [2, 1, 0]
    a.hasNutritionPreferences = false
    a.problems = [ProgramExerciseRef(dayNumber: 2, name: "Squat"): .some(.didntFeelRight)]
    a.techniqueConfidence = 4
    a.trackingEase = 3
    a.hunger = 2
    let s = FirstCheckinFlow.submission(a)
    #expect(s.painDescription == nil)
    #expect(s.trainingWeekdays == nil)
    #expect(s.minutesToCut == 15)
    #expect(s.mealOrder == nil)
    #expect(s.problemExercises.count == 1 && s.problemExercises[0].reason == .didntFeelRight)
    #expect(s.notes == nil)

    a.illOrInjured = true
    let ill = FirstCheckinFlow.submission(a)
    #expect(ill.illOrInjured && ill.problemExercises.isEmpty && ill.techniqueConfidence == nil)
}

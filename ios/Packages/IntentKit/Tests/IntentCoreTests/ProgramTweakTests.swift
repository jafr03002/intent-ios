import Testing
@testable import IntentCore

@Suite("Tweak something")
struct ProgramTweakTests {
    private func tweak(days: Int = 4, rest: [String] = ["wed", "sat", "sun"], equipment: [String] = ["Full gym"],
                       muscles: [String] = ["Chest"]) -> ProgramTweak {
        ProgramTweak(trainingDays: days, restDays: rest, equipment: equipment, priorityMuscles: muscles,
                     experience: "intermediate")
    }

    @Test func startsFromTheSavedAnswers() {
        let t = tweak()
        #expect(t.value(.trainingDays) == "Mon, Tue, Thu, Fri")
        #expect(t.value(.equipment) == "Full gym")
        #expect(t.value(.priorityMuscles) == "Chest")
        #expect(t.value(.experience) == "Intermediate")
        #expect(t.changed == [])
        #expect(t.categories == [])
        #expect(t.isValid)
    }

    @Test func readsOlderRestDaySpellings() {
        #expect(tweak(rest: ["wednesday", "Sat", "sunday"]).value(.trainingDays) == "Mon, Tue, Thu, Fri")
    }

    @Test func restDaysThatDontMatchTheCountShowTheCount() {
        var t = tweak(days: 3, rest: [])
        #expect(t.value(.trainingDays) == "3 days a week")
        t.form.toggleTrainingDay("mon")
        #expect(!t.isValid) // one day isn't enough
        t.form.toggleTrainingDay("mon")
        #expect(t.changed == []) // back where it was
        #expect(t.value(.trainingDays) == "3 days a week")
        var form = OnboardingForm()
        form.trainingDays = 3
        t.apply(to: &form)
        #expect(form.trainingDays == 3)
    }

    @Test func onlyChangedAnswersAreApplied() {
        var t = tweak()
        t.form.toggleTrainingDay("fri")
        t.form.toggleEquipment("Dumbbells only")
        #expect(t.categories == [.trainingDays, .equipment])
        var form = OnboardingForm()
        form.priorityMuscles = ["Back"]
        form.experience = "advanced"
        t.apply(to: &form)
        #expect(form.trainingDays == 3)
        #expect(form.trainingWeekdays == ["mon", "tue", "thu"])
        #expect(form.preferredRestDays == ["wed", "fri", "sat", "sun"])
        #expect(form.equipment == ["Dumbbells only"])
        #expect(form.priorityMuscles == ["Back"])
        #expect(form.experience == "advanced")
    }

    @Test func unknownSavedValuesStayUntilChanged() {
        var t = tweak(equipment: ["barbell", "cables"])
        #expect(t.value(.equipment) == "barbell, cables")
        #expect(t.isValid)
        t.form.toggleEquipment("Home gym")
        #expect(t.value(.equipment) == "Home gym")
    }

    @Test func equipmentCantBeEmptied() {
        var t = tweak()
        t.form.toggleEquipment("Full gym")
        #expect(!t.isValid)
    }

    @Test func noteIsTrimmed() {
        var t = tweak()
        t.note = "  No barbell squats \n"
        #expect(t.trimmedNote == "No barbell squats")
    }
}

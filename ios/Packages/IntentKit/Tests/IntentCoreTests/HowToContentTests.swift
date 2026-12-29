import Testing
@testable import IntentCore

@Suite struct HowToContentTests {
    private func guide(primary: [GuideMuscle] = [.quads], secondary: [GuideMuscle] = [], setup: String? = nil, howTo: String? = nil) -> ExerciseGuide {
        ExerciseGuide(slug: "x", name: "X", primaryMuscles: primary, secondaryMuscles: secondary, setup: setup, howTo: howTo)
    }

    @Test func exerciseWithoutGuideShowsItsMuscleGroup() {
        for muscle in Muscle.allCases {
            let page = HowToContent(name: "My own lift", muscle: muscle.label, cue: nil, guide: nil)
            #expect(page.name == "My own lift")
            #expect(page.mainMuscles == [muscle.label])
            #expect(page.otherMuscles.isEmpty && page.howTo == nil && page.setup == nil)
        }
        #expect(HowToContent(name: "X", muscle: "", cue: nil, guide: nil).mainMuscles.isEmpty)
    }

    @Test func guideMusclesAreNamedOnce() {
        let page = HowToContent(name: "X", muscle: "Glutes", cue: nil,
                                guide: guide(primary: [.glutes, .gluteMed], secondary: [.gluteMed, .hamstrings]))
        #expect(page.mainMuscles == ["Glutes"])
        #expect(page.otherMuscles == ["Hamstrings"])
    }

    @Test func guideTextComesBeforeTheCoachsCue() {
        #expect(HowToContent(name: "X", muscle: "Quads", cue: "Cue", guide: guide(howTo: "Text")).howTo == "Text")
        #expect(HowToContent(name: "X", muscle: "Quads", cue: "Cue", guide: guide()).howTo == "Cue")
        #expect(HowToContent(name: "X", muscle: "Quads", cue: " \n", guide: guide()).howTo == nil)
        #expect(HowToContent(name: "X", muscle: "Quads", cue: "Cue", guide: guide()).setup == nil)
    }

    @Test func onlyAWrittenGuideCanNeedNoSetup() {
        func page(_ guide: ExerciseGuide?) -> HowToContent { HowToContent(name: "X", muscle: "Biceps", cue: "Cue", guide: guide) }
        #expect(page(guide(howTo: "Text")).needsNoSetup)
        #expect(!page(guide(setup: "Setup", howTo: "Text")).needsNoSetup)
        #expect(!page(guide()).needsNoSetup)
        #expect(!page(nil).needsNoSetup)
    }
}

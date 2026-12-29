import Foundation
import Testing
@testable import IntentCore

@Suite struct ExerciseGuideTests {
    static let json = """
    {"guides":[
      {"slug":"t-bar-row","name":"T-Bar Row","aliases":["Old Name"],"primaryMuscles":["lats","new_muscle"],
       "secondaryMuscles":["rear_delts"],"setup":null,"howTo":"a",
       "animation":{"key":"tbar_row","approved":true,"loadingPictures":["t-bar-row-lengthened","t-bar-row-shortened"],
         "tempo":[{"phase":"lift","seconds":1},{"phase":"squeeze","seconds":0.5},{"phase":"lower","seconds":3},{"phase":"stretch","seconds":0.5}]}},
      {"slug":"cable-lateral-raises","name":"Cable Lateral Raises","aliases":[],"primaryMuscles":["side_delts"],
       "secondaryMuscles":[],"setup":null,"howTo":null,"animation":null}
    ]}
    """
    let book: ExerciseGuideBook
    init() throws { book = try JSONDecoder().decode(ExerciseGuideBook.self, from: Data(Self.json.utf8)) }

    @Test func namesMatchHoweverTheyAreWritten() {
        for name in ["T-Bar Row", "Tbar Row", " t bar  row ", "T-BAR ROWS", "old name"] {
            #expect(book.guide(named: name)?.slug == "t-bar-row", "\(name)")
        }
        #expect(book.guide(named: "Cable Lateral Raise")?.slug == "cable-lateral-raises")
    }

    @Test func otherNamesHaveNoGuide() {
        for name in ["", "s", "Row", "Landmine T-Bar Row", "T-Bar Row (paused)", "Rodd på bänk"] {
            #expect(book.guide(named: name) == nil, "\(name)")
        }
    }

    @Test func emptyAndUnknownContent() throws {
        let row = try #require(book.guide(named: "T-Bar Row"))
        #expect(row.primaryMuscles == [.lats])
        #expect(row.setup == nil)
        #expect(row.howTo == "a")
        #expect(book.guide(named: "Cable Lateral Raises")?.animation == nil)
        #expect(try JSONDecoder().decode(ExerciseGuide.self, from: JSONEncoder().encode(row)) == row)
    }

    @Test func phaseFollowsTheLoop() throws {
        let animation = try #require(book.guide(named: "T-Bar Row")?.animation)
        #expect(animation.loopSeconds == 5)
        let at: [(Double, RepPhase)] = [(0, .lift), (1, .squeeze), (1.5, .lower), (4.49, .lower), (4.5, .stretch), (5, .lift), (11.2, .squeeze), (-0.1, .stretch)]
        for (time, phase) in at { #expect(animation.phase(at: time) == phase, "\(time)") }
        let hold = ExerciseGuide.Animation(key: "db_plank", approved: true, tempo: [], loadingPictures: ["plank"])
        #expect(hold.phase(at: 2) == nil)
    }
}

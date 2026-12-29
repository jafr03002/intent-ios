import Foundation
import IntentCore
import IntentMotion
import Testing
@testable import IntentAPI

/// The how-to page's fixture is the server's real answer (exerciseGuides.test.ts writes
/// it), so this also checks that every guide reaches the app's own model.
@Suite struct FixturesExerciseGuideTests {
    let client = IntentAPIClient(environment: .production, transport: FixtureTransport(latency: .zero))

    @Test func guidesDecode() async throws {
        let answer = try await client.api.listExerciseGuides().ok.body.json
        let book = try JSONDecoder().decode(ExerciseGuideBook.self, from: JSONEncoder().encode(answer))
        #expect(book.guides.count == 91)

        // Every animation the server names is in the app.
        for guide in book.guides {
            let animation = try #require(guide.animation, "\(guide.name)")
            #expect(animation.approved && LifterLibrary.has(animation.key), "\(guide.name): \(animation.key)")
        }

        // Every exercise the picker offers has a guide with muscles this app can name.
        for exercise in ExerciseLibrary.allExercises {
            let guide = try #require(book.guide(named: exercise.name), "\(exercise.name)")
            #expect(guide.name == exercise.name)
        }
        for (sent, guide) in zip(answer.guides, book.guides) {
            #expect(guide.primaryMuscles.map(\.rawValue) == sent.primaryMuscles, "\(guide.name)")
            #expect(guide.secondaryMuscles.map(\.rawValue) == sent.secondaryMuscles, "\(guide.name)")
        }

        let legExtension = try #require(book.guide(named: "Leg Extensions"))
        #expect(legExtension.animation?.key == "leg_ext")
        #expect(legExtension.animation?.phase(at: 2) == .lower)
        #expect(legExtension.setup?.isEmpty == false && legExtension.howTo?.isEmpty == false)
        #expect(book.guide(named: "Thoracic Mobility") == nil)
    }
}

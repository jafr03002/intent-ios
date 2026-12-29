import Foundation

// The how-to page's content, as GET /exercise-guides sends it. The source of truth is
// artifacts/api-server/src/lib/exerciseGuides/data.ts.

/// The parts of a rep. `lift` shortens the muscle, `lower` lengthens it.
public enum RepPhase: String, Codable, Sendable, CaseIterable {
    case lift, squeeze, lower, stretch
}

/// A muscle an exercise trains, finer than `Muscle` (the 11 groups programs use).
public enum GuideMuscle: String, Codable, Sendable, CaseIterable {
    case chest
    case upperChest = "upper_chest"
    case frontDelts = "front_delts"
    case sideDelts = "side_delts"
    case rearDelts = "rear_delts"
    case biceps, triceps, brachioradialis, forearms, traps, lats
    case lowerBack = "lower_back"
    case abs, obliques, glutes
    case gluteMed = "glute_med"
    case hipFlexors = "hip_flexors"
    case quads, hamstrings, adductors, calves

    /// The name shown on the how-to page.
    public var label: String {
        switch self {
        case .chest: "Chest"
        case .upperChest: "Upper chest"
        case .frontDelts: "Front delts"
        case .sideDelts: "Side delts"
        case .rearDelts: "Rear delts"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .brachioradialis, .forearms: "Forearms"
        case .traps: "Upper back"
        case .lats: "Lats"
        case .lowerBack: "Lower back"
        case .abs: "Abs"
        case .obliques: "Obliques"
        case .glutes, .gluteMed: "Glutes"
        case .hipFlexors: "Hip flexors"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .adductors: "Adductors"
        case .calves: "Calves"
        }
    }
}

public struct ExerciseGuide: Codable, Sendable, Equatable, Identifiable {
    public struct TempoPhase: Codable, Sendable, Equatable {
        public var phase: RepPhase
        public var seconds: Double
        public init(phase: RepPhase, seconds: Double) { self.phase = phase; self.seconds = seconds }
    }

    public struct Animation: Codable, Sendable, Equatable {
        /// The exercise's key in the 3D viewer.
        public var key: String
        /// False while it waits for Jakob's approval: don't show it.
        public var approved: Bool
        /// In the order the loop plays, from its first frame. Empty for a hold (plank).
        public var tempo: [TempoPhase]
        /// Picture names without extension: lengthened, then shortened. One for a hold.
        public var loadingPictures: [String]

        public init(key: String, approved: Bool, tempo: [TempoPhase], loadingPictures: [String]) {
            self.key = key; self.approved = approved; self.tempo = tempo; self.loadingPictures = loadingPictures
        }

        public var loopSeconds: Double { tempo.reduce(0) { $0 + $1.seconds } }

        /// The part of the rep playing `time` seconds into the animation. Nil for a hold.
        public func phase(at time: Double) -> RepPhase? {
            let loop = loopSeconds
            guard loop > 0, time.isFinite else { return nil }
            var left = time.truncatingRemainder(dividingBy: loop)
            if left < 0 { left += loop }
            for part in tempo {
                if left < part.seconds { return part.phase }
                left -= part.seconds
            }
            return tempo.last?.phase
        }
    }

    public var slug: String
    public var name: String
    public var aliases: [String]
    public var primaryMuscles: [GuideMuscle]
    public var secondaryMuscles: [GuideMuscle]
    /// One short text. Nil: not written yet.
    public var setup: String?
    /// One short text. Nil: not written yet.
    public var howTo: String?
    /// Nil: no animation has been made yet.
    public var animation: Animation?

    public var id: String { slug }

    public init(slug: String, name: String, aliases: [String] = [], primaryMuscles: [GuideMuscle] = [],
                secondaryMuscles: [GuideMuscle] = [], setup: String? = nil, howTo: String? = nil, animation: Animation? = nil) {
        self.slug = slug; self.name = name; self.aliases = aliases; self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles; self.setup = setup; self.howTo = howTo; self.animation = animation
    }

    /// A muscle this version doesn't know is left out, so new content never breaks an older app.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func muscles(_ key: CodingKeys) throws -> [GuideMuscle] {
            try c.decode([String].self, forKey: key).compactMap(GuideMuscle.init(rawValue:))
        }
        slug = try c.decode(String.self, forKey: .slug)
        name = try c.decode(String.self, forKey: .name)
        aliases = try c.decode([String].self, forKey: .aliases)
        primaryMuscles = try muscles(.primaryMuscles)
        secondaryMuscles = try muscles(.secondaryMuscles)
        setup = try c.decodeIfPresent(String.self, forKey: .setup)
        howTo = try c.decodeIfPresent(String.self, forKey: .howTo)
        animation = try c.decodeIfPresent(Animation.self, forKey: .animation)
    }
}

/// Every guide, found by the name a program uses. Decodes the answer of
/// GET /exercise-guides, or the same JSON from a file in the app.
public struct ExerciseGuideBook: Decodable, Sendable {
    public let guides: [ExerciseGuide]
    private let byKey: [String: ExerciseGuide]

    private enum CodingKeys: String, CodingKey { case guides }

    public init(guides: [ExerciseGuide]) {
        self.guides = guides
        byKey = Dictionary(guides.flatMap { guide in
            ([guide.name] + guide.aliases).map { (Self.key($0), guide) }
        }, uniquingKeysWith: { first, _ in first })
    }

    public init(from decoder: Decoder) throws {
        self.init(guides: try decoder.container(keyedBy: CodingKeys.self).decode([ExerciseGuide].self, forKey: .guides))
    }

    /// Nil for a custom or unknown exercise.
    public func guide(named name: String) -> ExerciseGuide? { byKey[Self.key(name)] }

    /// The server's `guideKey`: case, spaces, punctuation and a plural "s" don't count. The old
    /// misspellings aren't handled here, because the server corrects them in every program it sends.
    static func key(_ name: String) -> String {
        JS.lower(name).split { !isWordCharacter($0) }
            .map { $0.last == "s" ? $0.dropLast() : $0 }
            .joined()
    }

    private static func isWordCharacter(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber)
    }
}

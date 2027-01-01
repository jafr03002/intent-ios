import Foundation

/// Turns the microphone's loudness (dBFS) into 0...1, fitted to the speaker and the room:
/// a soft voice still moves the picture, and steady noise (a gym, a fan) settles to still.
public struct VoiceGain: Sendable {
    private var floor = -50.0
    private var peak = -28.0

    public init() {}

    /// One slice's level, `VoiceTrace.rate` of them a second.
    public mutating func level(db: Double) -> Double {
        // Digital silence (the engine warming up, a muted input) says nothing about the room.
        guard db.isFinite, db > -90 else { return 0 }
        floor = db < floor ? floor + (db - floor) * 0.2 : floor + 2 / VoiceTrace.rate
        floor = min(max(floor, -65), -35)
        peak = max(db, peak - 1.5 / VoiceTrace.rate, floor + 18)
        let quiet = floor + 6
        return min(1, max(0, (db - quiet) / (peak - quiet)))
    }

    /// Root mean square of one slice of samples, in dBFS.
    public static func decibels(_ samples: UnsafeBufferPointer<Float>) -> Double {
        guard !samples.isEmpty else { return -160 }
        var sum = 0.0
        for s in samples { sum += Double(s) * Double(s) }
        let rms = (sum / Double(samples.count)).squareRoot()
        return rms > 0 ? 20 * log10(rms) : -160
    }
}

/// The last few seconds of voice, for the dictation box's ribbon and button ring.
///
/// The microphone delivers sound in lumps (about ten a second), so levels wait in a queue
/// and play out at a steady `rate`: the ribbon glides instead of jumping ten times a second.
public struct VoiceTrace: Sendable {
    /// Levels a second.
    public static let rate = 60.0
    /// How much history is kept: 3 seconds.
    public static let length = 180
    /// Levels allowed to wait. Beyond this the picture would lag behind the voice.
    static let maxWaiting = 15

    private var waiting: [Double] = []
    /// Newest first.
    private var played = [Double](repeating: 0, count: VoiceTrace.length)
    private var clock: Double?
    private var carry = 0.0

    public init() {}

    /// How loud it is right now, 0...1.
    public var level: Double { played[0] }

    public mutating func push(_ levels: [Double]) {
        waiting.append(contentsOf: levels)
    }

    /// Plays levels out up to `time` (seconds). Asking twice for the same time changes nothing.
    public mutating func advance(to time: Double) {
        guard let last = clock else {
            clock = time
            return
        }
        guard time > last else { return }
        clock = time
        // After a stall (app in the background) skip ahead instead of replaying it.
        carry += min(time - last, 0.25) * Self.rate
        while carry >= 1 {
            carry -= 1
            let target = waiting.isEmpty ? level * 0.4 : waiting.removeFirst()
            // Up fast, down slower: syllables read as swells, not flicker.
            let next = level + (target - level) * (target > level ? 0.42 : 0.14)
            played.insert(next, at: 0)
            played.removeLast()
        }
        if waiting.count > Self.maxWaiting { waiting.removeFirst(waiting.count - Self.maxWaiting) }
    }

    /// The smoothed level `age` slices ago, between two slices when `age` falls between them.
    public func value(age: Double) -> Double {
        // Everything drifts on by the part of a slice that has passed since the last one.
        let at = max(0, age - carry)
        var sum = 0.0
        for offset in -3...3 {
            let p = min(max(0, at + Double(offset)), Double(Self.length - 1))
            let i = Int(p)
            let next = min(i + 1, Self.length - 1)
            sum += played[i] + (played[next] - played[i]) * (p - Double(i))
        }
        return sum / 7
    }

    /// A speaking voice without a microphone: the tour's demo and the CI screenshots.
    public static func sample(at time: Double) -> Double {
        let words: [(start: Double, length: Double, loudness: Double)] = [
            (0.1, 0.24, 0.75), (0.38, 0.14, 0.45), (0.55, 0.5, 1),
            (1.35, 0.2, 0.55), (1.6, 0.42, 0.95), (2.12, 0.55, 0.8),
        ]
        let t = max(0, time).truncatingRemainder(dividingBy: 3.1)
        for word in words where t > word.start && t < word.start + word.length {
            let p = (t - word.start) / word.length
            return word.loudness * pow(sin(p * .pi), 0.6) * (0.75 + 0.25 * sin(t * 38))
        }
        return 0
    }
}

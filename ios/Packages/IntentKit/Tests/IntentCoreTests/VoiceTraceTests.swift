import Foundation
import Testing
@testable import IntentCore

// The dictation box's picture of the voice: levels fit the speaker and the room, and
// play out evenly however lumpy the microphone delivers them.

@Suite("Voice trace")
struct VoiceTraceTests {
    @Test func silenceIsStillAndSpeechMoves() {
        var gain = VoiceGain()
        #expect(gain.level(db: -160) == 0)
        #expect(gain.level(db: -.infinity) == 0)
        for _ in 0..<60 { #expect(gain.level(db: -52) < 0.05) }
        #expect(gain.level(db: -20) > 0.95)
    }

    @Test func softVoiceStillShows() {
        var gain = VoiceGain()
        for _ in 0..<60 { _ = gain.level(db: -58) }
        #expect(gain.level(db: -38) > 0.4)
    }

    @Test func steadyNoiseSettles() {
        var gain = VoiceGain()
        var last = 1.0
        for _ in 0..<(60 * 6) { last = gain.level(db: -38) }
        #expect(last < 0.05)
        #expect(gain.level(db: -18) > 0.9) // and a voice over it still shows
    }

    @Test func decibels() {
        let half = [Float](repeating: 0.5, count: 64)
        half.withUnsafeBufferPointer { #expect(abs(VoiceGain.decibels($0) + 6.02) < 0.01) }
        #expect(VoiceGain.decibels(UnsafeBufferPointer(start: nil, count: 0)) == -160)
    }

    @Test func lumpsPlayOutEvenly() {
        var trace = VoiceTrace()
        trace.advance(to: 10)
        trace.push([1, 1, 1, 1, 1, 1])
        #expect(trace.level == 0) // nothing jumps in at once
        trace.advance(to: 10.05)
        let early = trace.level
        #expect(early > 0 && early < 1)
        trace.advance(to: 10.05) // the same frame again
        #expect(trace.level == early)
        trace.advance(to: 10.09)
        #expect(trace.level > early)
        for frame in 1...60 { trace.advance(to: 10.09 + Double(frame) / 60) }
        #expect(trace.level < 0.01) // nothing more heard: fades out
    }

    @Test func neverLagsFarBehind() {
        var trace = VoiceTrace()
        trace.advance(to: 0)
        trace.push([Double](repeating: 0, count: 200) + [Double](repeating: 1, count: VoiceTrace.maxWaiting))
        for frame in 1...20 { trace.advance(to: Double(frame) / 60) }
        #expect(trace.level > 0.5)
    }

    @Test func historyMovesAway() {
        var trace = VoiceTrace()
        trace.advance(to: 0)
        trace.push([1, 1, 1, 1, 1, 1])
        for frame in 1...60 { trace.advance(to: Double(frame) / 60) }
        #expect(trace.value(age: 50) > trace.value(age: 5))
        #expect(trace.value(age: 100_000) == 0) // past the end is safe
    }

    /// Between slices the shape glides on: half a slice later, everything is half a slice older.
    @Test func glidesBetweenSlices() {
        var trace = VoiceTrace()
        trace.advance(to: 0)
        trace.push([1, 0.2, 0.9, 0.1, 0.6])
        for frame in 1...30 { trace.advance(to: Double(frame) / 60) }
        var later = trace
        later.advance(to: 30.5 / 60)
        for age in stride(from: 10.0, to: 40, by: 1) {
            #expect(abs(later.value(age: age + 0.5) - trace.value(age: age)) < 0.001)
        }
    }

    @Test func sampleVoiceStaysInRange() {
        let levels = stride(from: -1.0, to: 8, by: 0.01).map(VoiceTrace.sample)
        #expect(levels.allSatisfy { (0...1).contains($0) })
        #expect((levels.max() ?? 0) > 0.8)
    }
}

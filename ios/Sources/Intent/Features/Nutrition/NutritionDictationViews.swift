import AVFoundation
import IntentCore
import IntentDesign
import SwiftUI

// The dictation box while it works (Jakob's pick, January 2027: ribbon + shutter).
// Listening is shown, not written: the voice flows out of the button as one smooth shape
// that fades to the left, and the button is a stop square in a ring that thickens with it.

/// Carries the voice from the audio thread to the two views that draw it. The views read it
/// as they draw each frame, so nothing else on the screen updates while someone speaks.
final class VoiceMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var gain = VoiceGain()
    private var trace = VoiceTrace()

    func reset() {
        lock.withLock {
            gain = VoiceGain()
            trace = VoiceTrace()
        }
    }

    /// Called on the audio thread. One buffer is about a tenth of a second, so it's cut
    /// into slices first.
    func hear(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.stride == 1 else { return }
        let all = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))
        let slice = max(1, Int(buffer.format.sampleRate / VoiceTrace.rate))
        let loudness = Swift.stride(from: 0, to: all.count, by: slice).map {
            VoiceGain.decibels(UnsafeBufferPointer(rebasing: all[$0..<min($0 + slice, all.count)]))
        }
        lock.withLock { trace.push(loudness.map { gain.level(db: $0) }) }
    }

    func trace(at date: Date) -> VoiceTrace {
        lock.withLock {
            trace.advance(to: date.timeIntervalSinceReferenceDate)
            return trace
        }
    }

    /// A recording that has been speaking for three seconds, for the tour and CI.
    static func sample(from start: Date, at date: Date) -> VoiceTrace {
        let t = date.timeIntervalSince(start)
        var trace = VoiceTrace()
        let steps = VoiceTrace.length
        trace.advance(to: 0)
        for i in 1...steps {
            let back = Double(steps - i) / VoiceTrace.rate
            trace.push([VoiceTrace.sample(at: t - back)])
            trace.advance(to: Double(i) / VoiceTrace.rate + 0.0001)
        }
        return trace
    }
}

/// Where the picture's voice comes from.
enum VoiceSource {
    case microphone(VoiceMeter)
    /// Genie "speaking" in the tour, and CI's screenshots.
    case sample(start: Date)

    func trace(at date: Date) -> VoiceTrace {
        switch self {
        case .microphone(let meter): meter.trace(at: date)
        case .sample(let start): VoiceMeter.sample(from: start, at: date)
        }
    }
}

/// The voice as one smooth shape, newest at the right (the button's side).
/// Reduce Motion: nothing travels, the line only gets thicker and thinner in place.
struct DictationRibbon: View {
    let source: VoiceSource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation) { context in
            let trace = source.trace(at: context.date)
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
            Canvas { canvas, size in
                let points = 160
                // 2.5 s from edge to edge.
                let span = 150.0
                let middle = size.height / 2
                let reach = middle - 2
                func half(_ i: Int) -> CGFloat {
                    let u = Double(i) / Double(points)
                    let level = reduceMotion ? trace.level * 0.6 * sin(u * .pi) : trace.value(age: u * span)
                    // Tapers into the button's side.
                    return 0.9 + level * reach * min(1, u * 7 + 0.15)
                }
                func wobble(_ i: Int) -> CGFloat { reduceMotion ? 0 : 0.18 * sin(Double(i) / Double(points) * 21 - t * 6) }
                func x(_ i: Int) -> CGFloat { size.width * (1 - CGFloat(i) / CGFloat(points)) }
                var path = Path()
                path.move(to: CGPoint(x: x(0), y: middle - half(0)))
                for i in 1...points { path.addLine(to: CGPoint(x: x(i), y: middle - half(i) * (1 + wobble(i)))) }
                for i in (0...points).reversed() { path.addLine(to: CGPoint(x: x(i), y: middle + half(i) * (1 - wobble(i)))) }
                path.closeSubpath()
                let ink = Color.intent.foreground
                canvas.fill(path, with: .linearGradient(
                    Gradient(stops: [.init(color: ink.opacity(0), location: 0),
                                     .init(color: ink.opacity(0.55), location: 0.45),
                                     .init(color: ink, location: 1)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Listening")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// The face of the dictation button: a white disc with the mic (or the send arrow), a stop
/// square inside a live ring while listening, a dot inside a turning arc while sending, and
/// a check for a moment once it's logged.
struct DictationShutter: View {
    enum Phase: Equatable { case mic, arrow, listening, sending, logged }

    let phase: Phase
    let source: VoiceSource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var side: CGFloat {
        switch phase {
        case .listening: 16
        case .sending: 7
        default: 40
        }
    }

    private var symbol: String? {
        switch phase {
        case .mic: "mic"
        case .arrow: "arrow.up"
        case .logged: "checkmark"
        case .listening, .sending: nil
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: phase == .listening ? 4.5 : side / 2, style: .continuous)
                .fill(Color.intent.foreground)
                .frame(width: side, height: side)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.black)
                    .id(symbol)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
            if phase == .listening || phase == .sending {
                ring.transition(.opacity)
            }
        }
        .frame(width: 40, height: 40)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.28), value: phase)
    }

    private var ring: some View {
        TimelineView(.animation) { context in
            let listening = phase == .listening
            let level = listening && !reduceMotion ? CGFloat(source.trace(at: context.date).level) : 0
            // One turn in 1.2 s, as a spinner.
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
            Circle()
                .trim(from: 0, to: listening ? 1 : 0.3)
                .stroke(Color.intent.foreground, style: StrokeStyle(lineWidth: 1.6 + level * 4.2, lineCap: .round))
                .rotationEffect(.degrees(listening ? 0 : turn * 360))
                .frame(width: 37.2 + level * 4.4, height: 37.2 + level * 4.4)
                .frame(width: 40, height: 40)
        }
    }
}

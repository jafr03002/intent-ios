#if canImport(SwiftUI) // Apple-only module; compiles empty on Linux so `swift test` works in WSL
import SwiftUI

// Genie's drawing, ported 1:1 from the web glass `CoachRobot` (SVG viewBox
// "46 22 150 214"). Everything is drawn in those SVG user-space units and scaled
// once, so the paths stay vector-crisp at 28pt and at 120pt.
//
// Motion is split in two:
// - `GeniePose`: the mood-dependent expression (eye shape, smile, tilt, how much
//   of each motion layer is on). Moods blend into each other by lerping poses.
// - fixed oscillators (float, sway, blink, wave, bounce, ...) evaluated at the
//   frame time and *weighted* by the pose. Weighting fixed-period oscillators
//   (instead of changing a period) keeps mood blends free of phase jumps.

/// The SVG viewBox the web Genie is drawn in.
enum GenieGeometry {
    static let viewBox = CGRect(x: 46, y: 22, width: 150, height: 214)
    /// Height for a given width (the web `size` is the width).
    static func height(forWidth width: CGFloat) -> CGFloat { width * viewBox.height / viewBox.width }
    /// Room around the frame for float / sway / bounce / the sleep "z" to overflow into.
    static let overflow: CGFloat = 0.2
    /// The sway pivot: CSS `transform-origin: 50% 90%` of the viewBox.
    static let pivot = CGPoint(x: 46 + 150 * 0.5, y: 22 + 214 * 0.9)
}

/// One mood's expression. Every field is a plain number so two poses can be lerped.
struct GeniePose: Sendable, Equatable {
    /// Pill-eye height multiplier (1 = the web's 21-unit pill).
    var eyeOpen: Double = 1
    /// Pupil offset in viewBox units (negative y looks up).
    var lookX: Double = 0
    var lookY: Double = 0
    /// Happy "^ ^" arcs (0...1, cross-fades with the pills).
    var happy: Double = 0
    /// Closed, sleeping arcs (0...1, cross-fades with the pills).
    var closed: Double = 0
    /// Smile control-point depth below the mouth corners (web: 8).
    var smile: Double = 8
    /// Mouth half-width (web: 13).
    var smileWidth: Double = 13
    /// Static head tilt in degrees.
    var tilt: Double = 0
    /// Weights of the motion layers.
    var float: Double = 1
    var slowFloat: Double = 0
    var sway: Double = 1
    var wave: Double = 0
    var bounce: Double = 0
    var antennaPulse: Double = 0
    var sleepZ: Double = 0

    nonisolated static func target(for mood: GenieMood) -> GeniePose {
        var p = GeniePose()
        switch mood {
        case .idle:
            break
        case .wave:
            p.happy = 1
            p.eyeOpen = 0.6
            p.smile = 11
            p.smileWidth = 14
            p.tilt = 4
            p.wave = 1
            p.sway = 0.4
        case .think:
            p.eyeOpen = 0.85
            p.lookX = 4
            p.lookY = -6
            p.smile = 2.5
            p.smileWidth = 9
            p.tilt = -5
            p.antennaPulse = 1
            p.sway = 0.5
        case .cheer:
            p.happy = 1
            p.eyeOpen = 0.6
            p.smile = 14
            p.smileWidth = 15
            p.bounce = 1
            p.float = 0.25
            p.sway = 0.6
        case .sleep:
            p.closed = 1
            p.eyeOpen = 0.15
            p.lookY = 3
            p.smile = 3
            p.smileWidth = 9
            p.tilt = 6
            p.float = 0
            p.slowFloat = 1
            p.sway = 0.35
            p.sleepZ = 1
        }
        return p
    }

    nonisolated static func lerp(_ a: GeniePose, _ b: GeniePose, _ t: Double) -> GeniePose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return GeniePose(
            eyeOpen: m(a.eyeOpen, b.eyeOpen), lookX: m(a.lookX, b.lookX), lookY: m(a.lookY, b.lookY),
            happy: m(a.happy, b.happy), closed: m(a.closed, b.closed),
            smile: m(a.smile, b.smile), smileWidth: m(a.smileWidth, b.smileWidth), tilt: m(a.tilt, b.tilt),
            float: m(a.float, b.float), slowFloat: m(a.slowFloat, b.slowFloat), sway: m(a.sway, b.sway),
            wave: m(a.wave, b.wave), bounce: m(a.bounce, b.bounce),
            antennaPulse: m(a.antennaPulse, b.antennaPulse), sleepZ: m(a.sleepZ, b.sleepZ)
        )
    }
}

/// A mood blend in flight: `from` -> `to`, started at `start`.
struct GenieMoodBlend: Sendable, Equatable {
    var from: GeniePose
    var to: GeniePose
    var start: Date

    static let duration: TimeInterval = 0.5

    nonisolated init(settled pose: GeniePose) {
        from = pose
        to = pose
        start = .distantPast
    }

    nonisolated init(from: GeniePose, to: GeniePose, start: Date) {
        self.from = from
        self.to = to
        self.start = start
    }

    nonisolated func pose(at date: Date) -> GeniePose {
        let raw = date.timeIntervalSince(start) / Self.duration
        guard raw < 1 else { return to }
        let x = max(0, raw)
        // easeInOutCubic
        let eased = x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        return GeniePose.lerp(from, to, eased)
    }

    nonisolated var isSettled: Bool { from == to }
}

/// Everything one Canvas frame needs. Sendable so the renderer can run anywhere.
struct GenieFrame: Sendable {
    var pose: GeniePose
    /// Seconds; `0` when motion is reduced (every oscillator rests at t = 0).
    var time: Double
    /// Rendered width of the body (the web `size`).
    var width: CGFloat
}

enum GenieRenderer {
    // Web colours.
    static let graphite = Color(red: 0x3c / 255, green: 0x43 / 255, blue: 0x47 / 255) // #3c4347
    static let charcoal = Color(red: 0x2b / 255, green: 0x2d / 255, blue: 0x30 / 255) // #2b2d30
    static let teal = Color(red: 0x3c / 255, green: 0x75 / 255, blue: 0x84 / 255)     // #3c7584
    /// hsl(187 70% 52%), the head glow.
    static let glow: Color = {
        let c = IntentColorToken.hslToRGB(h: 187, s: 0.70, l: 0.52)
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1)
    }()

    /// The 3-unit web outline, thickened at small sizes so it never drops under ~0.75pt.
    nonisolated static func strokeWidth(scale: CGFloat) -> CGFloat {
        max(3, 0.75 / max(scale, 0.0001))
    }

    // MARK: Oscillators (all return 0 at t = 0, so reduced motion is the rest pose)

    /// coach-float: 0 -> -13 -> 0 over 3.6s, ease-in-out (a raised cosine).
    nonisolated static func float(_ t: Double, period: Double) -> Double {
        -13 * (0.5 - 0.5 * cos(2 * .pi * t / period))
    }

    /// coach-blink: pill scaleY 1 -> 0.1 -> 1 in the first 7% of every 4.4s.
    nonisolated static func blink(_ t: Double) -> Double {
        let phase = t.truncatingRemainder(dividingBy: 4.4) / 4.4
        guard phase < 0.07 else { return 1 }
        let x = abs(phase - 0.035) / 0.035 // 1 -> 0 -> 1
        return 0.1 + 0.9 * x
    }

    // MARK: Drawing

    nonisolated static func draw(_ context: inout GraphicsContext, canvasSize: CGSize, frame f: GenieFrame) {
        let p = f.pose
        let t = f.time
        let scale = f.width / GenieGeometry.viewBox.width
        let lw = strokeWidth(scale: scale)
        let k = lw / 3 // relative thickening for the thinner strokes
        let pad = f.width * GenieGeometry.overflow

        // viewBox -> canvas
        context.translateBy(x: pad, y: pad)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -GenieGeometry.viewBox.minX, y: -GenieGeometry.viewBox.minY)

        // Float (+ the slow sleep float, + the cheer hop).
        let floatY = p.float * float(t, period: 3.6)
            + p.slowFloat * 0.6 * float(t, period: 7.2)
            + p.bounce * -16 * abs(sin(.pi * t / 0.42))
        context.translateBy(x: 0, y: floatY)

        // The sleep "z"s ride the float but not the sway.
        if p.sleepZ > 0.01 { drawSleepZ(&context, t: t, opacity: p.sleepZ, lineWidth: lw * 0.8) }

        // Sway about the CSS transform-origin, plus the mood tilt and the wave rock.
        let swayDeg = p.sway * 2.2 * sin(2 * .pi * t / 6)
            + p.tilt
            + p.wave * 7 * sin(2 * .pi * t / 0.9)
        let pivot = GenieGeometry.pivot
        context.translateBy(x: pivot.x, y: pivot.y)
        context.rotate(by: .degrees(swayDeg))
        context.translateBy(x: -pivot.x, y: -pivot.y)

        let outline = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
        let white = GraphicsContext.Shading.color(.white)

        // Tail: three genie swirls, each with its own bounding-box gradient.
        for swirl in tailPaths() {
            let box = swirl.boundingRect
            context.fill(swirl, with: .linearGradient(
                Gradient(colors: [graphite, teal]),
                startPoint: CGPoint(x: box.minX, y: box.minY),
                endPoint: CGPoint(x: box.maxX, y: box.maxY)))
            context.stroke(swirl, with: white, style: outline)
        }

        // Antenna (pulses while thinking).
        var antenna = Path()
        antenna.move(to: CGPoint(x: 120, y: 58))
        antenna.addLine(to: CGPoint(x: 120, y: 42))
        context.stroke(antenna, with: white, style: outline)
        let pulse = 0.5 - 0.5 * cos(2 * .pi * t / 1.6) // 0...1, slow
        if p.antennaPulse > 0.01 {
            let haloR = 6 + 6 * pulse
            var halo = context
            halo.opacity = p.antennaPulse * (0.55 - 0.4 * pulse)
            halo.fill(Path(ellipseIn: CGRect(x: 120 - haloR, y: 36 - haloR, width: haloR * 2, height: haloR * 2)),
                      with: .color(IntentColorToken.sessionsCyan.color))
        }
        let ballR = 5 + p.antennaPulse * 1.2 * pulse
        context.fill(Path(ellipseIn: CGRect(x: 120 - ballR, y: 36 - ballR, width: ballR * 2, height: ballR * 2)), with: white)

        // Ears. While waving, the right ear wiggles like a little hand.
        let leftEar = Path(roundedRect: CGRect(x: 54, y: 96, width: 10, height: 26), cornerRadius: 5)
        context.fill(leftEar, with: .color(charcoal))
        context.stroke(leftEar, with: white, style: outline)
        do {
            var ear = context
            let lift = p.wave * (-5 - 4 * sin(2 * .pi * t / 0.3))
            let earPivot = CGPoint(x: 181, y: 122)
            ear.translateBy(x: earPivot.x, y: earPivot.y + lift)
            ear.rotate(by: .degrees(p.wave * 18 * sin(2 * .pi * t / 0.3)))
            ear.translateBy(x: -earPivot.x, y: -earPivot.y)
            let rightEar = Path(roundedRect: CGRect(x: 176, y: 96, width: 10, height: 26), cornerRadius: 5)
            ear.fill(rightEar, with: .color(charcoal))
            ear.stroke(rightEar, with: white, style: outline)
        }

        // Head: radial glass gradient (objectBoundingBox cx=1 cy=1 r=1.1 -> bottom-right corner).
        let headRect = CGRect(x: 63, y: 58, width: 114, height: 106)
        let head = Path(roundedRect: headRect, cornerRadius: 34)
        context.fill(head, with: .radialGradient(
            Gradient(stops: [
                .init(color: glow, location: 0),
                .init(color: graphite, location: 0.55),
                .init(color: charcoal, location: 1),
            ]),
            center: CGPoint(x: headRect.maxX, y: headRect.maxY),
            startRadius: 0,
            endRadius: 1.1 * headRect.width))
        context.stroke(head, with: white, style: outline)

        // Glass sheen along the top.
        var sheen = Path()
        sheen.move(to: CGPoint(x: 84, y: 68))
        sheen.addQuadCurve(to: CGPoint(x: 156, y: 68), control: CGPoint(x: 120, y: 60))
        do {
            var c = context
            c.opacity = 0.35
            c.stroke(sheen, with: white, style: StrokeStyle(lineWidth: 2 * k, lineCap: .round))
        }

        // Face panel.
        context.fill(Path(roundedRect: CGRect(x: 80, y: 75, width: 80, height: 64), cornerRadius: 22), with: .color(.black))

        // Eyes.
        drawEyes(&context, pose: p, blink: blink(t), lineWidth: lw * 1.1)

        // Smile.
        var smile = Path()
        smile.move(to: CGPoint(x: 120 - p.smileWidth, y: 124))
        smile.addQuadCurve(to: CGPoint(x: 120 + p.smileWidth, y: 124), control: CGPoint(x: 120, y: 124 + p.smile))
        context.stroke(smile, with: white, style: outline)
    }

    nonisolated static func tailPaths() -> [Path] {
        var a = Path()
        a.move(to: CGPoint(x: 86, y: 168))
        a.addQuadCurve(to: CGPoint(x: 150, y: 168), control: CGPoint(x: 118, y: 152))
        a.addQuadCurve(to: CGPoint(x: 86, y: 168), control: CGPoint(x: 118, y: 186))
        a.closeSubpath()

        var b = Path()
        b.move(to: CGPoint(x: 102, y: 184))
        b.addQuadCurve(to: CGPoint(x: 154, y: 186), control: CGPoint(x: 128, y: 171))
        b.addQuadCurve(to: CGPoint(x: 106, y: 194), control: CGPoint(x: 134, y: 200))
        b.closeSubpath()

        var c = Path()
        c.move(to: CGPoint(x: 126, y: 196))
        c.addQuadCurve(to: CGPoint(x: 157, y: 202), control: CGPoint(x: 144, y: 192))
        c.addQuadCurve(to: CGPoint(x: 159, y: 215), control: CGPoint(x: 167, y: 210))
        c.addQuadCurve(to: CGPoint(x: 126, y: 196), control: CGPoint(x: 143, y: 210))
        c.closeSubpath()

        // Back to front, as in the SVG.
        return [a, b, c]
    }

    nonisolated static func drawEyes(_ context: inout GraphicsContext, pose p: GeniePose, blink: Double, lineWidth: CGFloat) {
        let centers = [CGPoint(x: 102, y: 104.5), CGPoint(x: 138, y: 104.5)]
        let pillOpacity = max(0, 1 - max(p.happy, p.closed))
        let arcStyle = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)

        for base in centers {
            let c = CGPoint(x: base.x + p.lookX, y: base.y + p.lookY)

            if pillOpacity > 0.01 {
                let h = max(1.5, 21 * p.eyeOpen * blink)
                let rect = CGRect(x: c.x - 6, y: c.y - h / 2, width: 12, height: h)
                var e = context
                e.opacity = pillOpacity
                e.fill(Path(roundedRect: rect, cornerRadius: min(6, h / 2)), with: .color(.white))
            }
            if p.happy > 0.01 {
                // "^": an upturned arc.
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - 7, y: c.y + 4))
                arc.addQuadCurve(to: CGPoint(x: c.x + 7, y: c.y + 4), control: CGPoint(x: c.x, y: c.y - 8))
                var e = context
                e.opacity = p.happy
                e.stroke(arc, with: .color(.white), style: arcStyle)
            }
            if p.closed > 0.01 {
                // Sleeping: a soft downturned lid.
                var arc = Path()
                arc.move(to: CGPoint(x: c.x - 7, y: c.y))
                arc.addQuadCurve(to: CGPoint(x: c.x + 7, y: c.y), control: CGPoint(x: c.x, y: c.y + 7))
                var e = context
                e.opacity = p.closed
                e.stroke(arc, with: .color(.white), style: arcStyle)
            }
        }
    }

    /// Two small "z"s drifting up and to the right of the antenna, staggered.
    nonisolated static func drawSleepZ(_ context: inout GraphicsContext, t: Double, opacity: Double, lineWidth: CGFloat) {
        let period = 2.8
        for i in 0..<2 {
            let phase = ((t + Double(i) * period / 2) / period).truncatingRemainder(dividingBy: 1)
            let size = 9 + 5 * phase
            let origin = CGPoint(x: 150 + 22 * phase, y: 48 - 26 * phase)
            var z = Path()
            z.move(to: origin)
            z.addLine(to: CGPoint(x: origin.x + size, y: origin.y))
            z.addLine(to: CGPoint(x: origin.x, y: origin.y + size))
            z.addLine(to: CGPoint(x: origin.x + size, y: origin.y + size))
            var c = context
            // Fade in, hold, fade out.
            c.opacity = opacity * min(1, phase * 5) * min(1, (1 - phase) * 2.5) * 0.9
            c.stroke(z, with: .color(.white), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}
#endif

import Foundation

/// Where the camera stands on the how-to page, so the lifter and the gear stay inside the free
/// part of the picture from every side, with the sun behind them.
public struct HowToFraming: Sendable {
    /// The part of the picture nothing covers: between the exercise's name and the buttons.
    public struct Space: Sendable, Equatable {
        public var width, top, height: Float
        /// The sun's middle stays below this, clear of the name.
        public var sunTop: Float

        public init(width: Float, top: Float, height: Float, sunTop: Float) {
            (self.width, self.top, self.height, self.sunTop) = (width, top, height, sunTop)
        }
    }

    /// How large the exercise is drawn (points per slope), and how far it reaches down and up.
    struct Fit { var scale, low, high: Float }

    /// Everything the drawing code needs to know about the camera and the lamps.
    public struct Shot: Sendable {
        /// Model space to the screen, by column.
        public var toScreen: [SIMD4<Float>]
        /// Model space to the key light's picture, by column.
        public var toShadow: [SIMD4<Float>]
        public var eye: SIMD3<Float>
        public var lightTurn: SIMD2<Float>
        public var distance, middle, pitch, sunHeight: Float
        /// The camera's target in model space.
        public var target: SIMD3<Float>
        /// Radians between model and room.
        public var turn: Float
    }

    /// Distance from the lifter's middle to the sun.
    static let sun: Float = 6.1
    /// Half the picture's height at 1 metre, for the page's 26 degree lens.
    public static let lens: Float = 0.23087

    let camera: LifterMotion.Camera
    /// Every 15 degrees: left, low, right, high of the lifter and what moves, then of the rest.
    let bounds: [[Float]]

    func fits(_ space: Space, focal: Float) -> [Fit] {
        // The video's frame: a tall rack may stick out of it, the lifter may not.
        let t = tan(camera.fov * .pi / 360)
        let each = bounds.map { b -> Fit in
            let left = min(b[0], max(b[4], -t)), low = min(b[1], max(b[5], -t))
            let right = max(b[2], min(b[6], t)), high = max(b[3], min(b[7], t))
            let scale = min(space.width / 2 / max(-left, right), space.height / (high - low))
            // Not closer than 4.4 m, where a plank seen from the front would bulge.
            return Fit(scale: min(scale, camera.d * focal / 4.4), low: low, high: high)
        }
        // Softened, so turning doesn't jump closer and farther.
        let n = each.count
        return each.indices.map { i in
            var f = Fit(scale: 0, low: 0, high: 0)
            for (k, w) in zip(-2...2, [1, 4, 6, 4, 1] as [Float]) {
                let o = each[(i + k + n) % n]
                f.scale += o.scale * w / 16
                f.low += o.low * w / 16
                f.high += o.high * w / 16
            }
            return f
        }
    }

    private func middle(_ f: Fit, _ space: Space) -> Float {
        // Something low, like a bench, stands near the bottom, so the sun has room above it.
        let slack = max(0, space.height - (f.high - f.low) * f.scale)
        return space.top + space.height - 0.2 * slack + f.low * f.scale
    }

    /// `picture`: the height the lens fills. `size`: the whole view, in points.
    public func shot(yaw: Float, space: Space, picture: Float, size: SIMD2<Float>) -> Shot {
        let focal = picture * 0.5 / Self.lens
        let all = fits(space, focal: focal), n = Float(all.count)
        var x = (yaw / (2 * .pi) * n).truncatingRemainder(dividingBy: n)
        if x < 0 { x += n }
        let i = min(Int(x), all.count - 1), u = x - Float(i), a = all[i], b = all[(i + 1) % all.count]
        let fit = Fit(scale: a.scale * (1 - u) + b.scale * u, low: a.low * (1 - u) + b.low * u, high: a.high * (1 - u) + b.high * u)
        let distance = camera.d * focal / fit.scale, middle = middle(fit, space)

        let pitch = camera.el * .pi / 180, az = camera.az * .pi / 180
        let target = SIMD3(camera.at[0], camera.at[1], camera.at[2])
        // The sun hangs behind the lifter; when the camera looks down it sinks, to stay in the picture.
        let front = all[0]
        let q = (self.middle(front, space) - space.sunTop) / focal, d0 = camera.d * focal / front.scale
        let rise = (q * (d0 + Self.sun * cos(pitch)) - Self.sun * sin(pitch)) / (cos(pitch) + q * sin(pitch))
        let sunHeight = min(0.78, max(0, target.y + rise))

        let angle = az + yaw
        let back = SIMD3(sin(angle) * cos(pitch), sin(pitch), cos(angle) * cos(pitch))
        let right = SIMD3(cos(angle), 0, -sin(angle)), up = back.cross(right)
        let eye = target + back * distance
        func row(_ v: SIMD3<Float>) -> SIMD4<Float> { SIMD4(v, -(v * eye).sum()) }
        let near: Float = 0.3, far: Float = 30
        let depth = row(-back)
        let toScreen = Self.columns(row(right) * (2 * focal / size.x),
                                    row(up) * (2 * focal / size.y) + depth * (1 - 2 * middle / size.y),
                                    depth * (far / (far - near)) + SIMD4(0, 0, 0, -far * near / (far - near)),
                                    depth)

        // The key light looks at the lifter from the front right and follows most of a turn.
        let c = cos(yaw * 0.85), s = sin(yaw * 0.85)
        let l = SIMD3(c * 2.4 + s * 2.6, 4, -s * 2.4 + c * 2.6).unit
        let lr = SIMD3(l.z, 0, -l.x).unit, lu = l.cross(lr)
        let center = SIMD3(target.x, 0.9, target.z), size: Float = 3.8
        let toShadow = Self.columns(SIMD4(lr / size, 0.5 - (lr * center).sum() / size),
                                    SIMD4(-lu / size, 0.5 + (lu * center).sum() / size),
                                    SIMD4(-l / 8, 0.5 + (l * center).sum() / 8),
                                    SIMD4(0, 0, 0, 1))
        return Shot(toScreen: toScreen, toShadow: toShadow, eye: eye, lightTurn: SIMD2(c, s), distance: distance,
                    middle: middle, pitch: pitch, sunHeight: sunHeight, target: target, turn: az)
    }

    private static func columns(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>, _ d: SIMD4<Float>) -> [SIMD4<Float>] {
        (0..<4).map { SIMD4(a[$0], b[$0], c[$0], d[$0]) }
    }
}

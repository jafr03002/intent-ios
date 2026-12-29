import Foundation
import Testing
@testable import IntentMotion

/// The app's lifter against the animation kit the videos were made with. truth.json is written by
/// docs/training-tutorials/source/app/truth.py.
@Suite struct LifterMotionTests {
    struct Truth: Decodable {
        var seconds: Double, time: Double, points: [Int], at: [[Float]], gearLow: [Float], gearHigh: [Float]
    }

    static let truth: [String: Truth] = {
        let url = Bundle.module.url(forResource: "truth", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONDecoder().decode([String: Truth].self, from: Data(contentsOf: url))
    }()
    static let kit = try! LifterKit(read("shared"))

    static func read(_ key: String) throws -> Data {
        let packed = try Data(contentsOf: #require(LifterLibrary.url(key)))
        #if canImport(Darwin)
        return try (packed as NSData).decompressed(using: .zlib) as Data
        #else
        return Inflate.unpack(packed)
        #endif
    }

    @Test func thereAre91() { #expect(Self.truth.count == 91) }

    @Test(arguments: truth.keys.sorted()) func movesLikeTheVideo(key: String) throws {
        let truth = try #require(Self.truth[key])
        let motion = try LifterMotion(Self.read(key), kit: Self.kit)
        #expect(motion.seconds == truth.seconds)
        let work = LifterMotion.Workspace(), nodes = motion.nodes(at: truth.time)
        #expect(nodes.count == motion.nodeCount)
        motion.coarseSkin(at: truth.time, nodes, work)
        for (v, p) in zip(truth.points, truth.at) {
            let off = work.points[v] - SIMD3(p[0], p[1], p[2])
            #expect((off * off).sum().squareRoot() < 0.0012, "\(key) point \(v)")
        }

        // The gear: its outer edges are where the kit has them.
        var gear = motion.gear
        gear.withUnsafeMutableBufferPointer { motion.writeGear(at: truth.time, work, to: $0.baseAddress!) }
        var low = SIMD3<Float>(repeating: 99), high = -low
        for g in gear {
            let n = nodes[Int(g.node)]
            let p = LifterMotion.turn(n.turn, SIMD3(g.x, g.y, g.z) * n.size) + n.at
            low = low.min(p)
            high = high.max(p)
        }
        for i in 0..<3 {
            #expect(abs(low[i] - truth.gearLow[i]) < 0.001, "\(key) low \(i)")
            #expect(abs(high[i] - truth.gearHigh[i]) < 0.001, "\(key) high \(i)")
        }
        #expect(motion.gearIndices.allSatisfy { Int($0) < gear.count })
        #expect(gear.allSatisfy { abs(SIMD3($0.nx, $0.ny, $0.nz).length - 1) < 0.01 }, "\(key) directions")
    }

    @Test func theLoopHasNoJump() throws {
        let motion = try LifterMotion(Self.read("leg_ext"), kit: Self.kit)
        let a = motion.nodes(at: 0), b = motion.nodes(at: motion.seconds), c = motion.nodes(at: -motion.seconds * 3)
        for i in a.indices { #expect((a[i].at - b[i].at).length < 1e-4 && (a[i].at - c[i].at).length < 1e-4) }
    }

    @Test func theSkinIsWhole() throws {
        let motion = try LifterMotion(Self.read("leg_ext"), kit: Self.kit), n = Self.kit.skinPoints
        #expect(n == 53514 && Self.kit.skinIndices.count == 53512 * 6 && motion.paint.count == n * 6)
        #expect(Self.kit.light.count == 66 * 192 * 4)
        var out = [Float](repeating: .nan, count: n * 6)
        let work = LifterMotion.Workspace()
        let start = Date()
        for i in 0..<20 {
            let t = Double(i) / 4
            out.withUnsafeMutableBufferPointer { motion.writeSkin(at: t, motion.nodes(at: t), work, to: $0.baseAddress!) }
        }
        print("one frame: \(Date().timeIntervalSince(start) / 20 * 1000) ms")
        #expect(out.allSatisfy { $0.isFinite && abs($0) < 3 })
        // Only the thighs are red.
        #expect(motion.paint.enumerated().contains { $0.offset % 6 == 0 && $0.element > 0.5 })
        #expect(!motion.paint.enumerated().contains { $0.offset % 6 == 1 && $0.element > -1 })
    }

    @Test func aBrokenFileIsRefused() throws {
        let good = try Self.read("leg_ext")
        #expect(throws: (any Error).self) { try LifterMotion(Data(), kit: Self.kit) }
        #expect(throws: (any Error).self) { try LifterMotion(good.prefix(good.count / 2), kit: Self.kit) }
        #expect(LifterLibrary.url("../shared") == nil && LifterLibrary.url("no_such_thing") == nil)
    }

    /// From every side the lifter stays inside the free part of the picture.
    @Test(arguments: truth.keys.sorted()) func staysInThePicture(key: String) throws {
        let motion = try LifterMotion(Self.read(key), kit: Self.kit), work = LifterMotion.Workspace()
        let nodes = motion.nodes(at: 1), size = SIMD2<Float>(393, 717)
        motion.coarseSkin(at: 1, nodes, work)
        let space = HowToFraming.Space(width: 369, top: 111, height: 338, sunTop: 150)
        for step in 0..<24 {
            let shot = motion.framing.shot(yaw: Float(step) * .pi / 12, space: space, picture: 517, size: size)
            var low = SIMD2<Float>(repeating: 9999), high = -low
            for p in work.points {
                let m = shot.toScreen
                var c: SIMD4<Float> = m[3] + m[0] * p.x
                c += m[1] * p.y
                c += m[2] * p.z
                let x: Float = (c.x / c.w + 1) / 2, y: Float = (1 - c.y / c.w) / 2
                let s = SIMD2<Float>(x, y) * size
                low = low.min(s)
                high = high.max(s)
            }
            let wide = low.x > -6 && high.x < size.x + 6
            let tall = low.y > space.top - 24 && high.y < space.top + space.height + 24
            #expect(wide && tall,
                    "\(key) at \(step * 15) degrees: \(low) \(high)")
            #expect(shot.sunHeight >= 0 && shot.distance > 3 && shot.distance < 14, "\(key): \(shot.distance)")
        }
    }
}

private extension SIMD3<Float> {
    var length: Float { (self * self).sum().squareRoot() }
    func min(_ o: Self) -> Self { pointwiseMin(self, o) }
    func max(_ o: Self) -> Self { pointwiseMax(self, o) }
}

private extension SIMD2<Float> {
    func min(_ o: Self) -> Self { pointwiseMin(self, o) }
    func max(_ o: Self) -> Self { pointwiseMax(self, o) }
}

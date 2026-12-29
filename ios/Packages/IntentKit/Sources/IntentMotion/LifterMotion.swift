import Foundation

/// One exercise on the how-to page: how the lifter and the gear move, second by second.
///
/// The bones and the loose parts of the gear follow an average pose plus a few "directions",
/// each with one number per frame. The skin follows the bones, plus the small changes of shape
/// that bones can't make: shoulders, the fold of the hip, skin on a pad.
public final class LifterMotion: Sendable {
    public struct Camera: Decodable, Sendable {
        /// Degrees around the lifter and above the horizon, metres away, the point it looks at.
        public var az: Float, el: Float, d: Float
        public var at: [Float]
        public var fov: Float
    }

    struct Worked: Decodable { var muscles: [String]; var side: Float }

    struct Header: Decodable {
        var frames: Int, seconds: Double, nodes: Int, rigK: Int, skinK: Int, soft: Int
        var primary: Worked, secondary: Worked
        var camera: Camera
        var bounds: [[Float]]
    }

    /// A shape that bends while it moves (a resistance band).
    private struct Soft: Sendable {
        var first: Int
        var mean: [SIMD3<Float>]
        var basis: [[SIMD3<Float>]]
        var coef: [Float]
        var indices: [UInt32]
        var place: Place
    }

    /// Where a shape sits on the part it belongs to.
    private struct Place: Sendable {
        var x, y, z, at: SIMD3<Float>

        /// Rows of a 3 x 4 matrix, spread over `n` parts.
        init(_ a: [Float], _ i: Int, of n: Int) {
            func column(_ c: Int) -> SIMD3<Float> { SIMD3(a[c * n + i], a[(4 + c) * n + i], a[(8 + c) * n + i]) }
            (x, y, z, at) = (column(0), column(1), column(2), column(3))
        }

        func point(_ p: SIMD3<Float>) -> SIMD3<Float> { x * p.x + y * p.y + z * p.z + at }
        func normal(_ n: SIMD3<Float>) -> SIMD3<Float> {
            let a = x * (n.x / (x * x).sum()), b = y * (n.y / (y * y).sum()), c = z * (n.z / (z * z).sum())
            return (a + b + c).unit
        }
    }

    public struct Node: Sendable {
        var turn: SIMD4<Float> = SIMD4(0, 0, 0, 1)
        var at: SIMD3<Float> = .zero
        var size: SIMD3<Float> = .one
    }

    /// What the drawing code reads for one point of the gear.
    public struct GearPoint: Sendable {
        public var x, y, z, nx, ny, nz: Float
        public var node, material: UInt16

        init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, node: UInt16, material: UInt16) {
            (x, y, z, nx, ny, nz) = (p.x, p.y, p.z, n.x, n.y, n.z)
            self.node = node
            self.material = material
        }
    }

    public let seconds: Double
    public let framing: HowToFraming
    /// Per visible skin point: worked muscle, helping muscle, fibre, muscle edge, shorts, hair.
    public let paint: [Float]
    public let gear: [GearPoint]
    public let gearIndices: [UInt32]
    /// The room itself, the bones, then the loose parts.
    public let nodeCount: Int
    /// The gear's points change from frame to frame.
    public var gearBends: Bool { !soft.isEmpty }

    private let kit: LifterKit
    private let header: Header
    private let rigMean, rigBasis, rigCoef: [Float]
    private let skinAt: [Int32]
    private let skinMean: [SIMD3<Float>]
    private let skinBasis: [[SIMD3<Float>]]
    private let skinCoef: [Float]
    private let soft: [Soft]

    public init(_ data: Data, kit: LifterKit) throws {
        self.kit = kit
        let file = try PackedFile(data)
        header = try JSONDecoder().decode(Header.self, from: file.header)
        seconds = header.seconds
        framing = HowToFraming(camera: header.camera, bounds: header.bounds)
        nodeCount = 1 + kit.boneHeads.count + header.nodes
        rigMean = try file.floats("rigMean")
        rigBasis = try file.floats("rigBasis")
        rigCoef = try file.floats("rigCoef")
        guard rigMean.count == kit.boneHeads.count * 7 + header.nodes * 10,
              rigBasis.count == rigMean.count * header.rigK, rigCoef.count == header.frames * header.rigK
        else { throw PackedFile.Problem.notAPackedFile }
        if file.has("skinAt") {
            skinAt = try file.ints("skinAt")
            skinMean = LifterKit.points(try file.floats("skinMean"))
            skinBasis = Self.basis(try file.floats("skinBasis"), header.skinK)
            skinCoef = try file.floats("skinCoef")
        } else {
            (skinAt, skinMean, skinBasis, skinCoef) = ([], [], [], [])
        }

        // The worked muscles; one side only when just one arm or leg works.
        func worked(_ w: Worked) -> [Float] {
            var out = [Float](repeating: -1, count: kit.skinPoints)
            for name in w.muscles {
                guard let muscle = kit.muscles[name] else { continue }
                for i in out.indices { out[i] = max(out[i], muscle[i]) }
            }
            if w.side != 0 { for i in out.indices where kit.restSide[i] * w.side < -1e-6 { out[i] = -1 } }
            return out
        }
        let main = worked(header.primary), help = worked(header.secondary)
        var paint: [Float] = []
        paint.reserveCapacity(main.count * 6)
        for i in main.indices { paint += [main[i], help[i], kit.fibre[i], kit.edge[i], kit.shorts[i], kit.hair[i]] }
        self.paint = paint

        let parts = try file.ints("parts"), places = try file.floats("place"), n = parts.count / 3
        var gear: [GearPoint] = [], indices: [UInt32] = [], soft: [Soft] = []
        for i in 0..<n {
            let shape = Int(parts[i]), material = UInt16(parts[n + i]), node = UInt16(parts[2 * n + i] + 1)
            guard Int(material) < kit.materials.count, Int(node) < nodeCount else { throw PackedFile.Problem.notAPackedFile }
            let place = Place(places, i, of: n), first = UInt32(gear.count)
            if shape >= 0 {
                guard shape < kit.shapes.count else { throw PackedFile.Problem.notAPackedFile }
                let s = kit.shapes[shape]
                for (p, d) in zip(s.points, s.normals) { gear.append(GearPoint(place.point(p), place.normal(d), node: node, material: material)) }
                indices += s.indices.map { $0 + first }
            } else {
                let name = "soft\(-shape - 1)", coef = try file.floats(name + "Coef")
                let bend = Soft(first: gear.count, mean: LifterKit.points(try file.floats(name + "Mean")),
                                basis: Self.basis(try file.floats(name + "Basis"), coef.count / header.frames), coef: coef,
                                indices: try file.ints(name + "Index").map { UInt32($0) }, place: place)
                for p in bend.mean { gear.append(GearPoint(place.point(p), SIMD3(0, 1, 0), node: node, material: material)) }
                indices += bend.indices.map { $0 + first }
                soft.append(bend)
            }
        }
        self.gear = gear
        gearIndices = indices
        self.soft = soft
    }

    private static func basis(_ a: [Float], _ k: Int) -> [[SIMD3<Float>]] {
        guard k > 0 else { return [] }
        let n = a.count / k
        return (0..<k).map { LifterKit.points(Array(a[($0 * n)..<(($0 + 1) * n)])) }
    }

    /// The numbers per direction at a moment, between two frames.
    private func mix(_ coef: [Float], _ k: Int, _ time: Double) -> [Float] {
        let frames = header.frames, rate = Double(frames) / seconds
        var x = (time * rate).truncatingRemainder(dividingBy: Double(frames))
        if x < 0 { x += Double(frames) }
        let i = min(Int(x), frames - 1), j = (i + 1) % frames, f = Float(x - Double(i))
        return (0..<k).map { coef[$0 * frames + i] * (1 - f) + coef[$0 * frames + j] * f }
    }

    // MARK: One moment

    /// Room for the sums in between, so a frame doesn't ask for new memory. One per thread.
    public final class Workspace {
        var points: [SIMD3<Float>] = []
        fileprivate var visible: [SIMD3<Float>] = []
        fileprivate var normals: [SIMD3<Float>] = []
        public init() {}
    }

    /// Where every bone and loose part is.
    public func nodes(at time: Double) -> [Node] {
        var all = rigMean
        let w = mix(rigCoef, header.rigK, time), n = all.count
        all.withUnsafeMutableBufferPointer { all in
            rigBasis.withUnsafeBufferPointer { basis in
                for k in w.indices { for i in 0..<n { all[i] += w[k] * basis[k * n + i] } }
            }
        }
        let bones = kit.boneHeads.count
        return [Node()] + (0..<(bones + header.nodes)).map { i in
            let o = i < bones ? i * 7 : bones * 7 + (i - bones) * 10
            let q = SIMD4(all[o], all[o + 1], all[o + 2], all[o + 3])
            return Node(turn: q / (q * q).sum().squareRoot(), at: SIMD3(all[o + 4], all[o + 5], all[o + 6]),
                        size: i < bones ? .one : SIMD3(all[o + 7], all[o + 8], all[o + 9]))
        }
    }

    /// Two 4 x 4 matrices per node, by column: for points and for normals.
    public func write(_ nodes: [Node], to out: UnsafeMutablePointer<SIMD4<Float>>) {
        for (i, n) in nodes.enumerated() {
            let axes = [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)].map { Self.turn(n.turn, $0) }
            for k in 0..<3 {
                out[i * 8 + k] = SIMD4(axes[k] * n.size[k], 0)
                out[i * 8 + 4 + k] = SIMD4(axes[k] / n.size[k], 0)
            }
            out[i * 8 + 3] = SIMD4(n.at, 1)
            out[i * 8 + 7] = SIMD4(0, 0, 0, 1)
        }
    }

    /// The visible skin: position and direction of every point, six numbers each.
    public func writeSkin(at time: Double, _ nodes: [Node], _ work: Workspace, to out: UnsafeMutablePointer<Float>) {
        coarseSkin(at: time, nodes, work)
        let count = kit.skinPoints
        if work.visible.count != count { work.visible = [SIMD3<Float>](repeating: .zero, count: count) }
        kit.smooth.apply(work.points, to: &work.visible)
        Self.normals(work.visible, kit.smooth.indices, &work.normals)
        work.visible.withUnsafeBufferPointer { p in
            work.normals.withUnsafeBufferPointer { n in
                for i in 0..<count {
                    let a = p[i], b = n[i], o = out + i * 6
                    (o[0], o[1], o[2], o[3], o[4], o[5]) = (a.x, a.y, a.z, b.x, b.y, b.z)
                }
            }
        }
    }

    /// The gear that bends, at this moment.
    public func writeGear(at time: Double, _ work: Workspace, to out: UnsafeMutablePointer<GearPoint>) {
        for s in soft {
            var p = s.mean
            let w = mix(s.coef, s.basis.count, time)
            for k in w.indices { for i in p.indices { p[i] += s.basis[k][i] * w[k] } }
            Self.normals(p, s.indices, &work.normals)
            for i in p.indices {
                let old = out[s.first + i]
                out[s.first + i] = GearPoint(s.place.point(p[i]), s.place.normal(work.normals[i]), node: old.node, material: old.material)
            }
        }
    }

    /// The body before smoothing. Bones blend as dual quaternions, which keeps the volume in
    /// deep bends.
    func coarseSkin(at time: Double, _ nodes: [Node], _ work: Workspace) {
        work.points = kit.rest
        let w = mix(skinCoef, skinBasis.count, time)
        work.points.withUnsafeMutableBufferPointer { p in
            for (i, at) in skinAt.enumerated() { p[Int(at)] += skinMean[i] }
            for k in w.indices {
                skinBasis[k].withUnsafeBufferPointer { b in
                    skinAt.withUnsafeBufferPointer { at in for i in 0..<at.count { p[Int(at[i])] += b[i] * w[k] } }
                }
            }
        }
        let bones = kit.boneHeads.count
        var real: [SIMD4<Float>] = [], dual: [SIMD4<Float>] = []
        for i in 0..<bones {
            let n = nodes[i + 1], q = n.turn, t = n.at - Self.turn(q, kit.boneHeads[i])
            real.append(q)
            let v = SIMD3(q.x, q.y, q.z), c = t * q.w + t.cross(v)
            dual.append(SIMD4(c, -(t * v).sum()) * 0.5)
        }
        let count = work.points.count
        work.points.withUnsafeMutableBufferPointer { p in
        real.withUnsafeBufferPointer { real in
        dual.withUnsafeBufferPointer { dual in
        kit.boneAt.withUnsafeBufferPointer { boneAt in
        kit.boneWeight.withUnsafeBufferPointer { boneWeight in
            for v in 0..<count {
                let first = real[Int(boneAt[v * 6])]
                var r = SIMD4<Float>.zero, d = SIMD4<Float>.zero
                for k in (v * 6)..<(v * 6 + 6) {
                    var w = boneWeight[k]
                    if w == 0 { continue }
                    let b = Int(boneAt[k])
                    if (real[b] * first).sum() < 0 { w = -w }
                    r += real[b] * w
                    d += dual[b] * w
                }
                let l = 1 / (r * r).sum().squareRoot()
                r *= l
                d *= l
                let rv = SIMD3(r.x, r.y, r.z), dv = SIMD3(d.x, d.y, d.z)
                p[v] = Self.turn(r, p[v]) + (dv * r.w - rv * d.w + rv.cross(dv)) * 2
            }
        }}}}}
    }

    @inline(__always) static func turn(_ q: SIMD4<Float>, _ v: SIMD3<Float>) -> SIMD3<Float> {
        let u = SIMD3(q.x, q.y, q.z), t = u.cross(v) * 2
        return v + t * q.w + u.cross(t)
    }

    static func normals(_ p: [SIMD3<Float>], _ indices: [UInt32], _ out: inout [SIMD3<Float>]) {
        out.removeAll(keepingCapacity: true)
        out.append(contentsOf: repeatElement(.zero, count: p.count))
        p.withUnsafeBufferPointer { p in
        indices.withUnsafeBufferPointer { indices in
        out.withUnsafeMutableBufferPointer { out in
            var i = 0
            while i < indices.count {
                let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
                let n = (p[c] - p[b]).cross(p[a] - p[b])
                out[a] += n
                out[b] += n
                out[c] += n
                i += 3
            }
            for i in 0..<out.count { out[i] = out[i] == .zero ? SIMD3(0, 1, 0) : out[i].unit }
        }}}
    }
}

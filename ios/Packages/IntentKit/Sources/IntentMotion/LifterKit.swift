import Foundation

/// What all exercises on the how-to page share: the lifter's body at rest, the shapes the
/// gear is made of, the colours and the light.
public final class LifterKit: Sendable {
    public struct Material: Decodable, Sendable {
        public var color: Int
        public var metal: Float
        public var rough: Float
        /// Thin, so it is seen from both sides.
        public var double: Bool
    }

    struct Header: Decodable {
        var bones: Int
        var points: Int
        var materials: [Material]
        var muscles: [String]
    }

    struct Shape: Sendable {
        var points: [SIMD3<Float>]
        var normals: [SIMD3<Float>]
        var indices: [UInt32]
    }

    public let materials: [Material]
    /// Points of the visible (smoothed) skin.
    public var skinPoints: Int { smooth.count }
    public var skinIndices: [UInt32] { smooth.indices }
    /// Six pictures of the surroundings on top of each other, 66 x 192, half floats, RGBA.
    public let light: [UInt16]

    let boneHeads: [SIMD3<Float>]
    let rest: [SIMD3<Float>]
    /// Six bones per point, with their share.
    let boneAt: [UInt8]
    let boneWeight: [Float]
    let smooth: SmoothSkin
    let restSide: [Float]
    let muscles: [String: [Float]]
    let shorts, hair, fibre, edge: [Float]
    let shapes: [Shape]

    public init(_ data: Data) throws {
        let file = try PackedFile(data)
        let header = try JSONDecoder().decode(Header.self, from: file.header)
        materials = header.materials
        light = try file.ints("light").map { UInt16(truncatingIfNeeded: $0) }
        let heads = try file.floats("boneHeads")
        boneHeads = (0..<header.bones).map { SIMD3(heads[$0 * 3], heads[$0 * 3 + 1], heads[$0 * 3 + 2]) }
        rest = Self.points(try file.floats("rest"))
        let n = header.points
        let at = try file.ints("boneAt"), weight = try file.floats("boneWeight")
        boneAt = (0..<(n * 6)).map { UInt8(at[($0 % 6) * n + $0 / 6]) }
        boneWeight = (0..<(n * 6)).map { weight[($0 % 6) * n + $0 / 6] }
        smooth = SmoothSkin(points: n, faces: try file.ints("faces").map(Int.init))
        var visible = [SIMD3<Float>](repeating: .zero, count: smooth.count)
        smooth.apply(rest, to: &visible)
        restSide = visible.map(\.x)
        shorts = try file.floats("shorts")
        hair = try file.floats("hair")
        fibre = try file.floats("fibre")
        edge = try file.floats("edge")
        let all = try file.floats("muscles"), count = smooth.count
        muscles = Dictionary(uniqueKeysWithValues: header.muscles.enumerated().map { i, name in
            (name, Array(all[(i * count)..<((i + 1) * count)]))
        })

        let size = try file.floats("shapeSize")
        let pointCounts = try file.ints("shapePoints"), indexCounts = try file.ints("shapeIndices")
        let places = Self.points(try file.floats("shapeAt"))
        let folded = try file.floats("shapeNormal"), total = places.count
        let index = try file.ints("shapeIndex")
        var p = 0, q = 0
        var shapes: [Shape] = []
        for g in size.indices {
            let points = p..<(p + Int(pointCounts[g])), indices = q..<(q + Int(indexCounts[g]))
            shapes.append(Shape(points: places[points].map { $0 * size[g] },
                                normals: points.map { Self.unfold(folded[$0], folded[total + $0]) },
                                indices: index[indices].map { UInt32($0) }))
            p = points.upperBound
            q = indices.upperBound
        }
        self.shapes = shapes
    }

    /// All x, then all y, then all z.
    static func points(_ a: [Float]) -> [SIMD3<Float>] {
        let n = a.count / 3
        return (0..<n).map { SIMD3(a[$0], a[n + $0], a[2 * n + $0]) }
    }

    /// A direction from two numbers (octahedral).
    private static func unfold(_ x: Float, _ y: Float) -> SIMD3<Float> {
        let z = 1 - abs(x) - abs(y)
        guard z < 0 else { return SIMD3(x, y, z).unit }
        return SIMD3((1 - abs(y)) * (x >= 0 ? 1 : -1), (1 - abs(x)) * (y >= 0 ? 1 : -1), z).unit
    }
}

/// One round of Catmull-Clark smoothing: turns the body's coarse mesh into the visible skin.
struct SmoothSkin: Sendable {
    /// Coarse points, then face middles, then edge middles.
    let count: Int
    let indices: [UInt32]
    private let points: Int
    private let faces: [Int32]
    /// Two ends and the two faces next to it; -1 on a rim.
    private let edges: [SIMD4<Int32>]
    /// For every coarse point: its faces, and the points at the other end of its edges.
    private let faceStart, faceAt, nextStart, nextAt: [Int32]
    /// Set for a point on a rim: only its rim neighbours count.
    private let rim: [Bool]

    init(points n: Int, faces f: [Int]) {
        let nf = f.count / 4
        var ids: [Int: Int] = [:]
        ids.reserveCapacity(nf * 2 + 64)
        var edges: [SIMD4<Int32>] = [], faceEdges = [Int](repeating: 0, count: nf * 4)
        var facesOf = [[Int32]](repeating: [], count: n)
        for i in 0..<nf {
            for k in 0..<4 {
                let a = f[i * 4 + k], b = f[i * 4 + (k + 1) % 4]
                let key = min(a, b) << 20 | max(a, b)
                if let e = ids[key] {
                    edges[e].w = Int32(i)
                    faceEdges[i * 4 + k] = e
                } else {
                    ids[key] = edges.count
                    faceEdges[i * 4 + k] = edges.count
                    edges.append(SIMD4(Int32(a), Int32(b), Int32(i), -1))
                }
                facesOf[a].append(Int32(i))
            }
        }
        var next = [[Int32]](repeating: [], count: n), rimNext = next
        for e in edges {
            next[Int(e.x)].append(e.y)
            next[Int(e.y)].append(e.x)
            if e.w < 0 {
                rimNext[Int(e.x)].append(e.y)
                rimNext[Int(e.y)].append(e.x)
            }
        }
        rim = rimNext.map { !$0.isEmpty }
        for v in 0..<n where rim[v] { next[v] = rimNext[v] }
        (faceStart, faceAt) = Self.flat(facesOf)
        (nextStart, nextAt) = Self.flat(next)
        var indices: [UInt32] = []
        indices.reserveCapacity(nf * 24)
        for i in 0..<nf {
            for k in 0..<4 {
                let a = UInt32(f[i * 4 + k]), b = UInt32(n + nf + faceEdges[i * 4 + k])
                let c = UInt32(n + i), d = UInt32(n + nf + faceEdges[i * 4 + (k + 3) % 4])
                indices += [a, b, c, a, c, d]
            }
        }
        self.indices = indices
        self.edges = edges
        faces = f.map(Int32.init)
        points = n
        count = n + nf + edges.count
    }

    private static func flat(_ lists: [[Int32]]) -> ([Int32], [Int32]) {
        var start: [Int32] = [0], all: [Int32] = []
        for l in lists {
            all += l
            start.append(Int32(all.count))
        }
        return (start, all)
    }

    func apply(_ p: [SIMD3<Float>], to out: inout [SIMD3<Float>]) {
        let nf = faces.count / 4
        p.withUnsafeBufferPointer { p in
        out.withUnsafeMutableBufferPointer { out in
        faces.withUnsafeBufferPointer { faces in
            for i in 0..<nf {
                let a = p[Int(faces[i * 4])] + p[Int(faces[i * 4 + 1])]
                let b = p[Int(faces[i * 4 + 2])] + p[Int(faces[i * 4 + 3])]
                out[points + i] = (a + b) * 0.25
            }
        }
        edges.withUnsafeBufferPointer { edges in
            for i in 0..<edges.count {
                let e = edges[i]
                let ends = p[Int(e.x)] + p[Int(e.y)]
                out[points + nf + i] = e.w < 0 ? ends * 0.5 : (ends + out[points + Int(e.z)] + out[points + Int(e.w)]) * 0.25
            }
        }
        faceStart.withUnsafeBufferPointer { faceStart in
        faceAt.withUnsafeBufferPointer { faceAt in
        nextStart.withUnsafeBufferPointer { nextStart in
        nextAt.withUnsafeBufferPointer { nextAt in
            for v in 0..<points {
                var around = SIMD3<Float>.zero
                let near = Int(nextStart[v])..<Int(nextStart[v + 1])
                for i in near { around += p[Int(nextAt[i])] }
                if rim[v] {
                    out[v] = p[v] * 0.75 + around * (0.25 / Float(near.count))
                    continue
                }
                var middles = SIMD3<Float>.zero
                let own = Int(faceStart[v])..<Int(faceStart[v + 1])
                for i in own { middles += out[points + Int(faceAt[i])] }
                let n = Float(own.count)
                // (faces' middles + 2 x edges' middles + (n - 3) x itself) / n
                let halves = (p[v] * Float(near.count) + around) * 0.5
                out[v] = (middles / n + halves * (2 / n) + p[v] * (n - 3)) / n
            }
        }}}}
        }}
    }
}

extension SIMD3<Float> {
    @inline(__always) var unit: SIMD3<Float> {
        let l = (self * self).sum().squareRoot()
        return l > 0 ? self / l : self
    }

    @inline(__always) func cross(_ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }
}

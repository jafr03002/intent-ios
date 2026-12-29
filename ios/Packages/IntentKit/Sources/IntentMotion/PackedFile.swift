import Foundation

/// A file made by docs/training-tutorials/source/app/pack.py: a JSON header, then sections of
/// plain numbers. Numbers are stored as steps of `scale`, as differences where that packs
/// better, and with their low and high bytes apart.
struct PackedFile {
    enum Problem: Error { case notAPackedFile, missing(String) }

    struct Section: Decodable {
        var at: Int, n: Int, type: String, scale: Float, delta: Int
    }

    private struct Sections: Decodable { var sections: [String: Section] }

    let header: Data
    private let sections: [String: Section]
    private let body: Data

    init(_ data: Data) throws {
        let data = Data(data) // starts at index 0
        guard data.count > 8, data.prefix(4) == Data("IHOW".utf8) else { throw Problem.notAPackedFile }
        let length = (0..<4).reduce(0) { $0 | Int(data[4 + $1]) << (8 * $1) }
        guard data.count >= 8 + length else { throw Problem.notAPackedFile }
        header = data.subdata(in: 8..<(8 + length))
        body = data.subdata(in: (8 + length)..<data.count)
        sections = try JSONDecoder().decode(Sections.self, from: header).sections
    }

    func has(_ name: String) -> Bool { sections[name] != nil }

    func ints(_ name: String) throws -> [Int32] {
        let s = try section(name)
        let width = Self.width(s.type)
        var out = [Int32](repeating: 0, count: s.n)
        body.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            out.withUnsafeMutableBufferPointer { out in
                for i in 0..<s.n {
                    var v: UInt32 = 0
                    for k in 0..<width { v |= UInt32(bytes[s.at + k * s.n + i]) << UInt32(8 * k) }
                    // Differences wrap around at the stored width.
                    if s.delta > 0, i >= s.delta { v = v &+ UInt32(bitPattern: out[i - s.delta]) }
                    out[i] = switch s.type {
                    case "i8": Int32(Int8(truncatingIfNeeded: v))
                    case "u8": Int32(UInt8(truncatingIfNeeded: v))
                    case "i16": Int32(Int16(truncatingIfNeeded: v))
                    case "u16": Int32(UInt16(truncatingIfNeeded: v))
                    default: Int32(bitPattern: v)
                    }
                }
            }
        }
        return out
    }

    func floats(_ name: String) throws -> [Float] {
        let s = try section(name)
        let whole = try ints(name)
        if s.type == "f32" { return whole.map { Float(bitPattern: UInt32(bitPattern: $0)) } }
        return whole.map { Float($0) * s.scale }
    }

    private func section(_ name: String) throws -> Section {
        guard let s = sections[name] else { throw Problem.missing(name) }
        guard s.at >= 0, s.n >= 0, s.at + s.n * Self.width(s.type) <= body.count else { throw Problem.notAPackedFile }
        return s
    }

    private static func width(_ type: String) -> Int {
        switch type {
        case "i8", "u8": 1
        case "i16", "u16": 2
        default: 4
        }
    }
}

#if !canImport(Darwin)
import Foundation

/// Unpacks deflate data (RFC 1951). Only for tests on Linux, where Foundation can't.
enum Inflate {
    private struct Bits {
        let bytes: [UInt8]
        var at = 0

        mutating func take(_ n: Int) -> Int {
            var v = 0
            for i in 0..<n {
                v |= Int(bytes[at >> 3] >> UInt8(at & 7) & 1) << i
                at += 1
            }
            return v
        }
    }

    private struct Codes {
        var counts = [Int](repeating: 0, count: 16), symbols: [Int] = []

        init(_ lengths: ArraySlice<Int>) {
            for l in lengths where l > 0 { counts[l] += 1 }
            symbols = lengths.enumerated().filter { $0.element > 0 }.sorted { ($0.element, $0.offset) < ($1.element, $1.offset) }.map(\.offset)
        }

        func next(_ b: inout Bits) -> Int {
            var code = 0, first = 0, index = 0
            for l in 1..<16 {
                code |= b.take(1)
                let n = counts[l]
                if code - n < first { return symbols[index + code - first] }
                index += n
                first = (first + n) << 1
                code <<= 1
            }
            fatalError("broken deflate data")
        }
    }

    static func unpack(_ data: Data) -> Data {
        let base = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
        let extra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
        var far = [1, 2, 3, 4]
        for e in 1..<14 { for h in [2, 3] { far.append((h << e) + 1) } }
        var b = Bits(bytes: [UInt8](data)), out: [UInt8] = [], last = false
        while !last {
            last = b.take(1) == 1
            let kind = b.take(2)
            if kind == 0 {
                b.at = (b.at + 7) & ~7
                let n = b.take(16)
                _ = b.take(16)
                out += b.bytes[(b.at >> 3)..<(b.at >> 3 + n)]
                b.at += n * 8
                continue
            }
            var lengths: [Int], literals = 288
            if kind == 1 {
                lengths = (0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 } + [Int](repeating: 5, count: 30)
            } else {
                literals = b.take(5) + 257
                let distances = b.take(5) + 1, n = b.take(4) + 4
                var small = [Int](repeating: 0, count: 19)
                for i in [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15].prefix(n) { small[i] = b.take(3) }
                let codes = Codes(small[...])
                lengths = []
                while lengths.count < literals + distances {
                    switch codes.next(&b) {
                    case 16: lengths += [Int](repeating: lengths.last!, count: b.take(2) + 3)
                    case 17: lengths += [Int](repeating: 0, count: b.take(3) + 3)
                    case 18: lengths += [Int](repeating: 0, count: b.take(7) + 11)
                    case let l: lengths.append(l)
                    }
                }
            }
            let letters = Codes(lengths[..<literals]), places = Codes(lengths[literals...])
            while true {
                let s = letters.next(&b)
                if s < 256 { out.append(UInt8(s)); continue }
                if s == 256 { break }
                let n = base[s - 257] + b.take(extra[s - 257]), d = places.next(&b)
                let from = out.count - far[d] - b.take(d < 4 ? 0 : (d - 2) / 2)
                for i in 0..<n { out.append(out[from + i]) }
            }
        }
        return Data(out)
    }
}
#endif

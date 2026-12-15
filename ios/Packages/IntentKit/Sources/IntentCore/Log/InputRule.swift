import Foundation

/// What a text field accepts, applied on every keystroke and paste so bad input
/// never reaches the API (which enforces the same limits again: openapi.yaml).
/// Out-of-range numbers are still typed freely and reported by
/// `FieldLimits.rangeError`; a rule only removes what can never be valid.
public enum InputRule: Sendable, Equatable {
    /// Free text: invisible characters removed, at most `max` UTF-16 units (what the
    /// server's maxLength counts: an emoji is two), never cutting a character in half.
    case text(max: Int)
    /// A person's name: letters from any alphabet (and their accents), spaces,
    /// hyphens and apostrophes only, so no emoji, digits or symbols; at most `max`
    /// UTF-16 units. The server checks the same rule (api-server lib/profileName.ts).
    case name(max: Int)
    /// Digits only (no sign, no separator), at most `maxDigits` of them.
    case integer(maxDigits: Int)
    /// Digits and one decimal point (a typed or pasted comma becomes a point),
    /// at most `maxDigits` before it and `fractionDigits` after it.
    case decimal(maxDigits: Int, fractionDigits: Int = 2)

    /// The rule for a numeric `FieldLimit`: as many digits as its maximum has.
    public static func number(_ limit: FieldLimit) -> InputRule {
        let digits = String(Int(limit.max.rounded(.down))).count
        return limit.integer ? .integer(maxDigits: digits) : .decimal(maxDigits: digits)
    }

    /// Control characters (newline and tab stay: they belong in notes), zero-width
    /// characters, a byte-order mark and bidirectional overrides.
    static func isInvisible(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0A, 0x09: return false
        case 0x00...0x1F, 0x7F, 0x200B...0x200F, 0x202A...0x202E, 0x2060, 0x2066...0x2069, 0xFEFF: return true
        default: return false
        }
    }

    /// The longest whole-character prefix of `text` that is at most `max` UTF-16 units
    /// long. The API's limits are JavaScript string lengths, which count UTF-16 units,
    /// so a cap by visible characters lets emoji-heavy text through that the server
    /// then refuses with a 400.
    public static func capUTF16(_ text: String, max: Int) -> String {
        guard text.utf16.count > max else { return text }
        var units = 0
        var end = text.startIndex
        for i in text.indices {
            let next = text.index(after: i)
            units += text[i..<next].utf16.count
            if units > max { break }
            end = next
        }
        return String(text[..<end])
    }

    /// Letters, combining marks (the accent in a decomposed "é"), space, hyphen, apostrophes.
    static func isNameScalar(_ s: Unicode.Scalar) -> Bool {
        switch s {
        case " ", "-", "'", "\u{2019}": return true
        default: break
        }
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark:
            return true
        default:
            return false
        }
    }

    /// The name as it is saved: runs of whitespace become one space, ends trimmed, and
    /// nil when no letter is left (the server refuses a letterless name, and blank
    /// means "not set").
    public static func normalizedName(_ name: String) -> String? {
        let collapsed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let hasLetter = collapsed.unicodeScalars.contains { s in
            switch s.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
            default: return false
            }
        }
        return hasLetter ? collapsed : nil
    }

    public func clean(_ input: String) -> String {
        switch self {
        case .name(let max):
            var scalars = String.UnicodeScalarView()
            scalars.append(contentsOf: input.unicodeScalars.filter(Self.isNameScalar))
            return Self.capUTF16(String(scalars), max: max)
        case .text(let max):
            var scalars = String.UnicodeScalarView()
            scalars.append(contentsOf: input.unicodeScalars.filter { !Self.isInvisible($0) })
            return Self.capUTF16(String(scalars), max: max)
        case .integer(let maxDigits):
            return String(input.filter { $0.isASCII && $0.isNumber }.prefix(maxDigits))
        case .decimal(let maxDigits, let fractionDigits):
            var whole = "", fraction = "", seenPoint = false
            for ch in input {
                if ch == "." || ch == "," {
                    if !seenPoint && fractionDigits > 0 { seenPoint = true }
                } else if ch.isASCII && ch.isNumber {
                    if seenPoint { if fraction.count < fractionDigits { fraction.append(ch) } }
                    else if whole.count < maxDigits { whole.append(ch) }
                }
            }
            return seenPoint ? whole + "." + fraction : whole
        }
    }
}

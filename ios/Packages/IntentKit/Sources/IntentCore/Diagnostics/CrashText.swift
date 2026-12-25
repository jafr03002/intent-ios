import Foundation

/// What a crash report may say about itself.
///
/// The text of a crash can quote what was on screen (a note, an injury, a meal), so it
/// is never passed on as it is. This keeps only wording that Apple and Swift write
/// themselves and drops the rest. The stack trace, which holds names from our code and
/// no user data, still shows where it happened. The API server works the same way
/// (artifacts/api-server/src/lib/errorFacts.ts).
public enum CrashText {
    public static let withheld = "(text withheld)"

    private static let knownPhrases = [
        "Index out of range",
        "Array index is out of range",
        "Negative Array index is out of range",
        "Range requires lowerBound <= upperBound",
        "Unexpectedly found nil while unwrapping an Optional value",
        "Unexpectedly found nil while implicitly unwrapping an Optional value",
        "Division by zero",
        "Not enough bits to represent the passed value",
        "Dictionary literal contains duplicate keys",
        "Duplicate values for key",
        "Can't remove last element from an empty collection",
        "Simultaneous accesses",
        "Incorrect actor executor assumption",
        "Attempted to dereference null pointer",
        "Attempted to dereference garbage pointer",
        "Stack overflow",
        "unrecognized selector sent to instance",
    ]

    /// The parts of `text` that can't hold user data, or `withheld` if there are none.
    public static func safe(_ text: String?) -> String {
        guard let text else { return withheld }
        // MetricKit's own summaries, e.g. "MXHangDiagnostic hangDuration:2.5 sec".
        if text.wholeMatch(of: /MX[A-Za-z]+( [A-Za-z]+:[0-9.,]+[\s\u{00A0}\u{202F}]?\p{L}{0,8})+/) != nil { return text }

        var parts = knownPhrases.filter { text.localizedStandardContains($0) }
        // Signal and kernel codes: EXC_BAD_ACCESS, KERN_INVALID_ADDRESS, SIGABRT.
        for match in text.matches(of: /\b(?:EXC|KERN)_[A-Z_]+\b|\bSIG[A-Z]{2,6}\b/) {
            let code = String(match.output)
            if !parts.contains(code) { parts.append(code) }
        }
        return parts.isEmpty ? withheld : parts.joined(separator: " · ")
    }

    /// An exception's class name, or "Error" if it isn't shaped like one.
    public static func safeType(_ type: String?) -> String {
        guard let type, type.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_.]{0,79}/) != nil else { return "Error" }
        return type
    }
}

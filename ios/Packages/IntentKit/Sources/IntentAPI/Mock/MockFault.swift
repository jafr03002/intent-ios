import Foundation

/// Things that go wrong, for `-IntentMockScenario`, so CI can photograph what the app says
/// when they do. Combine with a data scenario as `fault+scenario`.
public enum MockFault: String, CaseIterable, Sendable {
    /// No connection and nothing saved on the phone.
    case offline
    /// No connection, but every read was saved two hours ago.
    case offlineSaved = "offline-saved"
    /// Every call answers 500.
    case serverError = "server-error"
    /// Every call answers 401.
    case expired
    /// Reads work; everything that costs AI answers 429.
    case aiLimit = "ai-limit"
    /// Reads work; every write answers 500.
    case writeError = "write-error"
    /// Nothing answers: whatever the app shows while it waits.
    case slow

    static let aiOperations: Set<String> = [
        "submitCheckin", "startCheckinJob", "startFirstCheckInJob", "generateProgram",
        "startProgramGenerationJob", "dictateNutrition",
    ]
    /// The server's words (api-server lib/aiCost.ts).
    static let aiLimitMessage =
        "You've used this month's AI allowance. It frees up gradually over the next few days; your check-ins keep working."

    static func parse(_ text: String) -> (fault: MockFault?, scenario: String) {
        let parts = text.split(separator: "+", maxSplits: 1).map(String.init)
        guard let first = parts.first, let fault = MockFault(rawValue: first) else { return (nil, text) }
        return (fault, parts.count > 1 ? parts[1] : "default")
    }

    /// The fault this process was launched with, if any.
    static let launched: MockFault? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let i = arguments.firstIndex(of: "-IntentMockScenario"), arguments.indices.contains(i + 1) else { return nil }
        return parse(arguments[i + 1]).fault
    }()
}

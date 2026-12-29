import Foundation

/// The animations that ship with the app, in Motion/.
public enum LifterLibrary {
    enum Problem: Error { case noFile(String) }

    private static let kit = Task.detached(priority: .userInitiated) { try LifterKit(read("shared")) }

    /// The body, the gear's shapes and the light: read once, then kept.
    public static func sharedKit() async throws -> LifterKit { try await kit.value }

    /// One exercise by its animation key ("leg_ext"). Throws when there is no such animation.
    public static func motion(_ key: String) async throws -> LifterMotion {
        let data = try read(key)
        let kit = try await kit.value
        return try await Task.detached(priority: .userInitiated) { try LifterMotion(data, kit: kit) }.value
    }

    public static func has(_ key: String) -> Bool { url(key) != nil }

    static func url(_ key: String) -> URL? {
        // A key is one word: never a path.
        guard !key.isEmpty, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
        return Bundle.module.url(forResource: key, withExtension: "bin", subdirectory: "Motion")
    }

    private static func read(_ key: String) throws -> Data {
        guard let url = url(key) else { throw Problem.noFile(key) }
        #if canImport(Darwin)
        return try (Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data
        #else
        throw Problem.noFile(key) // Foundation can't unpack on Linux; the tests bring their own way
        #endif
    }
}

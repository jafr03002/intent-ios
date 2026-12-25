import Foundation

/// A `KeyValueStore` that keeps each value in its own small file.
///
/// For things the user typed that the server doesn't have yet (finished workouts waiting
/// to upload, half-filled check-ins). Compared with UserDefaults, a write is on disk when
/// `set` returns, the files are encrypted until the phone is first unlocked, and they stay
/// out of iCloud backups: check-in answers are health information (App Review 5.1.3).
public final class LocalFileStore: KeyValueStore, @unchecked Sendable {
    public let directory: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    /// Application Support/Intent: never cleared by the system, unlike Caches.
    public static func standard() -> LocalFileStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return LocalFileStore(directory: base.appendingPathComponent("Intent", isDirectory: true))
    }

    public func string(forKey key: String) -> String? {
        lock.withLock { try? String(contentsOf: url(key), encoding: .utf8) }
    }

    public func set(_ value: String, forKey key: String) {
        lock.withLock {
            do {
                try prepareDirectory()
                var options: Data.WritingOptions = [.atomic]
                #if os(iOS)
                options.insert(.completeFileProtectionUntilFirstUserAuthentication)
                #endif
                try Data(value.utf8).write(to: url(key), options: options)
            } catch {
                // Best effort, like every KeyValueStore: callers that depend on the write
                // read it back.
            }
        }
    }

    public func removeValue(forKey key: String) {
        lock.withLock { try? FileManager.default.removeItem(at: url(key)) }
    }

    /// Everything kept under a key containing `text`, e.g. a deleted account's user id.
    public func removeValues(containing text: String) {
        guard !text.isEmpty else { return }
        let wanted = Self.fileName(text)
        lock.withLock {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            for file in files where file.contains(wanted) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
            }
        }
    }

    private func prepareDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
        #endif
    }

    private func url(_ key: String) -> URL {
        directory.appendingPathComponent(Self.fileName(key) + ".json")
    }

    /// Letters, digits, dots, dashes and underscores as they are; anything else as "%XX".
    static func fileName(_ key: String) -> String {
        var allowed = CharacterSet(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        allowed.insert(charactersIn: ".-_")
        return key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "value"
    }
}

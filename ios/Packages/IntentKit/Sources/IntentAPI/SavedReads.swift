import Foundation
import HTTPTypes

/// The last good answer to every read, kept on disk, so the app still opens (and the
/// logger still starts) without a connection.
///
/// It sits behind the in-memory `ResponseCache` and is only ever a fallback: a request
/// always goes to the server first (see SavedReadsTransport). One folder per user, in
/// Caches, so iOS may clear it and it never reaches an iCloud backup. Off until the app
/// says who is signed in.
public actor SavedReads {
    struct Copy: Codable, Sendable, Equatable {
        /// The whole request key: file names are hashes, so a collision reads as a miss.
        var key: String
        var status: Int
        var contentType: String?
        var body: Data?
        var savedAt: Date
    }

    /// Reads are keyed by date as well (a day's nutrition, a week's logs), so old days
    /// pile up. Past `maxFiles` only the newest `keepFiles` stay.
    static let maxFiles = 120
    static let keepFiles = 60

    private let root: URL
    private var folder: URL?

    public init(root: URL) {
        self.root = root
    }

    /// Caches/IntentReads.
    public static func standard() -> SavedReads {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return SavedReads(root: base.appendingPathComponent("IntentReads", isDirectory: true))
    }

    var isOn: Bool { folder != nil }

    /// Whose answers to keep. Another user's are deleted; nil (signed out) deletes them all.
    public func use(userId: String?) {
        let fm = FileManager.default
        guard let userId, !userId.isEmpty else {
            folder = nil
            try? fm.removeItem(at: root)
            return
        }
        let name = Self.hash(userId)
        for other in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] where other != name {
            try? fm.removeItem(at: root.appendingPathComponent(other))
        }
        let mine = root.appendingPathComponent(name, isDirectory: true)
        try? fm.createDirectory(at: mine, withIntermediateDirectories: true)
        folder = mine
        prune(mine)
    }

    func load(_ key: String) -> Copy? {
        guard let file = file(key), let copy = Self.read(file), copy.key == key else { return nil }
        return copy
    }

    func save(_ copy: Copy) {
        guard let file = file(copy.key), let data = try? Self.encoder.encode(copy) else { return }
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try? data.write(to: file, options: options)
    }

    private static let encoder: PropertyListEncoder = {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }()

    private static func read(_ file: URL) -> Copy? {
        (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(Copy.self, from: $0) }
    }

    private func file(_ key: String) -> URL? {
        folder?.appendingPathComponent(Self.hash(key) + ".plist")
    }

    private func prune(_ folder: URL) {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).map(folder.appendingPathComponent)
        guard files.count > Self.maxFiles else { return }
        let newestFirst = files.map { (file: $0, savedAt: Self.read($0)?.savedAt ?? .distantPast) }
            .sorted { $0.savedAt > $1.savedAt }
        for old in newestFirst.dropFirst(Self.keepFiles) { try? fm.removeItem(at: old.file) }
    }

    /// FNV-1a, 64 bit: stable across launches, unlike `Hasher`.
    static func hash(_ text: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let hex = String(h, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}

extension HTTPField.Name {
    /// On an answer that came from this phone instead of the server: when it was saved
    /// (seconds since 1970).
    static let intentSavedAt = HTTPField.Name("x-intent-saved-at")!
}

extension HTTPResponse {
    /// When this answer was saved, if it is a saved copy.
    var intentSavedAt: Date? {
        headerFields[.intentSavedAt].flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
    }
}

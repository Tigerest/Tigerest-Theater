import CryptoKit
import Foundation

extension EmbySession {
    /// Names the folder for what the device keeps for this user of this
    /// server: the list of titles, the anime index. It is the SHA-256 of the
    /// server address and the user, so the folder names neither.
    public var storageIdentity: String {
        let address = (try? ServerAddress(serverURL))?.baseURL.absoluteString ?? serverURL
        return SHA256.hash(data: Data((address + "|" + userID).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Where the anime wall keeps what it has read, for one user of one server:
/// each library's series, seasons and episode counts from Emby, the user's
/// watch state, and the anime details the backend answered with.
///
/// The files are a cache. tvOS may clear the Caches folder at any time, and a
/// file that is missing, unreadable or of another format reads as nothing; the
/// index is then read from the server again.
public struct AnimeIndexStore: Sendable {
    public enum Part: Sendable, Hashable {
        /// What Emby holds for one library.
        case library(String)
        /// The signed-in user's watch state in one library.
        case userState(String)
        /// The backend's answers, by TMDB id.
        case metadata
        /// The backend's schedule for one quarter, named by its first month ("2026-10").
        case schedule(String)

        /// nil for a library id or a quarter that cannot name a file.
        var fileName: String? {
            switch self {
            case .library(let id): (try? EmbyClient.identifier(id)).map { "library-\($0).json" }
            case .userState(let id): (try? EmbyClient.identifier(id)).map { "state-\($0).json" }
            case .metadata: "metadata.json"
            case .schedule(let quarter): AnimeMetadataClient.validQuarter(quarter) ? "schedule-\(quarter).json" : nil
            }
        }
        /// Whether the part came from the backend rather than from Emby.
        var fromBackend: Bool {
            switch self {
            case .metadata, .schedule: true
            case .library, .userState: false
            }
        }
    }

    private struct Envelope<Record: Codable>: Codable {
        var format: Int
        /// Milliseconds since 1970, as in the other clients' records.
        var saved: Double
        var record: Record
    }

    /// Raised when the layout of a stored record changes; older files then read as nothing.
    public static let format = 1
    public let directory: URL

    public init(root: URL, session: EmbySession) {
        directory = root.appending(path: session.storageIdentity)
    }
    private init(directory: URL) { self.directory = directory }

    /// Turning 新海报墙 off removes the index of every user this device has kept one for.
    public static func removeAll(root: URL) {
        try? FileManager.default.removeItem(at: root)
    }

    /// Turning 获取番剧资料 off removes what the backend sent, for every user, and keeps what Emby sent.
    public static func removeMetadata(root: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] {
            AnimeIndexStore(directory: root.appending(path: name)).removeMetadata()
        }
    }

    /// Signing out, or forgetting the server, removes the index from the device.
    public static func remove(root: URL, session: EmbySession) {
        AnimeIndexStore(root: root, session: session).removeAll()
    }

    private func file(_ part: Part) -> URL? { part.fileName.map { directory.appending(path: $0) } }

    /// The stored record and when it was written; nil when there is none that can be used.
    public func read<Record: Codable>(_ type: Record.Type, _ part: Part) -> (record: Record, saved: Date)? {
        guard let file = file(part), let data = try? Data(contentsOf: file),
              let envelope = try? JSONDecoder().decode(Envelope<Record>.self, from: data),
              envelope.format == Self.format, envelope.saved.isFinite else { return nil }
        return (envelope.record, Date(timeIntervalSince1970: envelope.saved / 1000))
    }

    public func write<Record: Codable>(_ record: Record, _ part: Part, now: Date = Date()) throws {
        guard let file = file(part) else { throw CoreError.invalidRequest }
        let envelope = Envelope(format: Self.format, saved: (now.timeIntervalSince1970 * 1000).rounded(), record: record)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(envelope).write(to: file, options: .atomic)
    }

    public func remove(_ part: Part) {
        if let file = file(part) { try? FileManager.default.removeItem(at: file) }
    }

    /// Turning 获取番剧资料 off removes what the backend sent and keeps what Emby sent.
    public func removeMetadata() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name == "metadata.json" || (name.hasPrefix("schedule-") && name.hasSuffix(".json")) {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    /// Turning 新海报墙 off, signing out and forgetting the server remove all of it.
    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Whether anything is stored, from Emby or from the backend.
    public var isEmpty: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).isEmpty
    }
}

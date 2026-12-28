import CryptoKit
import Foundation
/// Whose downloads are listed. A record names its viewer by the server's address and the user's id together, so
/// one viewer has several names once the server is reached at another address: https in place of http, or the
/// home network's address and the one outside.
public struct DownloadOwners: Equatable, Sendable {
    /// The name new records get.
    public private(set) var current: String
    /// Every name of this viewer that a record is known to have.
    public private(set) var all: Set<String>
    /// `stored`: what `stored` gave the last time, or the one name that was kept before 3.5.0.
    public init(stored: String) {
        let lines = stored.split(separator: "\n").map(String.init)
        current = lines.first ?? ""; all = Set(lines).union([current])
    }
    public var stored: String { ([current] + all.subtracting([current]).sorted()).joined(separator: "\n") }
    public static func name(address: String, user: String) -> String {
        user.isEmpty ? "" : SHA256.hash(data: Data((address + "\n" + user).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    /// Another viewer, or the same one at another address. `source` gives the address a record was downloaded
    /// from: it begins with the server's address of that time, and that address with this user must make the
    /// record's name. User ids are the server's own, so another server's downloads do not come in.
    public mutating func signIn(address: String, user: String, records: [DownloadRecord], source: (DownloadRecord) -> String?) {
        let name = Self.name(address: address, user: user)
        var found = name == current ? all : [name]
        if !user.isEmpty {
            for record in records where !record.owner.isEmpty && !found.contains(record.owner) {
                if let url = source(record), Self.begins(url, user: user, name: record.owner) { found.insert(record.owner) }
            }
        }
        current = name; all = found
    }
    /// A file the viewer has imported has no address, and the last download under its name is about to go: the one
    /// that takes over the address, so that it goes on proving whose they are.
    public static func heir(of record: DownloadRecord, in records: [DownloadRecord], source: (DownloadRecord) -> String?) -> DownloadRecord? {
        record.owner.isEmpty ? nil : records.first { $0.id != record.id && $0.owner == record.owner && source($0) == nil }
    }
    private static func begins(_ url: String, user: String, name: String) -> Bool {
        var place = url.prefix { $0 != "?" && $0 != "#" }
        while let slash = place.lastIndex(of: "/") {
            if Self.name(address: String(place[...slash]), user: user) == name { return true }
            place = place[..<slash]
            if Self.name(address: String(place), user: user) == name { return true }
        }
        return false
    }
}

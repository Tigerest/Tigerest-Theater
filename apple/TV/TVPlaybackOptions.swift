import Foundation
import AppleCore

/// Track IDs belong to an MPV file. An Emby stream index or the position
/// in a menu isn't a track ID, and a new episode can reuse the same ID.
struct TVAudioTrack: Identifiable, Equatable {
    let id: Int
    let generation: UUID
    let title: String
    let detail: String
    let language: String?
    let selected: Bool
    var row: String { "audio.\(id)" }

    static func read(_ tracks: [JSONValue], generation: UUID) -> [Self] {
        var seen: Set<Int> = []
        let locale = Locale(identifier: "zh_CN")
        return tracks.prefix(512).compactMap { track in
            guard track["type"].string == "audio",
                  let number = track["id"].number ?? track["id"].string.flatMap(Double.init),
                  let id = Int(exactly: number), (1...1_000_000).contains(id), seen.insert(id).inserted else { return nil }
            func text(_ key: String) -> String? {
                guard let s = track[key].string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
                return String(s.prefix(160))
            }
            let language = text("lang").map { locale.localizedString(forLanguageCode: $0) ?? $0 }
            let name = text("title") ?? language ?? "音轨 \(id)"
            var parts = [language, text("codec")?.uppercased()].compactMap { $0 }.filter { $0 != name }
            if let count = track["demux-channel-count"].number.flatMap(Int.init(exactly:)), (1...64).contains(count) {
                parts.append("\(count) 声道")
            }
            if track["default"].bool == true { parts.append("默认") }
            return Self(id: id, generation: generation, title: name, detail: parts.joined(separator: " · "),
                        language: text("lang"), selected: track["selected"].bool == true)
        }
    }
}

/// What the viewer chose by hand while the episodes of one series follow each other. A film chosen anew begins with the settings.
struct TVPlaybackWishes: Equatable {
    /// The series, or the film, it was chosen for.
    var work = ""
    var audio: (title: String, language: String?)?
    var rate: Double?, aspect: String?
    func find(_ tracks: [TVAudioTrack]) -> TVAudioTrack? {
        guard let audio else { return nil }
        let same = tracks.filter { TVSubtitleController.sameLanguage($0.language, audio.language) }
        return same.first { $0.title == audio.title } ?? (audio.language == nil ? nil : same.first)
    }
    static func == (one: Self, other: Self) -> Bool {
        one.work == other.work && one.rate == other.rate && one.aspect == other.aspect && one.audio?.title == other.audio?.title && one.audio?.language == other.audio?.language
    }
}

struct TVChapter: Identifiable, Equatable {
    let id: Int
    let generation: UUID
    let title: String
    let start: Double
    var row: String { "chapter.\(id)" }

    static func read(_ value: JSONValue, generation: UUID) -> [Self] {
        var previous = -1.0
        return (value.array ?? []).prefix(1024).enumerated().compactMap { index, chapter in
            guard let start = chapter["time"].number, start.isFinite,
                  (0...1_000_000_000).contains(start), start > previous else { return nil }
            previous = start
            let title = chapter["title"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Self(id: index, generation: generation,
                        title: title.isEmpty ? "章节 \(index + 1)" : String(title.prefix(160)), start: start)
        }
    }
}

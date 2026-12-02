import Foundation

/// The character tables of the title search: the two strings of
/// native/librarySearchData.js, read the way native/librarySearch.js reads
/// them. Apple TV matches titles with these and not with the system's pinyin
/// transform, which gives one reading a character and would find other titles
/// than the Windows, Mac, Android and iPhone/iPad clients do.
public struct SearchTables: Sendable {
    static let base = 0x3007, last = 0x9fff, slots = last - base + 1

    /// Changes when the tables do; a stored title list made with other tables is read again.
    public let version: String
    /// A variant character and the simplified character the search reads it as.
    let variants: [UInt16: UInt16]
    /// The toneless readings, each as its letters.
    let names: [[UInt16]]
    /// For each character from `base`, the readings it has, as indexes into `names`.
    let readings: [[Int]]
    /// For each character from `base`, one bit for each first letter of its readings.
    let letters: [UInt32]
    /// For each reading, the characters read that way.
    let sounds: [[Int]]

    public init(fold: String, pinyin: String) {
        let pairs = Array(fold.utf16), text = Array(pinyin.utf16)
        var variants: [UInt16: UInt16] = [:]
        var at = 0
        while at + 1 < pairs.count { variants[pairs[at]] = pairs[at + 1]; at += 2 }
        var names: [[UInt16]] = [], known: [[UInt16]: Int] = [:], sounds: [[Int]] = []
        var readings = [[Int]](repeating: [], count: Self.slots), letters = [UInt32](repeating: 0, count: Self.slots)
        func letter(_ unit: UInt16) -> Bool { unit >= 97 && unit <= 122 }
        at = 0
        // A reading is a run of a–z; the characters read that way follow it.
        while at < text.count {
            guard letter(text[at]) else { at += 1; continue }
            var end = at
            while end < text.count, letter(text[end]) { end += 1 }
            let name = Array(text[at..<end])
            var stop = end
            while stop < text.count, !letter(text[stop]) { stop += 1 }
            if stop > end {
                let id: Int
                if let seen = known[name] { id = seen; sounds[id] = [] }
                else { id = names.count; known[name] = id; names.append(name); sounds.append([]) }
                let bit = UInt32(1) << UInt32(name[0] - 97)
                for unit in text[end..<stop] {
                    let slot = Int(unit) - Self.base
                    guard slot >= 0, slot < Self.slots else { continue }
                    readings[slot].append(id)
                    letters[slot] |= bit
                    sounds[id].append(slot)
                }
            }
            at = stop
        }
        self.variants = variants; self.names = names; self.readings = readings; self.letters = letters; self.sounds = sounds
        version = "\(pairs.count):\(text.count)"
    }

    /// From a JSON object holding the two strings, as the app bundles them.
    public init(json data: Data) throws {
        struct Strings: Decodable { let fold: String; let pinyin: String }
        let strings = try JSONDecoder().decode(Strings.self, from: data)
        self.init(fold: strings.fold, pinyin: strings.pinyin)
    }

    /// From the text of native/librarySearchData.js.
    public init(script: String) throws {
        func value(_ name: String) throws -> String {
            guard let range = script.range(of: "\\b" + name + ": '[^']*'", options: .regularExpression) else { throw CoreError.invalidRequest }
            return String(script[range].dropFirst(name.count + 3).dropLast())
        }
        self.init(fold: try value("fold"), pinyin: try value("pinyin"))
    }

    /// The readings of one character, sorted; for checking the tables.
    public func readings(of character: Character) -> [String] {
        let units = Array(String(character).utf16)
        guard units.count == 1, let slot = Self.slot(units[0]) else { return [] }
        return readings[slot].map { String(decoding: names[$0], as: UTF16.self) }.sorted()
    }
    /// What a variant character is read as, or nil when it is read as itself.
    public func variant(of character: Character) -> Character? {
        let units = Array(String(character).utf16)
        guard units.count == 1, let to = variants[units[0]] else { return nil }
        return String(decoding: [to], as: UTF16.self).first
    }

    static func slot(_ unit: UInt16) -> Int? {
        let slot = Int(unit) - base
        return slot >= 0 && slot < slots ? slot : nil
    }

    private static let dropped = try! NSRegularExpression(pattern: "[^\\p{L}\\p{N}\\p{M}]+")
    private static let plainLocale = Locale(identifier: "en_US_POSIX")

    /// The form titles and searches are compared in: letters and digits only,
    /// lower case, full-width forms and accents removed, and traditional or
    /// Japanese characters as their simplified ones.
    public func fold(_ text: String?) -> String { String(decoding: folded(text), as: UTF16.self) }

    func folded(_ text: String?) -> [UInt16] {
        let value = text ?? "", units = Array(value.utf16)
        if units.allSatisfy({ $0 >= 0x20 && $0 <= 0x7e }) {
            var result: [UInt16] = []
            result.reserveCapacity(units.count)
            for unit in units {
                let lower = unit >= 65 && unit <= 90 ? unit + 32 : unit
                if (lower >= 97 && lower <= 122) || (lower >= 48 && lower <= 57) { result.append(lower) }
            }
            return result
        }
        var plain = String.UnicodeScalarView()
        for scalar in value.decomposedStringWithCompatibilityMapping.unicodeScalars where !(0x300...0x36f).contains(scalar.value) { plain.append(scalar) }
        // As JavaScript's toLowerCase: no language's own rules, and a Σ that ends a word becomes ς.
        let lower = String(plain).precomposedStringWithCompatibilityMapping.lowercased(with: Self.plainLocale)
        let kept = Self.dropped.stringByReplacingMatches(in: lower, range: NSRange(location: 0, length: (lower as NSString).length), withTemplate: "")
        return kept.utf16.map { $0 >= 0x3400 && $0 <= 0x9fff ? variants[$0] ?? $0 : $0 }
    }

    /// Where a pinyin search that has reached query[from] ends in the text
    /// when it continues at text[at], or -1. A character takes a whole
    /// syllable of one of its readings. From `loose` 1 the last syllable may
    /// still be half typed; at 2 a character may also give just its first
    /// letter (or zh, ch, sh). Anything that is not a Chinese character has
    /// to be typed as it is.
    func walk(_ text: UnsafeBufferPointer<UInt16>, _ at: Int, _ query: [UInt16], _ from: Int, _ loose: Int) -> Int {
        if from == query.count { return at }
        guard at < text.count else { return -1 }
        let code = text[at], list = Self.slot(code).map { readings[$0] } ?? []
        if list.isEmpty { return code == query[from] ? walk(text, at + 1, query, from + 1, loose) : -1 }
        let left = query.count - from, letter = query[from]
        var first = false, second = false
        for id in list {
            let name = names[id]
            guard name[0] == letter else { continue }
            first = true
            if name.count <= left {
                if query[from..<(from + name.count)].elementsEqual(name) {
                    let end = walk(text, at + 1, query, from + name.count, loose)
                    if end >= 0 { return end }
                }
            } else if loose > 0, name.starts(with: query[from...]) { return at + 1 }
            if name.count > 2, name[1] == 104 { second = true }
        }
        if loose < 2 || !first { return -1 }
        let end = walk(text, at + 1, query, from + 1, loose)
        if end >= 0 || !second || from + 1 >= query.count || query[from + 1] != 104 { return end }
        return walk(text, at + 1, query, from + 2, loose)
    }

    /// For a search with Chinese characters in it: for each of its characters,
    /// which characters share one of its readings, tone aside (鲁, 路 and 露
    /// all read lu). nil where a character has no reading, and for the whole
    /// search when it has nothing to hear or is a single character.
    func soundsLike(_ query: [UInt16]) -> [[Bool]?]? {
        var same: [[Bool]?] = [], heard = false
        for unit in query {
            guard let slot = Self.slot(unit), !readings[slot].isEmpty else { same.append(nil); continue }
            var marks = [Bool](repeating: false, count: Self.slots)
            for id in readings[slot] { for other in sounds[id] { marks[other] = true } }
            same.append(marks)
            heard = true
        }
        return heard && query.count > 1 ? same : nil
    }
}

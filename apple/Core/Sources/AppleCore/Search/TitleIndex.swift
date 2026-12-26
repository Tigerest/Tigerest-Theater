import Foundation

/// The titles one user can see on one server, in the form the search reads
/// them. A port of TitleIndex in native/librarySearch.js: the same input
/// gives the same titles in the same order on every client.
public struct TitleIndex: Sendable {
    public struct Item: Sendable, Equatable {
        public let id: String, type: String, name: String, originalTitle: String
        public init(id: String, type: String, name: String, originalTitle: String = "") {
            self.id = id; self.type = type; self.name = name; self.originalTitle = originalTitle
        }
    }
    public struct Match: Sendable, Equatable {
        /// Positions of the items that match, best first.
        public let positions: [Int]
        /// How many of them, from the front, hold the search as it was typed.
        public let typed: Int
    }
    public enum Failure: Error { case partsDoNotMatch }

    public static let typeNames = ["", "Movie", "Series", "BoxSet", "Video"]
    static let nameEnd: UInt16 = 1, itemEnd: UInt16 = 0
    // A match's rank, lower first: where it sits (whole title, start, inside),
    // then the title before the original title, on top of how it matched.
    // A search typed in Chinese that only sounds like the title starts at
    // `sounds` and loses a step of 8 for each further character that differs.
    // Below `soft` a title holds the search as it was typed, all of it or its
    // words apart (`apart`); from `soft` on it was reached by pinyin or by sound.
    static let apart = 6, soft = 8, pinyin = 8, partial = 16, initials = 24, sounds = 8, words = 40, none: UInt8 = 255
    static let itemBits = 1 << 21, lengthCap = 1023

    /// The item ids.
    public let ids: [String]
    /// One code an item, an index into `typeNames`.
    let types: [UInt8]
    /// For each item its folded title, then `nameEnd` and the folded original
    /// title when that differs, then `itemEnd`.
    let text: [UInt16]
    let starts: [Int], splits: [Int]
    public let tables: SearchTables

    public var count: Int { ids.count }
    /// The stored forms of `types` and `text`.
    public var typeCodes: String { String(decoding: types.map { UInt16($0) + 48 }, as: UTF16.self) }
    public var titles: String { String(decoding: text, as: UTF16.self) }

    public init(ids: [String], types: String, text: String, tables: SearchTables) throws {
        try self.init(ids: ids, types: types.utf16.map { UInt8(truncatingIfNeeded: $0 &- 48) }, text: Array(text.utf16), tables: tables)
    }

    init(ids: [String], types: [UInt8], text: [UInt16], tables: SearchTables) throws {
        let count = ids.count
        var starts = [Int](repeating: 0, count: count + 1), splits = [Int](repeating: 0, count: count)
        var item = 0, split = -1
        for (at, code) in text.enumerated() {
            if code == Self.nameEnd { split = at }
            else if code == Self.itemEnd {
                guard item < count else { throw Failure.partsDoNotMatch }
                splits[item] = split < 0 ? at : split
                item += 1
                starts[item] = at + 1
                split = -1
            }
        }
        guard item == count, types.count == count, count < Self.itemBits else { throw Failure.partsDoNotMatch }
        self.ids = ids; self.types = types; self.text = text; self.starts = starts; self.splits = splits; self.tables = tables
    }

    public init(items: [Item], tables: SearchTables) {
        var ids: [String] = [], types: [UInt8] = [], text: [UInt16] = []
        for item in items {
            ids.append(item.id)
            types.append(Self.code(item.type))
            text.append(contentsOf: Self.entry(item, tables))
            text.append(Self.itemEnd)
        }
        // Folded text holds neither separator, so the parts always agree.
        try! self.init(ids: ids, types: types, text: text, tables: tables)
    }

    static func code(_ type: String) -> UInt8 { UInt8(typeNames.firstIndex(of: type) ?? 0) }
    /// An item's text without its `itemEnd`.
    static func entry(_ item: Item, _ tables: SearchTables) -> [UInt16] {
        let name = tables.folded(item.name), original = tables.folded(item.originalTitle)
        return original.isEmpty || original == name ? name : name + [nameEnd] + original
    }
    public func typeName(_ position: Int) -> String {
        let code = Int(types[position])
        return code < Self.typeNames.count ? Self.typeNames[code] : ""
    }

    /// The rank of every item for one folded word; `none` where it is absent.
    func scan(_ query: [UInt16]) -> [UInt8] {
        var ranks = [UInt8](repeating: Self.none, count: count)
        let size = query.count
        guard size > 0, count > 0 else { return ranks }
        text.withUnsafeBufferPointer { text in
            var item = 0
            func note(_ at: Int, _ end: Int, _ base: Int) {
                while starts[item + 1] <= at { item += 1 }
                let split = splits[item], original = at > split
                let from = original ? split + 1 : starts[item], to = original ? starts[item + 1] - 1 : split
                let rank = UInt8(base + (at > from ? 4 : end < to ? 2 : 0) + (original ? 1 : 0))
                if rank < ranks[item] { ranks[item] = rank }
            }
            let last = text.count - size, typed = query[0]
            // The search as it was typed, anywhere in a title.
            if last >= 0 {
                for at in 0...last where text[at] == typed {
                    var step = 1
                    while step < size, text[at + step] == query[step] { step += 1 }
                    if step == size { note(at, at + size, 0) }
                }
            }
            if let same = tables.soundsLike(query), last >= 0 {
                // 鲁鲁修 finds 鲁路修: every character is the one typed or sounds like it.
                let first = same[0]
                item = 0
                for at in 0...last {
                    let code = text[at]
                    if let first {
                        guard let slot = SearchTables.slot(code), first[slot] else { continue }
                    } else if code != typed { continue }
                    var differing = 0, step = 0
                    while step < size {
                        let have = text[at + step]
                        if have != query[step] {
                            guard let marks = same[step], let slot = SearchTables.slot(have), marks[slot] else { break }
                            differing += 1
                        }
                        step += 1
                    }
                    if step == size, differing > 0 { note(at, at + size, Self.sounds + 8 * min(differing - 1, 3)) }
                }
            }
            // Pinyin: at least two letters or digits, one of them a letter.
            guard size >= 2, query.allSatisfy({ ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) }),
                  query.contains(where: { $0 >= 97 }) else { return }
            let bit: UInt32 = typed >= 97 ? 1 << UInt32(typed - 97) : 0
            item = 0
            for at in 0..<text.count {
                let code = text[at]
                if let slot = SearchTables.slot(code) {
                    if tables.letters[slot] & bit == 0 { continue }
                } else if code != typed { continue }
                // Whole syllables rank before a half-typed one, and that before initials.
                var loose = 0, end = -1
                while loose < 3 {
                    end = tables.walk(text, at, query, 0, loose)
                    if end >= 0 { break }
                    loose += 1
                }
                if end >= 0 { note(at, end, [Self.pinyin, Self.partial, Self.initials][loose]) }
            }
        }
        return ranks
    }

    // What JavaScript's trim() and \s take for white space.
    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x9...0xd, 0x20, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff: true
        default: false
        }
    }

    /// Positions of the items that match, best first. Words separated by
    /// spaces may also match apart from each other, in any order, unless
    /// one of them is a single letter.
    public func search(_ term: String?, types: [String]? = nil, limit: Int = 200) -> [Int] {
        match(term, types: types, limit: limit).positions
    }

    /// The same, with how many of them hold the search as it was typed.
    public func match(_ term: String?, types: [String]? = nil, limit: Int = 200) -> Match {
        let words = (term ?? "").unicodeScalars.split(whereSeparator: Self.isSpace)
            .map { tables.folded(String(String.UnicodeScalarView($0))) }.filter { !$0.isEmpty }
        let allowed = types.map { Set($0.map(Self.code).filter { $0 != 0 }) }
        if words.isEmpty || count == 0 || allowed?.isEmpty == true { return Match(positions: [], typed: 0) }
        var ranks = scan(words.flatMap { $0 })
        // A letter alone is no word of its own: nearly every title holds it somewhere. It is a
        // syllable an input method has still to finish, which sends the letters it has not yet
        // turned into characters with spaces between them (x r h h on the way to 夏日幻魂).
        if words.count > 1, !words.contains(where: { $0.count == 1 && $0[0] >= 97 && $0[0] <= 122 }) {
            let each = words.map(scan)
            for item in 0..<ranks.count where ranks[item] == Self.none {
                var worst: UInt8 = 0
                for one in each { worst = max(worst, one[item]) }
                if worst != Self.none { ranks[item] = Int(worst) < Self.soft ? UInt8(Self.apart) + (worst & 1) : UInt8(Self.words) + worst }
            }
        }
        var found: [UInt64] = []
        for item in 0..<ranks.count {
            guard ranks[item] != Self.none else { continue }
            if let allowed, !allowed.contains(self.types[item]) { continue }
            let length = min(Self.lengthCap, splits[item] - starts[item])
            found.append(UInt64((Int(ranks[item]) * (Self.lengthCap + 1) + length) * Self.itemBits + item))
        }
        found.sort()
        let best = found.prefix(max(0, limit)), step = UInt64((Self.lengthCap + 1) * Self.itemBits)
        return Match(positions: best.map { Int($0 % UInt64(Self.itemBits)) }, typed: best.filter { $0 < UInt64(Self.soft) * step }.count)
    }

    /// This index with the given server items added or replaced.
    public func merged(_ items: [Item]) -> TitleIndex {
        if items.isEmpty { return self }
        var ids = ids, types = types
        var entries = (0..<count).map { Array(self.text[starts[$0]..<(starts[$0 + 1] - 1)]) }
        var place = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { _, last in last })
        for item in items {
            let entry = Self.entry(item, tables), code = Self.code(item.type)
            if let position = place[item.id] { types[position] = code; entries[position] = entry }
            else { place[item.id] = ids.count; ids.append(item.id); types.append(code); entries.append(entry) }
        }
        var text: [UInt16] = []
        for entry in entries { text.append(contentsOf: entry); text.append(Self.itemEnd) }
        return try! TitleIndex(ids: ids, types: types, text: text, tables: tables)
    }

    /// This index without the given ids.
    public func without(_ gone: Set<String>) -> TitleIndex {
        let keep = (0..<count).filter { !gone.contains(ids[$0]) }
        if keep.count == count { return self }
        var text: [UInt16] = []
        for position in keep { text.append(contentsOf: self.text[starts[position]..<starts[position + 1]]) }
        return try! TitleIndex(ids: keep.map { ids[$0] }, types: keep.map { types[$0] }, text: text, tables: tables)
    }
}

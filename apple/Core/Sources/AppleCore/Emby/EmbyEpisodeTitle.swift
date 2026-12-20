import Foundation

extension EmbyHomeData {
    /// What the screen calls an item, nil when it has no name: an episode by
    /// its title, or 第 N 集 when its file name holds none. Only for showing:
    /// matching danmaku, reporting, searching and caching read the item's own
    /// Name. A name with nothing to remove comes back as it is, spaces included.
    public static func displayName(_ item: JSONValue) -> String? {
        let name = item["Name"].string
        guard item["Type"].string == "Episode", let number = whole(item["IndexNumber"]) else { return name }
        let title = episodeTitle(item)
        if title.isEmpty {
            let last = whole(item["IndexNumberEnd"]).flatMap { $0 > number ? "–\($0)" : nil } ?? ""
            return "第 \(number)\(last) 集"
        }
        return title == replace(spaces, in: strip(outerSpace, from: name ?? ""), with: " ") ? name : title
    }
    private static func whole(_ value: JSONValue) -> Int? {
        guard let number = value.number, number.isFinite, number >= 0, number <= 9999, number.rounded() == number else { return nil }
        return Int(number)
    }

    /// An episode the server has not identified is called by its file name. Its
    /// title, if it has one, stands behind the number and before the release;
    /// empty when the name holds nothing but the number. A port of
    /// `episodeTitle` in native/homeGallery.js: change one side only together
    /// with the other, then run apple/tools/episode_title_cases.cjs again.
    public static func episodeTitle(_ item: JSONValue) -> String {
        let name = strip(outerSpace, from: replace(databaseID, in: item["Name"].string ?? "", with: " "))
        guard let file = match(numbered, in: name), let number = item["IndexNumber"].number, Double(file[2]) == number,
              sameSeason(file[1], item["ParentIndexNumber"].number) else { return replace(spaces, in: name, with: " ") }
        var rest = replace(bracketed, in: strip(fileExtension, from: file[3]), with: " ")
        if match(space, in: strip(outerSpace, from: rest)) == nil { rest = replace(dots, in: rest, with: " ") }
        if let cut = range(release, in: rest) { rest = (rest as NSString).substring(to: cut.location) }
        rest = strip(edges, from: rest)
        if let again = match(counted, in: rest), Double(again[1]) == number {
            rest = strip(edges, from: (rest as NSString).substring(from: (again[0] as NSString).length))
        }
        return replace(spaces, in: rest, with: " ")
    }

    /// An episode whose season is not known goes by its number alone.
    private static func sameSeason(_ named: String, _ season: Double?) -> Bool {
        guard let season, season.isFinite, season.rounded() == season else { return true }
        return Double(named) == season
    }

    private static let databaseID = pattern(#"[\[{(]\s*(?:tmdb|tvdb|imdb)(?:id)?\s*[=-][^\]})]*[\]})]"#)
    private static let numbered = pattern(#"(?:^|[^a-z0-9])S([0-9]{1,3})[ ._-]*E([0-9]{1,4})(?![0-9])(.*)\z"#)
    private static let fileExtension = pattern(#"\.(?:mkv|mp4|m4v|avi|ts|m2ts|mov|wmv|flv|webm|strm|iso)\z"#)
    private static let bracketed = pattern(#"\[[^\]]*\]|\{[^}]*\}"#)
    private static let release = pattern(#"(?:^|[^a-z0-9])(?:[0-9]{3,4}[pi]|[248]k|uhd|web[ .-]?(?:dl|rip)|blu-?ray|bd(?:rip|remux)?|dvd(?:rip)?|hdtv|remux|[xh][ .]?26[45]|hevc|avc|av1|aac|flac|hdr(?:10)?|(?:8|10)bit)(?![a-z0-9])"#)
    private static let counted = pattern(#"^第\s*([0-9]+)\s*[集话話]"#)
    private static let edges = pattern(#"^[\s._–—-]+|[\s._–—-]+\z"#)
    private static let outerSpace = pattern(#"^\s+|\s+\z"#)
    private static let dots = pattern("[._]"), space = pattern(#"\s"#), spaces = pattern(#"\s{2,}"#)

    private static func pattern(_ text: String) -> NSRegularExpression { try! NSRegularExpression(pattern: text, options: .caseInsensitive) }
    private static func whole(_ text: String) -> NSRange { NSRange(location: 0, length: (text as NSString).length) }
    private static func range(_ pattern: NSRegularExpression, in text: String) -> NSRange? {
        pattern.firstMatch(in: text, range: whole(text))?.range
    }
    /// The first match and its groups.
    private static func match(_ pattern: NSRegularExpression, in text: String) -> [String]? {
        pattern.firstMatch(in: text, range: whole(text)).map { found in
            (0..<found.numberOfRanges).map { (text as NSString).substring(with: found.range(at: $0)) }
        }
    }
    private static func replace(_ pattern: NSRegularExpression, in text: String, with other: String) -> String {
        pattern.stringByReplacingMatches(in: text, range: whole(text), withTemplate: other)
    }
    private static func strip(_ pattern: NSRegularExpression, from text: String) -> String { replace(pattern, in: text, with: "") }
}

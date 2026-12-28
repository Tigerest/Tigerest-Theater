import Foundation

// The anime index (AnimeRows, AnimeIndex, AnimeWeek) is a port of the
// computing part of native/animeIndex.js, and is checked case by case against
// answers generated from that script (apple/tools/anime_index_cases.cjs,
// Tests/AppleCoreTests/Fixtures/anime-index-cases.json). A rule is changed in
// the script first, the cases are generated again, and then it is changed
// here: never here alone.
//
// This file holds what the script takes from JavaScript itself: how two texts
// are ordered and cut, how a date is read, and what a moment is on a clock.

/// Texts as JavaScript orders and cuts them: by UTF-16 code units. Swift's own
/// `<` and `==` on String answer differently for some pairs.
enum AnimeText {
    static func before(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }
    static func order(_ a: String, _ b: String) -> Int { before(a, b) ? -1 : before(b, a) ? 1 : 0 }
    static func same(_ a: String, _ b: String) -> Bool { a.utf16.elementsEqual(b.utf16) }
    /// The later of two texts.
    static func later(_ a: String, _ b: String) -> String { before(a, b) ? b : a }

    /// text.slice(from, to)
    static func slice(_ text: String, _ from: Int, _ to: Int = .max) -> String {
        let units = Array(text.utf16), start = min(max(0, from), units.count), end = min(max(start, to), units.count)
        return String(decoding: units[start..<end], as: UTF16.self)
    }
    /// String(number).padStart(2, '0')
    static func pad(_ number: Int) -> String { (0..<10).contains(number) ? "0\(number)" : String(number) }
    /// Number(text)
    static func number(_ text: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? 0 : Double(trimmed) ?? .nan
    }
    /// String(number)
    static func string(_ number: Double) -> String {
        if number.isNaN { return "NaN" }
        return number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : "\(number)"
    }
    /// text.replace(from, to): the first one only.
    static func replacingFirst(_ text: String, _ from: Character, _ to: Character) -> String {
        guard let at = text.firstIndex(of: from) else { return text }
        var out = text
        out.replaceSubrange(at...at, with: String(to))
        return out
    }
}

/// A text as the key of a map, equal only to the same code units.
struct AnimeTextKey: Hashable {
    let text: String
    init(_ text: String) { self.text = text }
    static func == (a: Self, b: Self) -> Bool { AnimeText.same(a.text, b.text) }
    func hash(into hasher: inout Hasher) { for unit in text.utf16 { hasher.combine(unit) } }
}

/// A day is the text 'YYYY-MM-DD' and days are compared as texts. Arithmetic
/// on them goes through UTC, so no time zone and no change of clocks moves one.
/// Times are milliseconds since 1970, and what cannot be read is NaN, as in the script.
enum AnimeDays {
    static let day = 86_400_000.0, hour = 3_600_000.0, minute = 60_000.0

    private static func daysFromCivil(_ year: Int, _ month: Int, _ date: Int) -> Int {
        let y = month <= 2 ? year - 1 : year, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + date - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    static func civil(_ days: Int) -> (year: Int, month: Int, date: Int) {
        let z = days + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }
    /// Math.round: a half goes up.
    static func round(_ value: Double) -> Double { (value + 0.5).rounded(.down) }

    /// Date.UTC(year, month - 1, date): a month or a date out of range carries
    /// over, and a year of two digits is of the last century.
    static func utc(_ year: Double, _ month: Double, _ date: Double, twoDigits: Bool = true) -> Double {
        guard year.isFinite, month.isFinite, date.isFinite, abs(year) < 1e6, abs(month) < 1e6, abs(date) < 1e8 else { return .nan }
        var y = Int(year.rounded(.towardZero))
        let m = Int(month.rounded(.towardZero)) - 1, d = Int(date.rounded(.towardZero))
        if twoDigits, (0...99).contains(y) { y += 1900 }
        let carried = Int((Double(m) / 12).rounded(.down)), inYear = m - carried * 12
        return Double(daysFromCivil(y + carried, inYear + 1, 1) + d - 1) * day
    }
    /// The start of a day, in UTC.
    static func at(_ text: String) -> Double {
        let bytes = Array(text.utf8.prefix(10))
        if bytes.count == 10, bytes[4] < 128, bytes[7] < 128 {
            var parts = [0, 0, 0], plain = true
            for (part, range) in [0..<4, 5..<7, 8..<10].enumerated() {
                for byte in bytes[range] {
                    if byte < 48 || byte > 57 { plain = false }
                    parts[part] = parts[part] * 10 + Int(byte) - 48
                }
            }
            if plain { return utc(Double(parts[0]), Double(parts[1]), Double(parts[2])) }
        }
        return utc(AnimeText.number(AnimeText.slice(text, 0, 4)), AnimeText.number(AnimeText.slice(text, 5, 7)), AnimeText.number(AnimeText.slice(text, 8, 10)))
    }
    /// The day a moment falls on, in UTC.
    static func text(_ ms: Double) -> String {
        guard ms.isFinite, abs(ms) < 8.64e15 else { return "" }
        let (year, month, date) = civil(Int((ms.rounded(.towardZero) / day).rounded(.down)))
        let digits = String(abs(year)), padded = String(repeating: "0", count: max(0, 4 - digits.count)) + digits
        return (year < 0 ? "-" : "") + padded + "-" + AnimeText.pad(month) + "-" + AnimeText.pad(date)
    }
    static func between(_ later: String, _ earlier: String) -> Double { round((at(later) - at(earlier)) / day) }
    /// 0 Sunday to 6 Saturday.
    static func weekday(_ day: String) -> Int? {
        let ms = at(day)
        guard ms.isFinite else { return nil }
        return ((Int(ms / Self.day) % 7) + 11) % 7
    }
    static func add(_ day: String, _ count: Int) -> String { text(at(day) + Double(count) * Self.day) }

    /// Date.parse, for the forms the server and the backend write: a date, or
    /// a date and a time with Z or an offset. Emby writes seven digits of a
    /// second (`2026-01-08T16:00:00.0000000Z`). A time without a zone is on
    /// this device's clock, as in the script.
    static func parse(_ value: String) -> Double {
        let text = Array(value.utf8)
        var at = 0
        func digits(_ count: Int) -> Int? {
            guard at + count <= text.count else { return nil }
            var number = 0
            for byte in text[at..<at + count] {
                guard byte >= 48, byte <= 57 else { return nil }
                number = number * 10 + Int(byte) - 48
            }
            at += count
            return number
        }
        func skip(_ byte: UInt8) -> Bool {
            guard at < text.count, text[at] == byte else { return false }
            at += 1
            return true
        }
        guard let year = digits(4) else { return .nan }
        var month = 1, date = 1
        if skip(45) {
            guard let value = digits(2) else { return .nan }
            month = value
            if skip(45) {
                guard let value = digits(2) else { return .nan }
                date = value
            }
        }
        guard (1...12).contains(month), (1...31).contains(date) else { return .nan }
        let midnight = utc(Double(year), Double(month), Double(date), twoDigits: false)
        if at == text.count { return midnight }
        guard skip(84) || skip(116) || skip(32), let hours = digits(2), skip(58), let minutes = digits(2), hours <= 24, minutes <= 59 else { return .nan }
        var seconds = 0, millis = 0
        if skip(58) {
            guard let value = digits(2), value <= 59 else { return .nan }
            seconds = value
            if skip(46) {
                var read = 0
                while at < text.count, text[at] >= 48, text[at] <= 57 {
                    if read < 3 { millis = millis * 10 + Int(text[at]) - 48 }
                    read += 1; at += 1
                }
                guard read > 0 else { return .nan }
                for _ in read..<max(read, 3) { millis *= 10 }
            }
        }
        let inDay = Double(hours) * hour + Double(minutes) * minute + Double(seconds) * 1000 + Double(millis)
        if skip(90) || skip(122) { return at == text.count ? midnight + inDay : .nan }
        if at < text.count, text[at] == 43 || text[at] == 45 {
            let sign = text[at] == 43 ? 1.0 : -1.0
            at += 1
            guard let offsetHours = digits(2) else { return .nan }
            _ = skip(58)
            guard let offsetMinutes = digits(2), at == text.count else { return .nan }
            return midnight + inDay - sign * (Double(offsetHours) * hour + Double(offsetMinutes) * minute)
        }
        guard at == text.count else { return .nan }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let local = calendar.date(from: DateComponents(year: year, month: month, day: date, hour: hours, minute: minutes, second: seconds)) else { return .nan }
        return (local.timeIntervalSince1970 * 1000).rounded() + Double(millis)
    }

    /// Emby writes an air date as midnight UTC or as the server's own midnight
    /// (16:00 the day before, for UTC+8). Half a day on, both fall on the day meant.
    static func day(_ value: String?) -> String {
        let ms = parse(value ?? "")
        return ms.isFinite ? text(ms + 12 * hour) : ""
    }
    /// A time to the minute, as written.
    static func minute(_ value: String?) -> String { value.map { AnimeText.slice($0, 0, 16) } ?? "" }
}

/// What a moment is on a clock: weekday 0 Sunday to 6 Saturday.
public struct AnimeLocalTime: Sendable, Equatable {
    public var year: Int, month: Int, date: Int, hours: Int, minutes: Int, weekday: Int
    public init(year: Int, month: Int, date: Int, hours: Int, minutes: Int, weekday: Int) {
        self.year = year; self.month = month; self.date = date; self.hours = hours; self.minutes = minutes; self.weekday = weekday
    }
    var day: String { "\(year)-\(AnimeText.pad(month))-\(AnimeText.pad(date))" }
}

/// The moment the index is built for, and the clock its days and weekdays are
/// read on: this device's, or a named zone's in tests and the cross-check
/// with the script.
public struct AnimeClock: Sendable {
    /// Milliseconds since 1970.
    public let now: Double
    /// The day it is on that clock.
    public let today: String
    public let local: @Sendable (Double) -> AnimeLocalTime

    public init(now: Double, local: @escaping @Sendable (Double) -> AnimeLocalTime) {
        self.now = now; self.local = local; today = local(now).day
    }
    public init(now: Date = Date(), zone: TimeZone = .current) {
        self.init(now: (now.timeIntervalSince1970 * 1000).rounded(.down), local: Self.zoneTime(zone))
    }
    public static func zoneTime(_ zone: TimeZone) -> @Sendable (Double) -> AnimeLocalTime {
        { ms in
            let whole = ms.rounded(.towardZero)
            let shifted = whole + Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: whole / 1000))) * 1000
            let days = (shifted / AnimeDays.day).rounded(.down), inDay = shifted - days * AnimeDays.day
            let (year, month, date) = AnimeDays.civil(Int(days))
            return AnimeLocalTime(year: year, month: month, date: date, hours: Int(inDay / AnimeDays.hour),
                                  minutes: Int(inDay.truncatingRemainder(dividingBy: AnimeDays.hour) / AnimeDays.minute), weekday: ((Int(days) % 7) + 11) % 7)
        }
    }
}

public extension AnimeClock {
    /// The day the schedule is on: it begins at five in the morning, so a show at 00:30 belongs to the evening before.
    var scheduleDay: String { local(now - Double(AnimeSlot.dayStarts) * AnimeDays.hour).day }
    /// The quarter the schedule is in, as the backend names it: 2026-10. It begins with the schedule's day, as in animeIndex.js.
    var quarter: String {
        let month = AnimeText.number(AnimeText.slice(scheduleDay, 5, 7))
        return AnimeText.slice(scheduleDay, 0, 4) + "-" + AnimeText.pad(Int((((month.isFinite ? month : 1) - 1) / 3).rounded(.down)) * 3 + 1)
    }
    /// Neither midnight nor the start of the schedule's day lies between the two.
    func isSameDay(as other: AnimeClock) -> Bool { today == other.today && scheduleDay == other.scheduleDay }
}

/// A quarter of the anime calendar. A show that starts in the last days of
/// March, June, September or December belongs to the quarter that follows.
public struct AnimeQuarter: Sendable, Equatable {
    static let names = [1: "冬", 4: "春", 7: "夏", 10: "秋"]
    /// 'YYYY-MM', the month the quarter starts in.
    public let key: String
    public let year: Int
    public let month: Int
    /// '2026 秋'
    public let label: String

    public init(day: String) {
        func part(_ from: Int, _ to: Int) -> Int {
            let value = AnimeText.number(AnimeText.slice(day, from, to))
            return value.isFinite && abs(value) < 1e9 ? Int(value) : 0
        }
        var year = part(0, 4)
        let month = part(5, 7), date = part(8, 10)
        var start = Int((Double(month - 1) / 3).rounded(.down)) * 3 + 1
        if month % 3 == 0 && date >= 20 { start += 3; if start > 12 { start = 1; year += 1 } }
        self.year = year; self.month = start
        key = "\(year)-\(AnimeText.pad(start))"
        label = "\(year) \(Self.names[start] ?? "undefined")"
    }
}

/// When a weekly broadcast falls on a clock: the weekday of the day it belongs
/// to (01:30 belongs to the day before) and its time. `label` counts the hour
/// on from that day, 25:30 for 01:30.
public struct AnimeSlot: Sendable, Equatable {
    /// The schedule's day runs 05:00 to 05:00.
    static let dayStarts = 5
    public var weekday: Int
    /// Minutes from the start of that day's midnight: 1530 for 25:30.
    public var minutes: Int
    public var time: String
    public var label: String
    public var late: Bool

    /// near: a moment; the broadcast of the week around it is the one read,
    /// so that where clocks change in spring and autumn the time is this
    /// week's and not the first episode's.
    public init?(start: String?, local: (Double) -> AnimeLocalTime, near: Double? = nil) {
        let began = AnimeDays.parse(start ?? "")
        guard began.isFinite else { return nil }
        let week = 7 * AnimeDays.day, ms = near.map { began + AnimeDays.round(($0 - began) / week) * week } ?? began
        let at = local(ms)
        late = at.hours < Self.dayStarts
        weekday = local(ms - Double(Self.dayStarts) * AnimeDays.hour).weekday
        minutes = (late ? 1440 : 0) + at.hours * 60 + at.minutes
        time = AnimeText.pad(at.hours) + ":" + AnimeText.pad(at.minutes)
        label = AnimeText.pad(at.hours + (late ? 24 : 0)) + ":" + AnimeText.pad(at.minutes)
    }
}

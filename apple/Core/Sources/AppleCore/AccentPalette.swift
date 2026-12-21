import Foundation

/// The theme colour, worked out exactly as tigerestAccentPalette in
/// native/nativeshell.js does, so every platform paints the same accent.
///
/// The accent marks focus, selection and progress; the main play button stays
/// white. A colour too dark for the dark surfaces is lightened for the
/// interface, while the setting keeps and shows what the user chose.
public struct AccentPalette: Equatable, Sendable {
    public static let defaultHex = "#FFB638"
    /// Text on an accent background.
    public static let ink = "#14161C"
    public static let presets: [(name: String, hex: String)] = [
        ("日光橙", "#FFB638"), ("薄荷青", "#5CDEC6"), ("海盐蓝", "#74B5FF"),
        ("紫藤", "#B8A1FF"), ("樱桃粉", "#FF89A6"), ("雾白", "#E4E9F4"),
    ]

    /// The colour asked for, in capitals, or the default when it was not a colour.
    public let chosen: String
    /// What the interface paints: the chosen colour, lightened if it was too dark.
    public let accent: String
    public let hi: String
    public let deep: String
    /// The interface lightened the chosen colour ("界面里调亮为 …").
    public var lightened: Bool { accent != chosen }

    /// Whether a stored value is a colour: exactly `#RRGGBB`, ASCII hex digits only.
    public static func isValid(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 7, bytes[0] == UInt8(ascii: "#") else { return false }
        return bytes.dropFirst().allSatisfy { byte in
            (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) || (0x61...0x66).contains(byte)
        }
    }

    public init(_ raw: String?) {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        chosen = Self.isValid(trimmed) ? trimmed.uppercased() : Self.defaultHex
        var rgb = Self.channels(chosen)
        var steps = 0
        while Self.luminance(rgb) < 0.36 && steps < 64 {
            rgb = rgb.map { min(255, $0 + 6) }
            steps += 1
        }
        accent = Self.hex(rgb.map(Double.init))
        hi = Self.hex(rgb.map { Double($0) + Double(255 - $0) * 0.42 })
        deep = Self.hex(rgb.map { Double($0) * (1 - 0.12) })
    }

    /// The 0…1 channels of a palette value, for drawing it.
    public static func components(_ hex: String) -> (red: Double, green: Double, blue: Double) {
        let rgb = channels(isValid(hex) ? hex : defaultHex)
        return (Double(rgb[0]) / 255, Double(rgb[1]) / 255, Double(rgb[2]) / 255)
    }

    /// WCAG relative luminance of 0…255 channels.
    static func luminance(_ rgb: [Int]) -> Double {
        let linear = rgb.map { value -> Double in
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    private static func channels(_ hex: String) -> [Int] {
        let digits = Array(hex.utf8.dropFirst())
        return stride(from: 0, to: 6, by: 2).map { Int(String(decoding: digits[$0..<$0 + 2], as: UTF8.self), radix: 16) ?? 0 }
    }

    private static func hex(_ values: [Double]) -> String {
        "#" + values.map { String(format: "%02X", Int(min(255, max(0, $0.rounded())))) }.joined()
    }
}

import AppleCore
import SwiftUI

/// The theme colour as the Apple TV paints it, from the choice kept by
/// TVAppModel (设置 → 外观). It marks focus, selection and progress; play
/// buttons stay white and status colours (new, watched, errors) keep theirs.
struct TVAccent: Equatable, Sendable {
    let palette: AccentPalette
    init(_ palette: AccentPalette = AccentPalette(nil)) { self.palette = palette }
    var color: Color { Color(accentHex: palette.accent) }
    var hi: Color { Color(accentHex: palette.hi) }
    var deep: Color { Color(accentHex: palette.deep) }
    /// Text on an accent background.
    static let ink = Color(accentHex: AccentPalette.ink)
}

extension Color {
    /// A palette value (#RRGGBB, sRGB); anything else draws the default accent.
    init(accentHex hex: String) {
        let channels = AccentPalette.components(hex)
        self.init(.sRGB, red: channels.red, green: channels.green, blue: channels.blue)
    }
}

private struct TVAccentKey: EnvironmentKey {
    static let defaultValue = TVAccent()
}

extension EnvironmentValues {
    var tvAccent: TVAccent {
        get { self[TVAccentKey.self] }
        set { self[TVAccentKey.self] = newValue }
    }
}

import Testing
@testable import AppleCore

/// Reference values from tigerestAccentPalette in native/nativeshell.js, run in Node.
@Test(arguments: [
    ("#FFB638", "#FFB638", "#FFD58C", "#E0A031"),
    ("#5CDEC6", "#5CDEC6", "#A0ECDE", "#51C3AE"),
    ("#74B5FF", "#74B5FF", "#AED4FF", "#669FE0"),
    ("#B8A1FF", "#B8A1FF", "#D6C8FF", "#A28EE0"),
    ("#FF89A6", "#FF89A6", "#FFBBCB", "#E07992"),
    ("#E4E9F4", "#E4E9F4", "#EFF2F9", "#C9CDD7"),
    ("#000000", "#A2A2A2", "#C9C9C9", "#8F8F8F"),
    ("#1E3A8A", "#84A0F0", "#B8C8F6", "#748DD3"),
    ("#7F1D1D", "#EB8989", "#F3BBBB", "#CF7979"),
    ("#336699", "#75A8DB", "#AFCDEA", "#6794C1"),
    ("#808080", "#A4A4A4", "#CACACA", "#909090"),
    ("bad", "#FFB638", "#FFD58C", "#E0A031"),
])
func accentPaletteMatchesTheWebPalette(input: String, accent: String, hi: String, deep: String) {
    let palette = AccentPalette(input)
    #expect(palette.accent == accent)
    #expect(palette.hi == hi)
    #expect(palette.deep == deep)
}

@Test func accentPaletteKeepsTheChoiceAndSaysWhenItLightensIt() {
    #expect(AccentPalette(" #1e3a8a\n").chosen == "#1E3A8A")
    #expect(AccentPalette("#1e3a8a").lightened)
    #expect(!AccentPalette("#ffb638").lightened)
    #expect(AccentPalette(nil) == AccentPalette(AccentPalette.defaultHex))
    // Every preset is light enough to be used as chosen.
    for preset in AccentPalette.presets { #expect(AccentPalette(preset.hex).accent == preset.hex) }
    #expect(AccentPalette.presets.first?.hex == AccentPalette.defaultHex)
    let ink = AccentPalette.components(AccentPalette.ink)
    #expect(ink.red == 0x14 / 255.0 && ink.green == 0x16 / 255.0 && ink.blue == 0x1C / 255.0)
}

@Test func accentValuesAreOnlySixAsciiHexDigits() {
    for valid in ["#FFB638", "#ffb638", "#000000", "#aBcDeF"] { #expect(AccentPalette.isValid(valid)) }
    for invalid in ["FFB638", "#FFB63", "#FFB6388", " #FFB638", "#FFB638 ", "#GGGGGG", "#ＦＦＢ６３８", "#FFB638;", "red", "", "url(x)"] {
        #expect(!AccentPalette.isValid(invalid), "\(invalid)")
    }
    // Text that is not a colour falls back to the default; it never reaches a style.
    #expect(AccentPalette("#FFB638;background:url(x)").accent == AccentPalette.defaultHex)
    let fallback = AccentPalette.components("not a colour"), standard = AccentPalette.components(AccentPalette.defaultHex)
    #expect(fallback.red == standard.red && fallback.green == standard.green && fallback.blue == standard.blue)
}

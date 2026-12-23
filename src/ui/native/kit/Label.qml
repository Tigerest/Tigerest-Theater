import QtQuick

// A text of the pages. What comes from a server is never read as markup.
Text {
    property int weight: Font.Normal
    property real leading: 0                       // a line's height in letters, as line-height in CSS; 0: the font's own
    color: Theme.text
    textFormat: Text.PlainText
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
    font.family: Theme.sans
    font.pixelSize: Theme.size.body
    font.weight: weight
    lineHeightMode: leading > 0 ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: leading > 0 ? Math.round(font.pixelSize * leading) : 1
}

#include "WallCard.h"
#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QTextLayout>
#include <private/qguiapplication_p.h>

WallCard WallCard::fromJson(const QJsonObject &from)
{
    WallCard card;
    card.key = from[u"key"].toString();
    card.poster = from[u"poster"].toString();
    card.title = from[u"title"].toString();
    card.meta = from[u"meta"].toString();
    card.tags = from[u"tags"].toString();
    card.ribbon = from[u"ribbon"].toString();
    card.kind = from[u"kind"].toString();
    const QJsonObject score = from[u"score"].toObject();
    card.score = score[u"text"].toString();
    card.top = score[u"top"].toBool();
    card.tmdb = score[u"tmdb"].toBool();
    card.unwatched = from[u"unwatched"].toInt();
    card.fresh = from[u"fresh"].toBool();
    card.done = from[u"done"].toBool();
    card.progress = float(from[u"progress"].toDouble());
    return card;
}

namespace {

// Fonts are set in device pixels: the page's 13.5 px has no place in QFont::setPixelSize at a ratio of one.
QFont fontOf(const LabelStyle &style, qreal px, int weight)
{
    QFont font;
    font.setFamilies(style.families);
    font.setPixelSize(std::max(1, qRound(px * style.dpr)));
    font.setWeight(QFont::Weight(weight));
    font.setHintingPreference(QFont::PreferVerticalHinting);
#if QT_VERSION >= QT_VERSION_CHECK(6, 7, 0)
    font.setFeature("tnum", 1);
#endif
    return font;
}

// At most `most` lines, the last one ending in an ellipsis. Returns where the text ends.
qreal drawLines(QPainter &p, const QString &text, const QFont &font, const QColor &color, QRectF room, int most, qreal lineHeight, bool fromBottom = false)
{
    if (text.isEmpty()) return room.top();
    QTextOption option;
    option.setWrapMode(QTextOption::WrapAtWordBoundaryOrAnywhere);
    QTextLayout layout(text, font);
    layout.setTextOption(option);
    layout.beginLayout();
    QStringList lines;
    for (int at = 0; at < most; ++at) {
        QTextLine line = layout.createLine();
        if (!line.isValid()) break;
        line.setLineWidth(room.width());
        const bool last = at == most - 1 && line.textStart() + line.textLength() < text.size();
        lines << (last ? QFontMetricsF(font).elidedText(text.mid(line.textStart()), Qt::ElideRight, room.width()) : text.mid(line.textStart(), line.textLength()));
    }
    layout.endLayout();
    const QFontMetricsF metrics(font);
    qreal y = fromBottom ? room.bottom() - lines.size() * lineHeight : room.top();
    p.setFont(font);
    p.setPen(color);
    for (const QString &line : std::as_const(lines)) {
        p.drawText(QPointF(room.left(), qRound(y + (lineHeight - metrics.height()) / 2 + metrics.ascent())), line);
        y += lineHeight;
    }
    return y;
}

void plate(QPainter &p, QRectF at, qreal radius, const QColor &fill, const QColor &line, qreal lineWidth)
{
    p.setPen(Qt::NoPen);
    p.setBrush(fill);
    p.drawRoundedRect(at, radius, radius);
    if (!line.alpha()) return;
    p.setBrush(Qt::NoBrush);
    p.setPen(QPen(line, lineWidth));
    const qreal in = lineWidth / 2;
    p.drawRoundedRect(at.adjusted(in, in, -in, -in), radius - in, radius - in);
}

}

// Qt (6.9.3) makes its tables for the smooth edges of text when the first text is drawn, without a lock. Of two
// threads that draw their first label in the same moment, the second took away the table the first was drawing with.
void readyForLabels()
{
    static const bool made = [] {
        auto *qt = QGuiApplicationPrivate::instance();
        return qt && qt->colorProfileForA8Text() && qt->colorProfileForA32Text();
    }();
    Q_UNUSED(made)
}

PaintedLabel paintLabel(const WallCard &card, const LabelStyle &style)
{
    readyForLabels();
    PaintedLabel out;
    out.image = QImage(style.layer, QImage::Format_RGBA8888_Premultiplied);
    out.image.fill(Qt::transparent);
    out.dpr = float(style.dpr);
    QPainter p(&out.image);
    p.setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing);
    const qreal k = style.dpr, width = style.width;
    const QColor ground(0x0b, 0x0d, 0x12, 0xd1);

    if (!card.score.isEmpty()) {
        out.badges = true;
        const QFont font = fontOf(style, 12.5, card.tmdb ? 600 : 700), small = fontOf(style, 9, 400);
        const QFontMetricsF metrics(font), smallMetrics(small);
        const QString source = card.tmdb ? QStringLiteral("TMDB") : QString();
        const qreal inner = metrics.horizontalAdvance(card.score) + (source.isEmpty() ? 0 : 4 * k + smallMetrics.horizontalAdvance(source));
        const QRectF box(7 * k, 7 * k, qRound(inner + 14 * k), qRound(22 * k));
        const bool top = card.top && !card.tmdb;
        QColor line = top ? style.accent : QColor(255, 255, 255, 0x17);
        if (top) line.setAlphaF(0.4f);
        plate(p, box, 5 * k, ground, line, k);
        const qreal base = qRound(box.center().y() - metrics.height() / 2 + metrics.ascent());
        p.setFont(font); p.setPen(top ? style.accent : card.tmdb ? style.dim : style.text);
        p.drawText(QPointF(box.left() + 7 * k, base), card.score);
        if (!source.isEmpty()) { p.setFont(small); p.setPen(style.mute); p.drawText(QPointF(box.left() + 11 * k + metrics.horizontalAdvance(card.score), base), source); }
    }
    if (card.unwatched > 0 || card.done) {
        out.badges = true;
        const bool tick = !(card.unwatched > 0);
        const QFont font = fontOf(style, 12, 700);
        const QFontMetricsF metrics(font);
        const QString text = tick ? QStringLiteral("✓") : QString::number(card.unwatched);
        const qreal high = qRound(22 * k), wide = tick ? high : std::max<qreal>(high, qRound(metrics.horizontalAdvance(text) + 14 * k));
        const QRectF box(width - 7 * k - wide, 7 * k, wide, high);
        if (!tick && card.fresh) {
            // The glow: 0 4px 12px of the badge's red, and a dark rim of 2 px.
            p.setPen(Qt::NoPen);
            for (int ring = 6; ring > 0; --ring) {
                const qreal out2 = ring * 1.6 * k;
                p.setBrush(QColor(0xe0, 0x3c, 0x4a, 14));
                p.drawRoundedRect(box.translated(0, 4 * k).adjusted(-out2, -out2, out2, out2), high / 2 + out2, high / 2 + out2);
            }
            p.setBrush(QColor(0x0b, 0x0d, 0x12, 0x99));
            p.drawRoundedRect(box.adjusted(-2 * k, -2 * k, 2 * k, 2 * k), high / 2 + 2 * k, high / 2 + 2 * k);
            plate(p, box, high / 2, QColor(0xe0, 0x3c, 0x4a), Qt::transparent, 0);
        } else plate(p, box, high / 2, ground, tick ? QColor(0x8f, 0xd6, 0xad, 0x59) : QColor(255, 255, 255, 0x26), k);
        p.setFont(font); p.setPen(tick ? QColor(0x8f, 0xd6, 0xad) : card.fresh ? QColor(Qt::white) : style.text);
        p.drawText(box, Qt::AlignCenter, text);
    }
    if (!card.ribbon.isEmpty()) {
        const bool airing = card.kind == u"airing";
        const QColor color = airing ? style.accent : card.kind == u"gap" ? QColor(0xff, 0xb4, 0xa8) : card.kind == u"soon" ? QColor(0x9c, 0xc2, 0xf5) : style.text;
        const qreal top = (LabelStyle::Badges + LabelStyle::Gap) * k, line = qRound(16.8 * k), lead = airing ? 13 * k : 0;
        const QRectF room(8 * k + lead, top, width - 16 * k - lead, (LabelStyle::Ribbon - 8) * k);
        // Kept from the page: the words break at the middle dot when they do not fit in one line.
        const QFont font = fontOf(style, 12, airing ? 600 : 400);
        QString text = card.ribbon;
        if (const qsizetype dot = text.indexOf(u" · "); dot > 0 && QFontMetricsF(font).horizontalAdvance(text) > room.width()) text.replace(dot, 3, QStringLiteral(" ·\u2028"));
        const int most = 3;
        QTextOption option; option.setWrapMode(QTextOption::WrapAtWordBoundaryOrAnywhere);
        QTextLayout layout(text, font); layout.setTextOption(option); layout.beginLayout();
        int lines = 0;
        for (QTextLine one = layout.createLine(); one.isValid() && lines < most; one = layout.createLine()) { one.setLineWidth(room.width()); ++lines; }
        layout.endLayout();
        drawLines(p, text, font, color, room, most, line, true);
        out.shade = float(28 + 8 + lines * line / k);
        if (airing) {       // the live dot, still: a pulse would keep the whole window drawing for ever
            const QPointF middle(8 * k + 4 * k, room.bottom() - lines * line + line / 2);
            QRadialGradient glow(middle, 7 * k); QColor soft = color; soft.setAlpha(120); glow.setColorAt(0.3, soft); soft.setAlpha(0); glow.setColorAt(1, soft);
            p.setPen(Qt::NoPen); p.setBrush(glow); p.drawEllipse(middle, 7 * k, 7 * k);
            p.setBrush(color); p.drawEllipse(middle, 3 * k, 3 * k);
        }
    }
    const qreal from = LabelStyle::above() * k;
    const QRectF title(0, from + 9 * k, width, 36 * k);
    qreal y = drawLines(p, card.title, fontOf(style, 13.5, 600), style.text, title, 2, qRound(17.8 * k));
    out.titleEnds = float((y - from) / k);
    y = drawLines(p, card.meta, fontOf(style, 12, 400), style.meta, QRectF(0, y + 3 * k, width, 20 * k), 1, qRound(17.4 * k));
    drawLines(p, card.tags, fontOf(style, 12, 400), style.mute, QRectF(0, y, width, 20 * k), 1, qRound(17.4 * k));
    return out;
}

QImage fitCover(const QImage &picture, QSize layer)
{
    if (picture.isNull()) return {};
    QSize fill = picture.size().scaled(layer, Qt::KeepAspectRatioByExpanding);
    QImage scaled = picture.size() == fill ? picture : picture.scaled(fill, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    if (scaled.size() != layer) scaled = scaled.copy((scaled.width() - layer.width()) / 2, (scaled.height() - layer.height()) / 2, layer.width(), layer.height());
    return scaled.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
}

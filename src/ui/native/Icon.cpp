#include "Icon.h"
#include "PictureStore.h"
#include <QHash>
#include <QPainter>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QSGTexture>
#include <cstring>

namespace {
// box, line width, then the parts: path data to draw along; "f " path data to fill; "c x y r" a
// circle; "r x y w h radius" a box; "w n " another line width for this part. Taken from
// homeGallery.js, nativeshell.js, animeWall.js, detailPage.js, updatePlugin.js and watchTogether.js.
struct Drawing { const char *name; float box, stroke; const char *parts; };
constexpr Drawing Drawings[] = {
    {"next", 24, 2, "M9 6l6 6-6 6"},
    {"back", 24, 2, "M15 6l-6 6 6 6"},
    {"down", 24, 2, "M6 9l6 6 6-6"},
    {"up", 24, 2, "M6 15l6-6 6 6"},
    {"play", 24, 2, "f M8 5.5v13l10.5-6.5z|M8 5.5v13l10.5-6.5z"},
    {"pause", 24, 2, "f M7 5.5h3.5v13H7zM13.5 5.5H17v13h-3.5z"},
    {"skip", 24, 2, "f M6.5 5.5v13l9-6.5z|M18 6v12"},
    {"search", 24, 2, "c 11 11 6.5|M20 20l-4.2-4.2"},
    {"gear", 24, 2, "c 12 12 3.1|M19.4 13.5a7.6 7.6 0 0 0 0-3l1.9-1.5-2-3.4-2.2.9a7.6 7.6 0 0 0-2.6-1.5L14.2 2.7H9.8L9.5 5a7.6 7.6 0 0 0-2.6 1.5l-2.2-.9-2 3.4 1.9 1.5a7.6 7.6 0 0 0 0 3l-1.9 1.5 2 3.4 2.2-.9A7.6 7.6 0 0 0 9.5 19l.3 2.3h4.4l.3-2.3a7.6 7.6 0 0 0 2.6-1.5l2.2.9 2-3.4z"},
    {"tune", 24, 2, "M4 7h9M17 7h3M4 17h3M11 17h9|c 15 7 2|c 9 17 2"},
    {"bars", 24, 2, "M5 10v4M9 6v12M13 8.5v7M17 11v2"},
    {"check", 24, 2, "M5 12.5l4.5 4.5L19 7.5"},
    {"close", 24, 2, "M6 6l12 12M18 6L6 18"},
    {"plus", 24, 2, "M12 5v14M5 12h14"},
    {"minus", 24, 2, "M5 12h14"},
    {"more", 24, 2.6, "M5.5 12h.01M12 12h.01M18.5 12h.01"},
    {"image", 24, 2, "r 3 5 18 14 2|c 8.5 10 1.5|M20 16l-5-5-8 8"},
    {"trash", 24, 1.8, "M4.5 7h15M9.5 7V4.5h5V7M6.5 7l.8 12.5h9.4L17.5 7M10 10.5v5.5M14 10.5v5.5"},
    {"refresh", 24, 2, "M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4.5V9H15"},
    {"restart", 24, 2, "M5.2 9.3A7.6 7.6 0 1 1 4.4 13M4.6 4.6v4.9h4.9|f M10.6 9.4v5.6l4.4-2.8z"},
    {"home", 24, 2, "M4 11l8-7 8 7v8.5a.5.5 0 0 1-.5.5H15v-6H9v6H4.5a.5.5 0 0 1-.5-.5z"},
    {"library", 24, 2, "M5 4v16M9.5 4v16M14 5l5 15"},
    {"calendar", 24, 2, "r 4 5 16 15 2|M4 10h16M9 3v4M15 3v4"},
    {"heart", 24, 2, "M12 20s-7.5-4.6-7.5-10.2A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.5C19.5 15.4 12 20 12 20z"},
    {"heart-on", 24, 2, "f M12 20s-7.5-4.6-7.5-10.2A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.5C19.5 15.4 12 20 12 20z|M12 20s-7.5-4.6-7.5-10.2A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.5C19.5 15.4 12 20 12 20z"},
    {"star", 24, 1.8, "M12 3.8l2.5 5.2 5.7.8-4.1 4 1 5.7-5.1-2.7-5.1 2.7 1-5.7-4.1-4 5.7-.8z"},
    {"palette", 24, 1.8, "M12 3.5a8.5 8.5 0 0 0 0 17c1 0 1.6-.7 1.6-1.5 0-.5-.2-.8-.5-1.1-.3-.3-.5-.7-.5-1.1 0-.9.7-1.5 1.6-1.5h1.9a4.4 4.4 0 0 0 4.4-4.4c0-4-3.8-7.4-8.5-7.4z|w 2.4 M7.6 11h.01M10.4 7.6h.01M14.6 7.6h.01"},
    {"watch", 24, 1.8, "c 12 12 8.5|M10 8.6v6.8l5.4-3.4z"},
    {"video", 24, 1.8, "r 3 6 12.5 12 2.5|M15.5 10.5L21 7.5v9l-5.5-3"},
    {"audio", 24, 1.8, "M4 9.5v5h3.2L12 18.5v-13L7.2 9.5z|M15.5 9a4.2 4.2 0 0 1 0 6M18 6.5a7.8 7.8 0 0 1 0 11"},
    {"subtitles", 24, 1.8, "r 3 5.5 18 13 2.5|M7 14.5h5M15 14.5h2M7 11h2M12 11h5"},
    {"chat", 24, 1.8, "M4 6.5A1.5 1.5 0 0 1 5.5 5h13A1.5 1.5 0 0 1 20 6.5v8a1.5 1.5 0 0 1-1.5 1.5H11l-4.5 3.5V16h-1A1.5 1.5 0 0 1 4 14.5z|M8 9.2h8M8 12.2h5"},
    {"keyboard", 24, 1.8, "r 2.5 6 19 12 2.5|M6.5 10h.01M10 10h.01M13.5 10h.01M17 10h.01M8 14h8"},
    {"person", 24, 1.7, "c 12 8 3.6|M4.5 20a7.5 6.5 0 0 1 15 0"},
    {"bell", 24, 1.8, "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15z|M10 20.5h4"},
    {"desktop", 24, 1.8, "r 3 4.5 18 12 2|M8.5 20h7M12 16.5V20"},
    {"plugin", 24, 1.8, "M9 4.5h4v2.3a1.7 1.7 0 1 0 3.3 0h3.2v4.7h-2a1.8 1.8 0 1 0 0 3.6h2v4.4H4.5v-15z"},
    {"server", 24, 1.7, "r 3 4 18 7 2|r 3 13 18 7 2|M7 7.5h.01M7 16.5h.01"},
    {"download", 24, 1.8, "M12 3v12m-4-4 4 4 4-4M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6"},
    {"folder", 24, 1.8, "M3.5 7.5a2 2 0 0 1 2-2h4l2 2.5h7a2 2 0 0 1 2 2v7.5a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"},
    {"out", 24, 1.8, "M8.5 5H19v10.5M19 5L6 18"},
    {"list", 24, 1.8, "M8.5 6.5H20M8.5 12H20M8.5 17.5H20M4.5 6.5h.01M4.5 12h.01M4.5 17.5h.01"},
    {"update", 24, 1.8, "M12 15V3m-4 4 4-4 4 4M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6"},
    {"group", 24, 1.85, "M14 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0ZM2.5 20a7.5 6 0 0 1 15 0M17 4.5a4 4 0 0 1 0 7M18.5 14.8Q22 16 22 20"},
    {"fullscreen", 24, 1.8, "M9 3H3v6m12-6h6v6M3 15v6h6m6 0h6v-6"},
    {"windowed", 24, 1.8, "M9 3v6H3m12-6v6h6M3 15h6v6m6 0v-6h6"},
    {"grid", 16, 1.5, "r 2 2 5 5 1.2|r 9 2 5 5 1.2|r 2 9 5 5 1.2|r 9 9 5 5 1.2"},
    {"rows", 16, 1.5, "M2 4h12M2 8h12M2 12h12"},
    {"days", 16, 1.5, "r 2 3 12 11 2|M2 6.5h12M5.5 1.5v3M10.5 1.5v3"},
    {"return", 16, 1.8, "M10 3L5 8l5 5"},
    {"track-video", 24, 1.8, "M4 4h16q2 0 2 2v11H2V6q0-2 2-2ZM8 20h8"},
    {"track-audio", 24, 1.8, "M3 9h4l5-5v16l-5-5H3ZM16 8q3.5 4 0 8m3-11q6 7 0 14"},
    {"track-subtitles", 24, 1.8, "M4 5h16q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V7q0-2 2-2ZM6 11h2m4 0h6M6 15h6m4 0h2"},
    {"sort", 24, 1.8, "M3 5h11M3 11h8M3 17h5M18 8v12m-4-4 4 4 4-4"},
    {"sort-up", 24, 1.8, "M3 7h5M3 13h8M3 19h11M18 16V4m-4 4 4-4 4 4"},
    {"tiles", 24, 1.8, "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z"},
    {"lines", 24, 1.8, "M3 5h1m4 0h13M3 12h1m4 0h13M3 19h1m4 0h13"},
    {"hidden", 24, 1.8, "M3 3l18 18M9.7 5.4A11 11 0 0 1 12 5c6 0 10 7 10 7a20 20 0 0 1-3.1 3.9M6.1 6.9A20 20 0 0 0 2 12s4 7 10 7c1.9 0 3.5-.6 4.9-1.5M10 10a3 3 0 0 0 4 4"},
    {"seen", 24, 1.8, "M5 12l4 4L19 6"},
    {"dice", 24, 1.8, "r 4 4 16 16 3.5|w 2.6 M8.5 8.5h.01M15.5 8.5h.01M12 12h.01M8.5 15.5h.01M15.5 15.5h.01"},
    {"info", 24, 1.8, "c 12 12 8.5|M12 11v5|w 2.4 M12 7.8h.01"},
    {"warning", 24, 1.8, "M12 4L21 19.5H3z|M12 10v4.5|w 2.4 M12 17h.01"},
};

const Drawing *drawingOf(const QString &name)
{
    static const QHash<QString, const Drawing *> all = [] { QHash<QString, const Drawing *> to; for (const Drawing &one : Drawings) to.insert(QString::fromLatin1(one.name), &one); return to; }();
    return all.value(name);
}

struct Reader
{
    QStringView text;
    qsizetype at = 0;
    bool good = true;
    void skip() { while (at < text.size() && (text[at].isSpace() || text[at] == u',')) ++at; }
    bool more() { skip(); return at < text.size() && (text[at].isDigit() || text[at] == u'-' || text[at] == u'+' || text[at] == u'.'); }
    qreal number()
    {
        skip();
        const qsizetype from = at;
        if (at < text.size() && (text[at] == u'-' || text[at] == u'+')) ++at;
        bool dot = false;
        while (at < text.size() && (text[at].isDigit() || (text[at] == u'.' && !dot))) { dot |= text[at] == u'.'; ++at; }
        if (at < text.size() && (text[at] == u'e' || text[at] == u'E')) { ++at; if (at < text.size() && (text[at] == u'-' || text[at] == u'+')) ++at; while (at < text.size() && text[at].isDigit()) ++at; }
        bool ok = false;
        const qreal value = text.mid(from, at - from).toDouble(&ok);
        good &= ok;
        if (!ok) at = text.size();
        return value;
    }
    bool flag() { skip(); if (at < text.size() && (text[at] == u'0' || text[at] == u'1')) return text[at++] == u'1'; good = false; return false; }     // "a1 1 0 011 1": flags need no gap
};

// The arc of SVG as pieces of cubics (the implementation notes of the SVG standard, F.6.5).
void arcTo(QPainterPath &path, QPointF from, qreal rx, qreal ry, qreal turn, bool large, bool sweep, QPointF to)
{
    rx = std::abs(rx); ry = std::abs(ry);
    if (rx == 0 || ry == 0 || from == to) { path.lineTo(to); return; }
    const qreal phi = turn * M_PI / 180, c = std::cos(phi), s = std::sin(phi);
    const QPointF half = (from - to) / 2, p(c * half.x() + s * half.y(), -s * half.x() + c * half.y());
    const qreal over = p.x() * p.x() / (rx * rx) + p.y() * p.y() / (ry * ry);
    if (over > 1) { rx *= std::sqrt(over); ry *= std::sqrt(over); }
    const qreal a = rx * rx * p.y() * p.y() + ry * ry * p.x() * p.x();
    const qreal k = (large == sweep ? -1 : 1) * std::sqrt(std::max(0.0, (rx * rx * ry * ry - a) / a));
    const QPointF q(k * rx * p.y() / ry, -k * ry * p.x() / rx), mid = (from + to) / 2, centre(c * q.x() - s * q.y() + mid.x(), s * q.x() + c * q.y() + mid.y());
    const qreal start = std::atan2((p.y() - q.y()) / ry, (p.x() - q.x()) / rx);
    qreal span = std::atan2((-p.y() - q.y()) / ry, (-p.x() - q.x()) / rx) - start;
    if (sweep && span < 0) span += 2 * M_PI; else if (!sweep && span > 0) span -= 2 * M_PI;
    const int pieces = std::max(1, int(std::ceil(std::abs(span) / (M_PI / 2) - 1e-6)));
    const qreal step = span / pieces, reach = 4.0 / 3 * std::tan(step / 4);
    const auto put = [&](qreal x, qreal y) { return QPointF(centre.x() + c * rx * x - s * ry * y, centre.y() + s * rx * x + c * ry * y); };
    for (int at = 0; at < pieces; ++at) {
        const qreal a1 = start + at * step, a2 = a1 + step;
        path.cubicTo(put(std::cos(a1) - reach * std::sin(a1), std::sin(a1) + reach * std::cos(a1)), put(std::cos(a2) + reach * std::sin(a2), std::sin(a2) - reach * std::cos(a2)), at == pieces - 1 ? to : put(std::cos(a2), std::sin(a2)));
    }
}
}

QPainterPath Icon::pathOf(QStringView data, bool *good)
{
    QPainterPath path;
    Reader in{data};
    QPointF at, start, handle;
    QChar command, before;
    while (in.good) {
        in.skip();
        if (in.at >= data.size()) break;
        if (data[in.at].isLetter()) command = data[in.at++];
        else if (command.isNull() || !in.more()) { in.good = false; break; }
        const bool here = command.isLower();
        const char16_t kind = command.toUpper().unicode();
        const auto point = [&] { const qreal x = in.number(), y = in.number(); return here ? at + QPointF(x, y) : QPointF(x, y); };
        const QPointF mirrored = at * 2 - handle;
        switch (kind) {
        case u'M': at = start = point(); path.moveTo(at); command = here ? u'l' : u'L'; break;
        case u'L': at = point(); path.lineTo(at); break;
        case u'H': { const qreal x = in.number(); at.setX(here ? at.x() + x : x); path.lineTo(at); break; }
        case u'V': { const qreal y = in.number(); at.setY(here ? at.y() + y : y); path.lineTo(at); break; }
        case u'C': { const QPointF a = point(), b = point(), to = point(); path.cubicTo(a, b, to); handle = b; at = to; break; }
        case u'S': { const QPointF a = before == u'C' || before == u'S' ? mirrored : at, b = point(), to = point(); path.cubicTo(a, b, to); handle = b; at = to; break; }
        case u'Q': { const QPointF a = point(), to = point(); path.quadTo(a, to); handle = a; at = to; break; }
        case u'T': { const QPointF a = before == u'Q' || before == u'T' ? mirrored : at, to = point(); path.quadTo(a, to); handle = a; at = to; break; }
        case u'A': { const qreal rx = in.number(), ry = in.number(), turn = in.number(); const bool large = in.flag(), sweep = in.flag(); const QPointF to = point(); if (in.good) arcTo(path, at, rx, ry, turn, large, sweep, to); at = to; break; }
        case u'Z': path.closeSubpath(); at = start; if (in.more()) in.good = false; break;
        default: in.good = false;
        }
        before = QChar(kind);
    }
    if (good) *good = in.good;
    return path;
}

QStringList Icon::names() { QStringList all; for (const Drawing &one : Drawings) all << QString::fromLatin1(one.name); return all; }

QImage Icon::mask(const QString &name, const QString &path, qreal box, qreal stroke, bool filled, QSize pixels)
{
    QImage image(pixels, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    const auto draw = [&](const QPainterPath &shape, qreal width, bool fill) {
        p.setBrush(fill ? QBrush(Qt::white) : QBrush(Qt::NoBrush));
        p.setPen(fill ? QPen(Qt::NoPen) : QPen(Qt::white, width, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p.drawPath(shape);
    };
    if (!path.isEmpty()) {
        p.scale(pixels.width() / box, pixels.height() / box);
        draw(pathOf(path), stroke > 0 ? stroke : 2, filled);
        return image;
    }
    const Drawing *drawing = drawingOf(name);
    if (!drawing) { if (!name.isEmpty()) qWarning("no icon is called %s", qPrintable(name)); return image; }
    p.scale(pixels.width() / double(drawing->box), pixels.height() / double(drawing->box));
    const QString parts = QString::fromLatin1(drawing->parts);
    for (QStringView part : QStringView(parts).split(u'|')) {
        qreal width = stroke > 0 ? stroke : drawing->stroke;
        bool fill = false;
        if (part.startsWith(u"w ")) { Reader in{part, 2}; width = in.number() * (stroke > 0 ? stroke / drawing->stroke : 1); part = part.mid(in.at); }
        if (part.startsWith(u"f ")) { fill = true; part = part.mid(2); }
        QPainterPath shape;
        if (part.startsWith(u"c ")) { Reader in{part, 2}; const qreal x = in.number(), y = in.number(), r = in.number(); shape.addEllipse(QPointF(x, y), r, r); }
        else if (part.startsWith(u"r ")) { Reader in{part, 2}; const qreal x = in.number(), y = in.number(), w = in.number(), h = in.number(), r = in.number(); shape.addRoundedRect(x, y, w, h, r, r); }
        else shape = pathOf(part);
        draw(shape, width, fill);
    }
    return image;
}

namespace {
class TintMaterial : public QSGMaterial
{
public:
    TintMaterial() { setFlag(Blending); }
    QSGMaterialType *type() const override { static QSGMaterialType type; return &type; }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override
    {
        const qint64 mine = texture->comparisonKey(), its = static_cast<const TintMaterial *>(other)->texture->comparisonKey();
        return mine == its ? 0 : mine < its ? -1 : 1;
    }
    std::shared_ptr<QSGTexture> texture;
};

class TintShader : public QSGMaterialShader
{
public:
    TintShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/tint.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/tint.frag.qsb"));
    }
    bool updateUniformData(RenderState &state, QSGMaterial *, QSGMaterial *) override
    {
        char *to = state.uniformData()->data();
        bool changed = false;
        if (state.isMatrixDirty()) { const QMatrix4x4 matrix = state.combinedMatrix(); memcpy(to, matrix.constData(), 64); changed = true; }
        if (state.isOpacityDirty()) { const float opacity = state.opacity(); memcpy(to + 64, &opacity, 4); changed = true; }
        return changed;
    }
    void updateSampledImage(RenderState &state, int, QSGTexture **texture, QSGMaterial *now, QSGMaterial *) override
    {
        QSGTexture *one = static_cast<TintMaterial *>(now)->texture.get();
        one->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        *texture = one;
    }
};
QSGMaterialShader *TintMaterial::createShader(QSGRendererInterface::RenderMode) const { return new TintShader; }

struct TintCorner { float x, y, u, v; uchar r, g, b, a; };
const QSGGeometry::AttributeSet &tintCorners()
{
    static const QSGGeometry::Attribute each[] = {QSGGeometry::Attribute::create(0, 2, QSGGeometry::FloatType, true), QSGGeometry::Attribute::create(1, 2, QSGGeometry::FloatType), QSGGeometry::Attribute::create(2, 4, QSGGeometry::UnsignedByteType)};
    static const QSGGeometry::AttributeSet all = {3, sizeof(TintCorner), each};
    return all;
}

class IconNode : public QSGGeometryNode
{
public:
    IconNode() : m_geometry(tintCorners(), 4) { m_geometry.setDrawingMode(QSGGeometry::DrawTriangleStrip); setGeometry(&m_geometry); setMaterial(&material); }
    TintMaterial material;
    QString drawn;
private:
    QSGGeometry m_geometry;
};

// Each drawing once per window, as long as anything shows it. Only used on the render thread that
// draws the window; the key keeps windows apart.
thread_local QHash<QString, std::weak_ptr<QSGTexture>> t_drawn;
}

Icon::Icon(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    setImplicitSize(24, 24);
    if (PictureStore *store = PictureStore::instance()) connect(store, &PictureStore::zoomChanged, this, &QQuickItem::update);
}

void Icon::itemChange(ItemChange change, const ItemChangeData &data)
{
    QQuickItem::itemChange(change, data);
    if (change == ItemDevicePixelRatioHasChanged) update();
}

QSGNode *Icon::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<IconNode *>(old);
    if (width() <= 0 || height() <= 0 || (m_name.isEmpty() && m_path.isEmpty())) { delete node; return nullptr; }
    const PictureStore *store = PictureStore::instance();
    const qreal by = window()->effectiveDevicePixelRatio() * (store ? store->zoom() : 1);
    const QSize pixels(std::clamp(qCeil(width() * by), 1, 512), std::clamp(qCeil(height() * by), 1, 512));
    const QString key = QString::number(quintptr(window()), 16) + u'|' + m_name + u'|' + m_path + u'|' + QString::number(m_box) + u'|' + QString::number(m_stroke) + (m_filled ? u"f|" : u"|") + QString::number(pixels.width()) + u'x' + QString::number(pixels.height());
    if (!node) node = new IconNode;
    if (node->drawn != key) {
        node->drawn = key;
        std::shared_ptr<QSGTexture> texture = t_drawn.value(key).lock();
        if (!texture) {
            texture.reset(window()->createTextureFromImage(mask(m_name, m_path, m_box, m_stroke, m_filled, pixels), QQuickWindow::TextureCanUseAtlas));
            texture->setFiltering(QSGTexture::Linear);
            if (t_drawn.size() > 400) t_drawn.removeIf([](const auto &one) { return one.value().expired(); });
            t_drawn.insert(key, texture);
        }
        node->material.texture = texture;
        node->markDirty(QSGNode::DirtyMaterial);
    }
    const QRectF in = node->material.texture->normalizedTextureSubRect();
    const float a = m_color.alphaF();
    const uchar r = uchar(qRound(m_color.redF() * a * 255)), g = uchar(qRound(m_color.greenF() * a * 255)), b = uchar(qRound(m_color.blueF() * a * 255)), alpha = uchar(qRound(a * 255));
    auto *corner = static_cast<TintCorner *>(node->geometry()->vertexData());
    for (int at = 0; at < 4; ++at) corner[at] = {at & 1 ? float(width()) : 0, at & 2 ? float(height()) : 0, float(at & 1 ? in.right() : in.left()), float(at & 2 ? in.bottom() : in.top()), r, g, b, alpha};
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}

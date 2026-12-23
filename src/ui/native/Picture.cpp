#include "Picture.h"
#include "SheetTexture.h"
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <cstring>
#include <rhi/qrhi.h>

namespace {
// The vectors of the uniform block of shaders/picture.*, in its order; before them a matrix and four floats.
enum { Box, NowUv, BeforeUv, Shown, Ground, GroundTo, Way, ShadeLeft, ShadeLow, ShadeLeftColor, ShadeLowColor, Feather, Line, Shadow, ShadowColor, Bar, BarFrom, BarTo, Ring, RingColor, Vectors };
constexpr int BlockSize = 64 + 16 + Vectors * 16;
}

class PictureMaterial : public QSGMaterial
{
public:
    PictureMaterial() { setFlag(Blending | NoBatching); }
    QSGMaterialType *type() const override { static QSGMaterialType type; return &type; }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override { return this == other ? 0 : this < other ? -1 : 1; }
    std::shared_ptr<SheetTexture> before, now, none;
    float values[3 + Vectors * 4] = {};                      // radius, mixed, gloss, then the vectors
    bool dirty = true;
};

namespace {
class PictureShader : public QSGMaterialShader
{
public:
    PictureShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/picture.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/picture.frag.qsb"));
    }
    bool updateUniformData(RenderState &state, QSGMaterial *now, QSGMaterial *before) override
    {
        auto *material = static_cast<PictureMaterial *>(now);
        char *to = state.uniformData()->data();
        Q_ASSERT(state.uniformData()->size() >= BlockSize);
        bool changed = false;
        if (state.isMatrixDirty()) { const QMatrix4x4 matrix = state.combinedMatrix(); memcpy(to, matrix.constData(), 64); changed = true; }
        if (state.isOpacityDirty()) { const float opacity = state.opacity(); memcpy(to + 64, &opacity, 4); changed = true; }
        if (now != before || material->dirty) { memcpy(to + 68, material->values, sizeof material->values); material->dirty = false; changed = true; }
        return changed;
    }
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture, QSGMaterial *now, QSGMaterial *) override
    {
        auto *material = static_cast<PictureMaterial *>(now);
        SheetTexture *one = (binding == 1 ? material->before : material->now).get();
        if (one) one->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        if (!one || !one->rhiTexture()) { one = material->none.get(); one->commitTextureOperations(state.rhi(), state.resourceUpdateBatch()); }
        *texture = one;
    }
};

struct Corner { float x, y, fx, fy; };
const QSGGeometry::AttributeSet &corners()
{
    static const QSGGeometry::Attribute each[] = {QSGGeometry::Attribute::create(0, 2, QSGGeometry::FloatType, true), QSGGeometry::Attribute::create(1, 2, QSGGeometry::FloatType)};
    static const QSGGeometry::AttributeSet all = {2, sizeof(Corner), each};
    return all;
}
}

QSGMaterialShader *PictureMaterial::createShader(QSGRendererInterface::RenderMode) const { return new PictureShader; }

class PictureNode : public QSGGeometryNode
{
public:
    PictureNode() : m_geometry(corners(), 4) { m_geometry.setDrawingMode(QSGGeometry::DrawTriangleStrip); setGeometry(&m_geometry); setMaterial(&material); }
    PictureMaterial material;
private:
    QSGGeometry m_geometry;
};

Picture::Picture(QQuickItem *parent) : QQuickItem(parent), m_mail(std::make_shared<Mail>()), m_clock(this, [this](float dt) { return advance(dt); })
{
    setFlag(ItemHasContents);
    m_mail->item = this;
    m_settle.setSingleShot(true);
    m_settle.setInterval(160);
    connect(&m_settle, &QTimer::timeout, this, &Picture::request);
}

Picture::~Picture()
{
    { QMutexLocker lock(&m_mail->mutex); m_mail->item = nullptr; }
    if (m_dropped) *m_dropped = true;
}

// ---- what to load ---------------------------------------------------------------------------

QSize Picture::wanted() const
{
    if (width() <= 0 || height() <= 0) return {};
    const PictureStore *store = PictureStore::instance();
    const qreal by = m_ask > 0 ? m_ask / width() : (window() ? window()->effectiveDevicePixelRatio() : 1) * (store ? store->zoom() : 1);
    // In steps, or every size of a window would be another picture in the store.
    const auto up = [](qreal v) { return (int(std::ceil(v)) + 15) / 16 * 16; };
    return {up(width() * by), up(height() * by)};
}

void Picture::setSource(const QString &source)
{
    if (source == m_source) return;
    m_source = source;
    m_loadedW = m_askedW = 0;
    m_anew |= !isVisible();
    emit sourceChanged();
    if (source.isEmpty()) {
        drop();
        m_failed = false;
        m_incoming = {};
        if (m_have) { m_clear = true; m_have = false; update(); }
        emit statusChanged();
        return;
    }
    request();
}

void Picture::drop()
{
    if (m_dropped) *m_dropped = true;
    m_dropped.reset();
    ++m_ticket;
    m_loading = false;
}

void Picture::retry()
{
    if (!m_failed) return;
    m_failed = false; m_askedW = 0;
    request();
}

void Picture::request()
{
    PictureStore *store = PictureStore::instance();
    const QSize size = wanted();
    if (!isComponentComplete() || !m_active || m_source.isEmpty() || size.isEmpty() || !window() || !store) return;
    // Finer than it is already, or as good: leave it.
    if (m_askedW && size.width() <= m_askedW * 1.15) return;
    drop();
    const bool again = m_loadedW > 0;
    m_askedW = size.width();
    const QString source = PictureStore::filled(m_source, size.width());
    if (QImage image = store->held(source, size, PictureStore::Whole); !image.isNull()) return take(std::move(image), false, m_ticket, size.width());
    m_loading = true;
    if (m_failed) m_failed = false;
    if (!again) emit statusChanged();
    if (m_patience > 0 && m_have && !again) QTimer::singleShot(m_patience, this, [this, ticket = m_ticket] {
        if (ticket != m_ticket || !m_loading || !m_have) return;
        m_clear = true; m_have = false;
        emit statusChanged();
        update();
    });
    m_dropped = std::make_shared<std::atomic<bool>>(false);
    store->fetch({source, size, PictureStore::Whole, m_urgency, m_dropped, [mail = m_mail, ticket = m_ticket, width = size.width()](PictureStore::Got got) {
        QMutexLocker lock(&mail->mutex);
        if (mail->item) QMetaObject::invokeMethod(mail->item, [item = mail->item, got = std::move(got), ticket, width]() mutable { item->take(std::move(got.image), got.away, ticket, width); }, Qt::QueuedConnection);
    }});
}

void Picture::take(QImage image, bool away, quint32 ticket, int width)
{
    if (ticket != m_ticket) return;
    m_loading = false;
    m_away = away;
    if (image.isNull()) {
        // A finer one did not come: the one shown will do. Otherwise what was here for another source goes.
        if (!m_loadedW) { m_failed = true; if (m_have) { m_clear = true; m_have = false; update(); } }
        m_askedW = m_loadedW;
        emit statusChanged();
        return;
    }
    m_same = m_loadedW > 0;
    m_loadedW = width;
    m_incoming = std::move(image);
    m_have = true; m_failed = false; m_clear = false;
    m_aspect = qreal(m_incoming.width()) / m_incoming.height();
    m_zoomLeft = m_zoom;
    emit statusChanged();
    if (!m_same) emit arrived();
    update();
}

void Picture::componentComplete()
{
    QQuickItem::componentComplete();
    if (PictureStore *store = PictureStore::instance()) {
        connect(store, &PosterLoader::serverBack, this, [this](const QString &server) {
            if (!m_away || !m_source.startsWith(server)) return;
            m_away = false;
            if (m_failed) retry(); else request();           // it is there, only not as fine as wanted
        });
        connect(store, &PictureStore::zoomChanged, this, [this] { if (m_askedW) m_settle.start(); });
    }
    request();
}

void Picture::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.size() == before.size()) return;
    update();
    if (!m_askedW && !m_failed) request(); else m_settle.start();
}

void Picture::itemChange(ItemChange change, const ItemChangeData &data)
{
    QQuickItem::itemChange(change, data);
    if ((change == ItemSceneChange && data.window) || change == ItemDevicePixelRatioHasChanged) request();
}

// ---- how it is drawn ------------------------------------------------------------------------

bool Picture::advance(float dt)
{
    if (m_mixed >= 1) return false;
    const int ms = m_fade >= 0 ? m_fade : PictureStore::instance() ? PictureStore::instance()->fade() : 260;
    m_mixed = ms > 0 ? std::min(1.f, m_mixed + dt * 1000 / ms) : 1;
    update();
    if (m_mixed >= 1) emit statusChanged();
    return m_mixed < 1;
}

// The part of the texture the box shows: cut to the shape of the box about the focus point.
QVector4D Picture::uv(qreal aspect, qreal zoom) const
{
    const qreal box = width() / std::max(1.0, height());
    if (aspect <= 0) aspect = box;
    qreal w = 1, h = 1;
    if ((aspect > box) != m_contain) w = box / aspect; else h = aspect / box;
    const qreal x = (1 - w) * (m_contain ? 0.5 : m_focusPoint.x()), y = (1 - h) * (m_contain ? 0.5 : m_focusPoint.y());
    const qreal cx = x + w / 2, cy = y + h / 2;
    w /= zoom; h /= zoom;
    return {float(cx - w / 2 - m_shift.x() * w), float(cy - h / 2 - m_shift.y() * h), float(w), float(h)};
}

QSGNode *Picture::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<PictureNode *>(old);
    if (width() <= 0 || height() <= 0) { delete node; return nullptr; }
    if (!node) {
        node = new PictureNode;
        QImage nothing(1, 1, QImage::Format_RGBA8888_Premultiplied);
        nothing.fill(Qt::transparent);
        node->material.none = std::make_shared<SheetTexture>(nothing);
        // The graphics are new: the picture has to be made again.
        if (m_loadedW && m_incoming.isNull()) QMetaObject::invokeMethod(this, [this] { m_loadedW = m_askedW = 0; m_mixed = 1; request(); }, Qt::QueuedConnection);
    }
    PictureMaterial &material = node->material;
    const auto leave = [&](qreal zoom) { material.before = std::exchange(material.now, nullptr); m_aspectBefore = m_aspectNow; m_zoomBefore = zoom; };
    if (std::exchange(m_anew, false)) { material.before.reset(); material.now.reset(); m_aspectNow = 0; m_clear = m_waits = false; m_mixed = 1; }
    if (m_clear) {                                           // what is shown fades out to the ground
        m_clear = false;
        leave(m_zoom);
        m_mixed = material.before ? 0 : 1;
        if (material.before) QMetaObject::invokeMethod(this, [this] { m_clock.wake(); }, Qt::QueuedConnection);
    } else if (!m_incoming.isNull() && (material.now || !material.before || m_mixed >= 1)) {      // one that is going out goes first
        if (!material.now) material.before.reset();
        // In the middle of a change the one that shows more is the one to go on from.
        if (material.now && (m_same || m_mixed >= 0.5f || !material.before)) leave(m_same ? m_zoom : m_zoomLeft);
        material.now = std::make_shared<SheetTexture>(std::exchange(m_incoming, {}), m_mipmap);
        material.now->stepped = [mail = m_mail] {
            QMutexLocker lock(&mail->mutex);
            if (mail->item) QMetaObject::invokeMethod(mail->item, [item = mail->item] { item->update(); }, Qt::QueuedConnection);
        };
        m_aspectNow = m_aspect;
        m_mixed = 0; m_waits = true;
    }
    if (m_waits && material.now && material.now->whole()) {
        m_waits = false;
        // A finer copy of the same picture needs no fade.
        if (m_same) { m_mixed = 1; QMetaObject::invokeMethod(this, &Picture::statusChanged, Qt::QueuedConnection); }
        else QMetaObject::invokeMethod(this, [this] { m_clock.wake(); }, Qt::QueuedConnection);
    }
    if (m_mixed >= 1) material.before.reset();

    const float w = float(width()), h = float(height());
    const float sigma = float(m_shadowBlur) / 2;
    const float ring = m_ring.alpha() ? float(m_ringGap + m_ringWidth) + 1 : 0, dark = m_shadow.alpha() ? sigma * 2.6f + float(m_shadowSpread) : 0;
    const float left = std::max({ring, dark - float(m_shadowAt.x()), 1.f}), right = std::max({ring, dark + float(m_shadowAt.x()), 1.f});
    const float up = std::max({ring, dark - float(m_shadowAt.y()), 1.f}), down = std::max({ring, dark + float(m_shadowAt.y()), 1.f});
    auto *corner = static_cast<Corner *>(node->geometry()->vertexData());
    for (int at = 0; at < 4; ++at) {
        const float x = at & 1 && !m_hidden ? w + right : -left, y = at & 2 && !m_hidden ? h + down : -up;
        corner[at] = {x, y, x - w / 2, y - h / 2};
    }

    float *to = material.values;
    const auto put = [&](int at, float a, float b, float c, float d) { float *v = to + 3 + at * 4; v[0] = a; v[1] = b; v[2] = c; v[3] = d; };
    const auto vector = [&](int at, const QVector4D &v) { put(at, v.x(), v.y(), v.z(), v.w()); };
    const auto straight = [&](int at, const QColor &c) { put(at, c.redF(), c.greenF(), c.blueF(), c.alphaF()); };
    const auto soaked = [&](int at, const QColor &c) { const float a = c.alphaF(); put(at, c.redF() * a, c.greenF() * a, c.blueF() * a, a); };
    const float eased = m_mixed >= 1 ? 1 : outCubic(m_mixed);
    to[0] = std::min(float(m_radius), std::min(w, h) / 2); to[1] = m_waits ? 0 : eased; to[2] = float(m_gloss);
    put(Box, w / 2, h / 2, float(m_glossAt.x()), float(m_glossAt.y()));
    vector(NowUv, uv(m_aspectNow, m_zoom));
    vector(BeforeUv, uv(m_aspectBefore, m_zoomBefore));
    put(Shown, material.before ? 1 : 0, material.now && material.now->whole() ? 1 : 0, float(m_brightness), float(m_saturation));
    soaked(Ground, m_color);
    soaked(GroundTo, m_colorTo.isValid() ? m_colorTo : m_color);
    const float angle = float(m_colorAngle) * float(M_PI) / 180;
    put(Way, std::sin(angle), -std::cos(angle), float(m_topLight), float(m_lineWidth));
    vector(ShadeLeft, m_shadeLeft); vector(ShadeLow, m_shadeLow);
    straight(ShadeLeftColor, m_shadeLeftColor); straight(ShadeLowColor, m_shadeLowColor);
    vector(Feather, m_feather);
    straight(Line, m_line);
    put(Shadow, float(m_shadowAt.x()), float(m_shadowAt.y()), sigma, float(m_shadowSpread));
    straight(ShadowColor, m_shadow);
    put(Bar, float(m_progress), float(m_progressHeight), 0.15f, m_contain ? 1 : 0);
    straight(BarFrom, m_progressFrom); straight(BarTo, m_progressTo);
    put(Ring, float(m_ringGap), float(m_ringWidth), 0, 0);
    straight(RingColor, m_ring);
    material.dirty = true;
    node->markDirty(QSGNode::DirtyMaterial | QSGNode::DirtyGeometry);
    return node;
}

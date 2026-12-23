#include "GroundArt.h"
#include "SheetTexture.h"
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QVector4D>
#include <cstring>

namespace {
class GroundMaterial : public QSGMaterial
{
public:
    GroundMaterial() { setFlag(Blending | NoBatching); }
    QSGMaterialType *type() const override { static QSGMaterialType type; return &type; }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override { return this == other ? 0 : this < other ? -1 : 1; }
    std::shared_ptr<SheetTexture> glow, before, now, none;
    float values[3 + 16] = {};
    bool dirty = true;
};

class GroundShader : public QSGMaterialShader
{
public:
    GroundShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/ground.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/ground.frag.qsb"));
    }
    bool updateUniformData(RenderState &state, QSGMaterial *now, QSGMaterial *before) override
    {
        auto *material = static_cast<GroundMaterial *>(now);
        char *to = state.uniformData()->data();
        Q_ASSERT(state.uniformData()->size() >= 144);
        bool changed = false;
        if (state.isMatrixDirty()) { const QMatrix4x4 matrix = state.combinedMatrix(); memcpy(to, matrix.constData(), 64); changed = true; }
        if (state.isOpacityDirty()) { const float opacity = state.opacity(); memcpy(to + 64, &opacity, 4); changed = true; }
        if (now != before || material->dirty) { memcpy(to + 68, material->values, sizeof material->values); material->dirty = false; changed = true; }
        return changed;
    }
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture, QSGMaterial *now, QSGMaterial *) override
    {
        auto *material = static_cast<GroundMaterial *>(now);
        SheetTexture *one = (binding == 1 ? material->glow : binding == 2 ? material->before : material->now).get();
        if (!one) one = material->none.get();
        one->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        *texture = one;
    }
};

QSGMaterialShader *GroundMaterial::createShader(QSGRendererInterface::RenderMode) const { return new GroundShader; }

class GroundNode : public QSGGeometryNode
{
public:
    GroundNode() : m_geometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4) { m_geometry.setDrawingMode(QSGGeometry::DrawTriangleStrip); setGeometry(&m_geometry); setMaterial(&material); }
    GroundMaterial material;
private:
    QSGGeometry m_geometry;
};
}

GroundArt::GroundArt(QQuickItem *parent) : QQuickItem(parent), m_mail(std::make_shared<Mail>()), m_clock(this, [this](float dt) {
    m_mixed = m_fade > 0 ? std::min(1.f, m_mixed + dt * 1000 / m_fade) : 1;
    update();
    return m_mixed < 1;
})
{
    setFlag(ItemHasContents);
    m_mail->item = this;
}

GroundArt::~GroundArt()
{
    { QMutexLocker lock(&m_mail->mutex); m_mail->item = nullptr; }
    if (m_dropped) *m_dropped = true;
}

// The five lights and the slope of --tgs-backdrop in webAppearance.js, in half floats at an eighth of the size.
QImage GroundArt::glow(QSizeF page, const QColor &accent, const QColor &cool, const QColor &deep, const QColor &hi)
{
    const int w = std::clamp(int(page.width() / 8), 16, 480), h = std::clamp(int(page.height() / 8), 9, 270);
    const float pw = float(page.width()), ph = float(page.height()), vw = pw / 100;
    struct Light { float cx, cy, rx, ry; QColor color; float at0, mid, atMid, end; };
    const Light lights[] = {        // from the lowest to the top
        {.46f * pw, .44f * ph, .72f * pw, .38f * ph, hi, .05f, 1, 0, 1},
        {.08f * pw, .98f * ph, std::max(520.f, 36 * vw), std::max(300.f, 22 * vw), cool, .15f, .72f, 0, .72f},
        {.76f * pw, 1.06f * ph, std::max(600.f, 42 * vw), std::max(340.f, 24 * vw), deep, .2f, .74f, 0, .74f},
        {.96f * pw, .04f * ph, std::max(620.f, 44 * vw), std::max(400.f, 28 * vw), cool, .3f, .5f, .1f, .78f},
        {.06f * pw, -.06f * ph, std::max(680.f, 48 * vw), std::max(420.f, 30 * vw), accent, .3f, .46f, .1f, .75f},
    };
    const float slope[3][3] = {{0x14 / 255.f, 0x1c / 255.f, 0x2c / 255.f}, {0x10 / 255.f, 0x17 / 255.f, 0x2a / 255.f}, {0x0c / 255.f, 0x10 / 255.f, 0x19 / 255.f}};
    const float sx = std::sin(170 * float(M_PI) / 180), sy = -std::cos(170 * float(M_PI) / 180), length = std::abs(pw * sx) + std::abs(ph * sy);
    QImage out(w, h, QImage::Format_RGBA16FPx4_Premultiplied);
    std::vector<float> line(size_t(w) * 4);
    for (int y = 0; y < h; ++y) {
        const float py = (y + .5f) / h * ph;
        for (int x = 0; x < w; ++x) {
            const float px = (x + .5f) / w * pw;
            const float t = std::clamp(((px - pw / 2) * sx + (py - ph / 2) * sy) / length + .5f, 0.f, 1.f);
            float *to = line.data() + x * 4;
            for (int c = 0; c < 3; ++c) to[c] = t < .42f ? slope[0][c] + (slope[1][c] - slope[0][c]) * t / .42f : slope[1][c] + (slope[2][c] - slope[1][c]) * (t - .42f) / .58f;
            for (const Light &light : lights) {
                const float far = std::hypot((px - light.cx) / light.rx, (py - light.cy) / light.ry);
                if (far >= light.end) continue;
                const float a = far < light.mid ? light.at0 + (light.atMid - light.at0) * far / light.mid : light.atMid * (light.end - far) / (light.end - light.mid);
                to[0] += (light.color.redF() - to[0]) * a; to[1] += (light.color.greenF() - to[1]) * a; to[2] += (light.color.blueF() - to[2]) * a;
            }
            to[3] = 1;
        }
        qFloatToFloat16(reinterpret_cast<qfloat16 *>(out.scanLine(y)), line.data(), w * 4);
    }
    return out;
}

void GroundArt::setSource(const QString &source)
{
    if (source == m_source) return;
    m_source = source;
    emit changed();
    request();
}

void GroundArt::request()
{
    if (!isComponentComplete()) return;
    if (m_dropped) *m_dropped = true;
    ++m_ticket;
    m_away = false;
    if (m_source.isEmpty()) return take({}, false, m_ticket);
    PictureStore *store = PictureStore::instance();
    if (!store) return;
    m_dropped = std::make_shared<std::atomic<bool>>(false);
    store->fetch({PictureStore::filled(m_source, 320), {}, PictureStore::Blur, 1, m_dropped, [mail = m_mail, ticket = m_ticket](PictureStore::Got got) {
        QMutexLocker lock(&mail->mutex);
        if (mail->item) QMetaObject::invokeMethod(mail->item, [item = mail->item, got = std::move(got), ticket]() mutable { item->take(std::move(got.image), got.away, ticket); }, Qt::QueuedConnection);
    }});
}

// A picture that does not come leaves the old one where it is.
void GroundArt::take(QImage image, bool away, quint32 ticket)
{
    if (ticket != m_ticket) return;
    m_away = away;
    if (image.isNull() && !m_source.isEmpty()) return;
    m_incoming = std::move(image);
    m_change = true;
    update();
}

void GroundArt::componentComplete()
{
    QQuickItem::componentComplete();
    if (PictureStore *store = PictureStore::instance()) connect(store, &PosterLoader::serverBack, this, [this](const QString &server) { if (m_away && m_source.startsWith(server)) request(); });
    if (!m_source.isEmpty()) request();
}

void GroundArt::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.size() != before.size()) { m_glowOld = true; update(); }
}

QVector4D GroundArt::uv(QSize picture) const
{
    // Over the edges as in CSS: 12 % beyond each side, then 1.16 times as large.
    const qreal box = width() / std::max(1.0, height()), aspect = qreal(picture.width()) / std::max(1, picture.height()), over = 1 / (1.24 * 1.16);
    qreal w = over, h = over;
    if (aspect > box) w *= box / aspect; else h *= aspect / box;
    return {float((1 - w) / 2), float((1 - h) / 2), float(w), float(h)};
}

QSGNode *GroundArt::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<GroundNode *>(old);
    if (width() <= 0 || height() <= 0) { delete node; return nullptr; }
    if (!node) {
        node = new GroundNode;
        QImage nothing(1, 1, QImage::Format_RGBA8888_Premultiplied);
        nothing.fill(Qt::transparent);
        node->material.none = std::make_shared<SheetTexture>(nothing);
        m_glowOld = true;
        if (!m_change && !m_source.isEmpty()) QMetaObject::invokeMethod(this, &GroundArt::request, Qt::QueuedConnection);
    }
    GroundMaterial &material = node->material;
    if (m_glowOld) { m_glowOld = false; material.glow = std::make_shared<SheetTexture>(glow(size(), m_accent, m_cool, m_deep, m_hi)); }
    if (m_change) {
        m_change = false;
        if (m_mixed >= 0.5f || !material.before) material.before = std::exchange(material.now, nullptr);
        material.now = m_incoming.isNull() ? nullptr : std::make_shared<SheetTexture>(std::exchange(m_incoming, {}));
        m_mixed = 0;
        QMetaObject::invokeMethod(this, [this] { m_clock.wake(); }, Qt::QueuedConnection);
    }
    if (m_mixed >= 1) material.before.reset();
    QSGGeometry::updateTexturedRectGeometry(node->geometry(), QRectF(0, 0, width(), height()), QRectF(0, 0, 1, 1));
    const float eased = m_mixed >= 1 ? 1 : outCubic(m_mixed), wall = float(m_wall);
    const QVector4D before = uv(material.before ? material.before->textureSize() : QSize(16, 9)), now = uv(material.now ? material.now->textureSize() : QSize(16, 9));
    const float values[3 + 16] = {eased, wall, 0.72f - 0.10f * wall, before.x(), before.y(), before.z(), before.w(), now.x(), now.y(), now.z(), now.w(),
        material.before ? 1.f : 0.f, material.now ? 1.f : 0.f, 0.78f + 0.22f * wall, 1.42f + 0.08f * wall, 0x0b / 255.f, 0x0d / 255.f, 0x12 / 255.f, 1};
    memcpy(material.values, values, sizeof values);
    material.dirty = true;
    node->markDirty(QSGNode::DirtyMaterial | QSGNode::DirtyGeometry);
    return node;
}

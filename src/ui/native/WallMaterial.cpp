#include "WallMaterial.h"
#include <QSGMaterialShader>
#include <cstring>

namespace {
class WallShader : public QSGMaterialShader
{
public:
    WallShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/wall.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/wall.frag.qsb"));
    }
    // std140: mat4 at 0, opacity 64, time 68, holo 72, radius 76, four colours from 80, the veil 144. 160 bytes.
    bool updateUniformData(RenderState &state, QSGMaterial *now, QSGMaterial *before) override
    {
        auto *material = static_cast<WallMaterial *>(now);
        char *to = state.uniformData()->data();
        Q_ASSERT(state.uniformData()->size() >= 160);
        bool changed = false;
        if (state.isMatrixDirty()) { const QMatrix4x4 matrix = state.combinedMatrix(); memcpy(to, matrix.constData(), 64); changed = true; }
        if (state.isOpacityDirty()) { const float opacity = state.opacity(); memcpy(to + 64, &opacity, 4); changed = true; }
        if (now != before || material->dirty) {
            const WallLook &look = material->look;
            const float few[3] = {look.time, look.holo, look.radius};
            memcpy(to + 68, few, 12);
            int at = 80;
            for (const QColor &color : {look.accent, look.accentHi, look.accentDeep, look.panel}) {
                const float four[4] = {color.redF(), color.greenF(), color.blueF(), color.alphaF()};
                memcpy(to + at, four, 16);
                at += 16;
            }
            const float veil[4] = {look.veilFrom, look.veilTo, look.veil, 0};
            memcpy(to + at, veil, 16);
            material->dirty = false;
            changed = true;
        }
        return changed;
    }
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture, QSGMaterial *now, QSGMaterial *) override
    {
        WallTextures *all = static_cast<WallMaterial *>(now)->textures.get();
        LayerTexture *one = binding == 1 ? &all->posters : &all->labels;
        one->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        if (WallTextures *next = static_cast<WallMaterial *>(now)->coming.get())
            (binding == 1 ? next->posters : next->labels).commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        *texture = one;
    }
};

const QSGGeometry::AttributeSet &wallAttributes()
{
    static const QSGGeometry::Attribute each[] = {
        QSGGeometry::Attribute::create(0, 4, QSGGeometry::FloatType, true),
        QSGGeometry::Attribute::create(1, 4, QSGGeometry::FloatType),
        QSGGeometry::Attribute::create(2, 4, QSGGeometry::FloatType),
        QSGGeometry::Attribute::create(3, 4, QSGGeometry::FloatType),
        QSGGeometry::Attribute::create(4, 4, QSGGeometry::FloatType),
    };
    static const QSGGeometry::AttributeSet all = {5, sizeof(WallVertex), each};
    return all;
}
}

QSGMaterialShader *WallMaterial::createShader(QSGRendererInterface::RenderMode) const { return new WallShader; }

WallNode::WallNode() : m_geometry(wallAttributes(), 0, 0)
{
    m_geometry.setDrawingMode(QSGGeometry::DrawTriangles);
    m_geometry.setVertexDataPattern(QSGGeometry::DynamicPattern);
    setGeometry(&m_geometry);
    setMaterial(&m_material);
}

WallVertex *WallNode::room(int quads)
{
    if (quads > m_room) {
        m_room = std::min((quads + 127) / 128 * 128, 16383);          // 65532 vertices: the indices are 16 bits wide
        m_geometry.allocate(m_room * 4, m_room * 6);
        quint16 *index = m_geometry.indexDataAsUShort();
        for (int quad = 0; quad < m_room; ++quad, index += 6) {
            const quint16 first = quint16(quad * 4);
            index[0] = first; index[1] = first + 1; index[2] = first + 2; index[3] = first + 2; index[4] = first + 1; index[5] = first + 3;
        }
    }
    return static_cast<WallVertex *>(m_geometry.vertexData());
}

// What is left over is folded into nothing: triangles without a surface draw no pixel.
void WallNode::used(int quads)
{
    auto *vertices = static_cast<WallVertex *>(m_geometry.vertexData());
    if (quads < m_room) memset(vertices + quads * 4, 0, size_t(m_room - quads) * 4 * sizeof(WallVertex));
    markDirty(DirtyGeometry);
}

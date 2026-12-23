#pragma once
#include "WallTextures.h"
#include <QColor>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <memory>

struct WallLook
{
    QColor accent, accentHi, accentDeep, panel;
    float time = 0, holo = 0, radius = 8;
    float veilFrom = 0, veilTo = 1, veil = 0;  // where the wall goes under the top of the page, and how much of that is seen
    bool operator==(const WallLook &) const = default;
};

class WallMaterial : public QSGMaterial
{
public:
    WallMaterial() { setFlag(Blending | NoBatching); }
    QSGMaterialType *type() const override { static QSGMaterialType type; return &type; }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override { return this == other ? 0 : this < other ? -1 : 1; }

    std::shared_ptr<WallTextures> textures;    // drawn from
    std::shared_ptr<WallTextures> coming;      // being filled beside them, after a change of the cards' size
    WallLook look;
    bool dirty = true;
};

struct WallVertex
{
    float x, y, z, w;
    float u, v, layer, kind;
    float px, py, bw, bh;
    float a[4];
    float b[4];
};

// One node, one geometry, one draw call for everything the field shows.
class WallNode : public QSGGeometryNode
{
public:
    WallNode();
    WallMaterial *material() { return &m_material; }
    // Room for so many quads; more is only ever asked for in steps, so the buffers are rarely made anew.
    WallVertex *room(int quads);
    void used(int quads);
private:
    QSGGeometry m_geometry;
    WallMaterial m_material;
    int m_room = 0;
};

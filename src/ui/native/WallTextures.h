#pragma once
#include <QImage>
#include <QSGTexture>
#include <QSize>
#include <QVector>
#include <atomic>

class QRhi;
class QRhiTexture;
class QRhiResourceUpdateBatch;

// A texture of many layers of one size, filled a layer at a time. Lives on the render thread: it is
// made in updatePaintNode (the GUI thread waits then), filled when the material binds it, and goes
// with the last node that holds it.
class LayerTexture : public QSGTexture
{
    Q_OBJECT
public:
    struct Upload { int layer; QImage image; };          // RGBA8888_Premultiplied, exactly the size of a layer

    LayerTexture(QSize layer, int layers);
    ~LayerTexture() override;
    void push(QVector<Upload> &&uploads);

    qint64 comparisonKey() const override { return qint64(quintptr(this)); }
    QRhiTexture *rhiTexture() const override { return m_texture; }
    QSize textureSize() const override { return m_layer; }
    bool hasAlphaChannel() const override { return true; }
    bool hasMipmaps() const override { return false; }
    void commitTextureOperations(QRhi *rhi, QRhiResourceUpdateBatch *updates) override;
    int layers() const { return m_layers; }
    bool unfit() const { return m_unfit; }               // no arrays here, or not so many layers
    bool failed() const { return m_failed; }             // not this time: no memory, or the device has just gone

private:
    QSize m_layer;
    int m_layers;
    QRhiTexture *m_texture = nullptr;
    bool m_unfit = false, m_failed = false;
    QVector<Upload> m_waiting;
};

// The posters and the texts of one size of card.
struct WallTextures
{
    WallTextures(QSize poster, QSize label, int layers, quint64 epoch) : posters(poster, layers), labels(label, layers), epoch(epoch) {}
    LayerTexture posters, labels;
    quint64 epoch;
};

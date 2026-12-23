#pragma once
#include <QImage>
#include <QSGTexture>
#include <functional>

class QRhi;
class QRhiTexture;
class QRhiResourceUpdateBatch;

// One picture as a texture. A large one goes up in strips over a few frames: a picture as wide as a
// 4K screen is twenty megabytes, and a long frame. Lives on the render thread, as LayerTexture does.
class SheetTexture : public QSGTexture
{
    Q_OBJECT
public:
    explicit SheetTexture(QImage image, bool mipmaps = false);     // RGBA8888_Premultiplied or RGBA16FPx4_Premultiplied
    ~SheetTexture() override;
    bool whole() const { return m_sent >= m_size.height(); }
    // After each part that went up, on the render thread: the item wants another frame then. Asking for
    // one until whole() instead would never end for an item that is not drawn.
    std::function<void()> stepped;

    qint64 comparisonKey() const override { return qint64(quintptr(this)); }
    QRhiTexture *rhiTexture() const override { return m_texture; }
    QSize textureSize() const override { return m_size; }
    bool hasAlphaChannel() const override { return true; }
    bool hasMipmaps() const override { return m_mipmaps; }
    void commitTextureOperations(QRhi *rhi, QRhiResourceUpdateBatch *updates) override;

private:
    QImage m_image;
    QSize m_size;
    bool m_mipmaps, m_failed = false;
    int m_sent = 0;
    QRhiTexture *m_texture = nullptr;
};

#include "WallTextures.h"
#include <rhi/qrhi.h>

LayerTexture::LayerTexture(QSize layer, int layers) : m_layer(layer), m_layers(layers)
{
    setFiltering(Linear);
    setMipmapFiltering(None);
    setHorizontalWrapMode(ClampToEdge);
    setVerticalWrapMode(ClampToEdge);
}

// deleteLater of QRhiResource, not of QObject: a frame being recorded may still use it.
LayerTexture::~LayerTexture()
{
    if (m_texture) m_texture->deleteLater();
}

void LayerTexture::push(QVector<Upload> &&uploads)
{
    if (m_waiting.isEmpty()) m_waiting = std::move(uploads);
    else m_waiting += std::move(uploads);
}

void LayerTexture::commitTextureOperations(QRhi *rhi, QRhiResourceUpdateBatch *updates)
{
    if (!m_texture && !m_failed && !m_unfit) {
        if (!rhi->isFeatureSupported(QRhi::TextureArrays) || m_layers > rhi->resourceLimit(QRhi::TextureArraySizeMax)) m_unfit = true;
        else {
            m_texture = rhi->newTextureArray(QRhiTexture::RGBA8, m_layers, m_layer);
            if (!m_texture->create()) { delete m_texture; m_texture = nullptr; m_failed = true; }
        }
        if (m_failed || m_unfit) qWarning("wall: no texture of %d layers of %dx%d here", m_layers, m_layer.width(), m_layer.height());
    }
    if (!m_texture || m_waiting.isEmpty()) return;
    QVarLengthArray<QRhiTextureUploadEntry, 16> entries;
    for (const Upload &one : std::as_const(m_waiting)) {
        Q_ASSERT(one.image.size() == m_layer && one.image.format() == QImage::Format_RGBA8888_Premultiplied);
        entries.append(QRhiTextureUploadEntry(one.layer, 0, QRhiTextureSubresourceUploadDescription(one.image)));
    }
    QRhiTextureUploadDescription all;
    all.setEntries(entries.cbegin(), entries.cend());
    updates->uploadTexture(m_texture, all);
    m_waiting.clear();
}

#include "SheetTexture.h"
#include <QElapsedTimer>
#include <algorithm>
#include <rhi/qrhi.h>

namespace {
// What all pictures together may send in a frame: 1.2 GB a second, at most 6 MB at once.
qint64 allowance(qint64 wanted)
{
    static thread_local QElapsedTimer clock;
    static thread_local qint64 left = 0;
    constexpr qint64 Most = 6 * 1024 * 1024;
    left = clock.isValid() ? std::min(Most, left + clock.nsecsElapsed() * 12 / 10) : Most;
    clock.start();
    const qint64 given = std::min(wanted, left);
    left -= given;
    return given;
}
}

SheetTexture::SheetTexture(QImage image, bool mipmaps) : m_image(std::move(image)), m_size(m_image.size()), m_mipmaps(mipmaps)
{
    setFiltering(Linear);
    setMipmapFiltering(mipmaps ? Linear : None);
    setHorizontalWrapMode(ClampToEdge);
    setVerticalWrapMode(ClampToEdge);
}

SheetTexture::~SheetTexture()
{
    if (m_texture) m_texture->deleteLater();                // QRhiResource's: a frame being recorded may still use it
}

void SheetTexture::commitTextureOperations(QRhi *rhi, QRhiResourceUpdateBatch *updates)
{
    if (m_failed || whole()) return;
    if (!m_texture) {
        QRhiTexture::Format format = QRhiTexture::RGBA8;
        if (m_image.format() == QImage::Format_RGBA16FPx4_Premultiplied) {
            if (rhi->isTextureFormatSupported(QRhiTexture::RGBA16F)) format = QRhiTexture::RGBA16F;
            else m_image.convertTo(QImage::Format_RGBA8888_Premultiplied);
        }
        m_texture = rhi->newTexture(format, m_size, 1, m_mipmaps ? QRhiTexture::MipMapped | QRhiTexture::UsedWithGenerateMips : QRhiTexture::Flags());
        if (!m_texture->create()) { delete m_texture; m_texture = nullptr; m_failed = true; m_sent = m_size.height(); if (stepped) stepped(); return; }
    }
    const qint64 line = m_image.bytesPerLine();
    // Small ones never wait: a grid of covers would come up a few at a time for no gain.
    const qint64 rest = line * (m_size.height() - m_sent), given = rest <= 512 * 1024 ? (allowance(rest), rest) : allowance(rest);
    const int rows = std::min(m_size.height() - m_sent, std::max(1, int(given / line)));
    QRhiTextureSubresourceUploadDescription strip(m_image);
    strip.setSourceTopLeft({0, m_sent});
    strip.setSourceSize({m_size.width(), rows});
    strip.setDestinationTopLeft({0, m_sent});
    updates->uploadTexture(m_texture, QRhiTextureUploadDescription(QRhiTextureUploadEntry(0, 0, strip)));
    m_sent += rows;
    if (whole()) {
        if (m_mipmaps) updates->generateMips(m_texture);
        m_image = {};
    }
    if (stepped) stepped();
}

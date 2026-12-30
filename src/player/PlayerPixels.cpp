#include "PlayerPixels.h"

#include <QBuffer>
#include <QFile>
#include <QImageReader>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace PlayerPixels
{
double linear(double code) { return code <= 0.04045 ? code / 12.92 : std::pow((code + 0.055) / 1.055, 2.4); }
double coded(double light) { return light <= 0.0031308 ? light * 12.92 : 1.055 * std::pow(light, 1 / 2.4) - 0.055; }

namespace
{
double pqCode(double light, double white = 203) // 0-1, 1 being so many nits
{
  const double k = std::pow(light * white / 10000, 0.1593017578125);
  return std::pow((0.8359375 + 18.8515625 * k) / (1 + 18.6875 * k), 78.84375);
}
} // namespace

std::array<double, 3> pq(double r, double g, double b)
{
  const auto at = [](double value) { return pqCode(std::clamp(value, 0.0, 1.0)); };
  return {at(0.6274 * r + 0.3293 * g + 0.0433 * b), at(0.0691 * r + 0.9195 * g + 0.0114 * b), at(0.0164 * r + 0.0880 * g + 0.8956 * b)};
}

std::array<double, 3> fromPq(const std::array<double, 3>& codes)
{
  std::array<double, 3> light;
  for (int i = 0; i < 3; ++i)
  {
    const double k = std::pow(std::clamp(codes[i], 0.0, 1.0), 1 / 78.84375);
    light[i] = std::pow(std::max(k - 0.8359375, 0.0) / (18.8515625 - 18.6875 * k), 1 / 0.1593017578125) * 10000 / 203;
  }
  const auto [r, g, b] = light;
  const auto at = [](double value) { return std::clamp(value, 0.0, 1.0); };
  return {at(1.6605 * r - 0.5876 * g - 0.0728 * b), at(-0.1246 * r + 1.1329 * g - 0.0083 * b), at(-0.0182 * r - 0.1006 * g + 1.1187 * b)};
}

namespace
{
// Of BT.2100, for a screen of 1000 nits: white, at 203 nits, has 75 % there.
double hlgCode(double light)
{
  const double scene = std::pow(light * 0.203, 1 / 1.2);
  return scene <= 1 / 12.0 ? std::sqrt(3 * scene) : 0.17883277 * std::log(12 * scene - 0.28466892) + 0.55991073;
}

// The BT.2020 codes of a linear BT.709 colour.
struct Wide
{
  std::array<float, 256> light;
  std::vector<uchar> code; // by the light in 65536 steps
  template <typename Curve> explicit Wide(Curve curve) : code(65536)
  {
    for (int i = 0; i < 256; ++i)
      light[i] = float(linear(i / 255.0));
    for (int i = 0; i < 65536; ++i)
      code[i] = uchar(std::lround(curve(i / 65535.0) * 255));
  }
  QRgb convert(QRgb pixel) const
  {
    const float r = light[qRed(pixel)], g = light[qGreen(pixel)], b = light[qBlue(pixel)];
    const auto at = [this](float value) { return code[int(std::clamp(value, 0.f, 1.f) * 65535.f + 0.5f)]; };
    return qRgb(at(0.6274f * r + 0.3293f * g + 0.0433f * b), at(0.0691f * r + 0.9195f * g + 0.0114f * b),
                at(0.0164f * r + 0.0880f * g + 0.8956f * b));
  }
};
} // namespace

QImage decode(const QByteArray& bytes)
{
  if (bytes.isEmpty())
    return {};
  QBuffer buffer;
  buffer.setData(bytes);
  buffer.open(QIODevice::ReadOnly);
  QImageReader reader(&buffer);
  reader.setAutoTransform(true);
  return reader.read().convertToFormat(QImage::Format_RGB32);
}

// Fills the whole tile; what is over at the sides goes.
QImage cover(const QImage& image, int width, int height)
{
  if (image.isNull())
    return {};
  const QImage scaled = image.scaled(width, height, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
  return scaled.copy((scaled.width() - width) / 2, (scaled.height() - height) / 2, width, height)
    .convertToFormat(QImage::Format_RGB32);
}

// One tile into the strip. Format_RGB32 is in memory what mpv calls bgra, alpha 255.
void draw(const QImage& tile, QByteArray& strip, int stride, int left, bool pq, double strength)
{
  static const Wide table([](double light) { return pqCode(light); });
  std::array<uchar, 256> level;
  for (int i = 0; i < 256; ++i)
    level[i] = uchar(i * strength);
  for (int y = 0; y < tile.height(); ++y)
  {
    const auto* from = reinterpret_cast<const QRgb*>(tile.constScanLine(y));
    auto* to = reinterpret_cast<QRgb*>(strip.data()) + qsizetype(y) * stride + left;
    for (int x = 0; x < tile.width(); ++x)
    {
      const QRgb pixel = strength == 1 ? from[x] : qRgb(level[qRed(from[x])], level[qGreen(from[x])], level[qBlue(from[x])]);
      to[x] = (pq ? table.convert(pixel) : pixel) | 0xff000000u;
    }
  }
}

QImage over(const QImage& picture, const QString& transfer, double white)
{
  const bool hlg = transfer == QLatin1String("hlg");
  if (picture.isNull() || (!hlg && transfer != QLatin1String("pq")))
    return picture;
  const Wide table([&](double light) { return hlg ? hlgCode(light) : pqCode(light, white); });
  QImage out = picture.convertToFormat(QImage::Format_ARGB32);
  for (int y = 0; y < out.height(); ++y)
  {
    auto* line = reinterpret_cast<QRgb*>(out.scanLine(y));
    for (int x = 0; x < out.width(); ++x)
      if (const int alpha = qAlpha(line[x]))
        line[x] = (table.convert(line[x]) & 0xffffffu) | uint(alpha) << 24;
  }
  return out.convertToFormat(QImage::Format_ARGB32_Premultiplied);
}

bool write(const QString& path, const QByteArray& bytes)
{
  QFile file(path);
  return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.flush();
}
} // namespace PlayerPixels

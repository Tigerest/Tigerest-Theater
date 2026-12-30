#ifndef PLAYERPIXELS_H
#define PLAYERPIXELS_H

#include <QByteArray>
#include <QImage>
#include <QString>
#include <array>

// Pictures as mpv's overlay-add takes them: raw pixels in a file, bgra with premultiplied alpha.
//
// mpv reads them in the colours of the video that is playing: over a PQ video an sRGB picture
// came out at 5310 nits where 141 were due. For those the pixels are encoded as BT.2020 PQ with
// white at 203 nits.
namespace PlayerPixels
{
double linear(double code); // sRGB to light, both 0-1
double coded(double light);
// The light of a BT.709 colour, whose white is 203 nits, as BT.2020 PQ codes.
std::array<double, 3> pq(double red, double green, double blue);
// And back; what BT.709 has no colour for is the nearest it has.
std::array<double, 3> fromPq(const std::array<double, 3>& codes);

QImage decode(const QByteArray& bytes); // Format_RGB32, or null
// Fills the whole tile; what is over at the sides goes.
QImage cover(const QImage& image, int width, int height);
// One tile into a strip `stride` pixels wide.
void draw(const QImage& tile, QByteArray& strip, int stride, int left, bool pq, double strength);
// A picture with transparent parts, for a video of this transfer ("pq", "hlg"; for any other as it is). With PQ its
// white has so many nits.
QImage over(const QImage& picture, const QString& transfer, double white = 203);
bool write(const QString& path, const QByteArray& bytes);
} // namespace PlayerPixels

#endif // PLAYERPIXELS_H

#include "PageGround.h"
#include "PlayerPixels.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QThreadPool>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

using namespace PlayerPixels;

namespace
{
constexpr double DARK = 0.245;       // the ground's lightness (OKLab)
constexpr double GREY = 0.02;        // and how colourful it is at most
constexpr double COLOURFUL = 0.066;  // the lights
constexpr double FIRST = 0.385, SECOND = 0.36;
// Across the window. mpv packs all such pictures into one and may upload that with every refresh:
// beside a row of stills each line of this one costs the width of the whole window.
constexpr int CELLS = 280;
constexpr int BINS = 36;
constexpr double TURN = 6.283185307179586;

struct Lab
{
  double L, a, b;
};

Lab lab(QRgb pixel)
{
  const double r = linear(qRed(pixel) / 255.0), g = linear(qGreen(pixel) / 255.0), b = linear(qBlue(pixel) / 255.0);
  const double l = std::cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const double m = std::cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const double s = std::cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return {0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
          0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s};
}

// Light, 0-1
std::array<double, 3> light(const Lab& colour)
{
  const double l = std::pow(colour.L + 0.3963377774 * colour.a + 0.2158037573 * colour.b, 3);
  const double m = std::pow(colour.L - 0.1055613458 * colour.a - 0.0638541728 * colour.b, 3);
  const double s = std::pow(colour.L - 0.0894841775 * colour.a - 1.2914855480 * colour.b, 3);
  const auto at = [](double value) { return std::clamp(value, 0.0, 1.0); };
  return {at(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s), at(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
          at(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)};
}

// As the screen gets it
std::array<double, 3> codes(const Lab& colour, bool hdr)
{
  const auto [r, g, b] = light(colour);
  return hdr ? pq(r, g, b) : std::array<double, 3>{coded(r), coded(g), coded(b)};
}

void limit(double& a, double& b, double most)
{
  const double k = std::min(1.0, most / std::max(1e-6, std::hypot(a, b)));
  a *= k;
  b *= k;
}

double smooth(double t)
{
  t = std::clamp(t, 0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// One axis of the picture: cells as wide as each other, with the video's two edges between two
// of them, and more than the window at both ends, where the enlarged picture fades out.
struct Axis
{
  double cell;
  int before, inside, after;
  Axis(int low, int high, int whole, double wanted)
  {
    inside = std::max(1, int(std::lround((high - low) / wanted)));
    cell = double(high - low) / inside;
    before = int(std::ceil(low / cell)) + 1;
    after = int(std::ceil((whole - high) / cell)) + 1;
  }
  int count() const { return before + inside + after; }
  // In the video. Enlarging spreads each cell into its neighbours, so the light ends across half
  // a cell on either side of the edge; kept out of the video altogether, it left a dark frame.
  bool clear(int i) const { return i >= before && i < before + inside; }
};
} // namespace

QJsonObject PageGround::colours(const QImage& image)
{
  if (image.isNull())
    return {};
  const QImage small = image.scaled(48, 27, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
  struct Spot
  {
    double a, b, weight;
    int bin;
  };
  std::vector<Spot> spots;
  std::array<double, BINS> bins{};
  double sumA = 0, sumB = 0, sum = 1e-6;
  for (int y = 0; y < small.height(); ++y)
    for (int x = 0; x < small.width(); ++x)
    {
      const Lab colour = lab(small.pixel(x, y));
      const double chroma = std::hypot(colour.a, colour.b);
      sumA += colour.a * chroma;
      sumB += colour.b * chroma;
      sum += chroma;
      const double angle = std::atan2(colour.b, colour.a) / TURN;
      const int bin = int((angle - std::floor(angle)) * BINS) % BINS;
      const double weight = chroma * std::clamp(colour.L * 2, 0.2, 1.0);
      spots.push_back({colour.a, colour.b, weight, bin});
      bins[bin] += weight;
    }

  // The ground: the picture's colour as a whole, always equally dark.
  Lab ground{DARK, sumA / sum, sumB / sum};
  limit(ground.a, ground.b, GREY);
  const auto tone = codes(ground, false);

  // The lights: the hue there is most of, and the one there is most of well away from it.
  const auto apart = [](int one, int other) { const int d = std::abs(one - other); return std::min(d, BINS - d); };
  std::array<double, BINS> near{};
  for (int i = 0; i < BINS; ++i)
    near[i] = bins[i] + 0.5 * (bins[(i + 1) % BINS] + bins[(i + BINS - 1) % BINS]) + 0.25 * (bins[(i + 2) % BINS] + bins[(i + BINS - 2) % BINS]);
  const auto around = [&](int bin) {
    double a = 0, b = 0, weight = 1e-6;
    for (const auto& spot : spots)
      if (apart(spot.bin, bin) <= 2)
      {
        a += spot.a * spot.weight;
        b += spot.b * spot.weight;
        weight += spot.weight;
      }
    return std::array<double, 2>{a / weight, b / weight};
  };
  const int first = int(std::max_element(near.begin(), near.end()) - near.begin());
  int second = -1;
  for (int i = 0; i < BINS; ++i)
    if (apart(i, first) >= 5 && near[i] > 0.12 * near[first] && (second < 0 || near[i] > near[second]))
      second = i;
  const auto one = around(first);
  // A picture of one hue: its neighbour on the wheel.
  const auto two = second >= 0 ? around(second)
                               : std::array<double, 2>{one[0] * std::cos(0.6) - one[1] * std::sin(0.6), one[0] * std::sin(0.6) + one[1] * std::cos(0.6)};
  const auto figure = [](double value) { return std::round(value * 10000) / 10000; };
  return {{QStringLiteral("tone"), QString::asprintf("%02X%02X%02X", int(std::lround(tone[0] * 255)), int(std::lround(tone[1] * 255)), int(std::lround(tone[2] * 255)))},
          {QStringLiteral("hues"), QJsonArray{figure(one[0]), figure(one[1]), figure(two[0]), figure(two[1])}}};
}

PageGround::Request PageGround::Request::parse(const QByteArray& json)
{
  const QJsonObject asked = QJsonDocument::fromJson(json).object();
  Request out;
  const auto number = [&asked](const char* name) { return asked.value(QLatin1String(name)).toInt(-1); };
  out.width = number("w");
  out.height = number("h");
  out.left = number("left");
  out.top = number("top");
  out.right = number("right");
  out.bottom = number("bottom");
  bool colour = false;
  const QString tone = asked.value(QStringLiteral("tone")).toString();
  out.tone = tone.toUInt(&colour, 16);
  const QJsonArray hues = asked.value(QStringLiteral("hues")).toArray();
  if (hues.size() == 4)
    for (int i = 0; i < 4; ++i)
      out.hues[i] = std::clamp(hues[i].toDouble(), -0.4, 0.4);
  else
  {
    // Nothing is known of what is playing: the ground's own colour, lighter.
    const Lab ground = lab(out.tone);
    out.hues[0] = out.hues[2] = ground.a * 1.5;
    out.hues[1] = out.hues[3] = ground.b * 1.5;
  }
  const QString space = asked.value(QStringLiteral("space")).toString();
  out.pq = space == QLatin1String("pq");
  out.screen = asked.value(QStringLiteral("screen")).toString() == QLatin1String("pq");
  out.line = std::clamp(number("line"), 0, 16);
  out.corner = std::clamp(number("corner"), 0, 64);
  if (out.corner < out.line)
    out.line = out.corner = 0;
  const bool good = colour && tone.size() == 6 && (out.pq || space == QLatin1String("sdr")) && out.width >= 64 && out.width <= 16384 &&
                    out.height >= 64 && out.height <= 16384 && out.left >= 0 && out.top >= 0 && out.right - out.left >= 16 &&
                    out.bottom - out.top >= 16 && out.right <= out.width && out.bottom <= out.height;
  if (!good)
    out.width = 0;
  return out;
}

PageGround::Picture PageGround::compose(const Request& r)
{
  const double wanted = std::max(4.0, std::max(r.width, r.height) / double(CELLS));
  const Axis across(r.left, r.right, r.width, wanted), down(r.top, r.bottom, r.height, wanted);
  Picture out;
  out.width = across.count();
  out.height = down.count();
  out.x = int(std::lround(r.left - across.before * across.cell));
  out.y = int(std::lround(r.top - down.before * down.cell));
  out.across = int(std::lround(out.width * across.cell));
  out.down = int(std::lround(out.height * down.cell));
  const qsizetype one = qsizetype(out.width) * out.height * 4;
  out.pixels = QByteArray(one * STEPS, '\0');

  const Lab ground = lab(r.tone);
  double hues[4] = {r.hues[0], r.hues[1], r.hues[2], r.hues[3]};
  limit(hues[0], hues[1], COLOURFUL);
  limit(hues[2], hues[3], COLOURFUL);
  // mpv blends in the codes the screen gets, and converts its background colour to them (seen in
  // PQ: 40 became 58), so that is what the light is reckoned in. It is no brighter than white
  // text is there.
  const auto base = codes(ground, r.screen);
  const double white = r.screen ? pq(1, 1, 1)[0] : 1.0;
  const double shape = double(r.width) / r.height;
  for (int y = 0; y < out.height; ++y)
    for (int x = 0; x < out.width; ++x)
    {
      if (across.clear(x) && down.clear(y))
        continue;
      const double u = (out.x + (x + 0.5) * across.cell) / r.width, v = (out.y + (y + 0.5) * down.cell) / r.height;
      const double upper = smooth(1 - std::hypot((u - 1.02) * shape, v + 0.05) / (0.98 * shape));
      const double lower = smooth(1 - std::hypot((u + 0.05) * shape, v - 1.05) / (0.9 * shape));
      const auto want = codes({ground.L + upper * (FIRST - ground.L) + lower * (SECOND - ground.L),
                             ground.a + upper * (hues[0] - ground.a) + lower * (hues[2] - ground.a),
                             ground.b + upper * (hues[1] - ground.b) + lower * (hues[3] - ground.b)}, r.screen);
      double alpha = 0;
      for (int c = 0; c < 3; ++c)
        alpha = std::max(alpha, (want[c] - base[c]) / (white - base[c]));
      alpha = std::clamp(alpha, 0.0, 1.0);
      if (alpha <= 0)
        continue;
      std::array<double, 3> lamp;
      for (int c = 0; c < 3; ++c)
        lamp[c] = std::max(0.0, std::max(want[c], base[c]) - (1 - alpha) * base[c]) / alpha;
      // The same colour as mpv reads it: an HDR video on an SDR screen, or the other way round.
      if (r.pq && !r.screen)
        lamp = pq(linear(lamp[0]), linear(lamp[1]), linear(lamp[2]));
      else if (!r.pq && r.screen)
      {
        lamp = fromPq(lamp);
        for (auto& code : lamp)
          code = coded(code);
      }
      // Rounded up or down by a pattern, which hides where one step of 255 ends.
      const double part = 0.06711056 * x + 0.00583715 * y, turned = 52.9829189 * (part - std::floor(part)), noise = turned - std::floor(turned);
      for (int step = 0; step < STEPS; ++step)
      {
        const double strength = (step + 1.0) / STEPS;
        auto* to = reinterpret_cast<uchar*>(out.pixels.data()) + one * step + (qsizetype(y) * out.width + x) * 4;
        const int a = int(alpha * strength * 255 + noise);
        to[3] = uchar(a);
        for (int c = 0; c < 3; ++c)
          to[2 - c] = uchar(std::min(a, int(lamp[c] * alpha * strength * 255 + noise)));
      }
    }
  return out;
}

QByteArray PageGround::edging(const Request& r)
{
  if (r.line <= 0)
    return {};
  constexpr double CARD = 0.2, RULE = 0.13, FINE = 8;
  const double white = r.pq ? pq(1, 1, 1)[0] : 1.0;
  QByteArray out;
  const auto put = [&out, white](double alpha) {
    const char light = char(uchar(std::lround(white * alpha * 255)));
    out.append(3, light).append(char(uchar(std::lround(alpha * 255))));
  };
  for (const double alpha : {CARD, RULE})
    for (int i = 0; i < REACH * r.line; ++i)
      put(alpha);
  // Top left, top right, bottom left, bottom right
  for (int corner = 0; corner < 4; ++corner)
    for (int y = 0; y < r.corner; ++y)
      for (int x = 0; x < r.corner; ++x)
      {
        int inside = 0;
        for (int i = 0; i < FINE * FINE; ++i)
        {
          const double across = (corner & 1 ? x : r.corner - 1 - x) + (i % int(FINE) + 0.5) / FINE;
          const double down = (corner & 2 ? y : r.corner - 1 - y) + (i / int(FINE) + 0.5) / FINE;
          const double far = std::hypot(across, down);
          inside += far <= r.corner && far >= r.corner - r.line;
        }
        put(CARD * inside / (FINE * FINE));
      }
  return out;
}

PageGround::PageGround(const QString& directory, QObject* parent) : QObject(parent), m_directory(directory) {}

void PageGround::request(const QByteArray& json)
{
  const Request asked = Request::parse(json);
  if (asked.width == 0)
  {
    qWarning() << "Page ground: request not understood:" << json.left(200);
    return;
  }
  if (!m_files)
  {
    QDir().mkpath(m_directory);
    QDir directory(m_directory);
    for (const auto& name : directory.entryList({QStringLiteral("ground-*")}, QDir::Dirs | QDir::NoDotAndDotDot))
      QDir(directory.filePath(name)).removeRecursively();
    m_files = std::make_unique<QTemporaryDir>(directory.filePath(QStringLiteral("ground-XXXXXX")));
  }
  if (!m_files->isValid())
    return;
  const int turn = ++m_turn;
  const QString file = m_files->filePath(QString::number(turn) + QStringLiteral(".bgra"));
  const QString key = QJsonDocument::fromJson(json).object().value(QStringLiteral("key")).toString();
  QPointer<PageGround> self(this);
  QThreadPool::globalInstance()->start([self, asked, turn, file, key]() {
    const Picture picture = compose(asked);
    const QByteArray edges = edging(asked);
    const bool good = write(file, picture.pixels + edges);
    QJsonObject out{{QStringLiteral("file"), file}, {QStringLiteral("w"), picture.width}, {QStringLiteral("h"), picture.height},
                          {QStringLiteral("x"), picture.x}, {QStringLiteral("y"), picture.y}, {QStringLiteral("dw"), picture.across},
                          {QStringLiteral("dh"), picture.down}, {QStringLiteral("steps"), STEPS}, {QStringLiteral("key"), key}};
    if (!edges.isEmpty())
      out.insert(QStringLiteral("lines"), QJsonObject{{QStringLiteral("from"), picture.pixels.size()}, {QStringLiteral("reach"), REACH},
                                                      {QStringLiteral("line"), asked.line}, {QStringLiteral("corner"), asked.corner}});
    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, out, turn, file, good]() {
      if (!self || self->m_turn != turn || !good)
      {
        QFile::remove(file);
        return;
      }
      // mpv may still be reading the last one.
      self->m_live << file;
      while (self->m_live.size() > 3)
        QFile::remove(self->m_live.takeFirst());
      emit self->changed(out);
    }, Qt::QueuedConnection);
  });
}

void PageGround::clear()
{
  ++m_turn;
  m_live.clear();
  m_files.reset();
}

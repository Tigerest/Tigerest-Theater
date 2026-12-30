#include "WaitingFigure.h"

#include <QPainter>

#include <array>
#include <cmath>

namespace
{
constexpr std::array Names{"bbq", "oven", "carry", "curtain", "run", "popcorn"};
constexpr double Pi = 3.14159265358979;
}

QString WaitingFigure::name(int which)
{
  return QLatin1String(Names[size_t(qBound(0, which, int(Names.size()) - 1))]);
}

QString WaitingFigure::source(int which, bool second)
{
  return QStringLiteral(":/web-client/extension/home-art/wait/%1-%2.png").arg(name(which), second ? QStringLiteral("b") : QStringLiteral("a"));
}

WaitingFigure::Pose WaitingFigure::pose(double ms, int which, double movement)
{
  Pose pose;
  if (movement <= 0 || ms < 0)
    return pose;
  const double turn = 2 * Pi * ms / BreathMs;
  // As much wider as she is lower: she keeps her volume.
  pose.width = 1 + 0.030 * movement * std::sin(turn);
  pose.height = 1 - 0.030 * movement * std::sin(turn);
  pose.lean = 0.018 * movement * std::sin(turn - Pi / 2);
  if (ms < PlopMs)
  {
    // Once past her height, and there.
    const double part = ms / PlopMs, rest = (1 - part) * std::cos(1.5 * Pi * part) * movement;
    pose.width *= 1 + 0.10 * rest;
    pose.height *= 1 - 0.14 * rest;
  }
  // The pictures change where she is widest and where she is highest, which hides it. She who runs takes two steps in that time.
  const double each = BreathMs / (which == Run ? 4 : 2);
  pose.second = (int(std::floor((ms - BreathMs / 4) / each)) & 1) == 0;
  return pose;
}

double WaitingFigure::side(const QSizeF& place, double unit)
{
  const double wanted = qBound(130 * unit, 0.28 * place.height(), 280 * unit);
  // In a small window she is smaller, and the lines keep their place below her.
  return qMin(wanted, qMin(0.4 * place.height(), 0.6 * place.width()));
}

QImage WaitingFigure::picture(int which, bool second, int side)
{
  const QImage whole(source(which, second));
  if (whole.isNull() || side < 1)
    return {};
  // Once here, and not at every step from a picture twice as large.
  return (side < whole.width() ? whole.scaled(side, side, Qt::IgnoreAspectRatio, Qt::SmoothTransformation) : whole)
      .convertToFormat(QImage::Format_ARGB32_Premultiplied);
}

void WaitingFigure::paint(QPainter& painter, const QImage& picture, const QPointF& feet, double side, const Pose& pose)
{
  painter.save();
  painter.setRenderHint(QPainter::SmoothPixmapTransform);
  painter.translate(feet);
  painter.shear(-pose.lean, 0);
  painter.scale(pose.width, pose.height);
  painter.drawImage(QRectF(-side / 2, -Feet * side, side, side), picture);
  painter.restore();
}

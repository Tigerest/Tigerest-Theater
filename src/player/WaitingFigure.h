#pragma once

#include <QImage>
#include <QPointF>
#include <QSizeF>
#include <QString>

class QPainter;

// 妹抖酱 on the black of a start, over the line that is said: for each line of WaitWords::opening() a pair of pictures
// (native/home-art/wait), which change over while she wobbles like jelly, so that a wait is not taken for a hang.
// Everything follows from the time since she came, and whoever draws her asks for it anew each time: when the client
// does hang, she stands still. src/ui/LoadingSign.qml has the same numbers for the pages; test_start_black compares them.
namespace WaitingFigure
{
// In the order of the lines. She who runs with the film also goes with the line of the next episode.
constexpr int Run = 4;
QString name(int which);
QString source(int which, bool second);

// One breath, and how long she takes to plop in. Her feet, in the picture from the top, never move.
constexpr double BreathMs = 1600, PlopMs = 320, Feet = 0.975;

struct Pose
{
  double width = 1, height = 1;
  double lean = 0;        // how far the head goes to the side, as a part of its height over the feet
  bool second = false;    // the other picture of the pair
};
// movement: 1, less for 简洁, 0 for none.
Pose pose(double ms, int which, double movement);

// How large her picture is, and how far below the middle her feet stand; the lines begin LinesBelow under them.
double side(const QSizeF& place, double unit);
constexpr double FeetBelow = 0.25, LinesBelow = 10;

// The picture for a side of so many pixels, null when there is none.
QImage picture(int which, bool second, int side);
void paint(QPainter& painter, const QImage& picture, const QPointF& feet, double side, const Pose& pose);
}

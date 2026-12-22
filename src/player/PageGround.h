#ifndef PAGEGROUND_H
#define PAGEGROUND_H

#include <QByteArray>
#include <QImage>
#include <QJsonObject>
#include <QObject>
#include <QStringList>
#include <QTemporaryDir>
#include <memory>

// The gradient on the ground of the player's own pages.
//
// The ground itself is mpv's background colour, which costs nothing, and mpv has no gradient for
// it. Drawn as ASS one would be packed and uploaded again with every change of the comments, at
// the window's full size. This is a picture of a few hundred pixels instead, which the graphics
// card enlarges over the window (overlay-add's dw and dh). Such pictures lie above all text, so
// it is light only: as little alpha as the colour needs, which leaves white text white. Where
// the video is it is empty.
class PageGround : public QObject
{
  Q_OBJECT

public:
  explicit PageGround(const QString& directory, QObject* parent = nullptr);

  // The colours that go with a picture: {"tone": "RRGGBB", "hues": [a, b, a, b]}, the ground and
  // the two lights on it (OKLab). Empty for no picture.
  static QJsonObject colours(const QImage& image);

  struct Request
  {
    int width = 0, height = 0;                   // the window
    int left = 0, top = 0, right = 0, bottom = 0; // the video in it
    QRgb tone = 0;
    double hues[4] = {};
    bool pq = false;    // the colours mpv reads the picture in: those of the video
    bool screen = false; // the screen gets PQ
    int line = 0, corner = 0; // how thick the thin lines are, and the radius of their corners; 0: none
    static Request parse(const QByteArray& json); // width 0: not understood
  };
  struct Picture
  {
    int width = 0, height = 0;             // of one step
    int x = 0, y = 0, across = 0, down = 0; // where it goes in the window
    QByteArray pixels;                     // STEPS of them, from faint to full, one below the other
  };
  static constexpr int STEPS = 6;
  static Picture compose(const Request& request);

  // What the thin frames on those pages are put together from: REACH x `line` pixels to be
  // stretched along the edge of a card, as many for the fainter line between two groups, and the
  // four corners. As ASS a line is a picture of its full length, and one as high as the window
  // made mpv upload twice as much with every refresh.
  static constexpr int REACH = 256;
  static QByteArray edging(const Request& request);

  // What the script asks for, as it sent it.
  void request(const QByteArray& json);
  void clear();

Q_SIGNALS:
  void changed(const QJsonObject& ground);

private:
  QString m_directory;
  std::unique_ptr<QTemporaryDir> m_files;
  QStringList m_live;
  int m_turn = 0;
};

#endif // PAGEGROUND_H

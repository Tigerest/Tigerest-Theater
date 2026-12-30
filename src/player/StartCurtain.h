#pragma once

#include <QElapsedTimer>
#include <QImage>
#include <QObject>
#include <QSize>
#include <QStringList>
#include <QTimer>

#include <array>

#include "StartSign.h"

// The black of a film's start in mpv's own window, which covers the pages and
// their black (src/ui/LoadingSign.qml) as soon as there is a picture: closed
// before that window is seen, it opens with the first picture, and nothing of
// it is left in mpv then.
//
// Pictures of overlay-add, not ASS: mpv packs and uploads everything drawn as
// ASS again whenever any of it changes, and a black of the whole window is
// 8 MB at 4K. Sixteen black points, enlarged by the graphics card, cost nothing;
// they lie over the comments, the subtitles and the controls. Where the picture
// follows the screen (display-resample, comments, interpolation) mpv draws at
// every refresh, so the fade is as smooth as the screen; on the sound's clock
// it has one step for each picture of the film.
class StartCurtain : public QObject
{
  Q_OBJECT
public:
  // The words and the spinner are gone long before the picture is there in full.
  static constexpr int SignMs = 150;

  explicit StartCurtain(QObject* parent = nullptr);

  // To full black within ms, of which `gone` are over: the page began to darken before mpv had the film.
  void close(int ms, int gone = 0);
  // From the darkness there is to the picture in full; ms are for all of it.
  void open(int ms);
  // Nothing is left, at once.
  void drop();
  // Full, or on its way there.
  bool closed() const { return m_phase == Phase::Closing; }
  bool gone() const { return m_phase == Phase::Gone; }
  double darkness() const;

  // As over the pages. Without a title: none.
  void setSign(const StartWords& words);
  // Of the window, in its pixels; unit: how many of them the sign's own pixel has.
  void setPlace(const QSize& window, double unit);
  // Without a window she moves for nobody.
  void setSeen(bool seen);
  // Of the figure on it: 1, less for 简洁, 0 for a figure that stands still beside a spinner that turns.
  void setMovement(double movement);
  // Of the film mpv shows, "pq" for example: it takes our pictures for ones of that film. Empty when it plays none;
  // under the black its window still has the last picture then, so that counts when the black is gone.
  // white: how many nits the pages' white has, for a PQ film.
  void setTransfer(const QString& transfer, double white = 203);
  // The first picture of a film is decoded, and will be shown in a moment. When it is of another kind than what the
  // window shows, she and the words are gone before: for one picture they would glare.
  void setComing(const QString& transfer);
  // mpv's option image-subs-hdr-peak, whenever it changes. It is ours while something stands on a PQ film: mpv would
  // darken our pictures with the film's highlights.
  void setImagePeak(const QString& peak);

  // How far a movement is after `part` of its time; LoadingSign.qml has the same curve.
  static double course(double part);
  // The system's own switch against movement.
  static bool systemKeepsStill();

Q_SIGNALS:
  // `picture` is what the command's address points to, and has to be kept until mpv has run it.
  void draw(const QStringList& command, const QImage& picture);

private:
  friend class TestStartBlack;
  enum class Phase { Gone, Closing, Opening };
  void step();
  void drawBlack();
  void drawWords();
  void drawFigure();
  // The side of her picture, 0 when there is none: then the spinner has her place.
  int figureSide();
  // Where the lines begin.
  double linesTop();
  void remove(int id);
  double signStrength() const;

  Phase m_phase = Phase::Gone;
  double m_from = 0;
  int m_ms = 0, m_before = 0;
  QElapsedTimer m_since, m_signSince;
  QTimer m_step, m_guard;
  StartWords m_said;
  QSize m_window;
  double m_unit = 1;
  bool m_seen = false;
  double m_movement = 1;
  void lendImagePeak(bool lend);

  QString m_transfer, m_transferTold;
  double m_white = 203;
  bool m_changes = false;
  QString m_peak, m_peakLent;
  double m_titleWidth = 0, m_titleHeight = 0;
  // Of m_figure, for m_figureSide pixels: both pictures of her pair.
  int m_figure = -1, m_figureSide = 0;
  std::array<QImage, 2> m_figurePictures;
  // What mpv shows of each, or -1.
  int m_black = -1, m_words = -1, m_spinner = -1;
  QImage m_wordsPicture;
};

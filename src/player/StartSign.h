#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QStringList>
#include <QTimer>

// One of WaitWords::opening(), how fast or how far, and what is waited for. Without a title nothing is said.
struct StartWords
{
  int opening = 0;     // which pair of pictures goes with the line (WaitingFigure)
  QString title, progress, detail;
  qint64 since = 0;    // when the line came, by the clock: she goes on from there in every window
  bool operator==(const StartWords& other) const
  {
    return opening == other.opening && title == other.title && progress == other.progress && detail == other.detail;
  }
  bool operator!=(const StartWords& other) const { return !(*this == other); }
};

// What is said on screen between the click on a film and its first picture:
// that it is loading and how fast, after a few seconds what it waits for, and
// how to leave. The start goes on in black: src/ui/LoadingSign.qml draws both
// over the pages, StartCurtain the same in mpv's own window. Another quality of
// the film that plays has no black; overlay() is its sign.
class StartSign : public QObject
{
  Q_OBJECT
public:
  enum class Stage
  {
    None,
    Asked,          // the page asks the server about the film; mpv has nothing yet
    Display,        // the screen changes its mode first
    Server,         // mpv has the address and opens the file
    LocalFile,
    Subtitle,       // the file is open, a stream in a file of its own is not here yet
    Audio,
    Reading,        // up to the first picture; interpolation that gets ready then has a notice of its own
  };

  // A start as quick as this says nothing.
  static constexpr int DelayMs = 400;
  static constexpr int DetailMs = 3000;
  // Of one stage. From then on it says what may be wrong.
  static constexpr int LongMs = 15000;
  // The page's word that a film comes, with nothing after it.
  static constexpr int AskedLimitMs = 75000;

  explicit StartSign(QObject* parent = nullptr);

  // follows: it is the episode after the one before, which has a line of its own.
  void enter(Stage stage, bool follows = false);
  void end() { enter(Stage::None); }
  Stage stage() const { return m_stage; }
  bool running() const { return m_stage != Stage::None; }
  // Whether mpv has the film: stopping the player ends the wait then.
  bool loading() const { return m_stage > Stage::Asked; }

  // mpv's cache-speed, in bytes a second, as often as it tells it.
  void readSpeed(qint64 told);
  // Another file: what it said until now is not about this one.
  void forgetSpeed();

  // Its line is the same from the click to the picture, and the next one at the next start.
  const StartWords& words() const { return m_words; }
  static QString waitingFor(Stage stage);
  // Empty for a stage that has nothing more to say. dry: no data comes.
  static QString waitingLong(Stage stage, bool dry);
  static QString speedText(qint64 bytesPerSecond);

  // As an osd-overlay command; `turn` moves the spinner on.
  static QStringList overlay(const StartWords& words, int turn);

Q_SIGNALS:
  void changed();
  void runs(bool running);
  // The page had no answer about the film for AskedLimitMs. The start is over by then.
  void unanswered();

private:
  void update();

  Stage m_stage = Stage::None;
  QElapsedTimer m_since, m_stageSince;
  QTimer m_next;
  int m_opening;
  bool m_follows = false;
  qint64 m_came = 0;
  StartWords m_words;
  int m_speedReadings = 0;
  qint64 m_speedLast = 0, m_speed = 0;
  QString m_speedShown;
  QElapsedTimer m_speedSince;
};

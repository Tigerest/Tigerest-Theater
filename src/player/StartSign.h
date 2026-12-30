#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QStringList>
#include <QTimer>

// What is said on screen between the click on a film and its first picture:
// that it is being opened, after a few seconds what it waits for, and how to
// leave. src/ui/LoadingSign.qml draws it over the pages. While mpv keeps its
// window (another quality of the same film, the next one in the list) that
// covers the pages, and overlay() draws it there.
class StartSign : public QObject
{
  Q_OBJECT
public:
  enum class Stage
  {
    None,
    Asked,          // the page asks the server about the film; nothing to stop yet
    Display,        // the screen changes its mode first
    Server,         // mpv has the address and opens the file
    LocalFile,
    Subtitle,       // the file is open, a stream in a file of its own is not here yet
    Audio,
    Reading,        // up to the first picture; interpolation that gets ready then has a notice of its own
  };

  // A start as quick as this shows nothing.
  static constexpr int DelayMs = 400;
  static constexpr int DetailMs = 3000;
  // The page's word that a film comes, with nothing after it.
  static constexpr int AskedLimitMs = 45000;

  explicit StartSign(QObject* parent = nullptr);

  void enter(Stage stage);
  void end() { enter(Stage::None); }
  Stage stage() const { return m_stage; }
  // Whether stopping the player ends the wait.
  bool leavable() const { return m_stage > Stage::Asked; }

  // Empty while nothing is to be seen.
  QString title() const { return m_title; }
  QString detail() const { return m_detail; }

  // As an osd-overlay command; `turn` moves the spinner on.
  static QStringList overlay(const QString& title, const QString& detail, bool leavable, int turn);

Q_SIGNALS:
  void changed();

private:
  void update();

  Stage m_stage = Stage::None;
  QElapsedTimer m_since;
  QTimer m_next;
  QString m_title, m_detail;
};

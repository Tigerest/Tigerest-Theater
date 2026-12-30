#include "StartSign.h"
#include "WaitWords.h"
#include "WaitingFigure.h"

#include <QDateTime>
#include <QRandomGenerator>

#include <cmath>

QString StartSign::waitingFor(Stage stage)
{
  switch (stage)
  {
    case Stage::Asked: return WaitWords::asked();
    case Stage::Display: return WaitWords::display();
    // mpv does not tell a server that is silent from one that sends slowly.
    case Stage::Server: return WaitWords::server();
    case Stage::Subtitle: return WaitWords::subtitle();
    case Stage::Audio: return WaitWords::audio();
    case Stage::LocalFile:
    case Stage::Reading: return WaitWords::reading();
    case Stage::None: break;
  }
  return {};
}

QString StartSign::waitingLong(Stage stage, bool dry)
{
  switch (stage)
  {
    case Stage::Asked: return WaitWords::longServer();
    case Stage::Server: return WaitWords::longFile();
    case Stage::Reading: return dry ? WaitWords::longPictureDry() : WaitWords::longPicture();
    default: return {};
  }
}

// Who opens the client for one film only does not read the same line every time.
StartSign::StartSign(QObject* parent) : QObject(parent), m_opening(QRandomGenerator::global()->bounded(int(WaitWords::opening().size())))
{
  m_next.setSingleShot(true);
  connect(&m_next, &QTimer::timeout, this, &StartSign::update);
}

void StartSign::enter(Stage stage, bool follows)
{
  if (stage == m_stage)
    return;
  const bool ran = running();
  // One wait from the click to the picture, whatever it goes through.
  if (!ran)
  {
    m_since.start();
    m_follows = follows;
    if (!follows)
      m_opening = int((m_opening + 1) % WaitWords::opening().size());
  }
  m_stage = stage;
  m_stageSince.start();
  if (ran != running())
    forgetSpeed();
  // First, so that what is said can go together with the black it stands on.
  if (ran != running())
    emit runs(running());
  update();
}

void StartSign::readSpeed(qint64 told)
{
  // mpv goes on telling it for as long as the film plays.
  if (!running())
    return;
  // mpv measures once a second and tells the mean of the last two seconds; its first word is about hardly any time, and
  // counts as one of the two (0.4, 1.4, 2.0 at a server that sends 2.0 MB/s).
  const qint64 last = qMax<qint64>(0, 2 * told - m_speedLast);
  m_speedLast = last;
  if (++m_speedReadings < 2)
    return;
  m_speed = m_speedReadings == 2 ? last : told;
  update();
}

void StartSign::forgetSpeed()
{
  m_speedReadings = 0;
  m_speedLast = m_speed = 0;
  m_speedShown.clear();
}

QString StartSign::speedText(qint64 bytesPerSecond)
{
  if (bytesPerSecond < 1000)
    return {};
  if (bytesPerSecond < 100000)
    return QStringLiteral("%1 KB/s").arg(bytesPerSecond / 1000);
  return QStringLiteral("%1 MB/s").arg(double(bytesPerSecond) / 1e6, 0, 'f', 1);
}

void StartSign::update()
{
  m_next.stop();
  const qint64 elapsed = running() ? m_since.elapsed() : 0;
  if (m_stage == Stage::Asked && elapsed >= AskedLimitMs)
  {
    end();
    emit unanswered();
    return;
  }
  const bool shown = running() && elapsed >= DelayMs;
  qint64 due = !running() ? 0 : elapsed < DelayMs ? DelayMs - elapsed : elapsed < DetailMs ? DetailMs - elapsed
      : m_stage == Stage::Asked ? AskedLimitMs - elapsed : 0;
  const qint64 here = running() ? m_stageSince.elapsed() : 0;
  if (running() && here < LongMs)
    due = due ? qMin(due, LongMs - here) : LongMs - here;
  if (const QString speed = speedText(m_speed); speed != m_speedShown)
  {
    // A number that changes more often cannot be read.
    constexpr int every = 950;
    if (m_speedShown.isEmpty() || m_speedSince.elapsed() >= every)
    {
      m_speedShown = speed;
      m_speedSince.start();
    }
    else
      due = due ? qMin(due, every - m_speedSince.elapsed()) : every - m_speedSince.elapsed();
  }
  if (due > 0)
    m_next.start(int(due));
  StartWords words;
  if (shown)
  {
    if (m_words.title.isEmpty())
      m_came = QDateTime::currentMSecsSinceEpoch();
    words = {m_follows ? WaitingFigure::Run : m_opening, m_follows ? WaitWords::next() : WaitWords::opening().at(m_opening), m_speedShown,
             elapsed >= DetailMs ? waitingFor(m_stage) : QString(), m_came};
    // A file of this computer comes from no server.
    if (const QString more = here >= LongMs ? waitingLong(m_stage, m_speedReadings > 0 && m_speedShown.isEmpty()) : QString(); !more.isEmpty())
      words.detail = more;
  }
  if (words == m_words)
    return;
  m_words = words;
  emit changed();
}

QStringList StartSign::overlay(const StartWords& words, int turn)
{
  const QString id = QStringLiteral("7332");
  if (words.title.isEmpty())
    return {QStringLiteral("osd-overlay"), id, QStringLiteral("none"), QString()};
  // A card over the picture that stands still, on a height of 720.
  const auto box = [](int x, int y, int w, int h, const char* alpha) {
    return QStringLiteral("{\\an7\\pos(%1,%2)\\bord0\\shad0\\1c&H261A12&\\1a&H%5&\\p1}m 0 0 l %3 0 %3 %4 0 %4{\\p0}\n")
        .arg(x).arg(y).arg(w).arg(h).arg(QLatin1String(alpha));
  };
  // Named, or its letters come from two fonts: the default one has no Chinese.
#if defined(Q_OS_WIN)
  const QString font = QStringLiteral("Microsoft YaHei UI");
#elif defined(Q_OS_MAC)
  const QString font = QStringLiteral("PingFang SC");
#else
  const QString font = QStringLiteral("Noto Sans CJK SC");
#endif
  const auto line = [&](int y, int size, const char* colour, const QString& text) {
    return QStringLiteral("{\\an4\\pos(520,%1)\\bord0\\shad0\\fn%2\\fs%3\\1c&H%4&}").arg(y).arg(font).arg(size).arg(QLatin1String(colour)) + text + QLatin1Char('\n');
  };
  // What is said later stands below what is there, and moves nothing.
  const bool more = !words.detail.isEmpty();
  QString ass = box(420, 316, 440, more ? 144 : 88, "1A");
  constexpr int dots = 8;
  for (int i = 0; i < dots; ++i)
  {
    const double angle = 2 * 3.14159265358979 * i / dots;
    const int age = ((turn - i) % dots + dots) % dots;
    ass += QStringLiteral("{\\an5\\pos(%1,%2)\\bord0\\shad0\\1c&HFFFFFF&\\1a&H%3&\\p1}m 0 0 l 6 0 6 6 0 6{\\p0}\n")
        .arg(472 + std::lround(18 * std::cos(angle))).arg(360 + std::lround(18 * std::sin(angle)))
        .arg(qMin(230, 20 + 30 * age), 2, 16, QLatin1Char('0'));
  }
  ass += line(348, 24, "F7F2F0", words.title);
  if (!words.progress.isEmpty())
    ass += line(377, 17, "A8998E", words.progress);
  if (more)
    ass += line(412, 19, "D8CBC2", words.detail) + line(438, 17, "A8998E", WaitWords::leaveVideo());
  return {QStringLiteral("osd-overlay"), id, QStringLiteral("ass-events"), ass, QStringLiteral("1280"), QStringLiteral("720"), QStringLiteral("900")};
}

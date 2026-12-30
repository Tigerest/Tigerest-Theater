#include "StartSign.h"

#include <cmath>

namespace
{
QString waitingFor(StartSign::Stage stage)
{
  switch (stage)
  {
    case StartSign::Stage::Asked: return QStringLiteral("服务器还没有回应");
    case StartSign::Stage::Display: return QStringLiteral("正在切换显示器的模式");
    // mpv does not tell a server that is silent from one that sends slowly.
    case StartSign::Stage::Server: return QStringLiteral("正在等服务器传来视频数据");
    case StartSign::Stage::Subtitle: return QStringLiteral("正在准备字幕");
    case StartSign::Stage::Audio: return QStringLiteral("正在准备音轨");
    case StartSign::Stage::LocalFile:
    case StartSign::Stage::Reading: return QStringLiteral("正在读取视频数据");
    case StartSign::Stage::None: break;
  }
  return {};
}
}

StartSign::StartSign(QObject* parent) : QObject(parent)
{
  m_next.setSingleShot(true);
  connect(&m_next, &QTimer::timeout, this, &StartSign::update);
}

void StartSign::enter(Stage stage)
{
  if (stage == m_stage)
    return;
  // One wait from the click to the picture, whatever it goes through.
  if (m_stage == Stage::None)
    m_since.start();
  m_stage = stage;
  update();
}

void StartSign::update()
{
  m_next.stop();
  const qint64 elapsed = m_stage == Stage::None ? 0 : m_since.elapsed();
  if (m_stage == Stage::Asked && elapsed >= AskedLimitMs)
    m_stage = Stage::None;
  const bool shown = m_stage != Stage::None && elapsed >= DelayMs;
  const QString title = shown ? QStringLiteral("正在打开视频…") : QString();
  const QString detail = shown && elapsed >= DetailMs ? waitingFor(m_stage) : QString();
  if (m_stage != Stage::None)
  {
    const qint64 due = elapsed < DelayMs ? DelayMs : elapsed < DetailMs ? DetailMs : m_stage == Stage::Asked ? AskedLimitMs : 0;
    if (due)
      m_next.start(int(due - elapsed));
  }
  if (title == m_title && detail == m_detail)
    return;
  m_title = title;
  m_detail = detail;
  emit changed();
}

QStringList StartSign::overlay(const QString& title, const QString& detail, bool leavable, int turn)
{
  const QString id = QStringLiteral("7332");
  if (title.isEmpty())
    return {QStringLiteral("osd-overlay"), id, QStringLiteral("none"), QString()};
  // The card and its lines as in LoadingSign.qml, on a height of 720.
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
  const bool more = !detail.isEmpty();
  QString ass = box(420, more ? 296 : 316, 440, more ? 128 : 88, "1A");
  constexpr int dots = 8;
  for (int i = 0; i < dots; ++i)
  {
    const double angle = 2 * 3.14159265358979 * i / dots;
    const int age = ((turn - i) % dots + dots) % dots;
    ass += QStringLiteral("{\\an5\\pos(%1,%2)\\bord0\\shad0\\1c&HFFFFFF&\\1a&H%3&\\p1}m 0 0 l 6 0 6 6 0 6{\\p0}\n")
        .arg(472 + std::lround(18 * std::cos(angle))).arg(360 + std::lround(18 * std::sin(angle)))
        .arg(qMin(230, 20 + 30 * age), 2, 16, QLatin1Char('0'));
  }
  if (more)
  {
    ass += line(330, 24, "F7F2F0", title) + line(362, 19, "D8CBC2", detail);
    // The mouse is mpv's here, and its Back does nothing over a film.
    if (leavable)
      ass += line(391, 17, "A8998E", QStringLiteral("按 Esc 可以离开"));
  }
  else
    ass += line(360, 24, "F7F2F0", title);
  return {QStringLiteral("osd-overlay"), id, QStringLiteral("ass-events"), ass, QStringLiteral("1280"), QStringLiteral("720"), QStringLiteral("900")};
}

#include "FilmEnd.h"

#include <cmath>
#include <cstring>

namespace
{
constexpr double EndSeconds = 60;
}

void FilmEnd::expect(const QUrl& url, bool film)
{
  m_counts = film && !url.scheme().isEmpty() && (!url.isLocalFile() || !url.host().isEmpty());
}

void FilmEnd::begin()
{
  m_broken = false;
  m_place = -1;
  m_length = 0;
  m_read = -1;
  m_size = 0;
}

void FilmEnd::jump()
{
  // mpv keeps its properties back until every event has been read. After a jump to the last
  // minute the end can come first, and the last known place would be the one jumped from.
  m_place = -1;
  m_broken = false;
}

void FilmEnd::setPlace(double seconds) { m_place = std::isfinite(seconds) && seconds >= 0 ? seconds : -1; }
void FilmEnd::setLength(double seconds) { m_length = std::isfinite(seconds) && seconds > 0 ? seconds : 0; }
void FilmEnd::setRead(qint64 position) { m_read = position; }
void FilmEnd::setSize(qint64 size) { m_size = size; }

void FilmEnd::hear(const char* prefix, const char* text)
{
  // After its own repeats: "transfer failed: Could not connect to server".
  if (prefix && text && strcmp(prefix, "curl") == 0 && strncmp(text, "transfer failed", 15) == 0)
    m_broken = true;
}

double FilmEnd::left() const { return m_place < 0 ? -1 : m_length - m_place; }

bool FilmEnd::cutShort() const
{
  if (!m_counts || m_length <= 0)
    return false;
  if (m_place < 0)
    return m_broken;
  if (left() <= EndSeconds)
    return false;
  // Read to its end: the file itself is shorter than it says. What comes after the last
  // picture is an index. A playlist of segments has no such place and is judged by the time.
  const qint64 index = qMax<qint64>(64 * 1024, m_size / 200);
  return m_size <= 0 || m_read < 0 || m_read < m_size - index;
}

QString FilmEnd::notice() const
{
  if (!cutShort())
    return QString();
  const QString why = QStringLiteral("可能是网络或服务器中断，重新打开可以接着看");
  return m_place < 0 ? QStringLiteral("视频提前结束了，") + why
                     : QStringLiteral("视频提前结束了，还剩约 %1 分钟。").arg(qMax(1, qRound(left() / 60))) + why;
}

QString FilmEnd::report() const
{
  return QStringLiteral("The film ended early: %1, %2")
    .arg(m_place < 0 ? QStringLiteral("after a jump") : QStringLiteral("%1 s were left").arg(qRound(left())),
         m_broken ? QStringLiteral("the stream had failed") : QStringLiteral("no word of a failed stream"));
}

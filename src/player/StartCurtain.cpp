#include "StartCurtain.h"
#include "PlayerPixels.h"
#include "WaitWords.h"
#include "WaitingFigure.h"

#include <QDateTime>
#include <QGuiApplication>
#include <QPainter>

#include <array>
#include <cmath>
#include <utility>

#ifdef Q_OS_WIN
#include <windows.h>
#elif defined(Q_OS_MACOS)
#include "utils/osx/OSXUtils.h"
#endif

namespace
{
// Above every number that the player's own pages use (page_lines.lua).
constexpr int BlackId = 61, WordsId = 62, FigureId = 63;
constexpr int GuardMs = 600;
constexpr double Pi = 3.14159265358979;

// Four by four points for each of 256 strengths. They are never freed, so mpv may read them whenever it likes.
const std::array<quint32, 256 * 16>& blackPoints()
{
  static const auto points = [] {
    std::array<quint32, 256 * 16> all;
    for (size_t i = 0; i < all.size(); ++i)
      all[i] = quint32(i / 16) << 24;
    return all;
  }();
  return points;
}

QString address(const void* memory)
{
  return QLatin1Char('&') + QString::number(quintptr(memory));
}
}

double StartCurtain::course(double part)
{
  return 0.5 - 0.5 * std::cos(Pi * qBound(0.0, part, 1.0));
}

bool StartCurtain::systemKeepsStill()
{
#ifdef Q_OS_WIN
  BOOL moves = TRUE;
  return SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &moves, 0) && !moves;
#elif defined(Q_OS_MACOS)
  return OSXUtils::ReducesMotion();
#else
  return false;   // the pages know it (PlayerComponent::setStartLook)
#endif
}

StartCurtain::StartCurtain(QObject* parent) : QObject(parent)
{
  m_step.setTimerType(Qt::PreciseTimer);
  connect(&m_step, &QTimer::timeout, this, &StartCurtain::step);
  // Black must not stay, whatever becomes of the steps.
  m_guard.setSingleShot(true);
  connect(&m_guard, &QTimer::timeout, this, &StartCurtain::drop);
}

double StartCurtain::darkness() const
{
  if (m_phase == Phase::Gone)
    return 0;
  const double part = m_ms > 0 ? course(double(m_before + m_since.elapsed()) / m_ms) : 1;
  return m_phase == Phase::Closing ? m_from + (1 - m_from) * part : m_from * (1 - part);
}

void StartCurtain::close(int ms, int gone)
{
  m_guard.stop();
  const double reached = darkness();
  const double already = ms > 0 ? course(double(gone) / ms) : 1;
  m_phase = Phase::Closing;
  m_ms = ms;
  // The rest of the page's own movement, or from what is still there of the last one.
  m_before = already > reached ? gone : 0;
  m_from = already > reached ? 0 : reached;
  m_since.start();
  step();
}

void StartCurtain::open(int ms)
{
  if (m_phase != Phase::Closing)
    return;
  m_from = darkness();
  m_phase = Phase::Opening;
  m_ms = int(ms * m_from);
  m_before = 0;
  m_since.start();
  m_guard.start(m_ms + GuardMs);
  step();
}

void StartCurtain::drop()
{
  m_phase = Phase::Gone;
  m_guard.stop();
  step();
}

void StartCurtain::setSign(const StartWords& words)
{
  if (words == m_said)
    return;
  // What was said goes with the black, not before it.
  if (words.title.isEmpty() && m_phase == Phase::Opening)
    return;
  if (m_said.title.isEmpty())
    m_signSince.start();
  m_said = words;
  m_wordsPicture = {};
  step();
}

void StartCurtain::setPlace(const QSize& window, double unit)
{
  if (window == m_window && qFuzzyCompare(unit, m_unit))
    return;
  m_window = window;
  m_unit = unit;
  m_wordsPicture = {};
  step();
}

void StartCurtain::setSeen(bool seen)
{
  if (m_seen == seen)
    return;
  m_seen = seen;
  step();
}

void StartCurtain::setMovement(double movement)
{
  m_movement = movement;
}

// What mpv does with our pictures: it leaves them as they are, or reads them as PQ or HLG.
static QString kind(const QString& transfer)
{
  return transfer == QLatin1String("pq") || transfer == QLatin1String("hlg") ? transfer : QString();
}

void StartCurtain::setTransfer(const QString& transfer, double white)
{
  m_transferTold = transfer;
  if (transfer.isEmpty() && m_phase != Phase::Gone)
    return;
  if (std::exchange(m_changes, false))
    m_signSince.start();
  if (kind(transfer) == m_transfer && (white == m_white || m_transfer != QLatin1String("pq")))
    return;
  m_transfer = kind(transfer);
  m_white = white;
  m_wordsPicture = {};
  m_figure = -1;
  step();
}

void StartCurtain::setComing(const QString& transfer)
{
  if (transfer.isEmpty() || kind(transfer) == m_transfer || m_phase == Phase::Gone)
    return;
  m_changes = true;
  step();
}

void StartCurtain::setImagePeak(const QString& peak)
{
  // Ours, or that of the player's own pages (TigerestStage.lua), which put it back themselves.
  if (peak != m_peakLent && (m_peak.isEmpty() || peak != QLatin1String("sdr")))
    m_peak = peak;
}

void StartCurtain::lendImagePeak(bool lend)
{
  const QString peak = lend ? QString::number(qRound(m_white)) : QString();
  if (peak == m_peakLent || m_peak.isEmpty())
    return;
  m_peakLent = peak;
  emit draw({QStringLiteral("set"), QStringLiteral("image-subs-hdr-peak"), lend ? peak : m_peak}, {});
}

double StartCurtain::signStrength() const
{
  if (m_said.title.isEmpty() || m_window.isEmpty() || m_changes)
    return 0;
  const double here = qMin(1.0, double(m_signSince.elapsed()) / SignMs);
  return m_phase == Phase::Opening ? qMax(0.0, here - double(m_since.elapsed()) / SignMs) : here;
}

void StartCurtain::step()
{
  const bool moves = m_phase != Phase::Gone && m_before + m_since.elapsed() < m_ms;
  if (m_phase == Phase::Opening && !moves)
  {
    m_phase = Phase::Gone;
    m_guard.stop();
  }
  if (m_phase == Phase::Gone)
  {
    m_step.stop();
    m_said = {};
    m_transfer = kind(m_transferTold);
    m_changes = false;
    lendImagePeak(false);
    m_wordsPicture = {};
    m_figure = -1;
    m_figurePictures = {};
    // The sign first: it would be seen on the picture.
    for (const auto [id, shown] : {std::pair{FigureId, &m_spinner}, std::pair{WordsId, &m_words}, std::pair{BlackId, &m_black}})
      if (std::exchange(*shown, -1) >= 0)
        remove(id);
    return;
  }
  lendImagePeak(m_transfer == QLatin1String("pq"));
  drawBlack();
  drawWords();
  drawFigure();
  const double sign = signStrength();
  const int interval = moves || (sign > 0 && sign < 1 && m_seen) ? 8 : m_said.title.isEmpty() ? 0 : m_seen ? 30 : 110;
  if (!interval)
    m_step.stop();
  else if (!m_step.isActive() || m_step.interval() != interval)
    m_step.start(interval);
}

void StartCurtain::remove(int id)
{
  emit draw({QStringLiteral("overlay-remove"), QString::number(id)}, {});
}

void StartCurtain::drawBlack()
{
  const int strength = qRound(255 * darkness());
  if (strength == m_black)
    return;
  m_black = strength;
  // Each point covers 16384 pixels, and the window lies among the inner ones: at the edges they are mixed with nothing.
  emit draw({QStringLiteral("overlay-add"), QString::number(BlackId), QStringLiteral("-16384"), QStringLiteral("-16384"),
             address(blackPoints().data()), QString::number(strength * 64), QStringLiteral("bgra"), QStringLiteral("4"), QStringLiteral("4"),
             QStringLiteral("16"), QStringLiteral("65536"), QStringLiteral("65536")}, {});
}

void StartCurtain::drawWords()
{
  const int strength = qRound(255 * signStrength());
  if (!strength)
  {
    if (std::exchange(m_words, -1) >= 0)
      remove(WordsId);
    return;
  }
  // Other words, or another size of the window, are drawn whatever is there now.
  if (strength == m_words && !m_wordsPicture.isNull())
    return;
  if (m_wordsPicture.isNull())
  {
    // As in LoadingSign.qml: the line, how fast or how far in a place that is kept for it, and what is waited for.
    struct Line { QString text; int size; QColor colour; int gap; };
    QList<Line> lines{{m_said.title, 15, QColor(0xd8, 0xdc, 0xe2), 0}, {m_said.progress, 13, QColor(0x7c, 0x84, 0x90), 5}};
    if (!m_said.detail.isEmpty())
      lines << Line{m_said.detail, 14, QColor(0xa8, 0xb0, 0xbc), 10} << Line{WaitWords::leaveVideo(), 13, QColor(0x7c, 0x84, 0x90), 5};
    m_wordsPicture = QImage(qMin(m_window.width(), qRound(420 * m_unit)), qRound(200 * m_unit), QImage::Format_ARGB32_Premultiplied);
    m_wordsPicture.fill(Qt::transparent);
    QPainter painter(&m_wordsPicture);
    painter.setRenderHint(QPainter::TextAntialiasing);
    double y = 0;
    for (const Line& line : lines)
    {
      QFont font = QGuiApplication::font();
      font.setPixelSize(qMax(1, qRound(line.size * m_unit)));
      painter.setFont(font);
      painter.setPen(line.colour);
      y += line.gap * m_unit;
      // A narrow window breaks it, and cuts nothing. Its height is that of LoadingSign.qml, whatever the font.
      const QFontMetricsF metrics(font);
      const double height = std::ceil(line.size * 1.4) * m_unit;
      QRectF drawn;
      painter.drawText(QRectF(0, y + (height - metrics.height()) / 2, m_wordsPicture.width(), m_wordsPicture.height()),
                       Qt::AlignHCenter | Qt::AlignTop | Qt::TextWordWrap, line.text, &drawn);
      y += height * qMax(1, qRound(drawn.height() / metrics.height()));
      if (&line == &lines.constFirst())
        m_titleWidth = drawn.width(), m_titleHeight = y;
    }
    painter.end();
    m_wordsPicture = PlayerPixels::over(m_wordsPicture.copy(0, 0, m_wordsPicture.width(), qMin(m_wordsPicture.height(), int(std::ceil(y)))), m_transfer, m_white);
  }
  m_words = strength;
  QImage picture = m_wordsPicture;
  if (strength < 255)
  {
    picture = QImage(m_wordsPicture.size(), QImage::Format_ARGB32_Premultiplied);
    picture.fill(Qt::transparent);
    QPainter painter(&picture);
    painter.setOpacity(strength / 255.0);
    painter.drawImage(0, 0, m_wordsPicture);
  }
  emit draw({QStringLiteral("overlay-add"), QString::number(WordsId), QString::number((m_window.width() - picture.width()) / 2),
             QString::number(qRound(linesTop())), address(picture.constBits()), QStringLiteral("0"), QStringLiteral("bgra"),
             QString::number(picture.width()), QString::number(picture.height()), QString::number(picture.bytesPerLine())}, picture);
}

int StartCurtain::figureSide()
{
  const int side = qRound(WaitingFigure::side(m_window, m_unit));
  if (m_said.title.isEmpty() || m_window.isEmpty())
    return 0;
  if (m_figure != m_said.opening || m_figureSide != side)
  {
    m_figure = m_said.opening;
    m_figureSide = side;
    for (int i = 0; i < 2; ++i)
      m_figurePictures[size_t(i)] = PlayerPixels::over(WaitingFigure::picture(m_figure, i == 1, side), m_transfer, m_white);
  }
  return m_figurePictures[0].isNull() || m_figurePictures[1].isNull() ? 0 : side;
}

double StartCurtain::linesTop()
{
  const int side = figureSide();
  return m_window.height() / 2.0 + (side ? side * WaitingFigure::FeetBelow + WaitingFigure::LinesBelow * m_unit : 30 * m_unit);
}

void StartCurtain::drawFigure()
{
  const double strength = signStrength();
  if (strength <= 0)
  {
    if (std::exchange(m_spinner, -1) >= 0)
      remove(FigureId);
    return;
  }
  m_spinner = 1;
  const int side = figureSide();
  const bool still = side && m_movement <= 0;
  // Something has to turn beside her when she stands still, small and before the line.
  const double ring = still ? 0.45 * m_unit : m_unit;
  QRectF place;
  if (side)
    // As far as she reaches when she is widest and highest.
    place = QRectF(m_window.width() / 2.0 - 0.6 * side, m_window.height() / 2.0 + side * (WaitingFigure::FeetBelow - 1.08), 1.2 * side, 1.12 * side);
  const QPointF middle = still ? QPointF((m_window.width() - m_titleWidth) / 2 - 18 * m_unit, linesTop() + m_titleHeight / 2)
                               : QPointF(m_window.width() / 2.0, m_window.height() / 2.0);
  if (!side || still)
    place = place.united(QRectF(middle, QSizeF()).adjusted(-20 * ring, -20 * ring, 20 * ring, 20 * ring));
  const QRect area = place.toAlignedRect();
  QImage picture(qMax(8, area.width()), qMax(8, area.height()), QImage::Format_ARGB32_Premultiplied);
  picture.fill(Qt::transparent);
  {
    QPainter painter(&picture);
    painter.translate(-area.topLeft());
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (side)
    {
      const WaitingFigure::Pose pose = WaitingFigure::pose(double(now - m_said.since), m_said.opening, m_movement);
      painter.setOpacity(strength);
      WaitingFigure::paint(painter, m_figurePictures[pose.second ? 1 : 0], QPointF(m_window.width() / 2.0, m_window.height() / 2.0 + side * WaitingFigure::FeetBelow),
                           side, pose);
    }
    if (!side || still)
    {
      painter.setRenderHint(QPainter::Antialiasing);
      painter.setPen(Qt::NoPen);
      QImage white(1, 1, QImage::Format_ARGB32_Premultiplied);
      white.fill(Qt::white);
      painter.setBrush(PlayerPixels::over(white, m_transfer, m_white).pixelColor(0, 0));
      painter.translate(middle);
      // The page's spinner turns by the same clock.
      painter.rotate(double(now % 900) / 900 * 360);
      for (int i = 0; i < 8; ++i)
      {
        painter.setOpacity(strength * (0.12 + 0.11 * i));
        painter.drawEllipse(QPointF(14 * ring * std::cos(i * Pi / 4), 14 * ring * std::sin(i * Pi / 4)), 3 * ring, 3 * ring);
      }
    }
  }
  emit draw({QStringLiteral("overlay-add"), QString::number(FigureId), QString::number(area.x()), QString::number(area.y()),
             address(picture.constBits()), QStringLiteral("0"), QStringLiteral("bgra"),
             QString::number(picture.width()), QString::number(picture.height()), QString::number(picture.bytesPerLine())}, picture);
}

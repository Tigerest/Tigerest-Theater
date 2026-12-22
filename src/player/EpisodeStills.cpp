#include "EpisodeStills.h"
#include "PageGround.h"
#include "PlayerPixels.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QThreadPool>
#include <algorithm>
#include <cmath>

using namespace PlayerPixels;

namespace
{
constexpr int PARTIAL_MS = 700;               // a slow server: show what is there after this long
constexpr int TIMEOUT_MS = 15000;
constexpr qsizetype MOST_BYTES = 12 * 1024 * 1024; // no still is larger
constexpr double DIM = 0.55;
} // namespace

bool EpisodeStills::Request::operator==(const Request& other) const
{
  return valid == other.valid && queue == other.queue && space == other.space && k == other.k && first == other.first &&
         count == other.count && width == other.width && height == other.height && gap == other.gap &&
         nextWidth == other.nextWidth && nextHeight == other.nextHeight;
}

EpisodeStills::EpisodeStills(const QString& directory, std::function<void(QNetworkRequest&)> prepare, QObject* parent)
  : QObject(parent), m_network(new QNetworkAccessManager(this)), m_prepare(std::move(prepare)), m_directory(directory),
    m_bytes(24 * 1024 * 1024)
{
  m_partial.setSingleShot(true);
  m_partial.setInterval(PARTIAL_MS);
  connect(&m_partial, &QTimer::timeout, this, [this]() {
    // Nothing of the row yet: what the script has may still do.
    const auto here = [this](const Picture& picture) { return m_bytes.contains(picture.row); };
    if (!m_pending.isEmpty() && std::any_of(m_pictures.cbegin(), m_pictures.cend(), here))
      compose();
  });
}

EpisodeStills::~EpisodeStills() { stop(); }

void EpisodeStills::setPictures(const QVector<Picture>& pictures, int current)
{
  if (pictures == m_pictures && current == m_current)
    return;
  m_pictures = pictures;
  m_current = current;
  m_done = false;
  // The script may have asked before the pictures were known.
  if (m_request.valid)
    begin();
}

void EpisodeStills::request(const QByteArray& json)
{
  const QJsonObject asked = QJsonDocument::fromJson(json).object();
  Request request;
  request.queue = asked.value(QStringLiteral("queue")).toString();
  request.space = asked.value(QStringLiteral("space")).toString();
  request.k = asked.value(QStringLiteral("k")).toInt();
  request.first = asked.value(QStringLiteral("first")).toInt();
  request.count = asked.value(QStringLiteral("count")).toInt();
  request.width = asked.value(QStringLiteral("w")).toInt();
  request.height = asked.value(QStringLiteral("h")).toInt();
  request.gap = asked.value(QStringLiteral("gap")).toInt();
  request.nextWidth = asked.value(QStringLiteral("next_w")).toInt();
  request.nextHeight = asked.value(QStringLiteral("next_h")).toInt();
  const auto within = [](int value, int low, int high) { return value >= low && value <= high; };
  request.valid = !request.queue.isEmpty() && (request.space == QLatin1String("sdr") || request.space == QLatin1String("pq")) &&
                  request.first >= 1 && within(request.count, 1, 40) && within(request.width, 16, 1200) &&
                  within(request.height, 16, 800) && within(request.gap, 0, 200) && within(request.nextWidth, 16, 4096) &&
                  within(request.nextHeight, 16, 2400);
  if (!request.valid)
  {
    qWarning() << "Episode stills: request not understood:" << json.left(200);
    return;
  }
  if (request == m_request && (m_done || !m_pending.isEmpty()))
    return;
  m_request = request;
  m_done = false;
  begin();
}

void EpisodeStills::clear()
{
  stop();
  m_pictures.clear();
  m_current = -1;
  m_request = {};
  m_done = false;
  m_live.clear();
  m_old.clear();
  m_bytes.clear();
  m_files.reset();
}

void EpisodeStills::stop()
{
  ++m_epoch;
  m_partial.stop();
  const auto pending = std::exchange(m_pending, {});
  for (auto* reply : pending)
  {
    reply->disconnect(this);
    reply->abort();
    reply->deleteLater();
  }
}

void EpisodeStills::begin()
{
  stop();
  if (m_pictures.isEmpty() || m_pictures.first().id != m_request.queue)
    return; // asked for a queue that is gone, or not here yet
  // The nearest first: those are looked at first.
  QStringList wanted;
  if (m_current >= 0)
    wanted << m_pictures[m_current].row;
  if (m_current >= 0 && m_current + 1 < m_pictures.size())
    wanted << m_pictures[m_current + 1].large;
  const int from = m_request.first - 1, to = std::min(from + m_request.count, int(m_pictures.size()));
  QVector<int> row;
  for (int i = from; i < to; ++i)
    row << i;
  std::stable_sort(row.begin(), row.end(), [this](int a, int b) { return std::abs(a - m_current) < std::abs(b - m_current); });
  for (int i : row)
    wanted << m_pictures[i].row;
  for (const auto& address : wanted)
    if (!address.isEmpty() && !m_bytes.contains(address) && !m_pending.contains(address))
      fetch(address);
  if (m_pending.isEmpty())
    compose();
  else
    m_partial.start();
}

void EpisodeStills::fetch(const QString& address)
{
  const QUrl url(address);
  if (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https"))
    return;
  QNetworkRequest request(url);
  if (m_prepare)
    m_prepare(request);
  request.setTransferTimeout(TIMEOUT_MS);
  request.setPriority(QNetworkRequest::LowPriority);
  auto* reply = m_network->get(request);
  m_pending.insert(address, reply);
  if (m_ignoreTlsErrors && m_ignoreTlsErrors())
    connect(reply, &QNetworkReply::sslErrors, reply, qOverload<>(&QNetworkReply::ignoreSslErrors));
  connect(reply, &QNetworkReply::downloadProgress, this, [reply](qint64 received, qint64 total) {
    if (received > MOST_BYTES || total > MOST_BYTES)
      reply->abort();
  });
  connect(reply, &QNetworkReply::finished, this, [this, reply]() { arrived(reply); });
}

void EpisodeStills::arrived(QNetworkReply* reply)
{
  const QString address = m_pending.key(reply);
  m_pending.remove(address);
  reply->deleteLater();
  if (reply->error() == QNetworkReply::NoError)
  {
    auto* bytes = new QByteArray(reply->readAll());
    m_bytes.insert(address, bytes, std::max<qsizetype>(1, bytes->size()));
  }
  else
  {
    // Not the address: it names the user's server.
    qDebug() << "Episode stills: a picture did not load:" << reply->error();
  }
  if (m_pending.isEmpty())
  {
    m_partial.stop();
    compose();
  }
}

void EpisodeStills::compose()
{
  if (!m_files)
  {
    // What a crash may have left behind goes first.
    QDir().mkpath(m_directory);
    QDir directory(m_directory);
    for (const auto& name : directory.entryList({QStringLiteral("stills-*")}, QDir::Dirs | QDir::NoDotAndDotDot))
      QDir(directory.filePath(name)).removeRecursively();
    m_files = std::make_unique<QTemporaryDir>(directory.filePath(QStringLiteral("stills-XXXXXX")));
  }
  if (!m_files->isValid())
  {
    qWarning() << "Episode stills: no place for the pictures:" << m_files->errorString();
    return;
  }

  struct Job
  {
    Request request;
    QVector<QByteArray> row;
    QByteArray current, next;
    QString nextId, stem;
  } job;
  const auto bytes = [this](const QString& address) {
    const auto* found = address.isEmpty() ? nullptr : m_bytes.object(address);
    return found ? *found : QByteArray();
  };
  job.request = m_request;
  const int from = m_request.first - 1, to = std::min(from + m_request.count, int(m_pictures.size()));
  for (int i = from; i < to; ++i)
    job.row << bytes(m_pictures[i].row);
  job.request.count = int(job.row.size());
  if (m_current >= 0)
    job.current = bytes(m_pictures[m_current].row);
  if (m_current >= 0 && m_current + 1 < m_pictures.size())
  {
    job.next = bytes(m_pictures[m_current + 1].large);
    job.nextId = m_pictures[m_current + 1].id;
  }
  const int turn = ++m_turn, epoch = m_epoch;
  const bool complete = m_pending.isEmpty();
  job.stem = m_files->filePath(QString::number(turn));

  // Decoding and scaling a season takes a few hundred milliseconds.
  QPointer<EpisodeStills> self(this);
  QThreadPool::globalInstance()->start([self, job, turn, epoch, complete]() {
    const Request& r = job.request;
    const bool pq = r.space == QLatin1String("pq");
    QJsonObject out;
    QStringList files;
    if (r.count > 0)
    {
      const int stride = r.count * (r.width + r.gap);
      QByteArray bright(qsizetype(stride) * r.height * 4, '\0'), dim = bright;
      QJsonArray missing;
      for (int i = 0; i < r.count; ++i)
      {
        const QImage tile = cover(decode(job.row[i]), r.width, r.height);
        if (tile.isNull())
        {
          missing.append(r.first + i);
          continue;
        }
        draw(tile, bright, stride, i * (r.width + r.gap), pq, 1);
        draw(tile, dim, stride, i * (r.width + r.gap), pq, DIM);
      }
      const QString file = job.stem + QStringLiteral("-row.bgra"), dimFile = job.stem + QStringLiteral("-dim.bgra");
      if (missing.size() < r.count && write(file, bright) && write(dimFile, dim))
      {
        files << file << dimFile;
        out.insert(QStringLiteral("row"),
                   QJsonObject{{QStringLiteral("file"), file}, {QStringLiteral("dim"), dimFile}, {QStringLiteral("first"), r.first},
                               {QStringLiteral("count"), r.count}, {QStringLiteral("w"), r.width}, {QStringLiteral("h"), r.height},
                               {QStringLiteral("gap"), r.gap}, {QStringLiteral("k"), r.k}, {QStringLiteral("space"), r.space},
                               {QStringLiteral("queue"), r.queue}, {QStringLiteral("missing"), missing}});
      }
    }
    if (const QImage next = cover(decode(job.next), r.nextWidth, r.nextHeight); !next.isNull())
    {
      QByteArray pixels(qsizetype(r.nextWidth) * r.nextHeight * 4, '\0');
      draw(next, pixels, r.nextWidth, 0, pq, 1);
      const QString file = job.stem + QStringLiteral("-next.bgra");
      if (write(file, pixels))
      {
        files << file;
        out.insert(QStringLiteral("next"),
                   QJsonObject{{QStringLiteral("file"), file}, {QStringLiteral("w"), r.nextWidth}, {QStringLiteral("h"), r.nextHeight},
                               {QStringLiteral("id"), job.nextId}, {QStringLiteral("space"), r.space}});
      }
    }
    const QJsonObject colours = PageGround::colours(decode(job.current));
    for (auto it = colours.begin(); it != colours.end(); ++it)
      out.insert(it.key(), it.value());

    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, out, files, turn, epoch, complete]() {
      if (!self || self->m_epoch != epoch || self->m_shown > turn)
      {
        for (const auto& file : files)
          QFile::remove(file);
        return;
      }
      self->m_shown = turn;
      self->m_done = complete;
      // The script may be reading those it was given last; the ones before are free.
      for (const auto& file : std::as_const(self->m_old))
        QFile::remove(file);
      self->m_old = std::exchange(self->m_live, files);
      emit self->ready(out);
    }, Qt::QueuedConnection);
  });
}

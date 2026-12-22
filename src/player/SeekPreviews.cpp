#include "SeekPreviews.h"
#include "PlayerPixels.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QThreadPool>
#include <QtEndian>
#include <algorithm>
#include <cmath>

namespace
{
constexpr int TIMEOUT_MS = 30000;                  // without anything coming in
constexpr qsizetype MOST_BYTES = 96 * 1024 * 1024; // a three-hour film has some 15 MB
constexpr qsizetype TABLE = 64;                    // where a BIF's table of pictures starts
constexpr int MOST_FILES = 40;

quint32 number(const QByteArray& bytes, qsizetype at) { return qFromLittleEndian<quint32>(bytes.constData() + at); }

// A light hairline, so that a dark picture has an edge on a dark scene.
void edge(QImage& image, int thick)
{
  const int w = image.width(), h = image.height();
  for (int y = 0; y < h; ++y)
  {
    auto* line = reinterpret_cast<QRgb*>(image.scanLine(y));
    const bool whole = y < thick || y >= h - thick;
    for (int x = 0; x < w; ++x)
    {
      if (!whole && x == thick)
        x = std::max(x, w - thick);
      const auto lift = [](int value) { return value + (235 - value) * 45 / 100; };
      line[x] = qRgb(lift(qRed(line[x])), lift(qGreen(line[x])), lift(qBlue(line[x])));
    }
  }
}
} // namespace

SeekPreviews::SeekPreviews(const QString& directory, std::function<void(QNetworkRequest&)> prepare, QObject* parent)
  : QObject(parent), m_network(new QNetworkAccessManager(this)), m_prepare(std::move(prepare)), m_directory(directory)
{
}

SeekPreviews::~SeekPreviews() { drop(); }

void SeekPreviews::drop()
{
  ++m_epoch;
  if (auto* reply = std::exchange(m_reply, nullptr))
  {
    reply->disconnect(this);
    reply->abort();
    reply->deleteLater();
  }
  m_bytes.clear();
  m_count = 0;
  m_request = {};
  m_busy = false;
  m_made.clear();
  m_order.clear();
  m_files.reset();
}

void SeekPreviews::setSource(const QString& address)
{
  const QUrl url(address);
  const bool usable = url.scheme() == QLatin1String("http") || url.scheme() == QLatin1String("https");
  drop();
  m_address = usable ? address : QString();
  emit changed(usable ? QJsonObject{{QStringLiteral("there"), true}} : QJsonObject());
}

void SeekPreviews::request(const QByteArray& json)
{
  if (m_address.isEmpty())
    return;
  const QJsonObject asked = QJsonDocument::fromJson(json).object();
  if (asked.contains(QStringLiteral("at")))
  {
    Request request;
    request.at = asked.value(QStringLiteral("at")).toDouble(-1);
    request.width = asked.value(QStringLiteral("w")).toInt();
    request.height = asked.value(QStringLiteral("h")).toInt();
    const QString space = asked.value(QStringLiteral("space")).toString();
    request.pq = space == QLatin1String("pq");
    request.valid = std::isfinite(request.at) && request.at >= 0 && request.width >= 16 && request.width <= 1920 &&
                    request.height >= 16 && request.height <= 1080 && (request.pq || space == QLatin1String("sdr"));
    if (!request.valid)
    {
      qWarning() << "Seek previews: request not understood:" << json.left(200);
      return;
    }
    m_request = request;
  }
  if (m_count > 0)
    answer();
  else if (!m_reply)
    fetch();
}

void SeekPreviews::fetch()
{
  QNetworkRequest request{QUrl(m_address)};
  if (m_prepare)
    m_prepare(request);
  request.setTransferTimeout(TIMEOUT_MS);
  // The video comes first.
  request.setPriority(QNetworkRequest::LowPriority);
  auto* reply = m_reply = m_network->get(request);
  if (m_ignoreTlsErrors && m_ignoreTlsErrors())
    connect(reply, &QNetworkReply::sslErrors, reply, qOverload<>(&QNetworkReply::ignoreSslErrors));
  connect(reply, &QNetworkReply::downloadProgress, this, [reply](qint64 received, qint64 total) {
    if (received > MOST_BYTES || total > MOST_BYTES)
      reply->abort();
  });
  connect(reply, &QNetworkReply::finished, this, &SeekPreviews::arrived);
}

void SeekPreviews::arrived()
{
  auto* reply = std::exchange(m_reply, nullptr);
  reply->deleteLater();
  const auto none = [this](const auto& reason) {
    // Not the address: it names the user's server.
    qInfo() << "Seek previews: none for this item:" << reason;
    m_address.clear();
    m_bytes.clear();
    m_request = {};
    emit changed({});
  };
  if (reply->error() != QNetworkReply::NoError)
    return none(reply->error());
  m_bytes = reply->readAll();
  if (m_bytes.size() < TABLE || !m_bytes.startsWith(QByteArray::fromHex("894249460d0a1a0a")))
    return none("not a BIF file");
  // Magic, version, how many, milliseconds a step of the times stands for (0: a second)
  const quint32 count = number(m_bytes, 12), step = number(m_bytes, 16);
  if (count == 0)
    return none("the server has made no pictures");
  if (count > 200000 || TABLE + 8 * (qsizetype(count) + 1) > m_bytes.size())
    return none("a damaged file");
  m_count = int(count);
  m_unit = step ? step / 1000.0 : 1;
  qInfo() << "Seek previews:" << m_count << "pictures," << m_bytes.size() / 1024 << "KB";
  if (m_request.valid)
    answer();
}

int SeekPreviews::nearest(double seconds) const
{
  // The table is in order; the last one that is not after this time, or the one after it.
  const auto time = [this](int index) { return number(m_bytes, TABLE + 8 * qsizetype(index)) * m_unit; };
  int low = 0, high = m_count - 1;
  while (low < high)
  {
    const int middle = (low + high + 1) / 2;
    if (time(middle) <= seconds)
      low = middle;
    else
      high = middle - 1;
  }
  return low + 1 < m_count && time(low + 1) - seconds < seconds - time(low) ? low + 1 : low;
}

QByteArray SeekPreviews::picture(int index) const
{
  const qsizetype from = number(m_bytes, TABLE + 8 * qsizetype(index) + 4), to = number(m_bytes, TABLE + 8 * qsizetype(index) + 12);
  return from < to && to <= m_bytes.size() ? m_bytes.mid(from, to - from) : QByteArray();
}

void SeekPreviews::answer()
{
  // One at a time: while the cursor sweeps along the line only the newest place counts.
  if (m_busy || !m_request.valid)
    return;
  const Request request = std::exchange(m_request, {});
  const int index = nearest(request.at);
  const QString key = QStringLiteral("%1 %2 %3 %4").arg(index).arg(request.width).arg(request.height).arg(request.pq);
  if (const auto made = m_made.constFind(key); made != m_made.cend())
  {
    m_order.removeOne(key);
    m_order.append(key);
    emit changed(*made);
    return;
  }
  if (!m_files)
  {
    // What a crash may have left behind goes first.
    QDir().mkpath(m_directory);
    QDir directory(m_directory);
    for (const auto& name : directory.entryList({QStringLiteral("seek-*")}, QDir::Dirs | QDir::NoDotAndDotDot))
      QDir(directory.filePath(name)).removeRecursively();
    m_files = std::make_unique<QTemporaryDir>(directory.filePath(QStringLiteral("seek-XXXXXX")));
  }
  if (!m_files->isValid())
  {
    qWarning() << "Seek previews: no place for the pictures:" << m_files->errorString();
    return;
  }
  m_busy = true;
  const double at = number(m_bytes, TABLE + 8 * qsizetype(index)) * m_unit;
  const double every = m_count > 1 ? (number(m_bytes, TABLE + 8 * qsizetype(m_count - 1)) - number(m_bytes, TABLE)) * m_unit / (m_count - 1) : 0;
  QThreadPool::globalInstance()->start([self = QPointer<SeekPreviews>(this), jpeg = picture(index), request, key, at, every, epoch = m_epoch,
                                        file = m_files->filePath(QStringLiteral("%1.bgra").arg(++m_turn))]() {
    QJsonObject out{{QStringLiteral("there"), true}, {QStringLiteral("at"), at}, {QStringLiteral("every"), every}};
    QImage image = PlayerPixels::decode(jpeg);
    bool made = false;
    if (!image.isNull())
    {
      image = image.scaled(request.width, request.height, Qt::KeepAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
      edge(image, std::max(1, request.height / 144));
      QByteArray pixels(qsizetype(image.width()) * image.height() * 4, '\0');
      PlayerPixels::draw(image, pixels, image.width(), 0, request.pq, 1);
      made = PlayerPixels::write(file, pixels);
      out.insert(QStringLiteral("file"), file);
      out.insert(QStringLiteral("w"), image.width());
      out.insert(QStringLiteral("h"), image.height());
      out.insert(QStringLiteral("space"), request.pq ? QStringLiteral("pq") : QStringLiteral("sdr"));
    }
    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, out, made, key, file, epoch]() {
      if (!self || self->m_epoch != epoch)
      {
        QFile::remove(file);
        return;
      }
      self->m_busy = false;
      if (made)
      {
        self->m_made.insert(key, out);
        self->m_order.append(key);
        // The newest ones may be on show or about to be.
        while (self->m_order.size() > MOST_FILES)
          QFile::remove(self->m_made.take(self->m_order.takeFirst()).value(QStringLiteral("file")).toString());
        emit self->changed(out);
      }
      self->answer();
    }, Qt::QueuedConnection);
  });
}

#include "PictureStore.h"
#include "WallCard.h"
#include "utils/AddressFamilyRace.h"
#include <QBuffer>
#include <QColorSpace>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QImageReader>
#include <QNetworkReply>
#include <QSaveFile>
#include <QUrl>
#include <QUrlQuery>
#include <QtMath>
#include <algorithm>

namespace {
constexpr int Together = 8;                                  // requests at a time; the rest waits in order of urgency
constexpr qint64 Largest = 40 * 1024 * 1024;

int schemeEnd(const QString &source) { const auto at = source.indexOf(u':'); return at > 0 && at < 12 ? int(at) : -1; }
bool fromServer(const QString &source) { return source.startsWith(u"http://", Qt::CaseInsensitive) || source.startsWith(u"https://", Qt::CaseInsensitive); }
}

PictureStore::PictureStore(Options options, QObject *parent)
    : PosterLoader(parent), m_options(std::move(options)), m_memory(m_options.memory), m_net(new QNetworkAccessManager), m_probe(new QTimer)
{
    if (!m_options.folder.isEmpty()) QDir().mkpath(m_options.folder);
    m_pool.setMaxThreadCount(std::clamp(QThread::idealThreadCount() / 2, 2, 6));
    m_pool.setThreadPriority(QThread::LowPriority);
    m_netThread.setObjectName(QStringLiteral("pictures"));
    m_net->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    m_net->moveToThread(&m_netThread);
    m_probe->setSingleShot(true);
    m_probe->moveToThread(&m_netThread);
    connect(m_probe, &QTimer::timeout, m_probe, [this] { probe(); });
    connect(&m_netThread, &QThread::finished, m_net, &QObject::deleteLater);
    connect(&m_netThread, &QThread::finished, m_probe, &QObject::deleteLater);
    m_netThread.start();
    if (!m_options.folder.isEmpty()) QTimer::singleShot(20000, this, [this] { m_pool.start([this] { trim(); }, -1); });
}

PictureStore::~PictureStore()
{
    m_closing = true;
    m_netThread.quit(); m_netThread.wait();
    m_pool.clear(); m_pool.waitForDone();
}

QString PictureStore::filled(QString source, int width)
{
    if (source.contains(u"{width}")) source.replace(QStringLiteral("{width}"), QString::number(std::max(100, (width + 99) / 100 * 100)));
    return source;
}

QImage PictureStore::held(const QString &source, QSize size, Treat treat)
{
    const Want want{source, treat == Blur ? QSize() : size, treat, 0, {}, {}};
    QMutexLocker lock(&m_mutex);
    const QImage *image = m_memory.object(memoryKey(want));
    return image ? *image : QImage();
}

void PictureStore::forget()
{
    QMutexLocker lock(&m_mutex);
    m_memory.clear();
}

void PictureStore::load(Request request)
{
    const QString source = filled(request.poster, std::min(600, request.layer.width()));
    fetch({source, request.layer, Cover, request.urgency, request.dropped, [done = std::move(request.done)](Got got) { done(std::move(got.image)); }});
}

void PictureStore::fetch(Want want)
{
    if (!want.dropped) want.dropped = std::make_shared<std::atomic<bool>>(false);
    want.urgency = std::clamp(want.urgency, 0, 2);
    if (want.treat == Blur) want.size = QSize();
    ++m_pending;
    if (QImage image = held(want.source, want.size, want.treat); !image.isNull()) return finish(want, {std::move(image), false});
    Waiter waiter{std::move(want), m_options.ignoreTlsErrors && m_options.ignoreTlsErrors()};
    const int priority = 3 - waiter.want.urgency;
    m_pool.start([this, waiter = std::move(waiter)]() mutable { look(std::move(waiter)); }, priority);
}

void PictureStore::finish(const Want &want, Got got)
{
    --m_pending;
    want.done(std::move(got));
}

// Addresses may carry a key that changes with every sign-in; the picture does not.
QString PictureStore::fileOf(const QString &source) const
{
    if (m_options.folder.isEmpty()) return {};
    QUrl url(source);
    QUrlQuery query(url);
    for (const auto *name : {"api_key", "ApiKey", "X-Emby-Token"}) query.removeAllQueryItems(QLatin1String(name));
    url.setQuery(query);
    return m_options.folder + u'/' + QString::fromLatin1(QCryptographicHash::hash(url.toEncoded(), QCryptographicHash::Sha1).toHex());
}

void PictureStore::look(Waiter waiter)
{
    const Want &want = waiter.want;
    if (*want.dropped || m_closing) return finish(want, {});
    const int colon = schemeEnd(want.source);
    const QString scheme = colon > 0 ? want.source.left(colon).toLower() : QString();
    if (const auto maker = m_options.makers.constFind(scheme); maker != m_options.makers.cend()) return keep(want, fit((*maker)(want.source, want.size), want));
    if (!fromServer(want.source)) {
        if (scheme == u"data") {
            const auto comma = want.source.indexOf(u',');
            const QByteArray data = QByteArray::fromPercentEncoding(want.source.mid(comma + 1).toLatin1());
            return decode(want, want.source.left(comma).endsWith(u";base64") ? QByteArray::fromBase64(data) : data, {});
        }
        QFile file(scheme == u"qrc" ? want.source.mid(3) : scheme == u"file" ? QUrl(want.source).toLocalFile() : want.source);
        return decode(want, file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray(), {});
    }
    const QString name = fileOf(want.source);
    if (QFile file(name); !name.isEmpty() && file.open(QIODevice::ReadWrite | QIODevice::ExistingOnly)) {
        const QDateTime now = QDateTime::currentDateTimeUtc();
        const qint64 age = file.fileTime(QFileDevice::FileModificationTime).secsTo(now);
        // With a tag another picture has another address. Without one (an avatar) it is asked for again after a week.
        const bool tagged = want.source.contains(u"tag=");
        if (tagged || age < 7 * 86400) {
            const QByteArray body = file.readAll();
            if (tagged && age > 86400) file.setFileTime(now, QFileDevice::FileModificationTime);      // used: trim() takes the oldest
            file.close();
            if (QImage image = make(body, want); !image.isNull()) return keep(want, std::move(image));
            QFile::remove(name);                             // cut short or not a picture
        }
    }
    QMetaObject::invokeMethod(m_net, [this, waiter = std::move(waiter), name]() mutable { queue(std::move(waiter), name); });
}

void PictureStore::decode(const Want &want, const QByteArray &body, const QString &file)
{
    if (!file.isEmpty() && !body.isEmpty()) {
        QSaveFile keep(file);
        if (keep.open(QIODevice::WriteOnly)) { keep.write(body); keep.commit(); }
        if ((m_written += body.size()) > m_options.limit / 16) { m_written = 0; trim(); }
    }
    if (*want.dropped || m_closing) return finish(want, {});
    keep(want, make(body, want));
}

void PictureStore::keep(const Want &want, QImage image)
{
    if (!image.isNull()) { QMutexLocker lock(&m_mutex); m_memory.insert(memoryKey(want), new QImage(image), image.sizeInBytes()); }
    finish(want, {std::move(image), false});
}

QImage PictureStore::make(QByteArray body, const Want &want)
{
    if (body.isEmpty()) return {};
    QBuffer buffer(&body);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    const QSize whole = reader.size();
    const QSize need = want.treat == Blur ? QSize(96, 54) : want.size;
    // A JPEG twice the size or more is read at half the size: a third of the time.
    if (whole.width() >= need.width() * 2 && whole.height() >= need.height() * 2 && !need.isEmpty() && !(reader.transformation() & QImageIOHandler::TransformationRotate90))
        reader.setScaledSize(whole.scaled(need * 2, Qt::KeepAspectRatioByExpanding).boundedTo(whole));
    return fit(reader.read(), want);
}

QImage PictureStore::fit(QImage image, const Want &want)
{
    if (image.isNull()) return {};
    if (image.colorSpace().isValid() && image.colorSpace() != QColorSpace(QColorSpace::SRgb)) image.convertToColorSpace(QColorSpace(QColorSpace::SRgb));
    if (want.treat == Cover) return fitCover(image, want.size);
    if (want.treat == Blur) return softened(image);
    if (!want.size.isEmpty() && image.width() > want.size.width() && image.height() > want.size.height())
        image = image.scaled(want.size, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    return image.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
}

// 64 pixels wide, blurred by 2.2 of them, which is what 58 px are on a window of 1690: the pages' own
// blur. In half floats, or the steps of eight bits would show once it is drawn over a whole screen.
QImage PictureStore::softened(const QImage &picture)
{
    if (picture.isNull()) return {};
    const int w = 64, h = std::clamp(qRound(64.0 * picture.height() / picture.width()), 8, 128);
    const QImage small = picture.scaled(w, h, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGBA8888_Premultiplied);
    constexpr float sigma = 2.2f;
    constexpr int reach = 7;
    float weight[reach + 1], sum = 0;
    for (int at = 0; at <= reach; ++at) { weight[at] = std::exp(-float(at * at) / (2 * sigma * sigma)); sum += at ? 2 * weight[at] : weight[at]; }
    std::vector<float> in(size_t(w * h * 4)), half(in.size()), out(in.size());
    for (int y = 0; y < h; ++y) { const uchar *line = small.constScanLine(y); for (int x = 0; x < w * 4; ++x) in[size_t(y * w * 4 + x)] = line[x] / 255.f; }
    const auto pass = [&](const std::vector<float> &from, std::vector<float> &to, bool across) {
        for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) for (int c = 0; c < 4; ++c) {
            float all = 0;
            for (int at = -reach; at <= reach; ++at) {
                const int px = across ? std::clamp(x + at, 0, w - 1) : x, py = across ? y : std::clamp(y + at, 0, h - 1);
                all += from[size_t((py * w + px) * 4 + c)] * weight[std::abs(at)];
            }
            to[size_t((y * w + x) * 4 + c)] = all / sum;
        }
    };
    pass(in, half, true); pass(half, out, false);
    QImage soft(w, h, QImage::Format_RGBA16FPx4_Premultiplied);
    for (int y = 0; y < h; ++y) qFloatToFloat16(reinterpret_cast<qfloat16 *>(soft.scanLine(y)), out.data() + y * w * 4, w * 4);
    return soft;
}

// ---- the thread of the network --------------------------------------------------------------

void PictureStore::queue(Waiter waiter, const QString &file)
{
    if (m_closing) return finish(waiter.want, {});
    const QString source = waiter.want.source;
    const int urgency = waiter.want.urgency;
    if (auto at = m_flights.find(source); at != m_flights.end()) {          // two places show the same picture
        if (!at->reply && urgency < at->urgency) { at->urgency = urgency; m_line[urgency].push_back(source); }
        at->waiters.push_back(std::move(waiter));
    } else {
        Flight flight;
        flight.file = file; flight.urgency = urgency;
        flight.waiters.push_back(std::move(waiter));
        m_flights.insert(source, std::move(flight));
        m_line[urgency].push_back(source);
    }
    sweep();
    next();
}

// What nobody waits for any more makes room for what is in sight now.
void PictureStore::sweep()
{
    QVector<QString> gone;
    for (auto at = m_flights.begin(); at != m_flights.end(); ++at) {
        std::erase_if(at->waiters, [this](const Waiter &one) { if (!*one.want.dropped) return false; finish(one.want, {}); return true; });
        if (at->waiters.empty()) gone << at.key();
    }
    for (const QString &source : std::as_const(gone)) {
        const Flight flight = m_flights.take(source);
        if (flight.reply) { flight.reply->disconnect(); flight.reply->abort(); flight.reply->deleteLater(); --m_running; }
    }
}

void PictureStore::next()
{
    for (auto &line : m_line)
        while (m_running < Together && !line.empty()) {
            const QString source = line.front();
            line.pop_front();
            if (const auto at = m_flights.constFind(source); at != m_flights.cend() && !at->reply) start(source);
        }
}

void PictureStore::start(const QString &source)
{
    Flight &flight = m_flights[source];
    QNetworkRequest request{QUrl(source)};
    request.setTransferTimeout(20000);
    raceAddressFamilies(request);
    // No WebP: Qt has no reader for it on Windows.
    request.setRawHeader("Accept", "image/jpeg,image/png;q=0.9,image/gif;q=0.5");
    if (!m_options.userAgent.isEmpty()) request.setHeader(QNetworkRequest::UserAgentHeader, m_options.userAgent);
    QNetworkReply *reply = flight.reply = m_net->get(request);
    ++m_running;
    if (flight.waiters.front().ignoreTls) connect(reply, &QNetworkReply::sslErrors, reply, [reply] { reply->ignoreSslErrors(); });
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 now, qint64) { if (now > Largest) reply->abort(); });
    connect(reply, &QNetworkReply::finished, reply, [this, source] { arrived(source); });
}

void PictureStore::arrived(const QString &source)
{
    Flight flight = m_flights.take(source);
    if (!flight.reply) return;
    --m_running;
    flight.reply->deleteLater();
    const int status = flight.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const bool good = flight.reply->error() == QNetworkReply::NoError;
    // 404 is an answer. No status, or an error of the server itself, is not: that may pass.
    const bool away = !good && (status == 0 || status >= 500 || status == 429);
    if (away) setAway(true, source, flight.waiters.empty() ? false : flight.waiters.front().ignoreTls);
    else setAway(false, {}, false);
    if (!good) for (const Waiter &one : flight.waiters) finish(one.want, {{}, away});
    else {
        ++m_fetched;
        const QByteArray body = flight.reply->readAll();
        QString file = flight.file;
        for (Waiter &one : flight.waiters) {
            m_pool.start([this, want = std::move(one.want), body, file] { decode(want, body, file); }, 4);
            file.clear();                                    // one of them writes it down
        }
    }
    next();
}

void PictureStore::setAway(bool away, const QString &probe, bool ignoreTls)
{
    if (away && !m_away) { m_wait = 2000; m_probed = probe; m_probeTls = ignoreTls; m_probe->start(m_wait); qWarning("pictures: the server does not answer"); }
    if (!away && m_away) { m_probe->stop(); qInfo("pictures: the server answers again"); }
    if (m_away.exchange(away) && !away) emit serverBack();
}

void PictureStore::probe()
{
    QNetworkRequest request{QUrl(m_probed)};
    request.setTransferTimeout(10000);
    raceAddressFamilies(request);
    if (!m_options.userAgent.isEmpty()) request.setHeader(QNetworkRequest::UserAgentHeader, m_options.userAgent);
    QNetworkReply *reply = m_net->head(request);
    if (m_probeTls) connect(reply, &QNetworkReply::sslErrors, reply, [reply] { reply->ignoreSslErrors(); });
    connect(reply, &QNetworkReply::finished, reply, [this, reply] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status > 0 && status < 500 && status != 429) return setAway(false, {}, false);
        if (m_away) m_probe->start(m_wait = std::min(m_wait * 2, 30000));
    });
}

void PictureStore::trim()
{
    if (m_options.folder.isEmpty()) return;
    struct One { QString path; qint64 size; QDateTime used; };
    std::vector<One> all;
    qint64 sum = 0;
    for (QDirIterator at(m_options.folder, QDir::Files); at.hasNext() && !m_closing;) {
        at.next();
        const QFileInfo info = at.fileInfo();
        all.push_back({info.filePath(), info.size(), info.lastModified()});
        sum += info.size();
    }
    if (sum <= m_options.limit) return;
    std::sort(all.begin(), all.end(), [](const One &a, const One &b) { return a.used < b.used; });
    for (const One &one : all) { if (sum <= m_options.limit * 8 / 10 || m_closing) break; if (QFile::remove(one.path)) sum -= one.size; }
}

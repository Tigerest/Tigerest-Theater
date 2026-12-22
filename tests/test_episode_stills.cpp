// The strips of episode pictures handed to uosc: sizes, places, colours, and what happens to their files.
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkRequest>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>
#include "player/EpisodeStills.h"

class TestEpisodeStills : public QObject
{
  Q_OBJECT

  QTcpServer m_server;
  QStringList m_asked;
  QByteArray m_agent;

  static QByteArray png(const QColor& colour, int width = 320, int height = 180)
  {
    QImage image(width, height, QImage::Format_RGB32);
    image.fill(colour);
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "PNG");
    return bytes;
  }

  QString address(const QString& path) const { return QStringLiteral("http://127.0.0.1:%1/%2").arg(m_server.serverPort()).arg(path); }

  QVector<EpisodeStills::Picture> season() const
  {
    return {{"a", address("red"), address("red-large")}, {"b", address("green"), address("green-large")}, {"c", address("missing"), address("missing")},
            {"d", address("white"), address("white")}};
  }

  static QByteArray ask(int first = 1, int count = 4, const char* space = "sdr", const char* queue = "a")
  {
    return QJsonDocument(QJsonObject{{"queue", queue}, {"space", space}, {"k", 100}, {"first", first}, {"count", count}, {"w", 64}, {"h", 36},
                                     {"gap", 4}, {"next_w", 128}, {"next_h", 72}}).toJson(QJsonDocument::Compact);
  }

  // One pixel of a strip as {blue, green, red, alpha}
  static QList<int> pixel(const QString& file, int stride, int x, int y)
  {
    QFile in(file);
    if (!in.open(QIODevice::ReadOnly) || !in.seek((qint64(y) * stride + x) * 4))
      return {};
    const auto four = in.read(4);
    return {uchar(four[0]), uchar(four[1]), uchar(four[2]), uchar(four[3])};
  }

private slots:
  void initTestCase()
  {
    QVERIFY(m_server.listen(QHostAddress::LocalHost));
    connect(&m_server, &QTcpServer::newConnection, this, [this]() {
      auto* socket = m_server.nextPendingConnection();
      connect(socket, &QTcpSocket::readyRead, this, [this, socket]() {
        const QByteArray head = socket->readAll();
        const QString path = QString::fromLatin1(head.split(' ').value(1).mid(1));
        m_asked << path;
        for (const auto& line : head.split('\n'))
          if (line.toLower().startsWith("user-agent:"))
            m_agent = line.mid(11).trimmed();
        QByteArray body;
        if (path.startsWith("red")) body = png(QColor(200, 0, 0), 320, 240); // 4:3: cut to fill
        else if (path.startsWith("green")) body = png(QColor(0, 200, 0));
        else if (path == "white") body = png(Qt::white);
        const QByteArray status = body.isEmpty() ? "404 Not Found" : "200 OK";
        socket->write("HTTP/1.1 " + status + "\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
        socket->disconnectFromHost();
      });
    });
  }

  void init() { m_asked.clear(); }

  void rowAndNext()
  {
    QTemporaryDir directory;
    // Left behind by a crash
    QVERIFY(QDir(directory.path()).mkdir("stills-old"));
    EpisodeStills stills(directory.path(), [](QNetworkRequest& request) { request.setRawHeader("User-Agent", "Fixture/1"); });
    QSignalSpy ready(&stills, &EpisodeStills::ready);
    stills.request(ask()); // the script may ask before the pictures are known
    stills.setPictures(season(), 0);
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    QCOMPARE(m_agent, QByteArray("Fixture/1"));
    QVERIFY(!QDir(directory.path()).exists("stills-old"));

    const auto out = ready.takeFirst().first().toJsonObject();
    const auto row = out.value("row").toObject();
    QCOMPARE(row.value("count").toInt(), 4);
    QCOMPARE(row.value("missing").toArray(), QJsonArray{3});
    const int stride = 4 * (64 + 4);
    const QString file = row.value("file").toString();
    QCOMPARE(QFileInfo(file).size(), qint64(stride) * 36 * 4);
    QCOMPARE(pixel(file, stride, 5, 5), (QList<int>{0, 0, 200, 255}));
    QCOMPARE(pixel(file, stride, 65, 5), (QList<int>{0, 0, 0, 0})); // between two pictures the page shows
    QCOMPARE(pixel(file, stride, 68 + 63, 35), (QList<int>{0, 200, 0, 255}));
    QCOMPARE(pixel(file, stride, 2 * 68 + 10, 10), (QList<int>{0, 0, 0, 0}));
    QCOMPARE(pixel(row.value("dim").toString(), stride, 5, 5), (QList<int>{0, 0, 110, 255}));
    const auto next = out.value("next").toObject();
    QCOMPARE(next.value("id").toString(), QStringLiteral("b"));
    QCOMPARE(QFileInfo(next.value("file").toString()).size(), qint64(128 * 72 * 4));
    // The page's colour: dark, with a little of the picture's red
    const QColor tone(QStringLiteral("#") + out.value("tone").toString());
    QVERIFY2(tone.isValid() && tone.red() > tone.blue() && tone.lightness() < 50, qPrintable(tone.name()));

    // The same again costs nothing; the next episode only what is new.
    m_asked.clear();
    stills.request(ask());
    QTest::qWait(200);
    QCOMPARE(ready.size(), 0);
    QVERIFY(m_asked.isEmpty());
    stills.setPictures(season(), 1);
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    QVERIFY(!m_asked.contains("green") && !m_asked.contains("red"));
    QVERIFY(!ready.takeFirst().first().toJsonObject().contains("next")); // it has no picture
    QVERIFY(QFile::exists(file)); // may still be on show
    stills.request(ask(2, 2));
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    QVERIFY(!QFile::exists(file));

    stills.clear();
    QCOMPARE(QDir(directory.path()).entryList({"stills-*"}, QDir::Dirs).size(), 0);
  }

  void hdr()
  {
    QTemporaryDir directory;
    EpisodeStills stills(directory.path(), {});
    QSignalSpy ready(&stills, &EpisodeStills::ready);
    stills.setPictures(season(), -1);
    stills.request(ask(4, 1, "pq"));
    QTRY_COMPARE_WITH_TIMEOUT(ready.size(), 1, 5000);
    const auto row = ready.first().first().toJsonObject().value("row").toObject();
    // White at 203 nits is 58% PQ
    QCOMPARE(pixel(row.value("file").toString(), 68, 10, 10), (QList<int>{148, 148, 148, 255}));
  }

  void refused()
  {
    QTemporaryDir directory;
    EpisodeStills stills(directory.path(), {});
    QSignalSpy ready(&stills, &EpisodeStills::ready);
    stills.setPictures(season(), 0);
    QTest::ignoreMessage(QtWarningMsg, QRegularExpression("request not understood"));
    stills.request("{}");
    QTest::ignoreMessage(QtWarningMsg, QRegularExpression("request not understood"));
    stills.request(ask(1, 4000));
    stills.request(ask(1, 4, "sdr", "another queue"));
    QTest::qWait(200);
    QCOMPARE(ready.size(), 0);
    QVERIFY(m_asked.isEmpty());
    // Nothing comes out after the end of playback
    stills.request(ask());
    stills.clear();
    QTest::qWait(400);
    QCOMPARE(ready.size(), 0);
  }
};

QTEST_MAIN(TestEpisodeStills)
#include "test_episode_stills.moc"

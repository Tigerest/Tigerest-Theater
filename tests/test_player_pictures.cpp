// The picture over the seek line, from an Emby server's BIF file, and the light on the ground of
// the player's pages.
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
#include <QtEndian>
#include <QtTest>
#include "player/PageGround.h"
#include "player/PlayerPixels.h"
#include "player/RangeNotice.h"
#include "player/SeekPreviews.h"

class TestPlayerPictures : public QObject
{
  Q_OBJECT

  QTcpServer m_server;
  QHash<QString, QByteArray> m_files;
  QStringList m_asked;

  static void put(QByteArray& to, quint32 value)
  {
    char bytes[4];
    qToLittleEndian(value, bytes);
    to.append(bytes, 4);
  }

  // Pictures of one colour each, the first at 0, `every` steps of `unit` ms apart
  static QByteArray bif(const QList<QColor>& colours, quint32 unit, quint32 every)
  {
    QByteArray head = QByteArray::fromHex("894249460d0a1a0a"), table, pictures;
    put(head, 0);
    put(head, quint32(colours.size()));
    put(head, unit);
    head.append(QByteArray(64 - head.size(), '\0'));
    const quint32 start = quint32(64 + 8 * (colours.size() + 1));
    for (int i = 0; i < colours.size(); ++i)
    {
      QImage image(320, 180, QImage::Format_RGB32);
      image.fill(colours[i]);
      QByteArray jpeg;
      QBuffer buffer(&jpeg);
      buffer.open(QIODevice::WriteOnly);
      image.save(&buffer, "JPG", 95);
      put(table, quint32(i) * every);
      put(table, start + quint32(pictures.size()));
      pictures += jpeg;
    }
    put(table, 0xffffffff);
    put(table, start + quint32(pictures.size()));
    return head + table + pictures;
  }

  static QByteArray ask(double at, int w = 64, int h = 36, const char* space = "sdr")
  {
    return QJsonDocument(QJsonObject{{"at", at}, {"w", w}, {"h", h}, {"space", space}}).toJson(QJsonDocument::Compact);
  }

  static QColor middle(const QJsonObject& out)
  {
    QFile file(out.value("file").toString());
    if (!file.open(QIODevice::ReadOnly))
      return {};
    const QByteArray all = file.readAll();
    const int w = out.value("w").toInt(), h = out.value("h").toInt();
    if (all.size() != qsizetype(w) * h * 4)
      return {};
    const auto* pixel = reinterpret_cast<const uchar*>(all.constData()) + (qsizetype(h / 2) * w + w / 2) * 4;
    return pixel[3] == 255 ? QColor(pixel[2], pixel[1], pixel[0]) : QColor();
  }

  static bool near(const QColor& a, const QColor& b, int by = 6)
  {
    return a.isValid() && std::abs(a.red() - b.red()) <= by && std::abs(a.green() - b.green()) <= by && std::abs(a.blue() - b.blue()) <= by;
  }

  static PageGround::Request ground(const char* space, const char* screen)
  {
    return PageGround::Request::parse(QJsonDocument(QJsonObject{{"w", 3840}, {"h", 2160}, {"left", 128}, {"top", 401}, {"right", 2585}, {"bottom", 1783},
      {"tone", "26211D"}, {"hues", QJsonArray{0.035, 0.063, -0.017, -0.056}}, {"space", space}, {"screen", screen}}).toJson());
  }

private slots:
  void initTestCase()
  {
    QVERIFY(m_server.listen(QHostAddress::LocalHost));
    connect(&m_server, &QTcpServer::newConnection, this, [this]() {
      auto* socket = m_server.nextPendingConnection();
      connect(socket, &QTcpSocket::readyRead, this, [this, socket]() {
        const QString path = QString::fromLatin1(socket->readAll().split(' ').value(1).mid(1));
        m_asked << path;
        const QByteArray body = m_files.value(path), status = m_files.contains(path) ? "200 OK" : "404 Not Found";
        socket->write("HTTP/1.1 " + status + "\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
        socket->disconnectFromHost();
      });
    });
    m_files["three"] = bif({Qt::red, Qt::green, Qt::blue}, 1000, 10);
    m_files["seconds"] = bif({Qt::red, Qt::green, Qt::blue}, 0, 10);
    m_files["none"] = bif({}, 1000, 10); // what Emby gives for an item without any
    m_files["cut"] = m_files["three"].left(80);
    m_files["page"] = "<html></html>";
  }
  void init() { m_asked.clear(); }

  QString address(const QString& path) const { return QStringLiteral("http://127.0.0.1:%1/%2").arg(m_server.serverPort()).arg(path); }

  void pictureOfATime_data()
  {
    QTest::addColumn<QString>("file");
    QTest::newRow("a step is given") << "three";
    QTest::newRow("no step is a second") << "seconds";
  }
  void pictureOfATime()
  {
    QFETCH(QString, file);
    QTemporaryDir directory;
    QVERIFY(QDir(directory.path()).mkdir("seek-old")); // left behind by a crash
    SeekPreviews previews(directory.path(), {});
    QSignalSpy changed(&previews, &SeekPreviews::changed);
    previews.request(ask(5)); // nothing plays
    QCOMPARE(changed.size(), 0);
    previews.setSource(address(file));
    QCOMPARE(changed.takeFirst().first().toJsonObject(), (QJsonObject{{"there", true}}));
    QTest::qWait(50);
    QVERIFY(m_asked.isEmpty()); // only once someone looks at the line

    previews.request("{}");
    QTRY_COMPARE_WITH_TIMEOUT(m_asked.size(), 1, 5000);
    const auto of = [&](const QByteArray& request) {
      changed.clear();
      previews.request(request);
      return QTest::qWaitFor([&]() { return !changed.isEmpty(); }, 5000) ? changed.last().first().toJsonObject() : QJsonObject();
    };
    const auto first = of(ask(4));
    QCOMPARE(first.value("at").toDouble(), 0.0);
    QCOMPARE(first.value("every").toDouble(), 10.0);
    QCOMPARE(first.value("w").toInt(), 64);
    QCOMPARE(first.value("h").toInt(), 36);
    QVERIFY(near(middle(first), Qt::red));
    QVERIFY(near(middle(of(ask(6))), Qt::green)); // the nearest
    QVERIFY(near(middle(of(ask(900))), Qt::blue));
    QCOMPARE(of(ask(1)).value("file"), first.value("file")); // made before
    QCOMPARE(of(ask(1, 64, 64)).value("h").toInt(), 36);     // keeps its proportions
    const auto pq = of(ask(1, 64, 36, "pq"));
    QCOMPARE(pq.value("space").toString(), QStringLiteral("pq"));
    QVERIFY(middle(pq).red() < 150 && middle(pq).red() > 110); // red at 203 nits in BT.2020 PQ, not at 10000
    QCOMPARE(m_asked.size(), 1);
    QVERIFY(!QDir(directory.path()).exists("seek-old"));

    const QString file1 = first.value("file").toString();
    QVERIFY(QFile::exists(file1));
    previews.setSource({});
    QVERIFY(!QFile::exists(file1));
    QCOMPARE(changed.last().first().toJsonObject(), QJsonObject());
  }

  void onlyTheNewestPlaceCounts()
  {
    QTemporaryDir directory;
    SeekPreviews previews(directory.path(), {});
    previews.setSource(address("three"));
    QSignalSpy changed(&previews, &SeekPreviews::changed);
    for (int at = 0; at <= 20; ++at)
      previews.request(ask(at));
    QTRY_VERIFY_WITH_TIMEOUT(!changed.isEmpty() && near(middle(changed.last().first().toJsonObject()), Qt::blue), 5000);
    QCOMPARE(changed.size(), 1);
    QCOMPARE(m_asked.size(), 1);
  }

  void noPictures_data()
  {
    QTest::addColumn<QString>("file");
    for (const char* file : {"none", "cut", "page", "missing"})
      QTest::newRow(file) << file;
  }
  void noPictures()
  {
    QFETCH(QString, file);
    QTemporaryDir directory;
    SeekPreviews previews(directory.path(), {});
    previews.setSource(address(file));
    QSignalSpy changed(&previews, &SeekPreviews::changed);
    previews.request(ask(5));
    QTRY_COMPARE_WITH_TIMEOUT(changed.size(), 1, 5000);
    QCOMPARE(changed.first().first().toJsonObject(), QJsonObject());
    previews.request(ask(5));
    QTest::qWait(100);
    QCOMPARE(m_asked.size(), 1); // and it does not ask again
  }

  void coloursOfAPicture()
  {
    QImage image(320, 180, QImage::Format_RGB32);
    image.fill(QColor(200, 120, 40));
    const auto one = PageGround::colours(image);
    const QColor tone("#" + one.value("tone").toString());
    QVERIFY(tone.red() > tone.blue() && tone.lightness() < 50);
    const auto hues = one.value("hues").toArray();
    QCOMPARE(hues.size(), 4);
    QVERIFY(hues[0].toDouble() > 0 && hues[1].toDouble() > 0);
    // A quarter of it blue: the second light is blue, the first is not
    for (int y = 0; y < 180; ++y)
      for (int x = 240; x < 320; ++x)
        image.setPixel(x, y, qRgb(30, 60, 200));
    const auto two = PageGround::colours(image).value("hues").toArray();
    QVERIFY(two[1].toDouble() * two[3].toDouble() < 0);
    QVERIFY(PageGround::colours({}).isEmpty());
  }

  void groundLeavesTheVideoAlone_data()
  {
    QTest::addColumn<QString>("space");
    QTest::addColumn<QString>("screen");
    for (const char* space : {"sdr", "pq"})
      for (const char* screen : {"sdr", "pq"})
        QTest::addRow("%s video on a %s screen", space, screen) << space << screen;
  }
  void groundLeavesTheVideoAlone()
  {
    QFETCH(QString, space);
    QFETCH(QString, screen);
    const auto request = ground(space.toLatin1().constData(), screen.toLatin1().constData());
    QCOMPARE(request.width, 3840);
    const auto made = PageGround::compose(request);
    QCOMPARE(made.pixels.size(), qsizetype(made.width) * made.height * 4 * PageGround::STEPS);
    QVERIFY(made.pixels.size() < 3 * 1024 * 1024);
    // More than the window at all sides, so that it does not fade there
    const double cx = double(made.across) / made.width, cy = double(made.down) / made.height;
    QVERIFY(made.x <= -cx / 2 && made.y <= -cy / 2 && made.x + made.across >= 3840 + cx / 2 && made.y + made.down >= 2160 + cy / 2);
    const auto* full = reinterpret_cast<const uchar*>(made.pixels.constData()) + qsizetype(made.width) * made.height * 4 * (PageGround::STEPS - 1);
    const double most = space == "pq" ? 0.60 : 1.0;
    int brightest = 0;
    for (int y = 0; y < made.height; ++y)
      for (int x = 0; x < made.width; ++x)
      {
        const auto* pixel = full + (qsizetype(y) * made.width + x) * 4;
        // The cells of the video are empty, and its edges lie between two cells.
        const double left = made.x + x * cx, right = left + cx, top = made.y + y * cy, bottom = top + cy;
        if (right > 130 && left < 2583 && bottom > 403 && top < 1781)
          QVERIFY2(pixel[3] == 0 && left > 126 && right < 2587 && top > 399 && bottom < 1785, qPrintable(QStringLiteral("%1 %2").arg(x).arg(y)));
        for (int c = 0; c < 3; ++c)
        {
          QVERIFY(pixel[c] <= pixel[3]);
          QVERIFY(pixel[3] < 12 || pixel[c] <= pixel[3] * most + 2);
        }
        QVERIFY(pixel[3] < (screen == "pq" ? 110 : 80)); // text under it stays what it is
        brightest = std::max(brightest, int(pixel[2]));
      }
    QVERIFY(brightest > 15);

    // What the viewer sees is the same on both screens: the light laid over the ground, as mpv
    // does it, in the upper right corner.
    const auto seen = [&]() {
      const auto* pixel = full + (qsizetype(made.height / 6) * made.width + made.width - 6) * 4;
      const double a = pixel[3] / 255.0;
      std::array<double, 3> lamp{pixel[2] / 255.0 / a, pixel[1] / 255.0 / a, pixel[0] / 255.0 / a}, under{0x26 / 255.0, 0x21 / 255.0, 0x1D / 255.0};
      const auto light = [](std::array<double, 3> v) { return std::array<double, 3>{PlayerPixels::linear(v[0]), PlayerPixels::linear(v[1]), PlayerPixels::linear(v[2])}; };
      const auto bare = space == "pq" ? PlayerPixels::fromPq(lamp) : light(lamp);
      const auto ground = light(under);
      const bool hdr = screen == "pq";
      const auto codes = [hdr](const std::array<double, 3>& v) {
        return hdr ? PlayerPixels::pq(v[0], v[1], v[2]) : std::array<double, 3>{PlayerPixels::coded(v[0]), PlayerPixels::coded(v[1]), PlayerPixels::coded(v[2])};
      };
      const auto over = codes(bare), below = codes(ground);
      std::array<double, 3> out;
      for (int c = 0; c < 3; ++c)
        out[c] = over[c] * a + below[c] * (1 - a);
      const auto back = hdr ? PlayerPixels::fromPq(out) : light(out);
      return QColor(qRound(PlayerPixels::coded(back[0]) * 255), qRound(PlayerPixels::coded(back[1]) * 255), qRound(PlayerPixels::coded(back[2]) * 255));
    }();
    static QColor first;
    if (!first.isValid())
      first = seen;
    QVERIFY(first.red() > 70 && first.red() > first.blue() + 20);
    QVERIFY2(near(seen, first, 9), qPrintable(seen.name() + " " + first.name()));
  }

  void linesOfAPage()
  {
    for (const bool pq : {false, true})
    {
      auto request = ground(pq ? "pq" : "sdr", "pq");
      QVERIFY(PageGround::edging(request).isEmpty()); // not asked for
      request.line = 2;
      request.corner = 10;
      const QByteArray made = PageGround::edging(request);
      const int straight = PageGround::REACH * 2;
      QCOMPARE(made.size(), qsizetype(2 * straight + 4 * 100) * 4);
      const auto* at = reinterpret_cast<const uchar*>(made.constData());
      const int light = pq ? int(std::lround(PlayerPixels::pq(1, 1, 1)[0] * 51)) : 51;
      for (const int i : {0, straight - 1})
      {
        QCOMPARE(int(at[i * 4 + 3]), 51);
        QCOMPARE(int(at[i * 4]), light);
      }
      QCOMPARE(int(at[straight * 4 + 3]), 33);
      // Each corner is the first one turned over, meets the straight lines and leaves the outside alone.
      const auto alpha = [&](int corner, int x, int y) { return int(at[(2 * straight + corner * 100 + y * 10 + x) * 4 + 3]); };
      for (int y = 0; y < 10; ++y)
        for (int x = 0; x < 10; ++x)
        {
          QCOMPARE(alpha(1, 9 - x, y), alpha(0, x, y));
          QCOMPARE(alpha(2, x, 9 - y), alpha(0, x, y));
          QCOMPARE(alpha(3, 9 - x, 9 - y), alpha(0, x, y));
        }
      QCOMPARE(alpha(0, 0, 0), 0);
      QCOMPARE(alpha(0, 9, 9), 0);
      QVERIFY(alpha(0, 9, 0) > 45 && alpha(0, 0, 9) > 45);
    }
  }

  void groundIsHandedOut()
  {
    QTemporaryDir directory;
    PageGround page(directory.path());
    QSignalSpy changed(&page, &PageGround::changed);
    page.request("{\"w\":3840}");
    page.request("not json");
    QTest::qWait(50);
    QCOMPARE(changed.size(), 0);
    const auto ask = [](int right) {
      return QJsonDocument(QJsonObject{{"w", 1920}, {"h", 1080}, {"left", 64}, {"top", 64}, {"right", right}, {"bottom", 700}, {"tone", "26221F"},
                                       {"space", "sdr"}, {"key", QString::number(right)}, {"line", 2}, {"corner", 10}}).toJson();
    };
    // Two in a row: only the newer one is of use.
    page.request(ask(1000));
    page.request(ask(1200));
    QTRY_COMPARE_WITH_TIMEOUT(changed.size(), 1, 5000);
    QTest::qWait(100);
    QCOMPARE(changed.size(), 1);
    const auto out = changed.first().first().toJsonObject();
    QCOMPARE(out.value("key").toString(), QStringLiteral("1200"));
    const QString file = out.value("file").toString();
    const auto lines = out.value("lines").toObject();
    QCOMPARE(lines.value("from").toInt(), out.value("w").toInt() * out.value("h").toInt() * 4 * out.value("steps").toInt());
    QCOMPARE(QFileInfo(file).size(), qint64(lines.value("from").toInt()) + (2 * lines.value("reach").toInt() * 2 + 4 * 100) * 4);
    page.clear();
    QVERIFY(!QFile::exists(file));
  }

  // The notice of HDR or SDR output belongs to the video: over a page it would lie on its titles.
  void rangeNoticeStandsInTheVideo()
  {
    const QString text = QStringLiteral("SDR 播放\n片源 1920×1080");
    const QStringList window{"osd-overlay", "47", "ass-events",
      QStringLiteral("{\\an9\\pos(3768,72)\\fs54\\bord4\\shad0\\1c&HFFFFFF&\\3c&H000000&\\3a&H40&}SDR 播放\\N片源 1920×1080"), "3840", "2160", "10"};
    QCOMPARE(rangeNoticeOverlay(text, 3840, 2160, {}), window);
    QCOMPARE(rangeNoticeOverlay(text, 3840, 2160, {{"l", 0}, {"t", 0}, {"s", 1}}), window);
    // The settings: the video from (128, 389) to (2586, 1771)
    const QVariantMap page{{"l", 0.033333}, {"t", 0.18}, {"s", 0.64}, {"clip", QVariantList{0.033333, 0.18, 0.673333, 0.82}}};
    QVERIFY2(rangeNoticeOverlay(text, 3840, 2160, page)[3].startsWith(QStringLiteral("{\\an9\\pos(2540,435)\\clip(128,389,2586,1771)\\fs35\\bord2")),
      qPrintable(rangeNoticeOverlay(text, 3840, 2160, page)[3]));
    // The next episode: a quarter of the window, but half the size, and never below 14 pixels
    const QVariantMap next{{"s", 0.25}, {"clip", QVariantList{0.033333, 0.19, 0.283333, 0.44}}};
    QVERIFY(rangeNoticeOverlay(text, 3840, 2160, next)[3].contains(QStringLiteral("\\fs27\\")));
    QVERIFY(rangeNoticeOverlay(text, 1280, 720, next)[3].contains(QStringLiteral("\\fs14\\")));
  }
};

QTEST_MAIN(TestPlayerPictures)
#include "test_player_pictures.moc"

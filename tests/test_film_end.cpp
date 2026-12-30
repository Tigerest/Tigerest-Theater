#include <QtTest/QtTest>
#include <QTcpServer>
#include <QTcpSocket>
#include <QThread>

#include <mpv/client.h>

#include <atomic>
#include <functional>
#include <limits>

#include "player/FilmEnd.h"

namespace
{
constexpr int Rate = 8000;

// Sound of so many seconds. `told` is the length that its header gives.
QByteArray wave(int seconds, int told)
{
  const auto number = [](quint32 value, int bytes) {
    QByteArray out;
    for (int i = 0; i < bytes; ++i) out.append(char(value >> (8 * i)));
    return out;
  };
  const quint32 size = quint32(told) * Rate;
  return "RIFF" + number(36 + size, 4) + "WAVEfmt " + number(16, 4) + number(1, 2) + number(1, 2) + number(Rate, 4) +
         number(Rate, 4) + number(1, 2) + number(8, 2) + "data" + number(size, 4) + QByteArray(seconds * Rate, char(128));
}

// A server of its own thread: mpv's reading must not wait for the test.
class Server : public QThread
{
public:
  QByteArray film;
  qint64 cut = 0;                        // it is gone for good after so many bytes
  std::atomic<int> port{0};
  Server(const QByteArray& data, qint64 after) : film(data), cut(after)
  {
    start();
    while (!port) msleep(2);
  }
  ~Server() override { quit(); wait(); }
  QByteArray url(const char* name = "film") const { return "http://127.0.0.1:" + QByteArray::number(port.load()) + "/" + name + ".wav"; }

protected:
  void run() override
  {
    QTcpServer server;
    server.listen(QHostAddress::LocalHost);
    port = server.serverPort();
    QObject::connect(&server, &QTcpServer::newConnection, &server, [&] {
      while (QTcpSocket* socket = server.nextPendingConnection())
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
          const auto range = QRegularExpression(QStringLiteral("bytes=(\\d+)-")).match(QString::fromLatin1(socket->readAll()));
          const qint64 from = range.hasMatch() ? range.captured(1).toLongLong() : 0;
          socket->write("HTTP/1.1 206 Partial Content\r\nAccept-Ranges: bytes\r\nContent-Type: audio/x-wav\r\nContent-Length: " +
                        QByteArray::number(film.size() - from) + "\r\nContent-Range: bytes " + QByteArray::number(from) + "-" +
                        QByteArray::number(film.size() - 1) + "/" + QByteArray::number(film.size()) + "\r\n\r\n");
          const qint64 to = cut ? qMax(from, cut) : film.size();
          socket->write(film.mid(from, to - from));
          if (to == film.size()) return;
          socket->disconnectFromHost();
          server.close();
        });
    });
    exec();
  }
};

// mpv without a window or a sound, a hundred times as fast, and FilmEnd told of it as PlayerComponent
// tells it. (As fast as it can be, a film was over before mpv had told of a single place in it.)
class Player
{
public:
  mpv_handle* mpv = mpv_create();
  FilmEnd end;
  QString notice;
  bool ended = false;
  int begun = 0;

  Player()
  {
    for (const auto& [name, value] : {std::pair{"vo", "null"}, {"ao", "null"}, {"speed", "100"}, {"audio-pitch-correction", "no"}, {"config", "no"}, {"terminal", "no"},
                                      {"load-scripts", "no"}, {"idle", "yes"}, {"ytdl", "no"}, {"cache", "yes"}})
      mpv_set_option_string(mpv, name, value);
    mpv_request_log_messages(mpv, "warn");
    mpv_initialize(mpv);
    mpv_observe_property(mpv, 0, "playback-time", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "stream-pos", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "file-size", MPV_FORMAT_INT64);
  }
  ~Player() { mpv_terminate_destroy(mpv); }

  void command(std::initializer_list<const char*> words)
  {
    std::vector<const char*> list(words);
    list.push_back(nullptr);
    mpv_command_async(mpv, 0, list.data());
  }
  void load(const QByteArray& url, const char* mode = "replace")
  {
    if (qstrcmp(mode, "replace") == 0) { ended = false; notice.clear(); }
    end.expect(QUrl(QString::fromLatin1(url)), true);
    command({"loadfile", url.constData(), mode});
  }

  // Until `done` says so, or the time is over.
  bool run(const std::function<bool(const mpv_event*)>& done, int limitMs = 20000)
  {
    QElapsedTimer clock;
    clock.start();
    while (clock.elapsed() < limitMs)
    {
      const mpv_event* event = mpv_wait_event(mpv, 0.05);
      take(event);
      if (event->event_id != MPV_EVENT_NONE && done(event)) return true;
    }
    return false;
  }
  bool runToTheEnd() { return run([this](const mpv_event*) { return ended; }); }

private:
  void take(const mpv_event* event)
  {
    if (event->event_id == MPV_EVENT_START_FILE) { ++begun; ended = false; end.begin(); }
    else if (event->event_id == MPV_EVENT_SEEK) end.jump();
    else if (event->event_id == MPV_EVENT_LOG_MESSAGE)
    {
      const auto* said = static_cast<mpv_event_log_message*>(event->data);
      end.hear(said->prefix, said->text);
    }
    else if (event->event_id == MPV_EVENT_END_FILE)
    {
      ended = true;
      if (static_cast<mpv_event_end_file*>(event->data)->reason != MPV_END_FILE_REASON_EOF) return;
      notice = end.notice();
      if (!notice.isEmpty()) command({"stop"});
    }
    else if (event->event_id == MPV_EVENT_PROPERTY_CHANGE)
    {
      const auto* property = static_cast<mpv_event_property*>(event->data);
      const bool known = property->format != MPV_FORMAT_NONE;
      if (qstrcmp(property->name, "playback-time") == 0 && known) end.setPlace(*static_cast<double*>(property->data));
      if (qstrcmp(property->name, "duration") == 0) end.setLength(known ? *static_cast<double*>(property->data) : 0);
      if (qstrcmp(property->name, "stream-pos") == 0) end.setRead(known ? *static_cast<int64_t*>(property->data) : -1);
      if (qstrcmp(property->name, "file-size") == 0) end.setSize(known ? *static_cast<int64_t*>(property->data) : 0);
    }
  }
};

const QString Tail = QStringLiteral("可能是网络或服务器中断，重新打开可以接着看");
bool restarted(const mpv_event* event) { return event->event_id == MPV_EVENT_PLAYBACK_RESTART; }
}

class TestFilmEnd : public QObject
{
  Q_OBJECT

private slots:
  void rule_data()
  {
    QTest::addColumn<QString>("url");
    QTest::addColumn<bool>("film");
    QTest::addColumn<double>("place");
    QTest::addColumn<double>("length");
    QTest::addColumn<QString>("minutes");
    const QString stream = QStringLiteral("https://media.example/Videos/1/stream.mkv");
    const double unknown = std::numeric_limits<double>::quiet_NaN();
    QTest::newRow("in the middle") << stream << true << 600.0 << 1440.0 << "14";
    QTest::newRow("a minute and a second") << stream << true << 1379.0 << 1440.0 << "1";
    QTest::newRow("a minute") << stream << true << 1380.0 << 1440.0 << "";
    QTest::newRow("at its end") << stream << true << 1440.0 << 1440.0 << "";
    QTest::newRow("behind its end") << stream << true << 1500.0 << 1440.0 << "";
    QTest::newRow("at its start") << stream << true << 0.0 << 1440.0 << "24";
    QTest::newRow("live television has no length") << stream << true << 600.0 << 0.0 << "";
    QTest::newRow("a length nobody knows") << stream << true << 600.0 << unknown << "";
    QTest::newRow("a trailer of a minute") << stream << true << 1.0 << 60.0 << "";
    QTest::newRow("a song, or a film behind a page") << stream << false << 60.0 << 300.0 << "";
    QTest::newRow("a file of this machine") << "file:///D:/film.mkv" << true << 600.0 << 1440.0 << "";
    QTest::newRow("a file of another machine") << "file://nas/films/film.mkv" << true << 600.0 << 1440.0 << "14";
  }
  void rule()
  {
    QFETCH(QString, url);
    QFETCH(bool, film);
    QFETCH(double, place);
    QFETCH(double, length);
    QFETCH(QString, minutes);
    FilmEnd end;
    end.expect(QUrl(url), film);
    end.begin();
    end.setLength(length);
    end.setPlace(place);
    QCOMPARE(end.notice(), minutes.isEmpty() ? QString() : QStringLiteral("视频提前结束了，还剩约 %1 分钟。").arg(minutes) + Tail);
  }

  void aFileShorterThanItSays()
  {
    FilmEnd end;
    end.expect(QUrl(QStringLiteral("https://media.example/film.mkv")), true);
    end.begin();
    end.setLength(7200);
    end.setPlace(3600);
    end.setSize(4'000'000'000);
    end.setRead(3'999'000'000);
    QVERIFY(end.notice().isEmpty());
    end.setRead(2'000'000'000);
    QVERIFY(!end.notice().isEmpty());
    // A playlist of segments: its size is that of the list, and there is no place in it.
    end.setSize(200'000);
    end.setRead(-1);
    QVERIFY(!end.notice().isEmpty());
  }

  void aJumpForgetsThePlace()
  {
    FilmEnd end;
    end.expect(QUrl(QStringLiteral("https://media.example/film.mkv")), true);
    end.begin();
    end.setLength(1440);
    end.setPlace(600);
    end.jump();
    QVERIFY(end.notice().isEmpty());
    end.hear("curl", "Could not connect to server, retrying (#2) from 15000\n");
    end.hear("ffmpeg", "transfer failed: something else\n");
    QVERIFY(end.notice().isEmpty());
    end.hear("curl", "transfer failed: Could not connect to server\n");
    QCOMPARE(end.notice(), QStringLiteral("视频提前结束了，") + Tail);
    QVERIFY(end.report().contains("after a jump"));
    // The next film has nothing of it.
    end.begin();
    QVERIFY(end.notice().isEmpty());
  }

  void aWholeFilm()
  {
    Server server(wave(240, 240), 0);
    Player player;
    player.load(server.url());
    QVERIFY(player.runToTheEnd());
    QCOMPARE(player.notice, QString());
  }

  void theServerGoesAwayInTheMiddle()
  {
    // What the sound has in its buffer counts for a hundred times as much here.
    Server server(wave(240, 240), 130 * Rate);
    Player player;
    player.load(server.url());
    QVERIFY(player.runToTheEnd());
    QCOMPARE(player.notice, QStringLiteral("视频提前结束了，还剩约 2 分钟。") + Tail);
  }

  void aLengthThatIsNotTrue()
  {
    Server server(wave(240, 480), 0);
    Player player;
    player.load(server.url());
    QVERIFY(player.runToTheEnd());
    QCOMPARE(player.notice, QString());
  }

  // The client may hear of the jump and of the end in one go.
  void aJumpToTheLastSeconds()
  {
    for (const bool late : {false, true})
    {
      Server server(wave(1200, 1200), 0);
      Player player;
      player.load(server.url());
      QVERIFY(player.run(restarted));
      player.command({"seek", "1199.5", "absolute"});
      if (late) QThread::msleep(800);
      QVERIFY(player.runToTheEnd());
      QCOMPARE(player.notice, QString());
    }
  }

  void aJumpWhileTheServerIsGone()
  {
    Server server(wave(1200, 1200), 900 * Rate);
    Player player;
    player.load(server.url());
    QVERIFY(player.run(restarted));
    player.command({"seek", "1000", "absolute"});
    QVERIFY(player.runToTheEnd());
    QVERIFY2(player.notice.startsWith(QStringLiteral("视频提前结束了，")) && player.notice.endsWith(Tail), qPrintable(player.notice));
  }

  // mpv would go on with the next file of its own list.
  void nothingFollowsInAListOfMpv()
  {
    Server gone(wave(240, 240), 100 * Rate), there(wave(5, 5), 0);
    Player player;
    player.load(gone.url());
    player.load(there.url("next"), "append");
    QVERIFY(player.runToTheEnd());
    QVERIFY(!player.notice.isEmpty());
    player.run([](const mpv_event*) { return false; }, 1000);
    QVERIFY(player.ended);
    char* idle = mpv_get_property_string(player.mpv, "idle-active");
    QCOMPARE(QByteArray(idle), QByteArray("yes"));
    mpv_free(idle);
    char* count = mpv_get_property_string(player.mpv, "playlist-count");
    QCOMPARE(QByteArray(count), QByteArray("0"));
    mpv_free(count);
    // What the viewer opens then plays.
    const int before = player.begun;
    player.load(there.url());
    QVERIFY(player.run([&](const mpv_event* event) { return player.begun > before && restarted(event); }, 5000));
    QVERIFY(player.runToTheEnd());
    QCOMPARE(player.notice, QString());
  }

  void aFilmInALoop()
  {
    Server server(wave(240, 240), 100 * Rate);
    Player player;
    mpv_set_option_string(player.mpv, "loop-file", "2");
    player.load(server.url());
    int rounds = 0;
    QVERIFY(player.run([&](const mpv_event* event) { rounds += restarted(event); return player.ended; }));
    // mpv goes back to the start by itself and tells of no end before the last round.
    QCOMPARE(rounds, 3);
    QVERIFY(!player.notice.isEmpty());
  }
};

QTEST_GUILESS_MAIN(TestFilmEnd)
#include "test_film_end.moc"

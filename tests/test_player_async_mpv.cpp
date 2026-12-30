#include <QtTest/QtTest>
#include <QTemporaryDir>
#include <QScopeGuard>
#include <QTcpServer>
#include <QTcpSocket>
#include <QThread>
#include <QElapsedTimer>
#include <QFile>
#include <algorithm>
#include <memory>
#include <MpvController>
#include "Paths.h"
#include "core/ProfileManager.h"
#include "settings/SettingsComponent.h"
#include "input/InputComponent.h"
#include "player/PlayerComponent.h"
#include "player/WaitWords.h"
#include "player/MpvConfigManager.h"
#ifdef Q_OS_WIN
#include "player/interpolation/FrameInterpolationController.h"
#include "player/interpolation/MpvPollAccess.h"
#endif
#include "system/LocalMedia.h"

// Answers every HTTP request after a delay from its own thread, like Emby
// extracting an embedded subtitle track on first request.
class SlowSubtitleServer : public QObject
{
  Q_OBJECT
public:
  QAtomicInt requests;
  QAtomicInt answered;

  quint16 listen(int delayMs)
  {
    m_server = new QTcpServer(this);
    if (!m_server->listen(QHostAddress::LocalHost))
      return 0;
    connect(m_server, &QTcpServer::newConnection, this, [this, delayMs] {
      while (auto* socket = m_server->nextPendingConnection())
      {
        connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        auto request = std::make_shared<QByteArray>();
        connect(socket, &QTcpSocket::readyRead, socket, [this, socket, request, delayMs] {
          *request += socket->readAll();
          if (!request->contains("\r\n\r\n") || socket->property("answering").toBool())
            return;
          socket->setProperty("answering", true);
          ++requests;
          QTimer::singleShot(delayMs, socket, [this, socket] {
            const QByteArray body = "1\n00:00:00,000 --> 00:01:00,000\nslow subtitle\n\n";
            socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/x-subrip\r\nContent-Length: " +
                          QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
            socket->disconnectFromHost();
            ++answered;
          });
        });
      }
    });
    return m_server->serverPort();
  }
  void close() { m_server->close(); }

private:
  QTcpServer* m_server = nullptr;
};

namespace {
QStringList* g_messages = nullptr;
QtMessageHandler g_previousHandler = nullptr;

void captureMessage(QtMsgType type, const QMessageLogContext& context, const QString& message)
{
  if (g_messages)
    g_messages->append(message);
  if (g_previousHandler)
    g_previousHandler(type, context, message);
}
}

class TestPlayerAsyncMpv : public QObject
{
  Q_OBJECT
  QTemporaryDir profile;
  QString media;

  struct Mpv {
    QObject owner;
    MpvController* controller = nullptr;
    PlayerComponent player;
    Mpv()
    {
      controller = new MpvController(&owner);
      controller->init();
      player.setMpvController(controller);
      // The Render API path forces vo=libmpv, which needs a Qt scene.
      player.setNativeVideoOutput(true);
      player.initializeMpv();
      controller->setProperty("vo", "null");
      controller->setProperty("ao", "null");
      controller->setProperty("audio", "no");
    }
    ~Mpv()
    {
      mpv_set_wakeup_callback(controller->mpv(), nullptr, nullptr);
      mpv_terminate_destroy(controller->mpv());
    }
  };

  // Track of the external file at url, or an empty map.
  static QVariantMap externalTrack(MpvController* controller, const QString& url)
  {
    for (const QVariant& track : controller->getProperty("track-list").toList())
      if (track.toMap().value("external-filename").toString() == url)
        return track.toMap();
    return {};
  }

private slots:
  void initTestCase()
  {
    QVERIFY(profile.isValid());
    Paths::setConfigDir(profile.path());
    Paths::setCacheDir(profile.filePath("cache"));
    ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Async mpv fixture"));
    QVERIFY(SettingsComponent::Get().componentInitialize());
    // Leave this machine's display mode alone.
    SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO, "hdr.auto_switch", false);
    SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO, "refreshrate.auto_switch", false);
    QVERIFY(InputComponent::Get().componentInitialize());
    QVERIFY(MpvConfigManager::prepare());

    // Ten seconds of 64x36 raw video; libavformat reads Y4M without a codec.
    media = profile.filePath("fixture.y4m");
    QFile file(media);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("YUV4MPEG2 W64 H36 F25:1 Ip A1:1 C420jpeg\n");
    const QByteArray frame(64 * 36 * 3 / 2, char(0x80));
    for (int i = 0; i < 250; ++i)
      file.write(QByteArray("FRAME\n") + frame);
  }

  // A slow external subtitle holds the item in on_preloaded, never the GUI
  // thread. Report: Emby answered Stream.ass after 8 s; the window froze.
  void externalSubtitleKeepsGuiResponsive()
  {
    QThread serverThread;
    auto* server = new SlowSubtitleServer;
    server->moveToThread(&serverThread);
    connect(&serverThread, &QThread::finished, server, &QObject::deleteLater);
    serverThread.start();
    const auto stopServer = qScopeGuard([&] { serverThread.quit(); serverThread.wait(); });
    quint16 port = 0;
    QMetaObject::invokeMethod(server, [&] { port = server->listen(1500); }, Qt::BlockingQueuedConnection);
    QVERIFY(port);
    const QString subtitle = QStringLiteral("http://127.0.0.1:%1/Subtitles/2/0/Stream.srt").arg(port);

    Mpv mpv;
    mpv.player.m_subtitleWaitMs = 5000;
    QElapsedTimer clock;
    qint64 last = 0, longestGap = 0;
    bool playedBeforeSubtitle = false;
    QTimer probe;
    connect(&probe, &QTimer::timeout, this, [&] {
      const qint64 now = clock.elapsed();
      longestGap = qMax(longestGap, now - last);
      last = now;
      if (server->answered.loadRelaxed() == 0 &&
          mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>())
        playedBeforeSubtitle = true;
    });
    clock.start();
    probe.start(20);
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(),
                            QStringLiteral("#,") + subtitle));
    QTRY_COMPARE_WITH_TIMEOUT(mpv.controller->getProperty("current-tracks/sub/external-filename").toString(),
                              subtitle, 15000);
    probe.stop();
    // A stall that ends with the subtitle selected leaves QTRY before the
    // next probe tick.
    longestGap = qMax(longestGap, clock.elapsed() - last);
    QCOMPARE(server->requests.loadRelaxed() >= 1, true);
    QVERIFY2(longestGap < 700, qPrintable(QStringLiteral("GUI thread stalled %1 ms").arg(longestGap)));
    QVERIFY2(!playedBeforeSubtitle, "the item started before its selected subtitle was loaded");
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(),
                             5000);
    QVERIFY(mpv.player.m_pendingStreamAdds.isEmpty());

    // A newer choice made while the server is still answering wins.
    const QString late = QStringLiteral("http://127.0.0.1:%1/Subtitles/3/0/Stream.srt").arg(port);
    const int answeredBefore = server->answered.loadRelaxed();
    mpv.player.setSubtitleStream(QStringLiteral("#,") + late);
    mpv.player.setSubtitleStream(-1);
    QTRY_VERIFY_WITH_TIMEOUT(!externalTrack(mpv.controller, late).isEmpty(), 15000);
    QVERIFY(server->answered.loadRelaxed() > answeredBefore);
    QTRY_VERIFY(mpv.player.m_pendingStreamAdds.isEmpty());
    QTest::qWait(200);
    QVERIFY(!externalTrack(mpv.controller, late).value("selected").toBool());
    QVERIFY(mpv.controller->getProperty("current-tracks/sub/id").metaType() ==
            QMetaType::fromType<ErrorReturn>());
  }

  // Issue 61: with subtitles off at the start, mpv has opened none of the
  // server's files, so a menu made from its track list was empty. The player's
  // menus are told of them, and a choice there goes to the page.
  void theMenusKnowTheServersSubtitleFiles()
  {
    QThread serverThread;
    auto* server = new SlowSubtitleServer;
    server->moveToThread(&serverThread);
    connect(&serverThread, &QThread::finished, server, &QObject::deleteLater);
    serverThread.start();
    const auto stopServer = qScopeGuard([&] { serverThread.quit(); serverThread.wait(); });
    quint16 port = 0;
    QMetaObject::invokeMethod(server, [&] { port = server->listen(50); }, Qt::BlockingQueuedConnection);
    QVERIFY(port);
    const auto address = [port](int index) {
      return QStringLiteral("http://127.0.0.1:%1/Subtitles/%2/0/Stream.srt").arg(port).arg(index);
    };
    const QVariantList files{
      QVariantMap{{"index", 2}, {"title", QStringLiteral("简体中文 (SRT)")}, {"language", "chi"}, {"url", address(2) + "?api_key=SECRET"}},
      QVariantMap{{"index", 3}, {"title", "English"}, {"language", "eng"}, {"url", address(3)}},
      QVariantMap{{"title", "no number"}, {"url", address(4)}}, QVariantMap{{"index", 5}, {"title", "no address"}}};

    Mpv mpv;
    // The page's part: the choice comes back as a stream of its playback manager.
    QSignalSpy asked(&mpv.player, &PlayerComponent::subtitleStreamRequested);
    connect(&mpv.player, &PlayerComponent::subtitleStreamRequested, this, [&](int index) {
      mpv.player.setSubtitleStream(QStringLiteral("#,") + address(index) + "?api_key=SECRET");
    });
    const auto published = [&] { return mpv.controller->getProperty("user-data/tigerest/subtitle-files").toList(); };
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}},
                            {{"media", QVariantMap{{"subtitleFiles", files}}}}, QVariant(), -1));
    QCOMPARE(int(published().size()), 2);
    QCOMPARE(published()[0].toMap(), (QVariantMap{{"index", qint64(2)}, {"title", QStringLiteral("简体中文 (SRT)")},
                                                  {"lang", "chi"}, {"file", address(2)}}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(), 5000);
    QCOMPARE(server->requests.loadRelaxed(), 0);

    // Not in the list: a menu that outlived its item, and what is no number.
    for (const char* wrong : {"7", "-1", "x", ""})
      mpv.controller->command(QStringList{"script-message", "tigerest-subtitle-file", QString::fromLatin1(wrong)});
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    const auto told = [&](const char* words) {
      return std::any_of(messages.cbegin(), messages.cend(), [&](const QString& message) { return message.contains(QLatin1String(words)); });
    };
    mpv.controller->command(QStringList{"script-message", "tigerest-subtitle-file", "2"});
    QTRY_VERIFY_WITH_TIMEOUT(!externalTrack(mpv.controller, address(2)).isEmpty(), 5000);
    QTRY_VERIFY(externalTrack(mpv.controller, address(2)).value("selected").toBool());
    QCOMPARE(asked.size(), 1);
    QCOMPARE(asked[0][0].toInt(), 2);
    // Under the server's name, where mpv would say "Stream.srt".
    QCOMPARE(externalTrack(mpv.controller, address(2)).value("title").toString(), QStringLiteral("简体中文 (SRT)"));
    QCOMPARE(externalTrack(mpv.controller, address(2)).value("lang").toString(), QStringLiteral("chi"));
    QTRY_VERIFY(told("Chosen external subtitle stream loaded"));

    // Off and on again needs neither the server nor a second copy.
    const int requests = server->requests.loadRelaxed();
    mpv.player.setSubtitleStream(-1);
    QTRY_VERIFY(!externalTrack(mpv.controller, address(2)).value("selected").toBool());
    mpv.controller->command(QStringList{"script-message", "tigerest-subtitle-file", "2"});
    QTRY_VERIFY(externalTrack(mpv.controller, address(2)).value("selected").toBool());
    QCOMPARE(server->requests.loadRelaxed(), requests);

    // A server that does not answer: the menu is closed by now, so it is said.
    QMetaObject::invokeMethod(server, [&] { server->close(); }, Qt::BlockingQueuedConnection);
    mpv.controller->command(QStringList{"script-message", "tigerest-subtitle-file", "3"});
    QTRY_VERIFY_WITH_TIMEOUT(told("Chosen external subtitle stream failed"), 10000);
    QVERIFY(externalTrack(mpv.controller, address(3)).isEmpty());

    // The next item has none; neither has a file of this computer.
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {{"localPlayback", true}}, QVariant(), -1));
    QVERIFY(published().isEmpty());
    asked.clear();
    mpv.controller->command(QStringList{"script-message", "tigerest-subtitle-file", "2"});
    QTest::qWait(200);
    QCOMPARE(asked.size(), 0);
  }

  // The hook is not held for ever. Report: Emby had not answered the subtitle
  // of a 24 GB film after 73 s, so the item never started and the startup
  // watchdog stopped it at 75 s, twice. The item starts without the track and
  // takes it when the server answers.
  void slowExternalSubtitleDoesNotHoldTheStart()
  {
    QThread serverThread;
    auto* server = new SlowSubtitleServer;
    server->moveToThread(&serverThread);
    connect(&serverThread, &QThread::finished, server, &QObject::deleteLater);
    serverThread.start();
    const auto stopServer = qScopeGuard([&] { serverThread.quit(); serverThread.wait(); });
    quint16 port = 0;
    QMetaObject::invokeMethod(server, [&] { port = server->listen(4000); }, Qt::BlockingQueuedConnection);
    QVERIFY(port);
    const QString subtitle = QStringLiteral("http://127.0.0.1:%1/Subtitles/7/0/Stream.srt").arg(port);

    Mpv mpv;
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(),
                            QStringLiteral("#,") + subtitle));
    // Playing while the server is still working on the subtitle: a second is all it gets.
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(),
                             2500);
    QTRY_VERIFY_WITH_TIMEOUT(messages.join('\n').contains(WaitWords::subtitleComes()), 1000);
    QCOMPARE(server->answered.loadRelaxed(), 0);
    QCOMPARE(server->requests.loadRelaxed(), 1);
    QVERIFY(mpv.controller->getProperty("current-tracks/sub/id").metaType() ==
            QMetaType::fromType<ErrorReturn>());
    QCOMPARE(int(mpv.player.m_pendingStreamAdds.size()), 1);
    QVERIFY(std::any_of(messages.cbegin(), messages.cend(), [](const QString& message) {
      return message.contains("starting playback without them");
    }));
    QVERIFY(std::any_of(mpv.player.m_pendingStreamAdds.cbegin(), mpv.player.m_pendingStreamAdds.cend(),
                        [](const auto& add) { return add.late && add.told; }));

    // The same request is answered later and its track is selected.
    QTRY_COMPARE_WITH_TIMEOUT(mpv.controller->getProperty("current-tracks/sub/external-filename").toString(),
                              subtitle, 15000);
    QCOMPARE(server->requests.loadRelaxed(), 1);
    QVERIFY(mpv.player.m_pendingStreamAdds.isEmpty());
    QVERIFY(std::any_of(messages.cbegin(), messages.cend(), [](const QString& message) {
      return message.contains("Late external subtitle stream loaded");
    }));
    QVERIFY(mpv.controller->getProperty("time-pos").toDouble() > 0.0);

    // A late answer for an item that has ended selects nothing in the next one.
    const QString stale = QStringLiteral("http://127.0.0.1:%1/Subtitles/8/0/Stream.srt").arg(port);
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(),
                            QStringLiteral("#,") + stale));
    QTRY_COMPARE_WITH_TIMEOUT(int(mpv.player.m_pendingStreamAdds.size()), 1, 5000);
    QTRY_VERIFY_WITH_TIMEOUT(std::any_of(mpv.player.m_pendingStreamAdds.cbegin(), mpv.player.m_pendingStreamAdds.cend(),
                                         [](const auto& add) { return add.late; }), 2500);
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pendingStreamAdds.isEmpty(), 15000);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(),
                             5000);
    QTest::qWait(200);
    QVERIFY(mpv.controller->getProperty("current-tracks/sub/id").metaType() ==
            QMetaType::fromType<ErrorReturn>());

    // Stopping aborts the fetch; that is not reported as a subtitle that failed.
    const QString stopped = QStringLiteral("http://127.0.0.1:%1/Subtitles/9/0/Stream.srt").arg(port);
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(),
                            QStringLiteral("#,") + stopped));
    QTRY_VERIFY_WITH_TIMEOUT(std::any_of(mpv.player.m_pendingStreamAdds.cbegin(), mpv.player.m_pendingStreamAdds.cend(),
                                         [](const auto& add) { return add.late; }), 5000);
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pendingStreamAdds.isEmpty(), 15000);
    QTest::qWait(200);
    QVERIFY(std::none_of(messages.cbegin(), messages.cend(), [](const QString& message) {
      return message.contains("Late external subtitle stream failed");
    }));
  }

  // The film starts without a subtitle that the server does not have, and the
  // viewer hears of it with the first picture.
  void aMissingExternalSubtitleIsTold()
  {
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    connect(&server, &QTcpServer::newConnection, this, [&server] {
      while (auto* socket = server.nextPendingConnection())
        connect(socket, &QTcpSocket::readyRead, socket, [socket] {
          socket->readAll();
          socket->write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
          socket->disconnectFromHost();
        });
    });
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    Mpv mpv;
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(),
                            QStringLiteral("#,http://127.0.0.1:%1/Subtitles/2/0/Stream.srt").arg(server.serverPort())));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(), 5000);
    QTRY_COMPARE_WITH_TIMEOUT(messages.join('\n').count(QStringLiteral("字幕加载失败，可以在菜单里重新选择")), 1, 2000);
    QVERIFY(mpv.player.m_pendingStreamAdds.isEmpty());
  }

  // Between the click and the first picture: what is told, and when it ends.
  void theStartIsTold()
  {
    QFile film(media);
    QVERIFY(film.open(QIODevice::ReadOnly));
    const QByteArray body = film.readAll();
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    int delay = 3500;
    connect(&server, &QTcpServer::newConnection, this, [&] {
      while (auto* socket = server.nextPendingConnection())
        connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
          if (!socket->readAll().contains("\r\n\r\n"))
            return;
          QTimer::singleShot(delay, socket, [&, socket] {
            socket->write("HTTP/1.1 200 OK\r\nContent-Type: video/x-yuv4mpeg\r\nContent-Length: " + QByteArray::number(body.size()) +
                          "\r\nConnection: close\r\n\r\n" + body);
          });
        });
    });
    const QString url = QStringLiteral("http://127.0.0.1:%1/Videos/1/stream.y4m").arg(server.serverPort());

    Mpv mpv;
    QElapsedTimer clock;
    struct Told { qint64 at; QString title, detail; };
    QList<Told> told;
    connect(&mpv.player, &PlayerComponent::startSignChanged, this,
            [&](const QVariantMap& said) { told.append({clock.elapsed(), said["title"].toString(), said["detail"].toString()}); });
    const auto playing = [&] { return mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(); };

    clock.start();
    mpv.player.expectPlayback(true);
    QTRY_COMPARE_WITH_TIMEOUT(int(told.size()), 1, 2000);
    QVERIFY(WaitWords::opening().contains(told[0].title));
    QVERIFY2(told[0].at >= 380, qPrintable(QString::number(told[0].at)));
    QVERIFY(told[0].detail.isEmpty());
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_COMPARE_WITH_TIMEOUT(int(told.size()), 2, 5000);
    QCOMPARE(told[1].title, told[0].title);
    QCOMPARE(told[1].detail, WaitWords::server());
    QVERIFY2(told[1].at >= 2950, qPrintable(QString::number(told[1].at)));
    QVERIFY(!playing());
    QTRY_VERIFY_WITH_TIMEOUT(told.last().title.isEmpty(), 5000);
    QTRY_VERIFY_WITH_TIMEOUT(playing(), 1000);
    QVERIFY(!mpv.player.leaveStart());
    const int before = int(told.size());

    // The next film is asked for while this one plays, which goes on until its end.
    mpv.player.expectPlayback(true);
    QTest::qWait(600);
    QCOMPARE(int(told.size()), before);
    mpv.player.stop();
    QTRY_COMPARE_WITH_TIMEOUT(int(told.size()), before + 1, 3000);
    QVERIFY(!told.last().title.isEmpty());
    // It comes to nothing.
    mpv.player.expectPlayback(false);
    QCOMPARE(int(told.size()), before + 2);
    QVERIFY(told.last().title.isEmpty());

    // Leaving the wait is a stop of the viewer's.
    QSignalSpy canceled(&mpv.player, &PlayerComponent::canceled);
    delay = 60000;
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_COMPARE_WITH_TIMEOUT(int(told.size()), before + 3, 2000);
    QVERIFY(mpv.player.leaveStart());
    QVERIFY(told.last().title.isEmpty());
    QTRY_COMPARE_WITH_TIMEOUT(int(canceled.count()), 1, 3000);

    // An error ends it too, and a start that is quick enough shows nothing, nor does a video behind the page.
    server.close();
    QSignalSpy failed(&mpv.player, &PlayerComponent::error);
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(failed.count() >= 1, 10000);
    QTRY_VERIFY_WITH_TIMEOUT(told.last().title.isEmpty(), 1000);
    QCOMPARE(mpv.player.m_startSign->stage(), StartSign::Stage::None);
    const int quiet = int(told.size());
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(playing(), 3000);
    QTest::qWait(500);
    QCOMPARE(int(told.size()), quiet);
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, {{"background", true}}, QVariant(), -1));
    QCOMPARE(mpv.player.m_startSign->stage(), StartSign::Stage::None);
  }

  // Where mpv keeps its window the page's sign is covered: mpv has to take these.
  void mpvDrawsTheStartSign()
  {
    Mpv mpv;
    for (const QString& title : {WaitWords::opening().first(), QString()})
      for (const QString& detail : {WaitWords::reading(), QString()})
      {
        const QVariant answer = mpv.controller->command(StartSign::overlay({0, title, QStringLiteral("2.0 MB/s"), detail}, 3));
        QVERIFY2(answer.metaType() != QMetaType::fromType<ErrorReturn>(), qPrintable(title + detail));
      }
    // Over a film the mouse's Back is mpv's and does nothing: it is not named.
    const QString drawn = StartSign::overlay({0, WaitWords::opening().first(), QString(), WaitWords::reading()}, 3).at(3);
    QVERIFY(drawn.contains(WaitWords::leaveVideo()) && !drawn.contains(WaitWords::leavePage()));
  }

  // Neither RIFE nor frame generation begins by itself on a 4K picture; its
  // viewer is told once how to have it. The film after it is as ever.
  void aLargePictureIsNotInterpolated()
  {
#ifdef Q_OS_WIN
    const QString large = profile.filePath("large.y4m");
    {
      QFile file(large);
      QVERIFY(file.open(QIODevice::WriteOnly));
      file.write("YUV4MPEG2 W3840 H2160 F2:1 Ip A1:1 Cmono\n");
      const QByteArray frame(3840 * 2160, char(0x40));
      for (int i = 0; i < 4; ++i)
        file.write(QByteArray("FRAME\n") + frame);
    }
    const auto remove = qScopeGuard([&] { QFile::remove(large); });
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    auto& settings = SettingsComponent::Get();
    const auto put = qScopeGuard([&] {
      settings.setValue(SETTINGS_SECTION_VIDEO, "aiRife", false);
      settings.setValue(SETTINGS_SECTION_VIDEO, "aiRife4k", false);
    });
    settings.setValue(SETTINGS_SECTION_VIDEO, "aiRife", true);
    QCOMPARE(settings.value(SETTINGS_SECTION_VIDEO, "aiRife4k").toBool(), false);

    Mpv mpv;
    const auto count = [&] { return messages.join('\n').count(QStringLiteral("4K 视频也用 RIFE 补帧")); };
    const auto play = [&](const QString& file, const QString& id, const QVariantMap& known) {
      QVariantMap metadata = known;
      metadata["metadata"] = QVariantMap{{"Id", id}};
      if (!mpv.player.load(QUrl::fromLocalFile(file).toString(), {{"autoplay", true}}, metadata, QVariant(), -1))
        return false;
      return QTest::qWaitFor([&] { return mpv.player.m_inPlayback && !mpv.player.m_replacementPending &&
                                          mpv.player.m_nativeVideoReady && !mpv.player.m_pictureUnchecked; }, 15000);
    };
    const QVariantMap known{{"videoWidth", 3840}, {"videoHeight", 2160}};

    // The server knew the size: RIFE does not even prepare.
    QVERIFY(play(large, "a", known));
    QCOMPARE(mpv.player.m_rife->state(), rife::State::Off);
    QVERIFY(mpv.player.m_largePicture);
    QTRY_COMPARE_WITH_TIMEOUT(count(), 1, 2000);
    // The same film again (another quality of it): said once.
    QVERIFY(play(large, "a", known));
    QTest::qWait(400);
    QCOMPARE(count(), 1);
    // The next one is asked again, whether it has 4K ...
    QVERIFY(play(media, "b", {{"videoWidth", 64}, {"videoHeight", 36}}));
    QVERIFY(mpv.player.m_rife->state() != rife::State::Off);
    QVERIFY(!mpv.player.m_largePicture);
    QCOMPARE(count(), 1);
    // ... or not, or only mpv sees how large it is: then RIFE gives it back.
    QVERIFY(play(large, "c", {}));
    QTRY_COMPARE_WITH_TIMEOUT(count(), 2, 2000);
    QTRY_VERIFY(!mpv.player.m_rifeStartup.waiting());
    QCOMPARE(mpv.player.m_rife->state(), rife::State::Bypassed);
    QVERIFY(!mpv.player.m_rife->ownsFilter());

    // Asked for in the settings, a 4K film is RIFE's as every other one.
    settings.setValue(SETTINGS_SECTION_VIDEO, "aiRife4k", true);
    QVERIFY(play(large, "d", known));
    QVERIFY(mpv.player.m_rife->state() != rife::State::Off);
    QTest::qWait(400);
    QCOMPARE(count(), 2);
#else
    QSKIP("the Mac's filters take no picture above 1080p");
#endif
  }

  // A picture that falls behind the sound loses its frame generation and goes
  // on. The filter here is a stand-in; so is the sound that runs ahead.
  void slowFrameGenerationIsTakenOut()
  {
#ifdef Q_OS_WIN
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    Mpv mpv;
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_nativeVideoReady, 3000);
    mpv.controller->command(QStringList{"vf", "add", "@tigerest-vfg:format"});
    const auto filters = [&] { return mpv.controller->getProperty("vf").toList().size(); };
    QCOMPARE(filters(), 1);
    mpv.player.m_proVfgMode = 2;
    mpv.player.m_proVfgEffectiveFactor = 2.5;
    double rate = 1;
    QTimer sound;
    connect(&sound, &QTimer::timeout, this, [&] {
      const double picture = mpv.player.m_rifeAccess->value("playback-time").toDouble();
      mpv.player.m_rifeAccess->observe("audio-pts", picture * rate);
    });
    sound.start(20);
    // In step: nothing happens, for as long as it takes to look.
    QTest::qWait(7000);
    QCOMPARE(mpv.player.m_proVfgMode, 2);
    rate = 1.5;
    QTRY_COMPARE_WITH_TIMEOUT(mpv.player.m_proVfgMode, -1, 3000);
    QTRY_COMPARE_WITH_TIMEOUT(filters(), 0, 1000);
    QTRY_COMPARE_WITH_TIMEOUT(mpv.controller->getProperty("user-data/tigerest/vfg").toMap().value("mode").toInt(), -1, 1000);
    QVERIFY(messages.join('\n').contains("Frame generation does not keep up"));
    QVERIFY(mpv.player.m_inPlayback);
#else
    QSKIP("NVIDIA frame generation is for Windows");
#endif
  }

  // mpv takes the filter in and finds out with the next picture that its script cannot run. The viewer, who was told that
  // it is on, is told that too, in professional mode by the page.
  void frameGenerationThatFailsIsTold()
  {
#ifdef Q_OS_WIN
    Mpv mpv;
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_nativeVideoReady, 3000);
    QSignalSpy failed(&mpv.player, &PlayerComponent::proSetFailed);
    const auto filters = [&] { return mpv.controller->getProperty("vf").toList().size(); };
    const QString script = profile.filePath("broken.vpy");
    QFile file(script);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.write("raise RuntimeError('no effect here')\n");
    file.close();
    mpv.player.m_proVfgMode = 1;
    const QVariant taken = mpv.controller->command(QStringList{"vf", "add", "@tigerest-vfg:vapoursynth=file=%" + QString::number(script.toUtf8().size()) + "%" + script});
    QVERIFY(taken.metaType() != QMetaType::fromType<ErrorReturn>());
    QTRY_COMPARE_WITH_TIMEOUT(mpv.player.m_proVfgMode, -1, 3000);
    QCOMPARE(int(failed.count()), 1);
    QCOMPARE(failed.at(0).at(0).toString(), QStringLiteral("vfg"));
    QTRY_COMPARE_WITH_TIMEOUT(int(filters()), 0, 1000);
    QVERIFY(mpv.player.m_inPlayback);

    // Refused at once: the answer comes with the command.
    mpv.player.m_proVfgMode = 1;
    const uint64_t reply = 0x58000000 | 1;
    mpv.player.m_proRequests.insert(reply, QStringLiteral("vfg"));
    mpv.controller->commandAsync(QStringList{"vf", "add", "@tigerest-vfg:nosuchfilter"}, int(reply));
    QTRY_COMPARE_WITH_TIMEOUT(mpv.player.m_proVfgMode, -1, 3000);
    QCOMPARE(int(failed.count()), 2);
#else
    QSKIP("NVIDIA frame generation is for Windows");
#endif
  }

  // A seek is over between two looks of the timer. In a film without sound the
  // clock then says that the picture is as far behind as the seek went back.
  void aQuickSeekIsNoLag()
  {
#ifdef Q_OS_WIN
    Mpv mpv;
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_nativeVideoReady, 3000);
    mpv.player.m_proVfgMode = 2;
    for (int i = 0; i < 2; ++i)
    {
      QTest::qWait(6600);
      mpv.controller->command(QStringList{"seek", "0", "absolute+exact"});
      QTest::qWait(1700);
      QCOMPARE(mpv.player.m_proVfgMode, 2);
    }
    mpv.player.m_proVfgMode = -1;
#else
    QSKIP("NVIDIA frame generation is for Windows");
#endif
  }

  // The theme song of a page covers nothing: the film that is asked for
  // meanwhile is told of like any other, in one piece until its picture.
  void theStartIsToldWhileASongPlays()
  {
    const QString song = profile.filePath("song.wav");
    {
      QFile file(song);
      QVERIFY(file.open(QIODevice::WriteOnly));
      const QByteArray samples(16000 * 10, char(0));
      QDataStream out(&file);
      out.setByteOrder(QDataStream::LittleEndian);
      out.writeRawData("RIFF", 4); out << quint32(36 + samples.size());
      out.writeRawData("WAVEfmt ", 8); out << quint32(16) << quint16(1) << quint16(1) << quint32(8000) << quint32(16000) << quint16(2) << quint16(16);
      out.writeRawData("data", 4); out << quint32(samples.size());
      out.writeRawData(samples.constData(), int(samples.size()));
    }
    Mpv mpv;
    QStringList titles;
    connect(&mpv.player, &PlayerComponent::startSignChanged, this, [&](const QVariantMap& said) { titles.append(said["title"].toString()); });
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(song).toString(), {{"autoplay", true}}, {{"type", "music"}}, 1, -1));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_nativeVideoReady, 3000);
    QCOMPARE(mpv.player.m_startSign->stage(), StartSign::Stage::None);
    mpv.player.expectPlayback(true);
    QTRY_COMPARE_WITH_TIMEOUT(int(titles.size()), 1, 1000);
    QVERIFY(WaitWords::opening().contains(titles.first()));
    // The page ends the song once it knows what to play.
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QTest::qWait(600);
    QCOMPARE(int(titles.size()), 1);
    QVERIFY(mpv.player.load(QUrl::fromLocalFile(media).toString(), {{"autoplay", true}}, {}, QVariant(), -1));
    QTRY_COMPARE_WITH_TIMEOUT(titles.last(), QString(), 3000);
    QCOMPARE(int(titles.size()), 2);
  }

  // A load that fails at once can put START_FILE and END_FILE in one event
  // batch, so the state goes from error to error. Report: a cached DNS failure
  // 1 ms after the start; the retry sat on the spinner until the startup
  // watchdog gave up. Whether both events share a batch is a race between mpv
  // and the GUI thread, so the batch is delivered directly.
  // \\server\share\film.mkv, as "open local video" and a drop on the window give it.
  void aFileOnAShareIsOpened()
  {
#ifdef Q_OS_WIN
    const QString native = QDir::toNativeSeparators(media);
    const QString share = QStringLiteral("\\\\localhost\\%1$%2").arg(native.at(0)).arg(native.mid(2));
    if (!QFile::exists(share))
      QSKIP("this computer does not share its drives with itself");
    Mpv mpv;
    QVERIFY(mpv.player.load(LocalMedia::playlist({share})[0].toMap()["url"].toString(), {{"autoplay", true}}, {{"localPlayback", true}}, {}, {}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.controller->getProperty("time-pos").metaType() == QMetaType::fromType<double>(), 10000);
    QCOMPARE(mpv.controller->getProperty("path").toString(), share);
#else
    QSKIP("shares have a path of their own everywhere else");
#endif
  }
  void failureInOneEventBatchIsReported()
  {
    Mpv mpv;
    QSignalSpy errors(&mpv.player, &PlayerComponent::error);
    mpv_event_start_file started{};
    mpv_event_end_file ended{};
    ended.reason = MPV_END_FILE_REASON_ERROR;
    ended.error = MPV_ERROR_LOADING_FAILED;
    mpv_event start{}, end{};
    start.event_id = MPV_EVENT_START_FILE;
    start.data = &started;
    end.event_id = MPV_EVENT_END_FILE;
    end.data = &ended;
    for (int failures = 1; failures <= 3; ++failures)
    {
      mpv.player.handleMpvEvent(&start);
      mpv.player.handleMpvEvent(&end);
      mpv.player.updatePlaybackState();
      QCOMPARE(errors.count(), failures);
    }
    // A second state update for the same END_FILE stays quiet.
    mpv.player.updatePlaybackState();
    QCOMPARE(errors.count(), 3);
  }

  // mpv only says "loading failed"; what went wrong stands in the log of its
  // network stream. The web page chooses its words and its button by it.
  void failureNamesItsCause()
  {
    Mpv mpv;
    QSignalSpy errors(&mpv.player, &PlayerComponent::error);
    mpv_event_start_file started{};
    mpv_event_end_file ended{};
    ended.reason = MPV_END_FILE_REASON_ERROR;
    ended.error = MPV_ERROR_LOADING_FAILED;
    mpv_event_log_message line{};
    line.prefix = "curl";
    line.level = "error";
    line.text = "HTTP error 404\n";
    line.log_level = MPV_LOG_LEVEL_ERROR;
    mpv_event start{}, log{}, end{};
    start.event_id = MPV_EVENT_START_FILE;
    start.data = &started;
    log.event_id = MPV_EVENT_LOG_MESSAGE;
    log.data = &line;
    end.event_id = MPV_EVENT_END_FILE;
    end.data = &ended;
    const auto fail = [&](const QList<mpv_event*>& batch) {
      for (mpv_event* event : batch)
        mpv.player.handleMpvEvent(event);
      mpv.player.updatePlaybackState();
      return errors.isEmpty() ? QStringLiteral("no error at all") : errors.takeLast().at(0).toString();
    };
    QCOMPARE(fail({&start, &log, &end}), QStringLiteral("loading failed: HTTP error 404"));
    // It belongs to that file only.
    QCOMPARE(fail({&start, &end}), QStringLiteral("loading failed"));
    mpv.player.handleMpvEvent(&log);
    QCOMPARE(fail({&start, &end}), QStringLiteral("loading failed"));
    // And only where mpv has nothing better to say.
    ended.error = MPV_ERROR_UNKNOWN_FORMAT;
    QCOMPARE(fail({&start, &log, &end}), QString::fromUtf8(mpv_error_string(MPV_ERROR_UNKNOWN_FORMAT)));
  }

  // Each profile option can make a paused VO recompile its shaders; the
  // GUI thread queues them instead of waiting. Report: 5.6 s freeze.
  void qualityProfileIsQueued()
  {
    const QString user = MpvConfigManager::defaultUser() + QStringLiteral(
        "\n[tigerest-async-a]\nprofile-desc=异步档位 A\ndeband=yes\ndeband-iterations=3\n"
        "glsl-shader=~~/shaders/async-a.glsl\nglsl-shader=~~/shaders/async-b.glsl\n"
        "\n[tigerest-async-b]\nprofile-desc=异步档位 B\ndeband=no\ndeband-iterations=1\n"
        "\n[tigerest-async-bad]\nprofile-desc=异步档位 C\ndeband-iterations=many\n");
    QVERIFY(MpvConfigManager::saveUser(user).ok);

    Mpv mpv;
    QTRY_VERIFY(mpv.player.m_profileRequests.isEmpty());
    QVERIFY(mpv.player.applyQualityProfile("tigerest-async-a", true));
    // Returned before mpv answered: the replies wait for this thread's loop.
    QVERIFY(!mpv.player.m_profileRequests.isEmpty());
    QTRY_VERIFY(mpv.player.m_profileRequests.isEmpty());
    QVERIFY(mpv.player.m_profileApplications.isEmpty());
    QCOMPARE(mpv.controller->getProperty("deband").toBool(), true);
    QCOMPARE(mpv.controller->getProperty("deband-iterations").toInt(), 3);
    QCOMPARE(mpv.controller->getProperty("glsl-shaders").toList().size(), 2);
    QCOMPARE(mpv.controller->getProperty("user-data/profile_menu/current").toString(),
             QStringLiteral("tigerest-async-a"));

    // Requests run in order: the last switch decides the result.
    QVERIFY(mpv.player.applyQualityProfile("tigerest-async-a", false));
    QVERIFY(mpv.player.applyQualityProfile("tigerest-async-b", false));
    QTRY_VERIFY(mpv.player.m_profileRequests.isEmpty());
    QCOMPARE(mpv.controller->getProperty("deband").toBool(), false);
    QCOMPARE(mpv.controller->getProperty("deband-iterations").toInt(), 1);
    QCOMPARE(mpv.controller->getProperty("glsl-shaders").toList().size(), 0);

    // A rejected option is still reported once mpv has answered.
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    QVERIFY(mpv.player.applyQualityProfile("tigerest-async-bad", false));
    QTRY_VERIFY(mpv.player.m_profileRequests.isEmpty());
    bool rejected = false;
    for (const QString& message : messages)
      rejected = rejected || (message.contains("options were rejected") && message.contains("deband-iterations"));
    QVERIFY2(rejected, qPrintable(messages.join('\n')));
  }

  // The preset without filters is what mpv does by itself but for what its section says, also after another one:
  // nothing of the shared base or of mpv's high-quality profile stays. And that one comes back as it was.
  void thePresetWithoutFiltersLeavesNothingBehind()
  {
    QVERIFY(MpvConfigManager::saveUser(MpvConfigManager::defaultUser()).ok);
    Mpv mpv;
    const QStringList keys{"scale", "cscale", "dscale", "scale-antiring", "cscale-antiring", "sigmoid-upscaling", "linear-downscaling",
                           "correct-downscaling", "deband", "deband-iterations", "deband-threshold", "deband-range", "deband-grain",
                           "hdr-compute-peak", "hdr-peak-percentile", "hdr-contrast-recovery", "tone-mapping", "gamut-mapping-mode",
                           "target-colorspace-hint", "dither-depth", "blend-subtitles", "interpolation"};
    const auto use = [&](const char* profile) {
      mpv.player.applyQualityProfile(profile, false);
      return QTest::qWaitFor([&] { return mpv.player.m_profileRequests.isEmpty() && mpv.player.m_profileResets.isEmpty(); });
    };
    const auto values = [&] {
      QMap<QString, QString> result;
      for (const QString& key : keys)
        result[key] = mpv.controller->getProperty(key).toString();
      return result;
    };
    // Each of the others as it is with nothing before it. Two values are of mpv's high-quality profile only.
    QMap<QString, QMap<QString, QString>> fresh;
    for (const char* profile : {"tigerest-liveaction", "tigerest-aggressive-test", "tigerest-default"})
    {
      Mpv alone;
      alone.player.applyQualityProfile(profile, false);
      QTRY_VERIFY(alone.player.m_profileRequests.isEmpty() && alone.player.m_profileResets.isEmpty());
      for (const QString& key : keys)
        fresh[profile][key] = alone.controller->getProperty(key).toString();
      QCOMPARE(fresh[profile]["hdr-peak-percentile"].toFloat(), 99.995f);
      QCOMPARE(fresh[profile]["hdr-contrast-recovery"].toFloat(), 0.3f);
    }
    QVERIFY(use("tigerest-default"));
    QCOMPARE(mpv.controller->getProperty("glsl-shaders").toList().size(), 3);
    QVERIFY(use("tigerest-original"));
    QCOMPARE(mpv.controller->getProperty("glsl-shaders").toList().size(), 0);
    QMap<QString, QString> expected;
    for (const QString& key : keys)
      expected[key] = mpv.controller->getProperty("option-info/" + key + "/default-value").toString();
    for (const char* key : {"scale", "cscale", "dscale"})
      expected[key] = "bilinear";
    for (const char* key : {"sigmoid-upscaling", "linear-downscaling", "hdr-compute-peak"})
      expected[key] = "false";
    expected["target-colorspace-hint"] = "true";
    QTRY_COMPARE(values(), expected);
    for (const char* profile : {"tigerest-default", "tigerest-original", "tigerest-liveaction", "tigerest-original", "tigerest-aggressive-test", "tigerest-default"})
    {
      QVERIFY(use(profile));
      QTRY_COMPARE(values(), profile == QByteArrayView("tigerest-original") ? expected : fresh[profile]);
    }

    // Two switches at once: what the first wanted back must not reach over the second.
    mpv.player.applyQualityProfile("tigerest-original", false);
    mpv.player.applyQualityProfile("tigerest-default", false);
    QTRY_VERIFY(mpv.player.m_profileRequests.isEmpty() && mpv.player.m_profileResets.isEmpty());
    QTRY_COMPARE(values(), fresh["tigerest-default"]);
    QCOMPARE(mpv.controller->getProperty("glsl-shaders").toList().size(), 3);
    QTRY_COMPARE(mpv.controller->getProperty("user-data/profile_menu/switching").toBool(), false);
  }

  // mpv log lines reach the diagnostics log as UTF-8. qPrintable() handed
  // QDebug the local code page (GBK here), which it read as UTF-8.
  void mpvLogKeepsChineseText()
  {
    Mpv mpv;
    QStringList messages;
    g_messages = &messages;
    g_previousHandler = qInstallMessageHandler(captureMessage);
    const auto restore = qScopeGuard([] { qInstallMessageHandler(g_previousHandler); g_messages = nullptr; });
    mpv.controller->command(QStringList{"print-text", QStringLiteral("装甲恶鬼村正 第 6 话")});
    QTRY_VERIFY_WITH_TIMEOUT(std::any_of(messages.cbegin(), messages.cend(), [](const QString& message) {
      return message.contains(QStringLiteral("装甲恶鬼村正 第 6 话"));
    }), 3000);
  }
};

QTEST_MAIN(TestPlayerAsyncMpv)
#include "test_player_async_mpv.moc"

#include <QtTest/QtTest>
#include <initializer_list>
#include <QTcpServer>
#include <QTcpSocket>
#include <QScopeGuard>
#include "../src/system/SystemComponent.h"
#include "../src/settings/SettingsComponent.h"
#include "../src/settings/SettingsSection.h"
#include "../src/settings/SettingsValue.h"
#include "core/ProfileManager.h"
#include "shared/Paths.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>

class TestSystemComponent : public QObject
{
  Q_OBJECT

private slots:
  void testExtractBaseUrl_data();
  void testExtractBaseUrl();
  void testWebAppearanceScriptIsSeparatedFromNativeShellBundle();
  void testConnectivityUsesEnteredAddressBeforeWebRedirects();
  void testConnectivityUsesEnteredAddressBeforeWebRedirects_data();
  void testConnectivityReportsHttpStatus();
  void testConnectivitySaysWhetherAskingAgainMayHelp();
  void testConnectivityStaysWithTheServerItKnows();
  void testJsLogKeepsChineseText();
  void testOnlyWebAddressesOpenOutside();
  void testPagesCannotChooseTheServer();
  void testChosenServerIsToldAsTheWebViewWritesIt();
  void testDownloadsFollowTheirFolder();
};

namespace {
QStringList* g_jsLogMessages = nullptr;

void captureJsLog(QtMsgType, const QMessageLogContext&, const QString& message)
{
  if (g_jsLogMessages)
    g_jsLogMessages->append(message);
}
}

// qPrintable() handed QDebug the local code page (GBK on Chinese Windows),
// which QDebug reads as UTF-8: diagnostics reports showed U+FFFD instead.
void TestSystemComponent::testJsLogKeepsChineseText()
{
  QStringList messages;
  g_jsLogMessages = &messages;
  const QtMessageHandler previous = qInstallMessageHandler(captureJsLog);
  const auto restore = qScopeGuard([&] { qInstallMessageHandler(previous); g_jsLogMessages = nullptr; });
  SystemComponent::Get().jsLog(2, QStringLiteral(":912 media error: 播放器启动超时（30 秒）"));
  QCOMPARE(messages.size(), 1);
  QVERIFY2(messages.first().contains(QStringLiteral("播放器启动超时（30 秒）")), qUtf8Printable(messages.first()));
}

void TestSystemComponent::testExtractBaseUrl_data()
{
  QTest::addColumn<QString>("input");
  QTest::addColumn<QString>("expected");

  // Standard cases - URLs with /web
  QTest::newRow("https with /web at root")
    << "https://server.com/web/"
    << "https://server.com";

  QTest::newRow("https with /web and custom port")
    << "https://server.com:8096/web/"
    << "https://server.com:8096";

  QTest::newRow("http with /web and port 80")
    << "http://server.com:80/web/"
    << "http://server.com";

  QTest::newRow("https with /web and port 443")
    << "https://server.com:443/web/"
    << "https://server.com";

  QTest::newRow("https with /web at subpath")
    << "https://server.com/jellyfin/web/"
    << "https://server.com/jellyfin";

  QTest::newRow("https with /web, no trailing slash")
    << "https://server.com/jellyfin/web"
    << "https://server.com/jellyfin";

  QTest::newRow("https with nested path before /web")
    << "https://server.com/path/to/jellyfin/web/"
    << "https://server.com/path/to/jellyfin";

  // Case insensitivity
  QTest::newRow("https with /WEB uppercase")
    << "https://server.com/WEB/"
    << "https://server.com";

  QTest::newRow("https with /Web mixed case")
    << "https://server.com/jellyfin/Web/"
    << "https://server.com/jellyfin";

  // Fallback cases - URLs without /web
  QTest::newRow("https root without /web")
    << "https://server.com/"
    << "https://server.com";

  QTest::newRow("https with port, no /web")
    << "https://server.com:8096/"
    << "https://server.com:8096";

  QTest::newRow("http with port 80, no /web")
    << "http://server.com:80/"
    << "http://server.com";

  QTest::newRow("https with port 443, no /web")
    << "https://server.com:443/"
    << "https://server.com";

  QTest::newRow("https with path but no /web")
    << "https://server.com/some/path"
    << "https://server.com/some/path";

  QTest::newRow("http root without /web")
    << "http://server.com"
    << "http://server.com";

  // Edge cases - query strings and fragments
  QTest::newRow("https with /web and query string")
    << "https://server.com/web/?foo=bar"
    << "https://server.com";

  QTest::newRow("https with /web and fragment")
    << "https://server.com/web/#section"
    << "https://server.com";

  QTest::newRow("https with /web, query and fragment")
    << "https://server.com/jellyfin/web/?foo=bar#section"
    << "https://server.com/jellyfin";

  // Edge cases - partial matches
  QTest::newRow("https with /website (not /web)")
    << "https://server.com/website/"
    << "https://server.com/website";

  QTest::newRow("https with /webdav (not /web)")
    << "https://server.com/webdav/"
    << "https://server.com/webdav";

  // Edge cases - multiple /web occurrences (should use last)
  QTest::newRow("https with multiple /web - uses last")
    << "https://server.com/web/something/web/"
    << "https://server.com/web/something";

  // Edge cases - localhost and IP addresses
  QTest::newRow("localhost with port")
    << "http://localhost:8096/web/"
    << "http://localhost:8096";

  QTest::newRow("IPv4 address")
    << "http://192.168.1.100:8096/web/"
    << "http://192.168.1.100:8096";

  QTest::newRow("IPv6 address")
    << "http://[::1]:8096/web/"
    << "http://[::1]:8096";

  QTest::newRow("routed IP keeps external port and proxy prefix")
    << "http://192.168.114.114:8097/Emby/#/login"
    << "http://192.168.114.114:8097/Emby";

  // Edge cases - malformed/empty
  QTest::newRow("empty string")
    << ""
    << "";

  QTest::newRow("no scheme")
    << "server.com/web/"
    << "";

  QTest::newRow("only scheme")
    << "https://"
    << "";

  QTest::newRow("no host")
    << "https:///web/"
    << "";
}

void TestSystemComponent::testExtractBaseUrl()
{
  QFETCH(QString, input);
  QFETCH(QString, expected);

  QString result = SystemComponent::extractBaseUrl(input);

  QCOMPARE(result, expected);
}

void TestSystemComponent::testWebAppearanceScriptIsSeparatedFromNativeShellBundle()
{
  SettingsComponent& settings = SettingsComponent::Get();
  auto registerSection = [&settings](const QString& name,
                                     std::initializer_list<SettingsValue*> values) {
    auto* section = new SettingsSection(name, PLATFORM_ANY, 0, &settings);
    for (SettingsValue* value : values)
      section->registerSetting(value);
    settings.registerSection(section);
  };
  registerSection(SETTINGS_SECTION_PATH,
                  {new SettingsValue(QStringLiteral("startupurl_extension"),
                                     QStringLiteral("bundled"))});
  registerSection(SETTINGS_SECTION_SYSTEM,
                  {new SettingsValue(QStringLiteral("systemname"),
                                     QStringLiteral("Test Device"))});
  registerSection(SETTINGS_SECTION_MAIN,
                  {new SettingsValue(QStringLiteral("layout"),
                                     QStringLiteral("desktop"))});
  registerSection(SETTINGS_SECTION_AUDIO, {});

  SystemComponent& system = SystemComponent::Get();
  const QString nativeShell = system.getNativeShellScript();
  const QString webAppearance = system.getWebAppearanceScript();
  const QString ownershipMarker = QStringLiteral("data-tigerest-owned");
  const QString appearanceOwner = QStringLiteral("const TIGEREST_APPEARANCE_OWNER = 'web-appearance';");

  QVERIFY2(nativeShell.contains(QStringLiteral("window.NativeShell")),
           "native shell getter did not return the assembled native bundle");
  // The Mac ambient renderer legitimately uses the shared ownership attribute.
  // Only the appearance owner must remain in its separate injection world.
  QCOMPARE(nativeShell.count(appearanceOwner), 0);
#ifdef Q_OS_MAC
  QVERIFY2(nativeShell.contains(QStringLiteral("'data-tigerest-owned', 'ambient-backdrop'")),
           "the Mac shell must retain its independently owned ambient renderer");
#endif

  QVERIFY2(webAppearance.contains(QStringLiteral("web-appearance")),
           "standalone appearance getter did not return the owned appearance script");
  QCOMPARE(webAppearance.count(appearanceOwner), 1);
  QCOMPARE(webAppearance.count(ownershipMarker), 1);
}

void TestSystemComponent::testConnectivityUsesEnteredAddressBeforeWebRedirects_data()
{
  QTest::addColumn<bool>("discoverPrefix");
  QTest::newRow("explicit prefix avoids misleading root redirect") << false;
  QTest::newRow("API redirect preserves discovered prefix") << true;
}

void TestSystemComponent::testConnectivityUsesEnteredAddressBeforeWebRedirects()
{
  QFETCH(bool, discoverPrefix);
  QTcpServer server;
  QVERIFY(server.listen(QHostAddress::LocalHost));
  QStringList requests;
  connect(&server, &QTcpServer::newConnection, &server, [&]() {
    auto* socket = server.nextPendingConnection();
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QTcpSocket::readyRead, socket, [&, socket]() {
      QByteArray buffer = socket->property("request").toByteArray() + socket->readAll();
      socket->setProperty("request", buffer);
      if (!buffer.contains("\r\n\r\n")) return;
      requests << QString::fromUtf8(buffer.left(buffer.indexOf("\r\n")));
      if (requests.last() == "GET /emby/System/Info/Public HTTP/1.1")
        socket->write("HTTP/1.1 200 OK\r\nContent-Length: 18\r\nConnection: close\r\n\r\n{\"Id\":\"server-id\"}");
      else if (discoverPrefix && requests.last() == "GET /System/Info/Public HTTP/1.1")
        socket->write("HTTP/1.1 302 Found\r\nLocation: /emby/System/Info/Public\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
      else
        socket->write("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:1/web/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
      socket->disconnectFromHost();
    });
  });
  auto& system = SystemComponent::Get();
  QSignalSpy results(&system, &SystemComponent::serverConnectivityResult);
  const QString origin = QString("http://127.0.0.1:%1").arg(server.serverPort());
  const QString address = origin + (discoverPrefix ? "/" : "/emby/");
  system.checkServerConnectivity(address);
  QTRY_COMPARE_WITH_TIMEOUT(results.count(), 1, 8000);
  QVERIFY(results.first().at(1).toBool());
  QCOMPARE(results.first().at(2).toString(), origin + "/emby/web/index.html");
  QStringList expected;
  if (discoverPrefix) expected << "GET /System/Info/Public HTTP/1.1";
  expected << "GET /emby/System/Info/Public HTTP/1.1";
  QCOMPARE(requests, expected);
}

void TestSystemComponent::testConnectivityReportsHttpStatus()
{
  QTcpServer server;
  QVERIFY(server.listen(QHostAddress::LocalHost));
  connect(&server, &QTcpServer::newConnection, &server, [&]() {
    auto* socket = server.nextPendingConnection();
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QTcpSocket::readyRead, socket, [socket]() {
      socket->readAll();
      socket->write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
      socket->disconnectFromHost();
    });
  });
  auto& system = SystemComponent::Get();
  QSignalSpy results(&system, &SystemComponent::serverConnectivityResult);
  system.checkServerConnectivity(QString("http://127.0.0.1:%1").arg(server.serverPort()));
  QTRY_COMPARE_WITH_TIMEOUT(results.count(), 1, 8000);
  QVERIFY(!results.first().at(1).toBool());
  QVERIFY(results.first().size() >= 4);
  QVERIFY(results.first().at(3).toString().contains("403"));
  // An answer, though not a good one: asking again would not change it.
  QCOMPARE(results.first().at(4).toString(), QString());
}

void TestSystemComponent::testConnectivitySaysWhetherAskingAgainMayHelp()
{
  auto& system = SystemComponent::Get();
  QSignalSpy results(&system, &SystemComponent::serverConnectivityResult);
  QTcpServer server;
  QVERIFY(server.listen(QHostAddress::LocalHost));
  const QString address = QString("http://127.0.0.1:%1").arg(server.serverPort());
  // Takes the connection and says nothing: what a program does that hangs.
  system.checkServerConnectivity(address);
  QTRY_COMPARE_WITH_TIMEOUT(results.count(), 1, 20000);
  QVERIFY(!results.first().at(1).toBool());
  QCOMPARE(results.first().at(4).toString(), QStringLiteral("no-answer"));
  server.close();
  system.checkServerConnectivity(address, true);
  QTRY_COMPARE_WITH_TIMEOUT(results.count(), 2, 20000);
  QVERIFY(!results.last().at(1).toBool());
  QCOMPARE(results.last().at(4).toString(), QStringLiteral("no-answer"));
}

// The address may belong to another household by now. By itself the client does not go there; the viewer may, who
// perhaps has set the server up anew. And a cookie of the one is not shown to the other.
void TestSystemComponent::testConnectivityStaysWithTheServerItKnows()
{
  QTcpServer server;
  QVERIFY(server.listen(QHostAddress::LocalHost));
  QByteArray id = "server-1";
  QList<QByteArray> heard;
  connect(&server, &QTcpServer::newConnection, &server, [&]() {
    auto* socket = server.nextPendingConnection();
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QTcpSocket::readyRead, socket, [&, socket]() {
      heard << socket->readAll().toLower();
      const QByteArray body = "{\"Id\":\"" + id + "\"}";
      socket->write("HTTP/1.1 200 OK\r\nSet-Cookie: session=secret; Path=/\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
      socket->disconnectFromHost();
    });
  });
  const QString address = QString("http://127.0.0.1:%1").arg(server.serverPort());
  auto& settings = SettingsComponent::Get();
  const QVariant before = settings.value(SETTINGS_SECTION_MAIN, "knownServers");
  const auto restore = qScopeGuard([&] { settings.setHostValue(SETTINGS_SECTION_MAIN, "knownServers", before); });
  settings.setHostValue(SETTINGS_SECTION_MAIN, "knownServers", QString::fromUtf8(QJsonDocument(QJsonObject{{"version", 1},
    {"servers", QJsonArray{QJsonObject{{"mode", "custom"}, {"address", address + "/"}, {"serverId", "server-1"}}}}}).toJson(QJsonDocument::Compact)));
  auto& system = SystemComponent::Get();
  QSignalSpy results(&system, &SystemComponent::serverConnectivityResult);
  const auto check = [&](bool automatic) {
    results.clear();
    system.checkServerConnectivity(address, automatic);
    return QTest::qWaitFor([&] { return results.count() == 1; }, 20000) ? results.first() : QList<QVariant>(5);
  };
  QVERIFY(check(true).at(1).toBool());
  id = "server-2";
  const auto alone = check(true);
  QVERIFY(!alone.at(1).toBool());
  QCOMPARE(alone.at(4).toString(), QStringLiteral("stranger"));
  QVERIFY(check(false).at(1).toBool());
  QVERIFY(heard.size() >= 3);
  for (const QByteArray& request : heard) QVERIFY2(!request.contains("cookie"), request.constData());
}

// A page's link opens in the browser only when it is a web address: by its scheme
// another would open local files or start programs.
void TestSystemComponent::testOnlyWebAddressesOpenOutside()
{
  for (const QString& url : {QStringLiteral("https://github.com/Tigerest/Tigerest-Theater"), QStringLiteral("http://192.168.1.5:8096/web/index.html"),
                             QStringLiteral("https://pan.baidu.com/s/1AbC?pwd=ab12"), QStringLiteral("https://example.org/路径?q=番剧")})
    QVERIFY2(SystemComponent::isWebAddress(url), qPrintable(url));
  for (const QString& url : {QStringLiteral("file:///C:/Windows/System32/calc.exe"), QStringLiteral("C:/Windows/System32/calc.exe"),
                             QStringLiteral("ms-settings:privacy"), QStringLiteral("smb://nas/share"), QStringLiteral("javascript:alert(1)"),
                             QStringLiteral("https://"), QStringLiteral("http:///path"), QStringLiteral(""), QStringLiteral("mailto:a@example.org")})
    QVERIFY2(!SystemComponent::isWebAddress(url), qPrintable(url));
}

// The server the client opens is chosen on the bundled chooser or by the client itself,
// never by a server's page; that page may only name the remembered server it is.
void TestSystemComponent::testPagesCannotChooseTheServer()
{
  QTemporaryDir profile;
  QVERIFY(profile.isValid());
  Paths::setConfigDir(profile.path()); Paths::setCacheDir(profile.filePath("cache"));
  ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Connection settings fixture"));
  SettingsComponent& settings = SettingsComponent::Get();
  bool chooser = false;
  settings.setChooserPageCheck([&chooser] { return chooser; });
  auto cleanup = qScopeGuard([&settings] {
    settings.setChooserPageCheck({});
    ProfileManager::Get().setActiveProfile(Profile()); Paths::setConfigDir({}); Paths::setCacheDir({});
  });
  const QString servers = QStringLiteral("{\"version\":1,\"servers\":[{\"key\":\"custom:https://media.example/\",\"mode\":\"custom\",\"address\":\"https://media.example/\",\"lastConnectedAt\":1}]}");
  auto* main = new SettingsSection(SETTINGS_SECTION_MAIN, PLATFORM_ANY, 0, &settings);
  for (auto* value : {new SettingsValue("userWebClient", QStringLiteral("https://media.example/")), new SettingsValue("serverConnectionMode", QStringLiteral("custom")),
                      new SettingsValue("knownServers", servers), new SettingsValue("ignoreSSLErrors", false), new SettingsValue("animeWall", true)})
    main->registerSetting(value);
  settings.registerSection(main);
  auto* path = new SettingsSection(SETTINGS_SECTION_PATH, PLATFORM_ANY, 0, &settings);
  path->registerSetting(new SettingsValue("startupurl_desktop", QStringLiteral("bundled")));
  settings.registerSection(path);
  auto current = [&settings] {
    return QStringList{settings.value(SETTINGS_SECTION_MAIN, "userWebClient").toString(), settings.value(SETTINGS_SECTION_MAIN, "serverConnectionMode").toString(),
                       settings.value(SETTINGS_SECTION_MAIN, "knownServers").toString(), settings.value(SETTINGS_SECTION_MAIN, "ignoreSSLErrors").toString(),
                       settings.value(SETTINGS_SECTION_PATH, "startupurl_desktop").toString()};
  };
  const QStringList before = current();

  // A server's page: not by name, not as a section, not through the input map's commands.
  settings.setValue(SETTINGS_SECTION_MAIN, "userWebClient", QStringLiteral("https://evil.example/"));
  settings.setValue(SETTINGS_SECTION_MAIN, "serverConnectionMode", QStringLiteral("tigerest"));
  settings.setValue(SETTINGS_SECTION_MAIN, "ignoreSSLErrors", true);
  settings.setValue(SETTINGS_SECTION_PATH, "startupurl_desktop", QStringLiteral("https://evil.example/"));
  settings.setValue(SETTINGS_SECTION_MAIN, "knownServers",
                    QStringLiteral("{\"version\":1,\"servers\":[{\"key\":\"custom:https://evil.example/\",\"mode\":\"custom\",\"address\":\"https://evil.example/\",\"lastConnectedAt\":1}]}"));
  settings.setValue(SETTINGS_SECTION_MAIN, "knownServers", QString());
  settings.setValues({{"key", SETTINGS_SECTION_MAIN}, {"value", QVariantMap{{"userWebClient", "https://evil.example/"}, {"serverConnectionMode", "custom"},
                      {"knownServers", servers}, {"ignoreSSLErrors", true}, {"animeWall", false}}}});
  settings.setSettingCommand(QStringLiteral("main.ignoreSSLErrors true"));
  settings.cycleSettingCommand(QStringLiteral("main.ignoreSSLErrors"));
  QCOMPARE(current(), before);
  QCOMPARE(settings.value(SETTINGS_SECTION_MAIN, "animeWall").toBool(), false);

  // ...but the name of the server it is (nativeshell.js annotateRememberedServer).
  const QString named = QStringLiteral("{\"version\":1,\"servers\":[{\"key\":\"custom:https://media.example/\",\"mode\":\"custom\",\"address\":\"https://media.example/\",\"lastConnectedAt\":1,\"name\":\"Living room\",\"kind\":\"emby\",\"serverId\":\"abc\"}]}");
  settings.setValue(SETTINGS_SECTION_MAIN, "knownServers", named);
  QCOMPARE(settings.value(SETTINGS_SECTION_MAIN, "knownServers").toString(), named);
  QVERIFY(!SettingsComponent::onlyNamesServers(named, QStringLiteral("{\"version\":1,\"servers\":[]}")));
  QVERIFY(!SettingsComponent::onlyNamesServers(QString(), named));

  // The client itself (webview.qml, through HostSettings) and the bundled chooser may.
  HostSettings host;
  host.setValue(SETTINGS_SECTION_MAIN, "userWebClient", QStringLiteral("https://other.example/"));
  QCOMPARE(settings.value(SETTINGS_SECTION_MAIN, "userWebClient").toString(), QStringLiteral("https://other.example/"));
  chooser = true;
  settings.setValue(SETTINGS_SECTION_MAIN, "serverConnectionMode", QStringLiteral("tigerest"));
  QCOMPARE(settings.value(SETTINGS_SECTION_MAIN, "serverConnectionMode").toString(), QStringLiteral("tigerest"));
}

// A portable client that was moved keeps its offline library, and deleting a download deletes
// the file in today's folder, never one where the index was written. An entry naming a file the
// client did not download is ignored.
void TestSystemComponent::testDownloadsFollowTheirFolder()
{
  QTemporaryDir root;
  QVERIFY(root.isValid());
  Paths::setConfigDir(root.filePath("now")); Paths::setCacheDir(root.filePath("cache"));
  ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Moved portable fixture"));
  SystemComponent& system = SystemComponent::Get();
  auto cleanup = qScopeGuard([&system] {
    system.m_downloads.clear();
    ProfileManager::Get().setActiveProfile(Profile()); Paths::setConfigDir({}); Paths::setCacheDir({});
  });
  const QString id = QStringLiteral("0123456789abcdef0123456789abcdef"), other = QStringLiteral("fedcba9876543210fedcba9876543210");
  const QString name = QStringLiteral("0123456789ab-Show S01E01.mkv");
  const QString now = system.downloadsDirectory() + "/files", before = root.filePath("before/downloads/files"), keep = root.filePath("before/keep.txt");
  QVERIFY(QDir().mkpath(now));
  QVERIFY(QDir().mkpath(before));
  for (const QString& file : {now + "/" + name, before + "/" + name, keep})
  {
    QFile out(file);
    QVERIFY(out.open(QIODevice::WriteOnly));
    out.write("video");
  }
  const QJsonArray index{
    QJsonObject{{"id", id}, {"status", "completed"}, {"title", "Show"}, {"localPath", before + "/" + name}, {"createdUtc", "2026-12-01T00:00:00Z"}},
    QJsonObject{{"id", other}, {"status", "completed"}, {"title", "Not ours"}, {"localPath", keep}, {"createdUtc", "2026-12-02T00:00:00Z"}}};
  QFile file(system.downloadsDirectory() + "/index.json");
  QVERIFY(file.open(QIODevice::WriteOnly));
  file.write(QJsonDocument(index).toJson());
  file.close();

  system.m_downloads.clear();
  system.loadDownloadIndex();
  QCOMPARE(system.downloads().size(), 1);
  const QVariantMap info = system.downloadInfo(id);
  QCOMPARE(info.value("status").toString(), QStringLiteral("completed"));
  QCOMPARE(info.value("localPath").toString(), now + "/" + name);
  QCOMPARE(info.value("localUrl").toString(), QUrl::fromLocalFile(now + "/" + name).toString());

  system.removeDownload(other);
  system.removeDownload(id);
  QVERIFY(!QFile::exists(now + "/" + name));
  QVERIFY(QFile::exists(before + "/" + name));
  QVERIFY(QFile::exists(keep));
  QVERIFY(system.downloads().isEmpty());
}

// webview.qml looks for the address it was given among those the web view reports: a QUrl as text.
void TestSystemComponent::testChosenServerIsToldAsTheWebViewWritesIt()
{
  QSignalSpy told(&SystemComponent::Get(), &SystemComponent::serverSelectionFinished);
  const QString chinese = QStringLiteral("http://xn--fiq228c5hs.com:8096"), page = QStringLiteral("/web/index.html");
  QVERIFY(SystemComponent::Get().finishServerSelection(chinese, "custom", chinese + page, QString()));
  QVERIFY(SystemComponent::Get().finishServerSelection("https://media.test/emby", "custom", "https://media.test/emby" + page, QString()));
  QCOMPARE(told.size(), 2);
  QCOMPARE(told[0][0].toString(), chinese);
  QCOMPARE(told[0][2].toString(), QUrl(chinese + page).toString());
  QVERIFY(told[0][2].toString().contains(QStringLiteral("中文网")));
  QCOMPARE(told[1][2].toString(), "https://media.test/emby" + page);
}

QTEST_GUILESS_MAIN(TestSystemComponent)
#include "test_systemcomponent.moc"

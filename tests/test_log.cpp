#include <QtTest/QtTest>
#include "../src/utils/Log.h"
#include "shared/Paths.h"
#include "core/ProfileManager.h"
#include <QTemporaryDir>
#include <QScopeGuard>
#include <QElapsedTimer>

class TestLog : public QObject
{
  Q_OBJECT

private slots:
  void reportAccountAndProfileIsolation()
  {
    QTemporaryDir root; QVERIFY(root.isValid());
    Paths::setConfigDir(root.path()); Paths::setCacheDir(root.filePath("cache"));
    const auto first = ProfileManager::createProfile("Reports first");
    ProfileManager::Get().setActiveProfile(first);
    Log::Init();
    const auto cleanup = qScopeGuard([] { Log::Cleanup(); });
    QVERIFY(Log::CollectReportDiagnostics().isEmpty());
    Log::SetReportDiagnosticsScope("private-old-account");
    qWarning("PREVIOUS_ACCOUNT");
    Log::SetReportDiagnosticsScope("private-current-account");
    qWarning("current playback fixture");
    const auto forged = QDateTime::currentDateTime().toString("yyyy-MM-dd hh:mm:ss.zzz") +
      " [warning] forged @ 1 - SECRET_CONTINUATION";
    qWarning().noquote() << "password:\n" + forged;
    Log::SetReportDiagnosticsScope("private-current-account");
    const auto current = Log::CollectReportDiagnostics();
    QVERIFY(current.value("logText").toString().contains("current playback fixture"));
    QVERIFY(!current.value("logText").toString().contains("PREVIOUS_ACCOUNT"));
    QVERIFY(!current.value("logText").toString().contains("SECRET_CONTINUATION"));
    QVERIFY(!current.value("logText").toString().contains("private-current-account"));
    ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Reports second"));
    qWarning("SECOND_PROFILE_RECORD");
    QVERIFY(Log::CollectReportDiagnostics().isEmpty());
    ProfileManager::Get().setActiveProfile(first);
    QVERIFY(!Log::CollectReportDiagnostics().value("logText").toString().contains("SECOND_PROFILE_RECORD"));
    Log::RotateLog(); qWarning("after rotation fixture");
    QVERIFY(Log::CollectReportDiagnostics().value("logText").toString().contains("after rotation fixture"));
    Log::SetReportDiagnosticsScope(""); QVERIFY(Log::CollectReportDiagnostics().isEmpty());
    Log::Cleanup();
  }
  void reportLogKeepsAWholeReportWhenFull()
  {
    QTemporaryDir root; QVERIFY(root.isValid());
    Paths::setConfigDir(root.path()); Paths::setCacheDir(root.filePath("cache"));
    ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Reports full"));
    Log::Init();
    const auto cleanup = qScopeGuard([] { Log::Cleanup(); });
    Log::SetReportDiagnosticsScope("private-full-account");
    const QString filler(200, QLatin1Char('x'));
    QElapsedTimer timer; timer.start();
    // About 3.4 MB: past the report log's 2 MB cap more than once.
    for (int i = 0; i < 15000; ++i)
      qWarning().noquote() << QStringLiteral("report fill %1 ").arg(i, 5, 10, QLatin1Char('0')) + filler;
    qWarning("NEWEST_REPORT_RECORD");
    qInfo() << "15000 records past the cap took" << timer.elapsed() << "ms";
    const auto report = Log::CollectReportDiagnostics();
    const auto text = report.value("logText").toString();
    QVERIFY(text.contains("NEWEST_REPORT_RECORD"));
    QVERIFY(text.contains("report fill 14999"));
    QVERIFY(!text.contains("report fill 00000"));
    QVERIFY(report.value("truncated").toBool());
    // A report still gets close to its full megabyte of the newest records.
    QVERIFY2(text.toUtf8().size() > 1000000, qPrintable(QString::number(text.toUtf8().size())));
    QVERIFY(text.toUtf8().size() <= 1048576);
  }
  void cleanupDetachesNativeMessageHandler(){
    QTemporaryDir root;QVERIFY(root.isValid());
    Paths::setConfigDir(root.path());Paths::setCacheDir(root.filePath("cache"));
    ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Log shutdown"));
    const auto previous=qInstallMessageHandler(nullptr);
    const auto defaultHandler=qInstallMessageHandler(nullptr);
    Log::Init();Log::Cleanup();
    const auto remaining=qInstallMessageHandler(previous);
    QVERIFY(remaining==defaultHandler);
  }
  // ParseLogLevel tests
  void testParseLogLevel_data();
  void testParseLogLevel();

  // CensorAuthTokens tests
  void testCensorAuthTokens_data();
  void testCensorAuthTokens();
};

///////////////////////////////////////////////////////////////////////////////
// ParseLogLevel
///////////////////////////////////////////////////////////////////////////////

void TestLog::testParseLogLevel_data()
{
  QTest::addColumn<QString>("input");
  QTest::addColumn<int>("expected");

  // Log levels.
  QTest::newRow("debug") << "debug" << 0;
  QTest::newRow("info")  << "info"  << 1;
  QTest::newRow("warn")  << "warn"  << 2;
  QTest::newRow("error") << "error" << 3;
  QTest::newRow("fatal") << "fatal" << 4;

  // Invalid log levels.
  QTest::newRow("empty string")    << ""         << -1;
  QTest::newRow("unknown level")   << "whoohoo"  << -1;
  QTest::newRow("numeric")         << "0"        << -1;
  QTest::newRow("uppercase DEBUG") << "DEBUG"    << -1;
  QTest::newRow("mixed case Info") << "InFo"     << -1;
  QTest::newRow("warning")         << "warning"  << -1;
  QTest::newRow("critical")        << "critical" << -1;
  QTest::newRow("space before")    << " debug"   << -1;
  QTest::newRow("trailing space")  << "debug "   << -1;
}

void TestLog::testParseLogLevel()
{
  QFETCH(QString, input);
  QFETCH(int, expected);

  QCOMPARE(Log::ParseLogLevel(input), expected);
}

///////////////////////////////////////////////////////////////////////////////
// CensorAuthTokens
///////////////////////////////////////////////////////////////////////////////

void TestLog::testCensorAuthTokens_data()
{
  QTest::addColumn<QString>("input");
  QTest::addColumn<QString>("expected");

  const QString masked32 = QString(32, 'x');

  // Base case: No tokens in string
  QTest::newRow("no token")
  << "GET /Items?UserId=abc123"
  << "GET /Items?UserId=abc123";

  // Base case: Empty string
  QTest::newRow("empty string")
  << ""
  << "";

  // API key
  QTest::newRow("api_key")
    << "url?api_key=abcdef0123456789abcdef0123456789&other=1"
    << "url?api_key=" + masked32 + "&other=1";

  // X-MediaBrowser-Token, URL-encoded
  QTest::newRow("X-MediaBrowser-Token URL-encoded")
    << "header=X-MediaBrowser-Token%3Dabcdef0123456789abcdef0123456789done"
    << "header=X-MediaBrowser-Token%3D" + masked32 + "done";

  // X-MediaBrowser-Token, plain
  QTest::newRow("X-MediaBrowser-Token plain")
    << "X-MediaBrowser-Token=abcdef0123456789abcdef0123456789end"
    << "X-MediaBrowser-Token=" + masked32 + "end";

  QTest::newRow("X-Emby-Token query")
    << "url?X-Emby-Token=abcdef0123456789abcdef0123456789&other=1"
    << "url?X-Emby-Token=" + masked32 + "&other=1";

  QTest::newRow("X-Emby authorization token")
    << "X-Emby-Authorization: MediaBrowser Token=\"abcdef0123456789abcdef0123456789\""
    << "X-Emby-Authorization: MediaBrowser Token=\"" + masked32 + "\"";

  QTest::newRow("X-Emby mpv header token")
    << "http-header-fields=[\"X-Emby-Token: abcdef0123456789abcdef0123456789\"]"
    << "http-header-fields=[\"X-Emby-Token: " + masked32 + "\"]";

  QTest::newRow("X-MediaBrowser mpv header token")
    << "X-MediaBrowser-Token: abcdef0123456789abcdef0123456789"
    << "X-MediaBrowser-Token: " + masked32;

  QTest::newRow("Emby media authorization header, escaped and longer")
    << "http-header-fields=[\"Authorization: MediaBrowser Token=\\\"abcdef0123456789abcdef0123456789abcd\\\"\"]"
    << "http-header-fields=[\"Authorization: MediaBrowser Token=\\\"" + QString(36, 'x') + "\\\"\"]";

  QTest::newRow("bearer authorization header")
    << "Authorization: Bearer abcdef0123456789abcdef0123456789"
    << "Authorization: Bearer " + masked32;

  // ApiKey= pattern
  QTest::newRow("ApiKey")
    << "ApiKey=abcdef0123456789abcdef0123456789rest"
    << "ApiKey=" + masked32 + "rest";

  // AccessToken= pattern
  QTest::newRow("AccessToken=")
    << "AccessToken=abcdef0123456789abcdef0123456789end"
    << "AccessToken=" + masked32 + "end";

  // AccessToken":" pattern (appears to be JSON formatted)
  QTest::newRow("AccessToken JSON")
    << R"({"AccessToken":"abcdef0123456789abcdef0123456789"})"
    << R"({"AccessToken":")" + masked32 + R"("})";

  // Multiple tokens
  QTest::newRow("two api_key tokens")
    << "url?api_key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&redirect=url2?api_key=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
    << "url?api_key=" + masked32 + "&redirect=url2?api_key=" + masked32;

  QTest::newRow("mixed token types")
    << "api_key=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA and AccessToken=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
    << "api_key=" + masked32 + " and AccessToken=" + masked32;

  // Truncated token
  QTest::newRow("api_key truncated at end")
    << "api_key=short"
    << "api_key=short";

  QTest::newRow("api_key exactly 32 chars at end")
    << "api_key=abcdef0123456789abcdef0123456789"
    << "api_key=" + masked32;

  // Not quite an API key
  QTest::newRow("partial pattern match")
    << "not_an_api_key=something"
    << "not_an_api_key=something";

  // Token with multiple parameters
  QTest::newRow("token in log line")
    << "2024-01-01 12:00:00 [info] Request GET /Items?api_key=abcdef0123456789abcdef0123456789&format=json"
    << "2024-01-01 12:00:00 [info] Request GET /Items?api_key=" + masked32 + "&format=json";
}

void TestLog::testCensorAuthTokens()
{
  QFETCH(QString, input);
  QFETCH(QString, expected);

  QString msg = input;
  Log::CensorAuthTokens(msg);
  QCOMPARE(msg, expected);
}

QTEST_APPLESS_MAIN(TestLog)
#include "test_log.moc"

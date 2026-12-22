#include <QtTest>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCryptographicHash>
#include <QTemporaryDir>
#include <QTimer>
#include "system/AppUpdater.h"
#ifdef Q_OS_WIN
#include <qt_windows.h>
#include <winioctl.h>
#include <atomic>
#include <thread>
#endif

// Network I/O is the external boundary. The real updater still owns request
// policy, parsing, state transitions, filesystem writes and digest validation.
struct Response { QByteArray bytes; int status = 200; QUrl redirect; bool held = false;
  QList<QPair<QByteArray, QByteArray>> headers;
  QNetworkReply::NetworkError error = QNetworkReply::NoError;
};
class FixtureReply : public QNetworkReply
{
public:
  FixtureReply(const QNetworkRequest& request, Response response, QObject* parent) : QNetworkReply(parent), m_response(response)
  {
    setRequest(request); setUrl(request.url()); setOperation(QNetworkAccessManager::GetOperation);
    setAttribute(QNetworkRequest::HttpStatusCodeAttribute, response.status);
    for (const auto& header : response.headers) setRawHeader(header.first, header.second);
    if (!response.redirect.isEmpty()) setAttribute(QNetworkRequest::RedirectionTargetAttribute, response.redirect);
    open(QIODevice::ReadOnly | QIODevice::Unbuffered);
    if (!response.held) QTimer::singleShot(0, this, [this] { complete(); });
  }
  void complete() { if (isFinished()) return; emit readyRead(); if (m_response.error != NoError) setError(m_response.error, "Interrupted by fixture"); setFinished(true); emit finished(); }
  void abort() override { setError(OperationCanceledError, "Canceled"); setFinished(true); emit finished(); }
  qint64 bytesAvailable() const override { return m_response.bytes.size() - m_offset + QIODevice::bytesAvailable(); }
protected:
  qint64 readData(char* data, qint64 max) override
  { const auto count = qMin(max, m_response.bytes.size() - m_offset); if (count <= 0) return -1; memcpy(data, m_response.bytes.constData() + m_offset, count); m_offset += count; return count; }
private:
  Response m_response; qint64 m_offset = 0;
};
class FixtureNetwork : public QNetworkAccessManager
{
public:
  QList<Response> responses;
  QList<QUrl> requests;
  QList<QNetworkRequest> requestDetails;
protected:
  QNetworkReply* createRequest(Operation, const QNetworkRequest& request, QIODevice*) override
  {
    requests.append(request.url());
    requestDetails.append(request);
    return new FixtureReply(request, responses.isEmpty() ? Response{{}, 503} : responses.takeFirst(), this);
  }
};
static const QString Release = "https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.0/TigerestTheater-2.0.0-x64.exe";
static QByteArray metadata()
{
  return R"([{"tag_name":"v2.0.0","draft":false,"prerelease":false,"body":"Notes","assets":[{"name":"TigerestTheater-2.0.0-x64.exe","size":3,"digest":"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad","browser_download_url":"https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.0/TigerestTheater-2.0.0-x64.exe"}]}])";
}
static const QUrl Feed("http://feed.test/api/tigerest/v1/app/releases");
static const QUrl GitHubReleases("https://api.github.com/repos/Tigerest/Tigerest-Theater/releases?per_page=30");
// Envelopes signed by the test key of fixtures/make_release_feed_cases.mjs; they offer the same v2.0.0 as metadata().
static QJsonObject feedCases()
{
  QFile file(FIXTURES "/release_feed_cases.json");
  if (!file.open(QIODevice::ReadOnly)) qFatal("release_feed_cases.json missing");
  return QJsonDocument::fromJson(file.readAll()).object();
}
static QByteArray feedEnvelope(const QString& name)
{
  for (const auto& value : feedCases().value("envelopes").toArray())
    if (value.toObject().value("name").toString() == name) return value.toObject().value("envelope").toString().toUtf8();
  qFatal("no such envelope");
  return {};
}
static void useFeed(AppUpdater& updater)
{
  const auto cases = feedCases();
  const QDateTime now = QDateTime::fromString(cases.value("now").toString(), Qt::ISODate);
  updater.setReleaseFeed(Feed, {{cases.value("keyId").toString(), QByteArray::fromBase64(cases.value("publicKey").toString().toLatin1())}},
                         [now] { return now; });
}
#ifdef Q_OS_WIN
// Holds a file's name the way a virus scanner does: a rename waits until the holder lets go, reading does not.
class NameHolder
{
public:
  explicit NameHolder(const QString& path)
  {
    m_file = CreateFileW(reinterpret_cast<const wchar_t*>(QDir::toNativeSeparators(path).utf16()), GENERIC_READ,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, nullptr);
    m_wait.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    REQUEST_OPLOCK_INPUT_BUFFER in{REQUEST_OPLOCK_CURRENT_VERSION, sizeof(in), OPLOCK_LEVEL_CACHE_READ | OPLOCK_LEVEL_CACHE_HANDLE,
      REQUEST_OPLOCK_INPUT_FLAG_REQUEST};
    held = m_file != INVALID_HANDLE_VALUE && !DeviceIoControl(m_file, FSCTL_REQUEST_OPLOCK, &in, sizeof(in), &m_out, sizeof(m_out), nullptr, &m_wait) &&
      GetLastError() == ERROR_IO_PENDING;
    m_thread = std::thread([this] {
      if (held && WaitForSingleObject(m_wait.hEvent, 20000) == WAIT_OBJECT_0) { asked = true; Sleep(1500); }
      if (m_file != INVALID_HANDLE_VALUE) CloseHandle(m_file);
    });
  }
  ~NameHolder() { m_thread.join(); CloseHandle(m_wait.hEvent); }
  std::atomic_bool held{false}, asked{false};
private:
  HANDLE m_file = INVALID_HANDLE_VALUE;
  OVERLAPPED m_wait{};
  REQUEST_OPLOCK_OUTPUT_BUFFER m_out{};
  std::thread m_thread;
};
#endif
class TestAppUpdater : public QObject
{
  Q_OBJECT
private slots:
  void signedFeedIsAskedBeforeGitHub_data()
  {
    QTest::addColumn<QByteArray>("body");
    QTest::addColumn<int>("status");
    QTest::addColumn<QUrl>("redirect");
    QTest::addColumn<bool>("trusted");
    QTest::newRow("signed") << feedEnvelope("valid") << 200 << QUrl() << true;
    QTest::newRow("stale") << feedEnvelope("stale") << 200 << QUrl() << false;
    QTest::newRow("other-key") << feedEnvelope("other-key") << 200 << QUrl() << false;
    QTest::newRow("tampered") << feedEnvelope("tampered-payload") << 200 << QUrl() << false;
    QTest::newRow("github-shaped") << metadata() << 200 << QUrl() << false;
    QTest::newRow("unavailable") << QByteArray() << 503 << QUrl() << false;
    QTest::newRow("not-modified") << feedEnvelope("valid") << 304 << QUrl() << false;
    QTest::newRow("redirect") << QByteArray() << 302 << GitHubReleases << false;
    QTest::newRow("oversized") << QByteArray(AppUpdatePolicy::MaximumMetadataBytes + 1, ' ') << 200 << QUrl() << false;
  }
  void signedFeedIsAskedBeforeGitHub()
  {
    QFETCH(QByteArray, body); QFETCH(int, status); QFETCH(QUrl, redirect); QFETCH(bool, trusted);
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{body, status, redirect}, {metadata()}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    useFeed(updater);
    updater.check(true, true);
    QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QCOMPARE(updater.state().value("version").toString(), "2.0.0");
    // Anything but a trusted envelope is GitHub's turn, as before the feed existed; it never reports an error itself.
    QCOMPARE(network.requests, trusted ? QList<QUrl>{Feed} : (QList<QUrl>{Feed, GitHubReleases}));
    QCOMPARE(network.requestDetails.first().rawHeader("Accept"), "application/json");
    QVERIFY(!network.requestDetails.first().hasRawHeader("X-GitHub-Api-Version"));
    if (!trusted) QVERIFY(network.requestDetails.last().hasRawHeader("X-GitHub-Api-Version"));
  }
  void githubErrorsStillShowWhenTheFeedFails()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{{}, 503}, {{}, 429}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    useFeed(updater);
    updater.check(true, true);
    QTRY_COMPARE(updater.state().value("status").toString(), "error");
    QCOMPARE(updater.state().value("error").toString(), "GitHub 请求受限，请稍后重试。");
    QCOMPARE(network.requests, (QList<QUrl>{Feed, GitHubReleases}));
  }
  void slowFeedFallsBackWithinTenSeconds()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{feedEnvelope("valid"), 200, {}, true}, {metadata()}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    useFeed(updater);
    QElapsedTimer clock; clock.start();
    updater.check(true, true);
    QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "available", 15000);
    QVERIFY(clock.elapsed() >= 9500 && clock.elapsed() < 14000);
    QCOMPARE(network.requests, (QList<QUrl>{Feed, GitHubReleases}));
  }
  void rememberedReleaseStaysWhenFeedAndGitHubFail()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{feedEnvelope("valid")}};
    const auto launch = [&] {
      auto updater = std::make_unique<AppUpdater>("1.0.0", AppUpdatePolicy::Package::WindowsInstaller,
        dir.filePath("cache"), dir.filePath("prefs.json"), &network, AppUpdater::Launcher{});
      useFeed(*updater); return updater; };
    { auto first = launch(); first->check(false, true); QTRY_COMPARE(first->state().value("status").toString(), "available"); }
    network.responses = {{{}, 503}, {{}, 503}};
    auto second = launch(); QStringList statuses;
    connect(second.get(), &AppUpdater::changed, this, [&](const QVariantMap& state) { statuses.append(state.value("status").toString()); });
    second->check(false, true);
    QVERIFY(second->state().value("cached").toBool());
    QTRY_COMPARE(network.requests.size(), 3);
    QTest::qWait(100);
    QCOMPARE(statuses, QStringList{"available"});
    QCOMPARE(network.requests.mid(1), (QList<QUrl>{Feed, GitHubReleases}));
  }
  void repeatedPrefixesDoNotRefillRetryBudget_data()
  {
    QTest::addColumn<QByteArray>("etag");
    QTest::newRow("missing-etag") << QByteArray();
    QTest::newRow("weak-etag") << QByteArray("W/\"asset\"");
    QTest::newRow("ignored-range") << QByteArray("\"asset\"");
  }
  void repeatedPrefixesDoNotRefillRetryBudget()
  {
    QFETCH(QByteArray, etag);
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()},
      {"ab", 200, {}, false, {{"ETag", etag}}, QNetworkReply::RemoteHostClosedError},
      {"a", 200, {}, false, {{"ETag", etag}}, QNetworkReply::RemoteHostClosedError},
      {"ab", 200, {}, false, {{"ETag", etag}}, QNetworkReply::RemoteHostClosedError}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available"); updater.download();
    // createRequest records the URL before the queued reply finishes.
    // Check the retry count once the third failure has scheduled its retry.
    QTRY_VERIFY_WITH_TIMEOUT(network.requests.size() == 4 && updater.state().value("retrying").toBool(), 10000);
    QCOMPARE(updater.state().value("retryAttempt").toInt(), 3);
    updater.cancel();
  }
  void progressRefillsRetryBudgetAndCompletesAfterRepeatedDisconnects()
  {
    QTemporaryDir dir; FixtureNetwork network;
    auto releases = QJsonDocument::fromJson(metadata()).array();
    auto release = releases.first().toObject(); auto assets = release.value("assets").toArray(); auto asset = assets.first().toObject();
    asset["size"] = 8;
    asset["digest"] = "sha256:" + QString::fromLatin1(QCryptographicHash::hash("abcdefgh", QCryptographicHash::Sha256).toHex());
    assets[0] = asset; release["assets"] = assets; releases[0] = release;
    network.responses = {{QJsonDocument(releases).toJson()},
      {"a", 200, {}, false, {{"ETag", "\"asset\""}}, QNetworkReply::RemoteHostClosedError},
      {"b", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 1-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"c", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 2-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"d", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 3-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"e", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 4-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"f", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 5-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"g", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 6-7/8"}}, QNetworkReply::RemoteHostClosedError},
      {"h", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 7-7/8"}}}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available"); updater.download();
    QTRY_VERIFY_WITH_TIMEOUT(updater.state().value("status") == "ready" || updater.state().value("status") == "error", 30000);
    QCOMPARE(updater.state().value("status").toString(), "ready");
    QCOMPARE(network.requests.size(), 9);
    QCOMPARE(network.requestDetails.last().rawHeader("Range"), QByteArray("bytes=7-"));
    QCOMPARE(updater.state().value("received").toLongLong(), 8);
  }
  void synchronousPauseDoesNotStartAnOrphanRequest()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
      if (state.value("status") == "downloading") updater.cancel();
    });
    updater.download(); QCOMPARE(network.requests.size(), 1);
    QCOMPARE(updater.state().value("status").toString(), "available");
  }
  void completedPackageCanBeReusedWhileFirstInstanceIsOpen()
  {
    QTemporaryDir dir; FixtureNetwork firstNetwork, secondNetwork;
    firstNetwork.responses = {{metadata()}, {"abc"}}; secondNetwork.responses = {{metadata()}};
    AppUpdater first("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("a.json"), &firstNetwork, {});
    AppUpdater second("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("b.json"), &secondNetwork, {});
    first.check(true, true); QTRY_COMPARE(first.state().value("status").toString(), "available"); first.download();
    QTRY_COMPARE(first.state().value("status").toString(), "ready");
    second.check(true, true); QTRY_COMPARE(second.state().value("status").toString(), "available"); second.download();
    QTRY_COMPARE(second.state().value("status").toString(), "ready"); QCOMPARE(secondNetwork.requests.size(), 1);
  }
  void retryBudgetStopsAfterConsecutiveAttemptsWithoutProgress()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()}, {{}, 503}, {{}, 503}, {{}, 503}, {{}, 503}, {{}, 503}, {{}, 503}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available"); updater.download();
    QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "error", 80000);
    QCOMPARE(network.requests.size(), 7); QCOMPARE(updater.state().value("retryAttempt").toInt(), 5);
    QVERIFY(!updater.state().value("installAfterDownload").toBool());
  }
  void cacheLockPreventsConcurrentWriters()
  {
    QTemporaryDir dir;
    FixtureNetwork firstNetwork, secondNetwork;
    firstNetwork.responses = {{metadata()}, {"a", 200, {}, true, {{"ETag", "\"asset\""}}}};
    secondNetwork.responses = {{metadata()}};
    AppUpdater first("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("locked"), dir.filePath("a.json"), &firstNetwork, {});
    AppUpdater second("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("locked"), dir.filePath("b.json"), &secondNetwork, {});
    first.check(true, true); QTRY_COMPARE(first.state().value("status").toString(), "available"); first.download();
    second.check(true, true); QTRY_COMPARE(second.state().value("status").toString(), "available"); second.download();
    QCOMPARE(second.state().value("status").toString(), "error");
    QCOMPARE(secondNetwork.requests.size(), 1);
    first.cancel();
  }
  void verifiedCachedPackageSurvivesRestartWithoutRedownload()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    }
    network.responses = {{metadata()}};
    AppUpdater restarted("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    restarted.check(true, true); QTRY_COMPARE(restarted.state().value("status").toString(), "available");
    restarted.download(); QTRY_COMPARE(restarted.state().value("status").toString(), "ready");
    QCOMPARE(network.requests.size(), 3);
  }
  // Reading a 400 MB package takes seconds; the window must stay usable and quitting must not wait for it.
  void packageIsCheckedInTheBackground()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}, {metadata()}, {metadata()}};
    int launches = 0;
    const auto launcher = [&](const QString&, AppUpdatePolicy::Package) { ++launches; return true; };
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, launcher);
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      QStringList shown;
      connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
        if (state.value("received") == state.value("size")) shown << state.value("status").toString(); });
      updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
      // The page words a complete download that is not ready yet as being checked.
      QVERIFY(shown.size() >= 2); QCOMPARE(shown.last(), "ready"); QCOMPARE(shown.at(shown.size() - 2), "downloading");
    }
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, launcher);
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.download(); QCOMPARE(updater.state().value("status").toString(), "downloading");
      QCOMPARE(updater.state().value("received").toLongLong(), 3);
      // A canceled check reports nothing.
      updater.cancel(); QTest::qWait(100); QCOMPARE(updater.state().value("status").toString(), "available");
      updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
      QCOMPARE(network.requests.size(), 3);
      updater.install(); QCOMPARE(updater.state().value("status").toString(), "installing"); QCOMPARE(launches, 0);
      // Closed before the check ended: nothing is launched.
    }
    QTest::qWait(100); QCOMPARE(launches, 0);
    // A package of the right size and the wrong content is downloaded again.
    QFile file(offeredPackage(dir.filePath("cache")) + "/TigerestTheater-2.0.0-x64.exe");
    QVERIFY(file.open(QIODevice::WriteOnly)); QCOMPARE(file.write("xyz"), 3); file.close();
    network.responses = {{metadata()}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, launcher);
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    QCOMPARE(network.requests.size(), 5);
    QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(), "abc");
  }
#ifdef Q_OS_WIN
  void savingThePackageNeverHoldsTheWindow()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}};
    std::unique_ptr<NameHolder> scanner;
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network,
      [](const QString&, AppUpdatePolicy::Package) { return true; });
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    const QString package = offeredPackage(dir.filePath("cache")) + "/TigerestTheater-2.0.0-x64.exe";
    // The last "downloading" of a complete package comes before it is saved.
    connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
      if (!scanner && state.value("status") == "downloading" && state.value("received") == state.value("size"))
        scanner = std::make_unique<NameHolder>(package + ".part"); });
    QElapsedTimer beat; qint64 longest = 0; QTimer heart; heart.setInterval(10);
    connect(&heart, &QTimer::timeout, &updater, [&] { longest = qMax(longest, beat.restart()); });
    beat.start(); heart.start();
    updater.download(); QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 15000);
    longest = qMax(longest, beat.elapsed());
    QVERIFY(scanner); QVERIFY(scanner->held); QVERIFY2(scanner->asked, "the rename was never held");
    QVERIFY2(longest < 700, qPrintable(QString("the window stood still for %1 ms").arg(longest)));
    QFile file(package); QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(), "abc");
    QVERIFY(!QFile::exists(package + ".part"));
  }
  void cancelWhileSavingLeavesTheFinishedPackage()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}};
    std::unique_ptr<NameHolder> scanner;
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network,
      [](const QString&, AppUpdatePolicy::Package) { return true; });
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    const QString package = offeredPackage(dir.filePath("cache")) + "/TigerestTheater-2.0.0-x64.exe";
    connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
      if (!scanner && state.value("status") == "downloading" && state.value("received") == state.value("size"))
        scanner = std::make_unique<NameHolder>(package + ".part"); });
    updater.download(); QTRY_VERIFY_WITH_TIMEOUT(scanner && scanner->asked, 10000);
    // Pause and continue while the scanner still holds it: neither runs into the rename.
    QVERIFY(updater.state().value("installAfterDownload").toBool());
    updater.cancel(); updater.download();
    QVERIFY(updater.state().value("error").toString().isEmpty());
    QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 10000);
    QVERIFY(QFile::exists(package)); QVERIFY(!QFile::exists(package + ".part"));
    QVERIFY(!updater.state().value("installAfterDownload").toBool());
    QCOMPARE(network.requests.size(), 2);
  }
#endif
  // A package directory as an earlier version left it: named after the package's digest, with a lock nobody holds.
  static QString oldPackage(const QString& cache, char digit, const QString& name)
  {
    const QString directory = cache + "/" + QString(64, QLatin1Char(digit));
    if (!QDir().mkpath(directory)) qFatal("no package directory");
    for (const auto& path : {directory + "/" + name, directory + "/download.json"})
    { QFile file(path); if (!file.open(QIODevice::WriteOnly) || file.write("old") != 3) qFatal("no package file"); }
    return directory;
  }
  static QString offeredPackage(const QString& cache)
  { return cache + "/ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"; }
  void releaseListRemovesEveryPackageButTheOfferedOne()
  {
    QTemporaryDir dir; FixtureNetwork network; const QString cache = dir.filePath("cache");
    network.responses = {{metadata()}, {"abc"}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    }
    const QString first = oldPackage(cache, '1', "TigerestTheater-0.8.0-x64.exe");
    const QString second = oldPackage(cache, '2', "TigerestTheater-0.9.0-x64.exe.part");
    // Nothing the updater did not create is touched.
    const QString other = cache + "/keep"; QVERIFY(QDir().mkpath(other));
    const QString nested = oldPackage(cache, '3', "TigerestTheater-0.7.0-x64.exe"); QVERIFY(QDir().mkpath(nested + "/folder"));
    QFile loose(cache + "/" + QString(64, '4')); QVERIFY(loose.open(QIODevice::WriteOnly)); loose.close();
    network.responses = {{metadata()}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QVERIFY(!QFileInfo::exists(first)); QVERIFY(!QFileInfo::exists(second));
    QVERIFY(QFileInfo(other).isDir()); QVERIFY(QFileInfo(nested + "/folder").isDir()); QVERIFY(loose.exists());
    // The offered package is still the verified one: no new download.
    updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready"); QCOMPARE(network.requests.size(), 3);
  }
  void launchAfterInstallingRemovesThePackage_data()
  {
    QTest::addColumn<bool>("enabled");
    QTest::newRow("checks on, offline") << true;
    QTest::newRow("checks off") << false;
  }
  void launchAfterInstallingRemovesThePackage()
  {
    QFETCH(bool, enabled);
    QTemporaryDir dir; FixtureNetwork network; const QString cache = dir.filePath("cache");
    network.responses = {{metadata()}, {"abc"}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    }
    const QString old = oldPackage(cache, '1', "TigerestTheater-0.9.0-x64.exe");
    {
      // Not installed yet: the downloaded release stays, everything before it goes.
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
      updater.check(false, enabled);
      QVERIFY(!QFileInfo::exists(old)); QVERIFY(QFileInfo::exists(offeredPackage(cache) + "/TigerestTheater-2.0.0-x64.exe"));
      QCOMPARE(updater.state().value("status").toString(), enabled ? "available" : "idle");
    }
    AppUpdater installed("2.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
    installed.check(false, enabled);
    QVERIFY(!QFileInfo::exists(offeredPackage(cache)));
    QCOMPARE(installed.state().value("status").toString(), enabled ? "checking" : "idle");
    QCOMPARE(installed.state().value("version").toString(), "");
  }
  void rememberedReleaseDownloadRemovesOldPackages()
  {
    QTemporaryDir dir; FixtureNetwork network; const QString cache = dir.filePath("cache");
    network.responses = {{metadata()}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
      updater.check(false, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    }
    network.responses = {{metadata(), 200, {}, true}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
    updater.check(false, true); QCOMPARE(updater.state().value("status").toString(), "available");
    const QString old = oldPackage(cache, '1', "TigerestTheater-0.9.0-x64.exe");
    updater.download(); QVERIFY(!QFileInfo::exists(old));
    QTRY_COMPARE(updater.state().value("status").toString(), "ready");
  }
  void packageAnotherWindowIsDownloadingStays()
  {
    QTemporaryDir dir; FixtureNetwork network; const QString cache = dir.filePath("cache"); network.responses = {{metadata()}, {metadata()}};
    const QString busy = oldPackage(cache, '1', "TigerestTheater-0.9.0-x64.exe.part");
    QLockFile owner(busy + "/download.lock"); owner.setStaleLockTime(0); QVERIFY(owner.tryLock(0));
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, cache, dir.filePath("prefs.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QVERIFY(QFileInfo::exists(busy + "/TigerestTheater-0.9.0-x64.exe.part"));
    owner.unlock();
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QVERIFY(!QFileInfo::exists(busy));
  }
  void interruptedTransferResumesExactRangeAndVerifies()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()}, {"a", 200, {}, false, {{"ETag", "\"asset-v1\""}, {"Content-Length", "3"}}, QNetworkReply::RemoteHostClosedError},
      {"bc", 206, {}, false, {{"ETag", "\"asset-v1\""}, {"Content-Range", "bytes 1-2/3"}, {"Content-Length", "2"}}}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 5000);
    QCOMPARE(network.requestDetails.size(), 3);
    QCOMPARE(network.requestDetails.last().rawHeader("Range"), QByteArray("bytes=1-"));
    QCOMPARE(network.requestDetails.last().rawHeader("If-Range"), QByteArray("\"asset-v1\""));
    QCOMPARE(updater.state().value("received").toLongLong(), 3);
  }
  void restartKeepsPartialAndIgnoredRangeRestartsSafely()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()}, {"a", 200, {}, true, {{"ETag", "\"asset-v1\""}, {"Content-Length", "3"}}}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
      updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.download(); FixtureReply *reply = nullptr;
      // The metadata reply is deleteLater'd before QTRY returns; locate the pending package reply.
      for (auto *item : network.findChildren<QNetworkReply*>()) if (!item->isFinished()) reply = static_cast<FixtureReply*>(item);
      QVERIFY(reply); emit reply->readyRead();
      QCOMPARE(updater.state().value("received").toLongLong(), 1);
      updater.cancel(); QCOMPARE(updater.state().value("received").toLongLong(), 1);
    }
    network.responses = {{metadata()}, {"abc", 200, {}, false, {{"ETag", "\"asset-v2\""}, {"Content-Length", "3"}}}};
    AppUpdater restarted("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    restarted.check(true, true); QTRY_COMPARE(restarted.state().value("status").toString(), "available");
    QCOMPARE(restarted.state().value("received").toLongLong(), 1);
    restarted.download(); QTRY_COMPARE(restarted.state().value("status").toString(), "ready");
    QCOMPARE(network.requestDetails.last().rawHeader("Range"), QByteArray("bytes=1-"));
    QCOMPARE(restarted.state().value("received").toLongLong(), 3);
  }
  void invalidRangeNeverAppendsAndCancellationStopsRetry()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()}, {"a", 200, {}, false, {{"ETag", "\"asset-v1\""}}, QNetworkReply::RemoteHostClosedError},
      {"bc", 206, {}, false, {{"ETag", "\"asset-v1\""}, {"Content-Range", "bytes 0-1/3"}}}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available"); updater.download();
    QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 5000);
    QCOMPARE(network.requestDetails.size(), 4);
    QVERIFY(network.requestDetails.last().rawHeader("Range").isEmpty());
    network.responses = {{metadata()}, {"a", 200, {}, false, {{"ETag", "\"asset-v1\""}}, QNetworkReply::RemoteHostClosedError}};
    AppUpdater other("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("other"), dir.filePath("other-skip.json"), &network, {});
    other.check(true, true); QTRY_COMPARE(other.state().value("status").toString(), "available"); other.download();
    QTRY_VERIFY(other.state().value("retrying").toBool());
    other.cancel(); const auto count = network.requests.size();
    QTest::qWait(1200); QCOMPARE(network.requests.size(), count);
    QCOMPARE(other.state().value("received").toLongLong(), 1);
    QVERIFY(!other.state().value("installAfterDownload").toBool());
  }
  void automaticCheckRunsOnceAndManualBypassesDisabled()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(false, false); QCOMPARE(updater.state().value("status").toString(), "idle");
    updater.check(false, true); QVERIFY(network.requests.isEmpty());
    updater.check(true, false);
    QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QCOMPARE(network.requests.first(), QUrl("https://api.github.com/repos/Tigerest/Tigerest-Theater/releases?per_page=30"));
    QVERIFY(updater.state().value("manual").toBool());
    updater.check(false, true); QCOMPARE(network.requests.size(), 1);
  }
  void skippedVersionPersistsAndManualBypassesIt()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {metadata()}, {metadata()}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
      updater.check(false, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
      updater.skip(); QCOMPARE(updater.state().value("status").toString(), "idle");
    }
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(false, true); QTRY_COMPARE(network.requests.size(), 2);
    QTRY_COMPARE(updater.state().value("status").toString(), "idle");
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
  }
  void rememberedReleaseShowsAtOnceAndRefreshesSilently()
  {
    QTemporaryDir dir; FixtureNetwork network;
    auto releases = QJsonDocument::fromJson(metadata()).array();
    auto release = releases.first().toObject();
    release["body"] = R"(Notes <!-- tigerest-mirrors {"baidu":"https://pan.baidu.com/s/1AbCdEf?pwd=ab12"} -->)";
    releases[0] = release;
    const auto launch = [&] { return std::make_unique<AppUpdater>("1.0.0", AppUpdatePolicy::Package::WindowsInstaller,
      dir.filePath("cache"), dir.filePath("prefs.json"), &network, AppUpdater::Launcher{}); };
    network.responses = {{QJsonDocument(releases).toJson()}};
    {
      auto first = launch(); first->check(false, true);
      QCOMPARE(first->state().value("status").toString(), "checking");
      QTRY_COMPARE(first->state().value("status").toString(), "available");
      QVERIFY(!first->state().value("cached").toBool());
      QCOMPARE(first->state().value("mirrors").toMap().value("baidu").toString(), "https://pan.baidu.com/s/1AbCdEf?pwd=ab12");
    }
    // Next launch: shown before the network answers; a failed refresh keeps it.
    network.responses = {{{}, 503}};
    auto second = launch(); QStringList statuses;
    connect(second.get(), &AppUpdater::changed, this, [&](const QVariantMap& state) { statuses.append(state.value("status").toString()); });
    second->check(false, true);
    QCOMPARE(second->state().value("status").toString(), "available");
    QVERIFY(second->state().value("cached").toBool());
    QCOMPARE(second->state().value("notes").toString(), "Notes");
    QCOMPARE(network.requests.size(), 2);
    QTest::qWait(100);
    QCOMPARE(statuses, QStringList{"available"});
    // A withdrawn release is forgotten by the refresh.
    network.responses = {{"[]"}};
    auto third = launch(); third->check(false, true);
    QCOMPARE(third->state().value("status").toString(), "available");
    QTRY_COMPARE(third->state().value("status").toString(), "current");
    network.responses = {{"[]", 200, {}, true}};
    auto fourth = launch(); fourth->check(false, true);
    QCOMPARE(fourth->state().value("status").toString(), "checking");
    fourth->cancel();
  }
  void netdiskButtonsOpenTheVersionFolder()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()},
      {R"({"data":{"stoken":"a+b/c="}})"},
      {R"({"data":{"list":[{"fid":"f1","file_name":"notes.txt","dir":false},{"fid":"root1","file_name":"Tigerest-Theater","dir":true}]}})"},
      {R"({"data":{"list":[{"fid":"f204","file_name":"2.0.4","dir":true},{"fid":"f200","file_name":"2.0.0","dir":true}]}})"},
      {"<html></html>", 200, {}, false, {{"Set-Cookie", "BAIDUID=abc123; path=/; domain=.baidu.com"}}},
      {R"({"errno":0,"list":[{"isdir":1,"server_filename":"Tigerest-Theater","path":"/software/Tigerest-Theater"}]})"},
      {R"({"errno":0,"list":[{"isdir":"1","server_filename":"2.0.0","path":"/software/Tigerest-Theater/2.0.0"}]})"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    QList<QUrl> opened;
    connect(&updater, &AppUpdater::openUrl, this, [&](const QUrl& url) { opened.append(url); });
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.openMirror("quark");
    updater.openMirror("quark");
    QTRY_COMPARE(opened.size(), 1);
    QCOMPARE(opened.first().toString(QUrl::FullyEncoded), "https://pan.quark.cn/s/88e6f7a795b4#/list/share/f200");
    QCOMPARE(network.requests.at(1).toString(), "https://drive-h.quark.cn/1/clouddrive/share/sharepage/token?pr=ucpro&fr=pc");
    QVERIFY(network.requests.at(2).toString(QUrl::FullyEncoded).contains("stoken=a%2Bb%2Fc%3D&pdir_fid=0&"));
    QVERIFY(network.requests.at(3).toString(QUrl::FullyEncoded).contains("&pdir_fid=root1&"));
    updater.openMirror("baidu");
    QTRY_COMPARE(opened.size(), 2);
    QCOMPARE(opened.last().toString(QUrl::FullyEncoded),
      "https://pan.baidu.com/s/58azzOU4piiB3miyZqA1dig#list/path=%2Fsoftware%2FTigerest-Theater%2F2.0.0");
    QCOMPARE(network.requests.at(4), QUrl("https://pan.baidu.com/s/58azzOU4piiB3miyZqA1dig"));
    QCOMPARE(network.requests.at(5).toString(QUrl::FullyEncoded),
      "https://pan.baidu.com/share/list?shorturl=8azzOU4piiB3miyZqA1dig&page=1&num=100&web=1&root=1");
    QCOMPARE(network.requests.at(6).toString(QUrl::FullyEncoded),
      "https://pan.baidu.com/share/list?shorturl=8azzOU4piiB3miyZqA1dig&page=1&num=100&web=1&dir=%2Fsoftware%2FTigerest-Theater&root=0");
    const auto cookies = network.requestDetails.at(6).header(QNetworkRequest::CookieHeader).value<QList<QNetworkCookie>>();
    QCOMPARE(cookies.size(), 1); QCOMPARE(cookies.first().name(), "BAIDUID"); QCOMPARE(cookies.first().value(), "abc123");
    QCOMPARE(network.requests.size(), 7);
  }
  void netdiskButtonsFallBackToTheShare()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()},
      {R"({"data":{"stoken":"token"}})"}, {R"({"data":{"list":[{"fid":"f300","file_name":"3.0.0","dir":true}]}})"}, {"{}"},
      {{}, 503},
      {"<html></html>"}, {R"({"errno":9019,"errmsg":"need verify"})"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    QList<QUrl> opened;
    connect(&updater, &AppUpdater::openUrl, this, [&](const QUrl& url) { opened.append(url); });
    updater.openMirror("quark");
    QTest::qWait(50); QVERIFY(opened.isEmpty());
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    // A missing version folder, an unreachable service and a refused listing all open the share.
    for (const char* kind : {"quark", "quark", "baidu"})
    {
      const int count = opened.size();
      updater.openMirror(kind);
      QTRY_COMPARE(opened.size(), count + 1);
      QCOMPARE(opened.last(), QUrl(QString(kind) == "quark" ? AppUpdatePolicy::DefaultQuarkShare : AppUpdatePolicy::DefaultBaiduShare));
    }
    updater.openMirror("other");
    QTest::qWait(50); QCOMPARE(opened.size(), 3);
  }
  void liveSharesResolveTheVersionFolder()
  {
    // Reads the production shares anonymously; run with TIGEREST_LIVE_NETDISK=<released version>.
    const QString version = qEnvironmentVariable("TIGEREST_LIVE_NETDISK");
    if (version.isEmpty()) QSKIP("TIGEREST_LIVE_NETDISK is not set");
    QNetworkAccessManager network; NetdiskFolder folder(&network);
    for (const char* share : {AppUpdatePolicy::DefaultQuarkShare, AppUpdatePolicy::DefaultBaiduShare})
    {
      QUrl page;
      folder.resolve(QUrl(share), version, [&](const QUrl& url) { page = url; });
      QTRY_VERIFY_WITH_TIMEOUT(!page.isEmpty(), 15000);
      qInfo().noquote() << page.toString(QUrl::FullyEncoded);
      QVERIFY2(page.hasFragment(), "version folder not found");
    }
  }
  void liveDownloadThroughTheFirstProxy()
  {
    // Downloads the latest Windows installer from GitHub's production release through the first accelerator and
    // verifies it against the API digest; run with TIGEREST_LIVE_PROXY=<a version older than the latest release>.
    const QString version = qEnvironmentVariable("TIGEREST_LIVE_PROXY");
    if (version.isEmpty()) QSKIP("TIGEREST_LIVE_PROXY is not set");
    QTemporaryDir dir; QNetworkAccessManager network;
    AppUpdater updater(version, AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    QStringList sources;
    connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
      const auto source = state.value("source").toString();
      if (!source.isEmpty() && sources.value(sources.size() - 1) != source) sources << source;
    });
    updater.check(true, true); QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "available", 30000);
    QElapsedTimer clock; clock.start(); updater.download();
    QTRY_VERIFY_WITH_TIMEOUT(updater.state().value("status") == "ready" || updater.state().value("status") == "error", 600000);
    const auto bytes = updater.state().value("size").toLongLong();
    qInfo().noquote() << updater.state().value("version").toString() << bytes << "bytes in" << clock.elapsed() << "ms via" << sources.join(" -> ")
      << updater.state().value("error").toString();
    QCOMPARE(updater.state().value("status").toString(), "ready");
    QCOMPARE(sources.value(0), "gh-proxy.com");
  }
  void rememberedReleaseIsNotShownOnceInstalledOrIgnored()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {metadata(), 200, {}, true}, {metadata(), 200, {}, true}};
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
      updater.check(false, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    }
    AppUpdater installed("2.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    installed.check(false, true); QCOMPARE(installed.state().value("status").toString(), "checking"); installed.cancel();
    {
      AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
      updater.check(false, true); QCOMPARE(updater.state().value("status").toString(), "available");
      updater.skip(); QCOMPARE(updater.state().value("status").toString(), "idle");
    }
    AppUpdater ignored("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("prefs.json"), &network, {});
    ignored.check(false, true); QCOMPARE(ignored.state().value("status").toString(), "checking"); ignored.cancel();
  }
  void startupCannotDowngradeAnExplicitCheckToSilent()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata(), 200, {}, true}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true);
    updater.check(false, true);
    QVERIFY(updater.state().value("manual").toBool());
    QCOMPARE(network.requests.size(), 1);
    updater.cancel();
  }
  void deferSurvivesDocumentReloadButNotManualCheck()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {metadata()}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(false, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.defer(); QVERIFY(updater.state().value("deferred").toBool());
    updater.check(false, true); QVERIFY(updater.state().value("deferred").toBool()); QCOMPARE(network.requests.size(), 1);
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    QVERIFY(!updater.state().value("deferred").toBool());
  }
  void downloadVerifiesBeforeReadyAndInstallRechecks()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"abc"}};
    QString launched; int launches = 0;
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network,
      [&](const QString& path, AppUpdatePolicy::Package package) { launched = path; ++launches; return package == AppUpdatePolicy::Package::WindowsInstaller; });
    updater.install(); QVERIFY(launched.isEmpty());
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QVERIFY(updater.state().value("installAfterDownload").toBool());
    QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    QVERIFY(updater.state().value("installAfterDownload").toBool()); // Survives a web document replacement.
    QCOMPARE(updater.state().value("received").toLongLong(), 3);
    QVERIFY(updater.state().value("autoRestart").toBool());
    updater.install(true); QCOMPARE(updater.state().value("status").toString(), "installing");
    QTRY_COMPARE(launches, 1); QVERIFY(QFile::exists(launched));
    QVERIFY(!updater.state().value("installAfterDownload").toBool());
    updater.install(true); updater.install(); QTest::qWait(100); QCOMPARE(launches, 1); // Nothing relaunches the running installer.
    updater.installerReturned("安装已取消"); // e.g. its UAC prompt was declined
    QCOMPARE(updater.state().value("status").toString(), "ready"); QCOMPARE(updater.state().value("error").toString(), "安装已取消");
    updater.install(); QTRY_COMPARE(launches, 2);
    updater.installerReturned({});
    QFile file(launched); QVERIFY(file.open(QIODevice::WriteOnly)); file.write("abd"); file.close();
    launched.clear(); updater.install(); QTRY_COMPARE(updater.state().value("status").toString(), "error");
    QVERIFY(launched.isEmpty()); QCOMPARE(launches, 2);
  }
  void rejectsDamagedDownloadThenAllowsRetry()
  {
    // The accelerated package fails GitHub's digest, so the release URL is tried alone; it fails too.
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"bad"}, {"bad"}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "error");
    QVERIFY(!updater.state().value("error").toString().isEmpty());
    QCOMPARE(updater.state().value("version").toString(), "2.0.0");
    QCOMPARE(network.requests.mid(1), (QList<QUrl>{QUrl("https://gh-proxy.com/" + Release), QUrl(Release)}));
    QVERIFY(network.requestDetails.last().rawHeader("Range").isEmpty());
    updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    QCOMPARE(network.requests.last(), QUrl("https://gh-proxy.com/" + Release));
  }
  void downloadsThroughTheProxiesBeforeTheReleaseUrl()
  {
    // A refusing and an unavailable accelerator are skipped; the release URL then delivers the package.
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {{}, 404}, {{}, 503}, {"abc"}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    QStringList sources;
    connect(&updater, &AppUpdater::changed, &updater, [&](const QVariantMap& state) {
      if (state.value("status") == "downloading" && sources.value(sources.size() - 1) != state.value("source").toString())
        sources << state.value("source").toString();
    });
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 15000);
    QCOMPARE(network.requests.mid(1), (QList<QUrl>{QUrl("https://gh-proxy.com/" + Release), QUrl("https://ghproxy.net/" + Release), QUrl(Release)}));
    QCOMPARE(sources, (QStringList{"gh-proxy.com", "ghproxy.net", "github.com"}));
  }
  void progressingProxyIsResumedAndMisbehavingProxyIsSkipped()
  {
    QTemporaryDir dir; FixtureNetwork network;
    network.responses = {{metadata()}, {"a", 200, {}, false, {{"ETag", "\"asset\""}}, QNetworkReply::RemoteHostClosedError},
      {"bc", 206, {}, false, {{"ETag", "\"asset\""}, {"Content-Range", "bytes 1-2/3"}}}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QTRY_COMPARE_WITH_TIMEOUT(updater.state().value("status").toString(), "ready", 10000);
    QCOMPARE(network.requests.last(), QUrl("https://gh-proxy.com/" + Release));
    QCOMPARE(network.requestDetails.last().rawHeader("Range"), QByteArray("bytes=1-"));
    // An untrusted redirect or a wrong length from an accelerator moves on instead of failing the download.
    QTemporaryDir other; FixtureNetwork second;
    second.responses = {{metadata()}, {{}, 302, QUrl("http://example.com/package")}, {"abcd", 200, {}, false, {{"Content-Length", "4"}}}, {"abc"}};
    AppUpdater skipping("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, other.filePath("cache"), other.filePath("skip.json"), &second, {});
    skipping.check(true, true); QTRY_COMPARE(skipping.state().value("status").toString(), "available");
    skipping.download(); QTRY_COMPARE_WITH_TIMEOUT(skipping.state().value("status").toString(), "ready", 15000);
    QCOMPARE(second.requests.mid(1), (QList<QUrl>{QUrl("https://gh-proxy.com/" + Release), QUrl("https://ghproxy.net/" + Release), QUrl(Release)}));
  }
  void rejectsInsecureRedirectsAndOversizedMetadata()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{{}, 302, QUrl("http://api.github.com/downgrade")}, {QByteArray(AppUpdatePolicy::MaximumMetadataBytes + 1, ' ')}};
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network, {});
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "error");
    QCOMPARE(network.requests.size(), 1);
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "error");
    QVERIFY(updater.state().value("version").toString().isEmpty());
  }
  void cancelReturnsToAvailableAndCannotInstallPartial()
  {
    QTemporaryDir dir; FixtureNetwork network; network.responses = {{metadata()}, {"ab", 200, {}, true}, {"abc"}};
    bool launched = false;
    AppUpdater updater("1.0.0", AppUpdatePolicy::Package::WindowsInstaller, dir.filePath("cache"), dir.filePath("skip.json"), &network,
      [&](const QString&, AppUpdatePolicy::Package) { launched = true; return true; });
    updater.check(true, true); QTRY_COMPARE(updater.state().value("status").toString(), "available");
    updater.download(); QCOMPARE(updater.state().value("status").toString(), "downloading");
    updater.cancel(); QCOMPARE(updater.state().value("status").toString(), "available");
    QVERIFY(!updater.state().value("installAfterDownload").toBool());
    updater.install(); QVERIFY(!launched);
    updater.download(); QTRY_COMPARE(updater.state().value("status").toString(), "ready");
    // Mutating the completed package must never reach the OS launcher.
    QDirIterator files(dir.filePath("cache"), {"*.exe"}, QDir::Files, QDirIterator::Subdirectories);
    QVERIFY(files.hasNext()); QFile file(files.next()); QVERIFY(file.open(QIODevice::WriteOnly)); file.write("xyz"); file.close();
    updater.install(); QTRY_COMPARE(updater.state().value("status").toString(), "error"); QVERIFY(!launched);
  }
};
QTEST_GUILESS_MAIN(TestAppUpdater)
#include "test_appupdater.moc"

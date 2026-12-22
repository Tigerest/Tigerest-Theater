#pragma once

#include "AppUpdatePolicy.h"
#include "NetdiskFolder.h"
#include "ReleaseFeed.h"
#include <QObject>
#include <QVariantMap>
#include <QPointer>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QFile>
#include <QTimer>
#include <QElapsedTimer>
#include <QLockFile>
#include <atomic>
#include <memory>
#include <functional>

// Only native code supplies configuration, transport and a package launcher.
// The WebChannel surface forwards parameterless actions to this owner.
class AppUpdater : public QObject
{
  Q_OBJECT
public:
  using Launcher = std::function<bool(const QString&, AppUpdatePolicy::Package)>;
  AppUpdater(const QString& currentVersion, AppUpdatePolicy::Package package,
             const QString& cacheDirectory, const QString& preferencePath,
             QNetworkAccessManager* network, Launcher launcher, QObject* parent = nullptr);
  ~AppUpdater() override;
  QVariantMap state() const;
  // The signed release feed asked before the GitHub API; without one only GitHub is asked.
  void setReleaseFeed(const QUrl& feed, const ReleaseFeed::Keys& keys,
                      std::function<QDateTime()> now = &QDateTime::currentDateTimeUtc)
  { m_releaseFeed = feed; m_feedKeys = keys; m_now = std::move(now); }
  void check(bool manual, bool enabled);
  void download();
  void install(bool automatic = false);
  // The silent installer ended without closing the app, e.g. its UAC prompt was declined.
  void installerReturned(const QString& message);
  void cancel();
  void skip();
  void defer();
  // Opens the release's netdisk folder page ("quark" or "baidu"), or the share when it is not found.
  void openMirror(const QString& kind);
signals:
  void changed(const QVariantMap& state);
  void openUrl(const QUrl& url);
private:
  void publish(const QString& status, const QString& error = {});
  // Asks the release feed when there is one, else the GitHub API.
  void requestReleases();
  void request(const QUrl& url, bool metadata, int redirects = 0);
  void receive(QNetworkReply* reply, bool metadata);
  void finish(QNetworkReply* reply, bool metadata, int redirects);
  void fail(const QString& message, bool discard = false);
  void clearTransfer(bool discard = false);
  bool acceptDownloadHeaders(QNetworkReply* reply);
  bool saveDownloadMetadata();
  bool restoreDownloadMetadata();
  void refreshCachedProgress();
  // Deletes every downloaded package except the offered release's.
  void removeOldPackages();
  // Checks the package's size and SHA-256 on a worker thread. done runs on this thread, and not at all
  // once the transfer was cleared or the updater is gone.
  void verify(const QString& path, std::function<void(bool)> done);
  // Gives the checked download its final name, on a worker thread as well: the rename waits for whoever
  // holds the installer, such as a virus scanner. Reports show it freezing the window for 14 to 16 seconds.
  void savePackage(std::function<void(bool)> done);
  // Runs work on a worker thread and done(result) on this one, unless stopVerifying() came first.
  void runInBackground(std::function<bool(const std::atomic_bool&)> work, std::function<void(bool)> done);
  void stopVerifying();
  // A finished package of the offered size; only verify() tells whether it is the right one.
  bool hasPackage() const;
  // Takes the writer lock and downloads; recheck looks again for a package another window just finished.
  void startDownload(bool recheck);
  void openPartial();
  void packageReady();
  void beginDownloadRequest();
  void completeDownload();
  void launchPackage();
  void retryDownload(const QString& message, bool switchSource = false);
  void restartDownload();
  // Retries on the next source when an accelerator misbehaves; false on the release URL itself.
  bool skipProxy(const QString& message);
  QJsonObject preferences() const;
  bool savePreferences(const QJsonObject& preferences);
  void rememberCandidate(const QJsonArray& releases);
  bool restoreCandidate();
  const QString m_currentVersion;
  const AppUpdatePolicy::Package m_package;
  const QString m_cacheDirectory;
  const QString m_preferencePath;
  QNetworkAccessManager* m_network;
  Launcher m_launcher;
  QUrl m_releaseFeed;
  ReleaseFeed::Keys m_feedKeys;
  std::function<QDateTime()> m_now;
  // The metadata request in flight is the release feed's; any failure of it falls back to GitHub.
  bool m_feedRequest = false;
  NetdiskFolder* m_folders = nullptr;
  QPointer<QNetworkReply> m_reply;
  QFile m_file;
  QByteArray m_metadata;
  AppUpdatePolicy::Candidate m_candidate;
  QVariantMap m_state;
  QString m_downloadDirectory;
  QString m_readyPath;
  QString m_metadataPath;
  QByteArray m_etag;
  std::unique_ptr<QLockFile> m_cacheLock;
  // Set while a package is being checked or saved; stops that check when true.
  std::shared_ptr<std::atomic_bool> m_verifying;
  bool m_saving = false; // the checked package waits for its final name
  QTimer m_retryTimer;
  QElapsedTimer m_transferClock;
  QElapsedTimer m_progressClock;
  qint64 m_requestOffset = 0;
  qint64 m_progressHighWater = 0;
  int m_retryCount = 0;
  // Index into AppUpdatePolicy::downloadSources(); the release URL alone once a package failed its digest.
  int m_source = 0;
  bool m_directOnly = false;
  bool m_headersAccepted = false;
  bool m_restartedFresh = false;
  bool m_automaticAttempted = false;
  // A remembered release is on screen while its metadata is refreshed in the background.
  bool m_silentRefresh = false;
  bool m_packageOpened = false;
};

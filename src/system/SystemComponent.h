#ifndef __SYSTEM_COMPONENT_H__
#define __SYSTEM_COMPONENT_H__

#include "ComponentManager.h"
#include <QTimer>
#include <QNetworkReply>
#include <QNetworkAccessManager>
#include <QJSValue>
#include <QHash>
#include <QPointer>
#include <QFile>
#include <QUrl>
#include <memory>
#include <utility>
#include "AddressWatch.h"
#include "utils/Utils.h"
#include "Paths.h"
#include "Names.h"

// System modifiers
#define SYSTEM_MODIFIER_OPENELEC "OpenELEC"

// Network timeouts (milliseconds)
constexpr int NETWORK_REQUEST_TIMEOUT_MS = 30000;
constexpr int CONNECTIVITY_REQUEST_TIMEOUT_MS = 5000;

class AddressPage;
class AppUpdater;
class CommunityBridge;
class MainThreadWatchdog;

class SystemComponent : public ComponentBase
{
  Q_OBJECT
  DEFINE_SINGLETON(SystemComponent);

public:
  Q_PROPERTY(bool isMacos READ platformIsMac CONSTANT)
  Q_PROPERTY(bool isWindows READ platformIsWindows CONSTANT)
  Q_PROPERTY(bool isLinux READ platformIsLinux CONSTANT)
  Q_PROPERTY(bool isFreeBSD READ platformIsFreeBSD CONSTANT)
  Q_PROPERTY(qreal scale MEMBER m_scale CONSTANT)

  bool componentExport() override { return true; }
  const char* componentName() override { return "system"; }
  bool componentInitialize() override;
  void componentPostInitialize() override;

  Q_INVOKABLE QVariantMap systemInformation() const;
  Q_INVOKABLE void exit();
  Q_INVOKABLE static void restart();

  Q_INVOKABLE void jsLog(int level, QString text);

  // automatic: the chooser's repeat by itself. It never goes to a server that calls itself something else.
  Q_INVOKABLE void checkServerConnectivity(QString url, bool automatic = false);
  Q_INVOKABLE void cancelServerConnectivity();
  // trouble: empty for an answer of the server, else "no-answer", "offline" or "stranger", and asking
  // again later may help.
  Q_SIGNAL void serverConnectivityResult(QString url, bool success, QString resolvedUrl, QString errorMessage, QString trouble);
  Q_INVOKABLE bool isAddressOnLocalSubnet(const QString& address) const;

  static QString extractBaseUrl(const QString& url);
  // What openExternalUrl opens: an http or https address with a host.
  static bool isWebAddress(const QString& url);
  void resolveUrl(const QString& url, std::function<void(const QString&)> callback,
                  int timeoutMs = NETWORK_REQUEST_TIMEOUT_MS);

  Q_INVOKABLE QString getUserAgent();

  Q_INVOKABLE QString debugInformation();
  Q_INVOKABLE void communityRequest(const QString& id, const QVariantMap& request);
  Q_INVOKABLE void communitySourceAvatar(const QString& id, const QVariantMap& session);
  Q_INVOKABLE void communityCancel(const QString& id);
  Q_INVOKABLE QVariantMap communityCredential(const QString& operation, const QString& key, const QString& value);
  Q_INVOKABLE bool communitySetEmbySession(const QVariantMap& session);
  Q_INVOKABLE bool communitySetUser(const QString& token, double until);
  Q_SIGNAL void communityResponse(const QString& id, const QVariantMap& result);
  QString communityMappingAuthFile() const;
  QString communityUserAuthFile() const;
  QString communityAuthGeneration() const;
  Q_INVOKABLE bool setReportDiagnosticsScope(const QString& key);
  Q_INVOKABLE QVariantMap collectReportDiagnostics() const;
  // Main-thread stalls for automatic fault reports. The unfinished fault is the
  // one a previous process never recovered from; it is returned once.
  Q_INVOKABLE QVariantMap takeUnfinishedFault();
  Q_SIGNAL void mainThreadStallRecovered(const QVariantMap& fault);

  Q_INVOKABLE QStringList networkAddresses() const;

  Q_INVOKABLE void openExternalUrl(const QString& url);
  Q_INVOKABLE void openServerSettings();
  Q_SIGNAL void serverSettingsRequested();
  Q_INVOKABLE bool finishServerSelection(const QString& server, const QString& mode, const QString& target, const QString& history);
  Q_SIGNAL void serverSelectionFinished(const QString& server, const QString& mode, const QString& target, const QString& history);
  // What the chooser hears of a server whose page did not come: true, or the word it has a text of its own for ("no-page").
  Q_INVOKABLE void markServerSelectionError(const QVariant& problem = true) { m_serverSelectionError = problem; }
  Q_INVOKABLE QVariant takeServerSelectionError() { return std::exchange(m_serverSelectionError, QVariant(false)); }

  // Native download/offline library API. Source URLs and authorization data are
  // kept in memory only; the persistent index contains local metadata only.
  Q_INVOKABLE QString startDownload(const QVariantMap& downloadInfo);
  Q_INVOKABLE void pauseDownload(const QString& id);
  Q_INVOKABLE void resumeDownload(const QString& id);
  Q_INVOKABLE void cancelDownload(const QString& id);
  Q_INVOKABLE void removeDownload(const QString& id);
  Q_INVOKABLE QVariantList downloads() const;
  Q_INVOKABLE QVariantMap downloadInfo(const QString& id) const;
  // Shows a finished download in the file manager (a subtitle, which the client does not play).
  Q_INVOKABLE void revealDownload(const QString& id);
  Q_INVOKABLE QString downloadsDirectory() const;

  // Local video files from the command line, a later launch or the file
  // dialog. Launches arriving together (Explorer starts one per selected file)
  // form one batch; the page takes it once the batch is complete, as
  // {items, start}. A single file plays within its folder's videos.
  void openLocalFiles(const QStringList& files, bool atStartup = false);
  Q_INVOKABLE QVariantMap takeLocalFiles();
  Q_INVOKABLE bool startedWithLocalFiles() const { return m_startedWithLocalFiles; }
  Q_INVOKABLE bool chooseLocalFiles();
  Q_SIGNAL void localFilesRequested();

  Q_INVOKABLE void runUserScript(QString script);

  Q_INVOKABLE QString getNativeShellScript();
  Q_INVOKABLE QString getWebAppearanceScript();

  Q_INVOKABLE void fetchPageForCSPWorkaround(QString url);
  Q_SIGNAL void pageContentReady(QString html, QString finalUrl, bool hadCSP);

  Q_INVOKABLE void checkForUpdates(bool manual = false);
  Q_INVOKABLE QVariantMap appUpdateState() const;
  Q_INVOKABLE void downloadAppUpdate();
  Q_INVOKABLE void installAppUpdate(bool automatic = false);
  Q_INVOKABLE void cancelAppUpdate();
  Q_INVOKABLE void skipAppUpdate();
  Q_INVOKABLE void deferAppUpdate();
  Q_INVOKABLE void openAppUpdateMirror(const QString& kind);
  Q_SIGNAL void appUpdateChanged(const QVariantMap& state);

  // called by the web-client when everything is properly inited
  Q_INVOKABLE void hello(const QString& version);

  Q_INVOKABLE QString getCapabilitiesString();
  Q_SIGNAL void capabilitiesChanged(const QString& capabilities);
  Q_SIGNAL void userInfoChanged();

  Q_SIGNAL void updateInfoEmitted(QString url);

  // possible os types type enum
  enum PlatformType
  {
    platformTypeUnknown,
    platformTypeOsx,
    platformTypeWindows,
    platformTypeLinux,
    platformTypeOpenELEC,
    platformTypeFreeBSD
  };

  // possible values for target types
  enum PlatformArch
  {
    platformArchUnknown,
    platformArchX86_32,
    platformArchX86_64,
    platformArchRpi2
  };

  inline PlatformType getPlatformType() { return m_platformType; }
  inline PlatformArch getPlatformArch() { return m_platformArch; }

  QString getPlatformTypeString() const;
  QString getPlatformArchString() const;

  inline bool isOpenELEC() const { return m_platformType == platformTypeOpenELEC; }
  bool isWebClientConnected() const { return !m_webClientVersion.isEmpty(); }

  inline QString authenticationToken() { return m_authenticationToken; }

  Q_INVOKABLE void crashApp();

  void updateScale(qreal scale);

  QSslConfiguration getSSLConfiguration();

  // For webview.qml: the server's page that did not come.
  AddressPage* addressPage() const { return m_addressPage; }

signals:
  void hostMessage(const QString& message);
  void settingsMessage(const QString& setting, const QString& value);
  void downloadsChanged(const QVariantList& downloads);
  void scaleChanged(qreal scale);

private:
  explicit SystemComponent(QObject* parent = nullptr);
  static QMap<QString, QString> networkInterfaces();

  bool platformIsWindows() const { return m_platformType == platformTypeWindows; }
  bool platformIsMac() const { return m_platformType == platformTypeOsx; }
  bool platformIsLinux() const { return m_platformType == platformTypeLinux; }
  bool platformIsFreeBSD() const { return m_platformType == platformTypeFreeBSD; }

  void setReplyTimeout(QNetworkReply* reply, int ms);
  struct ServerCheck
  {
    QString url;
    quint64 generation = 0;
    bool automatic = false;
    bool looked = false;                   // a round has been there: no second one for this check
    bool offline = false;
  };
  using ServerCheckPtr = std::shared_ptr<ServerCheck>;
  void checkServerBase(const ServerCheckPtr& check, const QString& base, bool discoverPath);
  void lookForServer(const ServerCheckPtr& check, const QString& base, const QString& event, QObject* context,
                     std::function<void(AddressWatch::Answer::What)> done);
  AddressWatch::Question addressQuestion(const QUrl& base) const;
  friend class TestSystemComponent;
  void loadDownloadIndex();
  void saveDownloadIndex() const;
  void startDownloadRequest(const QString& id, const QUrl& url, bool resume);
  void emitDownloadsChanged();

  struct ActiveDownload
  {
    QPointer<QNetworkReply> reply;
    QPointer<QFile> file;
    bool paused = false;
    bool canceled = false;
  };

  QNetworkAccessManager* m_networkManager;
  // Only the server check: its connections are thrown away when the server may have moved, and a
  // running download would go with them.
  QNetworkAccessManager* m_checkNetwork;
  AddressWatch* m_addressWatch;
  AddressPage* m_addressPage;
  AppUpdater* m_appUpdater = nullptr;
  QTimer* m_installAfterPlayback = nullptr;
#ifdef Q_OS_WIN
  class InstallerHandoff* m_installerHandoff = nullptr;
#endif
  CommunityBridge* m_communityBridge = nullptr;
  MainThreadWatchdog* m_watchdog = nullptr;
  QVariantMap m_unfinishedFault;
  PlatformType m_platformType;
  PlatformArch m_platformArch;
  bool m_doLogMessages;
  QString m_authenticationToken;
  QString m_webClientVersion;
  qreal m_scale;
  QNetworkReply* m_connectivityCheckReply;
  QNetworkReply* m_resolveUrlReply;
  quint64 m_connectivityGeneration = 0;
  QVariant m_serverSelectionError = false;
  QHash<QString, QVariantMap> m_downloads;
  QHash<QString, QUrl> m_downloadUrls;
  QHash<QString, ActiveDownload*> m_activeDownloads;
  QStringList m_localFiles;
  QTimer m_localFilesBatch;
  bool m_startedWithLocalFiles = false;
  QPointer<QObject> m_localFileDialog;
  QString m_localFileDirectory;

};

#endif

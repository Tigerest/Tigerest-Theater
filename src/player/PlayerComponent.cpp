#include "PlayerComponent.h"
#include <QSettings>
#include <QString>
#include <Qt>
#include <QDir>
#include <QFontDatabase>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QScreen>
#include <QDebug>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrlQuery>
#include <QRegularExpression>
#include "display/DisplayComponent.h"
#include "settings/SettingsComponent.h"
#include "system/SystemComponent.h"
#include "system/CommunityBridge.h"
#include "system/LocalMedia.h"
#include "utils/Utils.h"
#include "utils/Log.h"
#include "ui/WindowManager.h"
#ifdef Q_OS_MAC
#include <CoreAudio/CoreAudio.h>
#include "utils/osx/OSXUtils.h"
#include "utils/osx/SystemLoad.h"
#endif
#include "ComponentManager.h"
#include "settings/SettingsSection.h"
#include "core/ProfileManager.h"

#include "MpvVideoItem.h"
#include "ConnectionCheck.h"
#include "PlaybackIdentity.h"
#include "MpvConfigManager.h"
#include "MpvConfEditor.h"
#ifdef Q_OS_WIN
#include "power/PowerComponent.h"
#include "interpolation/windows/RifeRuntimeManager.h"
#include "interpolation/windows/RifeVSScriptRuntime.h"
#include "interpolation/windows/RifePlaybackCoordinator.h"
#include "interpolation/windows/RifeMigration.h"
#include "interpolation/windows/RifePreparationOverlay.h"
#include "interpolation/windows/RifeExtensionManager.h"
#include <QFileDialog>
#include "system/NativeFileDialog.h"
#include "Version.h"
#include "display/win/WindowsHdr.h"
#include "utils/win/SystemLoad.h"
#include "shared/Paths.h"
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
#include "interpolation/FrameInterpolationController.h"
#include "interpolation/MpvPollAccess.h"
#endif
#ifdef Q_OS_MAC
#include "interpolation/NativeInterpolationPolicy.h"
#endif
#include "AlbumArtProvider.h"
#include "EpisodeStills.h"
#include "SeekPreviews.h"
#include "PageGround.h"
#include "RangeNotice.h"
#include "WaitWords.h"
#include "utils/AddressFamilyRace.h"
#include "input/InputComponent.h"
#include <MpvController>

#include <math.h>
#include <cmath>
#include <algorithm>
#include <string.h>
#include <shared/Paths.h>
#include <QRegularExpression>
#include <QLocalSocket>
#include <QFileInfo>
#include <QThread>
#include <QThreadPool>
#include <QClipboard>
#include <QDesktopServices>
#include <QFileSystemWatcher>
#include <QProcess>
#include <QSaveFile>
#include <QJsonDocument>
#include <QStandardPaths>
#include <QUrl>

#if !defined(Q_OS_WIN)
#include <unistd.h>
#endif

#ifdef TARGET_RPI
#include <bcm_host.h>
#include <interface/vmcs_host/vcgencmd.h>
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
static void wakeup_cb(void *context)
{
  auto *player = static_cast<PlayerComponent*>(context);

  emit player->onMpvEvents();
}

// Settle time after Windows switches HDR mode, before the video output opens.
static constexpr int HdrSwitchDelayMs = 1000;

// Reply ids of external stream adds and quality-profile requests: a tag plus
// a 24-bit serial.
static constexpr uint64_t StreamAddReply = 0x55000000;
static constexpr uint64_t ProfileReply = 0x56000000;
// Reply of the seek sent by seekToKeyframe.
static constexpr uint64_t KeyframeSeekReply = 0x57000000;
// Replies of professional-mode requests: the tag plus a 24-bit serial.
static constexpr uint64_t ProReply = 0x58000000;
// Reads of an option's default value for a profile switch, by key.
static constexpr uint64_t ProfileResetReply = 0x59000000;
// Commands that add, remove or move the RTX video filter (updateRtx).
static constexpr uint64_t RtxReply = 0x5a000000;
// Reads of the Apple-native interpolation filter's statistics (Mac).
static constexpr uint64_t NativeStatsReply = 0x5b000000;
// Pictures of the curtain (StartCurtain), kept until mpv has copied them.
static constexpr uint64_t CurtainReply = 0x5c000000;
// {ok: false, error}: a professional-mode request refused (defined below).
static QVariantMap proRefusal(const QString& message);
static bool isStreamAddReply(uint64_t reply)
{
  return (reply & ~uint64_t(0xffffff)) == StreamAddReply;
}

#ifdef Q_OS_WIN
namespace {
constexpr uint64_t ApplicationQuitStop = 0x54000001;
constexpr uint64_t ApplicationQuitIdle = 0x54000002;
constexpr uint64_t ApplicationQuitVo = 0x54000003;
}
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
PlayerComponent::PlayerComponent(QObject* parent)
  : ComponentBase(parent), m_state(State::finished), m_paused(false), m_playbackActive(false),
  m_windowVisible(false), m_videoPlaybackActive(false), m_inPlayback(false), m_playbackCanceled(false),
  m_bufferingPercentage(100), m_lastBufferingPercentage(-1),
  m_lastPositionUpdate(0.0), m_playbackAudioDelay(0),
  m_window(nullptr), m_mediaFrameRate(0),
  m_restoreDisplayTimer(this), m_reloadAudioTimer(this), m_audioOutputWarningTimer(this),
  m_streamSwitchImminent(false), m_doAc3Transcoding(false),
  m_videoRectangle(-1, 0, 0, 0),
  m_albumArtProvider(new AlbumArtProvider(this))
{
  qmlRegisterType<MpvVideoItem>("Konvergo", 1, 0, "MpvVideo"); // deprecated name
  qmlRegisterType<MpvVideoItem>("Konvergo", 1, 0, "KonvergoVideo");
  qmlRegisterType<MpvVideoItem>("Konvergo", 1, 0, "MpvVideoItem");

  m_restoreDisplayTimer.setSingleShot(true);
#ifdef Q_OS_MAC
  // A keyframe seek's landing waits for the frame's position; this long when
  // mpv reports none because the position did not move.
  m_keyframeLandingTimer.setSingleShot(true);
  m_keyframeLandingTimer.setInterval(200);
  connect(&m_keyframeLandingTimer, &QTimer::timeout, this, &PlayerComponent::finishKeyframeLanding);
#endif
#ifdef Q_OS_WIN
  m_applicationQuitTimer.setInterval(100);
  connect(&m_applicationQuitTimer, &QTimer::timeout, this, &PlayerComponent::checkApplicationQuit);
  m_hdrSwitch = std::make_unique<WindowsHdrSwitch>(Paths::globalDataDir("windows-hdr-restore.txt"));
  m_hdrSwitch->recover();
  // Next-episode autoplay loads within seconds; turning HDR off and on again
  // in between would blank the screen twice.
  m_restoreHdrTimer.setSingleShot(true);
  m_restoreHdrTimer.setInterval(8000);
  connect(&m_restoreHdrTimer, &QTimer::timeout, this, [this]() {
    if (!m_shuttingDown && !m_inPlayback && m_mpv && m_mpv->getProperty("idle-active").toBool())
      m_hdrSwitch->restore();
  });
  connect(qApp, &QCoreApplication::aboutToQuit, this, [this]() {
    m_restoreHdrTimer.stop();
    m_hdrSwitch->restore();
  });
#endif
  connect(&m_restoreDisplayTimer, &QTimer::timeout, this, &PlayerComponent::onRestoreDisplay);

  connect(&DisplayComponent::Get(), &DisplayComponent::refreshRateChanged, this, &PlayerComponent::onRefreshRateChange);

  m_reloadAudioTimer.setSingleShot(true);
  connect(&m_reloadAudioTimer, &QTimer::timeout, this, &PlayerComponent::updateAudioDevice);

  m_startSign = new StartSign(this);
  connect(m_startSign, &StartSign::changed, this, &PlayerComponent::showStartSign);
  connect(m_startSign, &StartSign::runs, this, [this](bool running) { if (!running) endStart(); });
  connect(m_startSign, &StartSign::unanswered, this, [this] {
    qWarning() << "The server gave no answer about the film";
    // If it comes after all, nobody waits for it any more.
    emit startLeft(true);
  });
  m_startCurtain = new StartCurtain(this);
  connect(m_startCurtain, &StartCurtain::draw, this, [this](const QStringList& command, const QImage& picture) {
    if (!m_mpv)
      return;
    const uint64_t reply = CurtainReply | (++m_curtainSerial & 0xffffff);
    if (!picture.isNull())
      m_curtainPictures.insert(reply, picture);
    if (m_mpv->commandAsync(command, int(reply)) < 0)
      m_curtainPictures.remove(reply);
  });
  m_startGuard.setSingleShot(true);
  m_startGuard.setInterval(1500);
  connect(&m_startGuard, &QTimer::timeout, this, [this] {
    // It plays: whatever was not said, this is a film and no start that came to nothing.
    m_pictureOut = m_inPlayback;
    m_startSign->end();
  });
  m_startLinger.setSingleShot(true);
  m_startLinger.setInterval(300);
  connect(&m_startLinger, &QTimer::timeout, this, [this] {
    if (!m_startSign->running())
      emit startBlackChanged(false, startMs(StartLeaveMs));
  });
  m_startSignTurn.setInterval(110);
  connect(&m_startSignTurn, &QTimer::timeout, this, [this] { ++m_startSignTurns; drawStartSign(); });

  m_audioOutputWarningTimer.setSingleShot(true);
  m_audioOutputWarningTimer.setInterval(1800);
  connect(&m_audioOutputWarningTimer, &QTimer::timeout, this, &PlayerComponent::checkAudioOutput);
#ifdef Q_OS_MAC
  m_nativeSpaceTimer.setInterval(20);
  connect(&m_nativeSpaceTimer, &QTimer::timeout, this, [this] {
    if (m_shuttingDown || !MpvVideoItem::macLeavingFullScreenSpace())
      completeNativeVoTransition();
  });
#endif
#ifdef Q_OS_WIN
  m_windowsRifeRuntime=std::make_unique<rife::RifeRuntimeManager>();
  connect(m_windowsRifeRuntime.get(),&rife::RifeRuntimeManager::runtimeReady,this,[this](bool ready,const QString& error){
    m_windowsRifeError=error;
    if(ready&&m_vapoursynthRoot.isEmpty()){
      ready=!m_mpv&&rife::activateVSScriptRuntime(m_windowsRifeRoot,&m_windowsRifeError);
      if(ready){m_vapoursynthRoot=m_windowsRifeRoot;m_vapoursynthSource=QStringLiteral("extension");m_vapoursynthError.clear();}
      else m_windowsRifeRuntime->disableTensorRT(m_windowsRifeError);
    }
    m_windowsRifeActivated=m_windowsRifeRuntime->diagnostics()["runtimeReady"].toBool();
    emit windowsRifeReady(ready,m_windowsRifeError);
    emit rifeExtensionStatusChanged(rifeExtensionStatus());
    if(m_windowsRifeStartupPending)finishWindowsRifeStartup();
  });
#endif
}

#ifdef Q_OS_WIN
bool PlayerComponent::prepareBundledWindowsRife(const QString& runtime,const QString& cache,bool extensionVerified)
{
  if(m_mpv){m_windowsRifeError=QStringLiteral("RIFE runtime requires restart before mpv creation");return false;}
  const auto playback=rife::bundledWindowsRifePaths(QCoreApplication::applicationDirPath(),&m_windowsRifeError);
  if(!playback.available){m_windowsRifeActivated=false;return false;}
  return prepareWindowsRife(runtime,cache,playback.plugin,playback.script,extensionVerified);
}
bool PlayerComponent::prepareWindowsRife(const QString& runtime,const QString& cache,const QString& monitor,const QString& script,bool extensionVerified)
{
#ifndef TIGEREST_MPVQT_HAS_EVENT_HANDOFF
  m_windowsRifeError=QStringLiteral("Windows RIFE requires Tigerest's bundled MpvQt event handoff");
  return false;
#endif
  if(m_mpv){m_windowsRifeError=QStringLiteral("RIFE runtime requires restart before mpv creation");return false;}
  m_windowsRifeActivated=false;m_windowsRifeError.clear();
  m_windowsRifeRoot=QFileInfo(runtime).canonicalFilePath();
  if(m_windowsRifeRuntime->configure(runtime,cache,monitor,script,extensionVerified))return true;
  m_windowsRifeError=QStringLiteral("Invalid or missing verified RIFE extension");
  return false;
}
QVariantMap PlayerComponent::windowsRifeStatus() const
{
  auto status=m_windowsRifeRuntime->diagnostics();
  status["activated"]=m_windowsRifeActivated;status["error"]=m_windowsRifeError;
  status["vapoursynth"]=QVariantMap{{"source",m_vapoursynthSource},{"root",m_vapoursynthRoot},{"error",m_vapoursynthError}};
  if(m_rife)status["playback"]=m_rife->diagnostics();
  if(m_windowsRifePlayback){
    status["itemGeneration"]=qulonglong(m_windowsRifePlayback->generation());
    status["playbackError"]=m_windowsRifePlayback->activationError();
    status["engineCacheHitForItem"]=m_windowsRifePlayback->engineCacheHitForItem();
    status["preparingForItem"]=m_windowsRifePlayback->preparingEngine();
  }
  status["startupWaiting"]=m_rifeStartup.waiting();
  status["startupWantsPlay"]=m_rifeStartup.waitingToPlay();
  status["preparationElapsedMs"]=qlonglong(m_rifeStartup.elapsed(m_rifeClock.isValid()?m_rifeClock.elapsed():0));
  return status;
}
bool PlayerComponent::selectWindowsRifeModel(const QString& model,int targetFps)
{
  // Selection is applied before the next item; never mutate an active graph.
  if(m_inPlayback||!m_windowsRifeRuntime->select(model,targetFps))return false;
  SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO,"aiRifeModel",model);
  SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO,"aiRifeTarget",targetFps);
  return true;
}
void PlayerComponent::initializeWindowsRife(const QString& extensionRoot,const QJsonObject& catalog)
{
  if(m_rifeExtension||m_mpv)return;
  m_windowsRifeStartupPending=true;
  m_rifeExtension=std::make_unique<rife::RifeExtensionManager>(extensionRoot,catalog,Version::GetCanonicalVersionString());
  connect(m_rifeExtension.get(),&rife::RifeExtensionManager::packageChanged,this,&PlayerComponent::clearRifeFailures);
  connect(m_rifeExtension.get(),&rife::RifeExtensionManager::statusChanged,this,[this]{
    if(!m_windowsRifeStartupPending)configureInstalledRife();
    emit rifeExtensionStatusChanged(rifeExtensionStatus());
  });
  connect(m_rifeExtension.get(),&rife::RifeExtensionManager::operationFinished,this,[this](bool ok,const QString& error){
    if(!m_windowsRifeStartupPending)return;
    const auto paths=m_rifeExtension->runtimePaths();
    if(paths.contains("runtime")&&rife::nvidiaDriverInstalled()&&prepareBundledWindowsRife(paths["runtime"].toString(),
        ProfileManager::activeProfile().cacheDir("rife/engines"),true)) {
      // configure() may complete synchronously on a failed helper launch.
      if(m_windowsRifeStartupPending)m_windowsRifeRuntime->select(
          SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeModel").toString(),
          SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeTarget").toInt());
      return;
    }
    if(!ok)m_windowsRifeError=error;
    emit rifeExtensionStatusChanged(rifeExtensionStatus());
    finishWindowsRifeStartup();
  });
  connect(&SettingsComponent::Get(),&SettingsComponent::sectionValueUpdate,this,
          [this](const QString& section,const QVariantMap& values){
    if(section==SETTINGS_SECTION_VIDEO&&values.value("aiRifeEngine").toString()=="rife.cpp")retryRifeCpp();
    if(section==SETTINGS_SECTION_VIDEO&&values.value("aiRife").toBool())downloadMissingRifeCpp(true);
  });
  m_rifeExtension->initialize();
}
void PlayerComponent::finishWindowsRifeStartup()
{
  m_windowsRifeStartupPending=false;
  // One VSScript runtime per process, activated before mpv_create: without the
  // extension's, vapoursynth filters use the one installed with the player.
  if(m_vapoursynthRoot.isEmpty()&&!m_mpv){
    const auto installed=QCoreApplication::applicationDirPath()+QStringLiteral("/vapoursynth");
    if(!QFileInfo(installed).isDir())
      m_vapoursynthError=QStringLiteral("This package has no VapourSynth runtime");
    else if(rife::activateVSScriptRuntime(installed,&m_vapoursynthError)){
      m_vapoursynthRoot=QFileInfo(installed).canonicalFilePath();
      m_vapoursynthSource=QStringLiteral("installed");
    }
    qInfo()<<"VapourSynth runtime:"<<(m_vapoursynthRoot.isEmpty()?m_vapoursynthError:m_vapoursynthSource+" "+m_vapoursynthRoot);
  }
  configureInstalledRife();
  emit rifeExtensionStatusChanged(rifeExtensionStatus());
  emit windowsRifeStartupFinished();
  downloadMissingRifeCpp();
}
void PlayerComponent::downloadMissingRifeCpp(bool enabledByUser)
{
  auto& settings=SettingsComponent::Get();
  if(m_windowsRifeStartupPending||!settings.value(SETTINGS_SECTION_VIDEO,"aiRife").toBool()||
     settings.value(SETTINGS_SECTION_VIDEO,"aiRifeEngine").toString()=="TensorRT")return;
  if(!m_rifeMigration){
    m_rifeMigration=std::make_unique<rife::RifeMigration>(ProfileManager::activeProfile().dataDir("rife/migration.ini"));
    m_rifeMigration->start(m_windowsRifeRuntime->diagnostics());
    emit rifeExtensionStatusChanged(rifeExtensionStatus());
  }
  m_rifeExtension->downloadMissingRifeCpp(enabledByUser);
}
void PlayerComponent::acknowledgeRifeCppMigration()
{
  if(m_rifeMigration)m_rifeMigration->acknowledge();
}
void PlayerComponent::configureInstalledRife()
{
  // Both packages use R79. Keep the pinned interpreter and add only verified
  // plugins. Never replace a graph (or a loaded DLL) during installation.
  if(!m_rifeExtension||m_vapoursynthRoot.isEmpty())return;
  const auto paths=m_rifeExtension->runtimePaths();
  const auto app=QCoreApplication::applicationDirPath();
  const auto plugin=paths["rifeCpp"].toString();
  if(!plugin.isEmpty()&&m_windowsRifeRuntime->pathsFor({}).backend!=rife::Backend::RifeCpp){
    const auto playback=rife::bundledWindowsRifePaths(app,&m_windowsRifeError,rife::Backend::RifeCpp);
    if(playback.available){
      m_windowsRifeRuntime->configureRifeCpp(m_vapoursynthRoot,plugin,playback);
      m_windowsRifeActivated=true;
    }
  }
  if(paths.contains("runtime")&&m_windowsRifeRoot.isEmpty()&&rife::nvidiaDriverInstalled()){
    m_windowsRifeRoot=paths["runtime"].toString();
    const auto playback=rife::bundledWindowsRifePaths(app,&m_windowsRifeError);
    if(playback.available&&!m_windowsRifeRuntime->configure(m_windowsRifeRoot,
        ProfileManager::activeProfile().cacheDir("rife/engines"),playback.plugin,playback.script,true))
      m_windowsRifeError=QStringLiteral("TensorRT 扩展加载失败");
  }
}
void PlayerComponent::updateRifeEnginePreference(bool failedTensorRT)
{
  const auto paths=m_rifeExtension?m_rifeExtension->runtimePaths():QVariantMap{};
  const auto status=m_rifeExtension?m_rifeExtension->status():QVariantMap{};
  const auto version=paths.value("rifeCppVersionKey",status.value("rifeCppVersionKey")).toString();
  const bool failed=!status.value("rifeCppError").toString().isEmpty()||
      (paths.contains("rifeCpp")&&m_windowsRifeRuntime->pathsFor({}).backend!=rife::Backend::RifeCpp);
  m_windowsRifePlayback->setEnginePreference(
      failedTensorRT||SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeEngine").toString()=="TensorRT",
      version.isEmpty()?QString():version+rife::displayDriverVersions(),
      ProfileManager::activeProfile().cacheDir("rife/failures.ini"),failed);
  m_windowsRifePlayback->setTensorRTDownloadAvailable(m_rifeExtension&&rife::nvidiaDriverInstalled()&&
      !m_rifeExtension->downloadPackageId(true).isEmpty());
}
void PlayerComponent::clearRifeFailures()
{
  if(m_windowsRifePlayback)m_windowsRifePlayback->clearFailures();
  else QSettings(ProfileManager::activeProfile().cacheDir("rife/failures.ini"),QSettings::IniFormat).clear();
}
bool PlayerComponent::retryRifeCpp()
{
  clearRifeFailures();
  emit rifeExtensionStatusChanged(rifeExtensionStatus());
  return true;
}
QVariantMap PlayerComponent::rifeExtensionStatus() const
{
  auto status=m_rifeExtension?m_rifeExtension->status():QVariantMap{{"state","notInstalled"},{"busy",false},{"packages",QVariantList{}}};
  status["runtime"]=windowsRifeStatus();
  status["inPlayback"]=inPlayback();
  status["rifeCppStopped"]=m_windowsRifePlayback&&m_windowsRifePlayback->rifeCppStopped();
  status["nvidia"]=rife::nvidiaDriverInstalled();
  if(m_rifeExtension){
    const bool explicitTrt=SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeEngine").toString()=="TensorRT";
    const bool failed=!status.value("rifeCppError").toString().isEmpty()||
        (m_windowsRifePlayback&&m_windowsRifePlayback->rifeCppFailed());
    status["rifeCppMigrationPending"]=m_rifeMigration&&!explicitTrt&&!failed&&
        SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRife").toBool()&&
        m_rifeMigration->pending(status["runtime"].toMap());
    const bool offerTrt=status["nvidia"].toBool()&&(explicitTrt||failed);
    auto package=m_rifeExtension->downloadPackageId(offerTrt);
    if(package.isEmpty()&&offerTrt&&!explicitTrt)package=m_rifeExtension->downloadPackageId(false);
    status["downloadPackageId"]=package;
  }
  return status;
}
bool PlayerComponent::downloadRifeExtension(const QString& packageId)
{
  if(!m_rifeExtension||m_rifeExtension->status()["busy"].toBool())return false;
  if(packageId.isEmpty()||packageId!=rifeExtensionStatus()["downloadPackageId"].toString())return false;
  m_rifeExtension->download(packageId);return true;
}
bool PlayerComponent::importRifeExtension()
{
  if(!m_rifeExtension||m_rifeExtension->status()["busy"].toBool()||m_rifeImportDialog)return false;
  auto* dialog=new QFileDialog(nullptr,QStringLiteral("导入 RIFE 扩展包"),QString(),QStringLiteral("RIFE 扩展包 (*.zip)"));
  m_rifeImportDialog=dialog;dialog->setAttribute(Qt::WA_DeleteOnClose);
  dialog->setFileMode(QFileDialog::ExistingFile);
  connect(dialog,&QFileDialog::accepted,this,[this,dialog]{
    const auto files=dialog->selectedFiles();
    if(!files.isEmpty()&&!m_rifeExtension->status()["busy"].toBool())m_rifeExtension->importPackage(files.first());
  });
  showFileDialog(dialog);return true;
}
void PlayerComponent::cancelRifeExtensionOperation(){if(m_rifeExtension)m_rifeExtension->cancel();}
bool PlayerComponent::reinstallRifeExtension(const QString& versionKey)
{
  return m_rifeExtension&&m_rifeExtension->reinstall(versionKey);
}
bool PlayerComponent::removeRifeExtension(const QString& versionKey)
{
  if(!m_rifeExtension||m_rifeExtension->status()["busy"].toBool())return false;
  m_rifeExtension->scheduleRemoval(versionKey);return true;
}
bool PlayerComponent::recoverWindowsRifeError(const mpv_event_end_file& event)
{
  if(event.reason!=MPV_END_FILE_REASON_ERROR||event.playlist_entry_id!=m_windowsCurrentEntryId||
     m_replacementPending||m_windowsRifeReloaded||
     m_windowsCurrentLoad.command.isEmpty()||!m_rife||!m_rife->ownsFilter()||
     (m_rife->state()!=rife::State::Preparing&&m_rife->state()!=rife::State::Active))return false;
  const auto position=m_rifeAccess?m_rifeAccess->value("playback-time"):QVariant();
  const double seconds=position.toDouble();
  if(!position.isValid()||!std::isfinite(seconds)||seconds<0)return false;
  auto snapshot=m_windowsCurrentLoad;
  snapshot.recovery=true;
  snapshot.failedRifeCpp=m_windowsRifePlayback&&m_windowsRifePlayback->failedAtEnd();
  if(m_rifeAccess) {
    snapshot.restoreAudioId=m_rifeAccess->value("aid");
    snapshot.restoreSubtitleId=m_rifeAccess->value("sid");
  }
  auto command=snapshot.command;
  auto options=command.last().toMap();
  options["start"]=QStringLiteral("+")+QString::number(seconds,'f',3);
  const bool requestedPause=m_rifeStartup.waiting()?!m_rifeStartup.waitingToPlay():m_paused;
  options["pause"]=requestedPause?QStringLiteral("yes"):QStringLiteral("no");
  command.last()=options;
  snapshot.command=command;
  const auto entryId=m_windowsCurrentEntryId;
  m_windowsRifeReloaded=true;
  // A start that is still black stays so until the picture of the second try: this one's is gone.
  m_pictureOut=false;
  if(m_windowsRifePlayback)m_windowsRifePlayback->endItem(); // asynchronous owned-filter cleanup
  m_rifeStartup.cancel();publishInterpolationPause();
  const auto generation=++m_windowsPlaybackGeneration;
  // Let mpv finish the failed graph/VO before issuing the one bounded reload.
  // A stop, new load or queued item's START_FILE invalidates this callback.
  QTimer::singleShot(0,this,[this,generation,snapshot,entryId]{
    if(generation!=m_windowsPlaybackGeneration||!m_inPlayback||m_replacementPending)return;
    const auto fail=[this]{
      m_windowsReplacementTargetEntryId=-1;
      m_replacementPending=false;m_inPlayback=false;m_windowVisible=false;
      m_playbackError=QStringLiteral("补帧滤镜失败，恢复原帧播放失败");
      // Its END_FILE has gone by.
      m_startSign->end();m_startCurtain->setSeen(false);
      emit windowVisible(false);updatePlaybackState();
    };
    const auto playlist=m_mpv->getProperty("playlist").toList();
    int index=-1;
    for(int i=0;i<playlist.size();++i)if(playlist[i].toMap()["id"].toLongLong()==entryId){index=i;break;}
    if(index<0){fail();return;}
    auto command=snapshot.command;
    // insert-at-play only starts playback when the playlist is idle. Select
    // the inserted entry explicitly before removing the failed current item;
    // otherwise mpv advances to the next queued item instead of the recovery.
    command[2]=QStringLiteral("insert-at");command[3]=index;
    m_currentAudioStream=snapshot.audioStream;m_currentSubtitleStream=snapshot.subtitleStream;
    if(m_mpv->setProperty("http-header-fields",snapshot.httpHeaders)<0){fail();return;}
    m_replacementPending=true;
    const auto result=m_mpv->command(command);
    if(result.metaType()==QMetaType::fromType<ErrorReturn>()) {
      fail();return;
    }
    const auto loaded=result.toMap();
    if(!loaded.contains("playlist_entry_id")){fail();return;}
    m_windowsRecoveryLoads.insert(loaded["playlist_entry_id"].toLongLong(),snapshot);
    m_windowsReplacementTargetEntryId=loaded["playlist_entry_id"].toLongLong();
    const auto play=m_mpv->command(QStringList{"playlist-play-index",QString::number(index)});
    if(play.metaType()==QMetaType::fromType<ErrorReturn>()){fail();return;}
    const auto updated=m_mpv->getProperty("playlist").toList();
    for(int i=0;i<updated.size();++i)if(updated[i].toMap()["id"].toLongLong()==entryId){
      m_mpv->command(QStringList{"playlist-remove",QString::number(i)});break;
    }
  });
  return true;
}
#endif

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::componentPostInitialize()
{
  // Not through userCommand, which pages cannot use.
  InputComponent::Get().registerHostCommandWithArguments("player", [this](const QString& command) { runMpvCommand(command); });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
PlayerComponent::~PlayerComponent()
{
  // m_mpv is owned by MpvVideoItem, don't access it here as it may be destroyed
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::componentInitialize()
{
  // Defer mpv creation until setQtQuickWindow() where we get MpvQt's handle
  // m_mpv will be set via setMpvHandle() called from MpvVideoItem::initMpv()
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::initializeMpv()
{
  if (!m_mpv)
    throw FatalException(tr("Failed to load mpv."));

  // MpvQt already called mpv_initialize(), so mpv is ready
  // Properties that needed to be set before init were set in MpvVideoItem constructor

  mpv_request_log_messages(m_mpv->mpv(), "terminal-default");
  m_mpv->setProperty("msg-level", "all=v");

#ifdef TIGEREST_MPVQT_HAS_EVENT_HANDOFF
  // Complete the handoff on MpvQt's worker thread before adding observations.
  // Otherwise an old queued wakeup can steal never-changing initial values.
  const auto handoff=[this]{m_mpv->handoffEvents(wakeup_cb,this);};
  if(m_mpv->thread()==QThread::currentThread())handoff();
  else QMetaObject::invokeMethod(m_mpv,handoff,Qt::BlockingQueuedConnection);
#else
  // System MpvQt retains its existing host API; Windows RIFE is unavailable
  // there because it needs exclusive ownership of initial observations.
  mpv_set_wakeup_callback(m_mpv->mpv(),wakeup_cb,this);
#endif

  // Native gpu-next owns a child window. Keep it closed while idle so the
  // Emby library remains visible; the Render API can keep its in-scene target.
  m_mpv->setProperty("force-window", !m_nativeVideoOutput);

  // Disable native OSD if mpv_command_string() is used.
  m_mpv->setProperty("osd-level", "0");

  // This forces the player not to rebase playback time to 0 with mkv. We
  // require this, because mkv transcoding lets files start at times other
  // than 0, and web-client expects that we return these times unchanged.
  m_mpv->setProperty( "demuxer-mkv-probe-start-time", false);

  // "auto" (upstream default) skips avformat_find_stream_info() only for MP4 and
  // Matroska, whose headers already describe every stream; HLS and MPEG-TS are
  // still probed. Forcing it for a network MP4 (2.4.1 report) cost about 120
  // HTTP range requests between audio and video samples, and startup hit the
  // 30 s timeout before the first frame.
  m_mpv->setProperty( "demuxer-lavf-probe-info", "auto");

  // Just discard audio output if no audio device could be opened. This gives
  // us better flexibility how to react to such errors (instead of just
  // aborting playback immediately).
  m_mpv->setProperty( "audio-fallback-to-null", "yes");

  // Do not let the decoder downmix (better customization for us).
  m_mpv->setProperty( "ad-lavc-downmix", false);

  // User-visible application name used by some audio APIs (at least PulseAudio).
  m_mpv->setProperty( "audio-client-name", QCoreApplication::applicationName());

  // User-visible stream title used by some audio APIs (at least PulseAudio and wasapi).
  m_mpv->setProperty( "title", QCoreApplication::applicationName());

  // See: https://github.com/plexinc/plex-media-player/issues/736
  m_mpv->setProperty( "cache-seek-min", 5000);

  // Disable ytdl
  m_mpv->setProperty( "ytdl", false);

  if (SettingsComponent::Get().ignoreSSLErrors()) {
    m_mpv->setProperty( "tls-ca-file", "");
    m_mpv->setProperty( "tls-verify", "no");
  } else {
#if !defined(Q_OS_WIN) && !defined(Q_OS_MAC)
    if (SettingsComponent::Get().autodetectCertBundle()) {
      QString certPath = SettingsComponent::Get().detectCertBundlePath();
      if (!certPath.isEmpty()) {
        m_mpv->setProperty("tls-ca-file", certPath);
        m_mpv->setProperty("tls-verify", QString("yes"));
      } else {
        throw FatalException(tr("Failed to locate CA bundle."));
      }
    } else {
      m_mpv->setProperty( "tls-verify", "yes");
    }
#else
    // We need to not use Shinchiro's personal CA file...
    m_mpv->setProperty( "tls-ca-file", "");
#endif
  }

  // Apply some low-memory settings on RPI, which is relatively memory-constrained.
#ifdef TARGET_RPI
  // The backbuffer makes seeking back faster (without having to do a HTTP-level seek)
  m_mpv->setProperty( "cache-backbuffer", 10 * 1024); // KB
  // The demuxer queue is used for the readahead, and also for dealing with badly
  // interlaved audio/video. Setting it too low increases sensitivity to network
  // issues, and could cause playback failure with "bad" files.
  m_mpv->setProperty( "demuxer-max-bytes", 50 * 1024 * 1024); // bytes
  // Specifically for enabling mpeg4.
  m_mpv->setProperty( "hwdec-codecs", "all");
  // Do not use exact seeks by default. (This affects the start position in the "loadfile"
  // command in particular. We override the seek mode for normal "seek" commands.)
  m_mpv->setProperty( "hr-seek", "no");
  // Force vo_rpi to fullscreen.
  m_mpv->setProperty( "fullscreen", true);
#endif

  // MpvQt already called mpv_initialize() - don't call it again
  // if (mpv_initialize(m_mpv) < 0)
  //   throw FatalException(tr("Failed to initialize mpv."));

  mpv_observe_property(m_mpv->mpv(), 0, "pause", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "volume", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "core-idle", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "cache-buffering-state", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "playback-time", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "vo-configured", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "duration", MPV_FORMAT_DOUBLE);
  // For FilmEnd.
  mpv_observe_property(m_mpv->mpv(), 0, "stream-pos", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "file-size", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "audio-device-list", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "current-ao", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "video-dec-params", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "demuxer-cache-state", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "cache-speed", MPV_FORMAT_INT64);
  // Published by plugins/tigerest_pro.lua while professional mode is on.
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/pro/stats", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/pro/options", MPV_FORMAT_NODE);
#ifdef Q_OS_WIN
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/cursor-autohide", MPV_FORMAT_NODE);
#endif
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/pointer-on-control", MPV_FORMAT_NODE);
#endif
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/text-input", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/mpv/console/open", MPV_FORMAT_NODE);
  // uosc shows the mode's button only where the mode exists.
  m_mpv->setPropertyAsync("user-data/tigerest/pro/available", proModeAvailable());
  publishAccent();
  mpv_observe_property(m_mpv->mpv(), 0, "fullscreen", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "vo", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "gpu-api", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "gpu-context", MPV_FORMAT_STRING);
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  mpv_observe_property(m_mpv->mpv(), 0, "vf", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "hwdec", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "video-params", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "video-target-params", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "current-tracks/video/dolby-vision-profile", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "tone-mapping", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "osd-dimensions", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "image-subs-hdr-peak", MPV_FORMAT_STRING);
#ifdef Q_OS_MAC
  mpv_observe_property(m_mpv->mpv(), 0, "vid", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "current-tracks/video/albumart", MPV_FORMAT_FLAG);
  // Where the video is while a page of uosc is open, for the notice of reportDynamicRange().
  mpv_observe_property(m_mpv->mpv(), 0, "user-data/tigerest/stage/rect", MPV_FORMAT_NODE);
#endif
  mpv_observe_property(m_mpv->mpv(), 0, "video-frame-info", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "container-fps", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "seeking", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "paused-for-cache", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "frame-drop-count", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "decoder-frame-drop-count", MPV_FORMAT_INT64);
  mpv_observe_property(m_mpv->mpv(), 0, "glsl-shaders", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "current-gpu-context", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "current-vo", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "hwdec-current", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "scale", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "cscale", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "dscale", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "tscale", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "interpolation", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "deband", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "scripts", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "load-scripts", MPV_FORMAT_FLAG);
  mpv_observe_property(m_mpv->mpv(), 0, "video-out-params", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "aid", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "sid", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "audio-params", MPV_FORMAT_NODE);
  mpv_observe_property(m_mpv->mpv(), 0, "audio-device", MPV_FORMAT_STRING);
  mpv_observe_property(m_mpv->mpv(), 0, "video-sync", MPV_FORMAT_STRING);
#ifdef Q_OS_WIN
  mpv_observe_property(m_mpv->mpv(), 0, "avsync", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "audio-pts", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "audio-delay", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "display-fps", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "speed", MPV_FORMAT_DOUBLE);
  mpv_observe_property(m_mpv->mpv(), 0, "mistimed-frame-count", MPV_FORMAT_INT64);
#endif
  m_rifeAccess=std::make_unique<rife::MpvPollAccess>(rife::MpvAccess{
    [this](const QString& key){return m_mpv->getProperty(key);},
    [this](const QString& key,const QVariant& value){return m_mpv->setProperty(key,value)>=0;},
    [this](const QStringList& arguments){
      const auto run=[&]{
        QList<QByteArray> storage;QList<const char*> command;
        for(const auto& argument:arguments)storage.append(argument.toUtf8());
        for(const auto& argument:storage)command.append(argument.constData());
        command.append(nullptr);return mpv_command(m_mpv->mpv(),command.data())>=0;
      };
#ifdef Q_OS_WIN
      if(addsInterpolation(arguments))return addBeforeRtx(run);
#endif
      return run();
    },
    [this](const QString& key,const QVariant& value){return m_mpv->setPropertyAsync(key,value)>=0;},
    [this](const QStringList& arguments){
#ifdef Q_OS_WIN
      if(addsInterpolation(arguments))return addBeforeRtx([&]{return m_mpv->commandAsync(arguments)>=0;});
#endif
      return m_mpv->commandAsync(arguments)>=0;
    },
    [this](const QString& key,const QVariant& value,int id){return m_mpv->setPropertyAsync(key,value,id)>=0;},
    [this](const QString& key,int id){return mpv_get_property_async(m_mpv->mpv(),uint64_t(id),key.toUtf8().constData(),MPV_FORMAT_NODE)>=0;},
    true
  });
#ifdef Q_OS_WIN
  m_rife=std::make_unique<rife::FrameInterpolationController>(
      m_rifeAccess->interface(),m_windowsRifeRuntime->pathsFor({}));
  m_windowsRifePlayback=std::make_unique<rife::RifePlaybackCoordinator>(*m_windowsRifeRuntime,*m_rife,
      [this](const rife::RuntimePaths&,QString* error){return rife::validateVSScriptRuntime(m_vapoursynthRoot,error);});
  updateRifeEnginePreference(false);
  // Windowed and fullscreen presentation pace TensorRT playback differently.
  connect(&WindowManager::Get(),&WindowManager::fullScreenSwitched,this,
          &PlayerComponent::updateInterpolationPresentation,Qt::UniqueConnection);
#else
  m_rife=std::make_unique<rife::FrameInterpolationController>(
      m_rifeAccess->interface(),rife::bundledRuntimePaths());
#endif
  m_rifeClock.start();m_rifeTimer.setInterval(250);
  m_rifeSuppressedSvp=MpvConfigManager::ownsDefaultSvpIpc()&&SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRife").toBool();
  connect(&m_rifeTimer,&QTimer::timeout,this,&PlayerComponent::pollInterpolation);
  m_rifeTimer.start();
#endif

  // Setup a hook with the ID 1, which is run during the file is loaded.
  // Used to delay playback start for display framerate switching.
  // (See handler in handleMpvEvent() for details.)
  // Setup a hook with the ID 2, which is run at a certain stage during loading.
  // We use it to initialize stream selections and to probe the codecs.
#if MPV_CLIENT_API_VERSION < MPV_MAKE_VERSION(1, 100)
  m_mpv->command( QStringList() << "hook-add" << "on_load" << "1" << "0");
  m_mpv->command( QStringList() << "hook-add" << "on_preloaded" << "2" << "0");
#else
  mpv_hook_add(m_mpv->mpv(), 1, "on_load", 0);
  mpv_hook_add(m_mpv->mpv(), 2, "on_preloaded", 0);
#endif

  updateAudioDeviceList();
  setAudioConfiguration();
#ifdef Q_OS_MAC
  // Only the libmpv of our own build has it; another refuses a film whose options it does not know.
  m_atmosDecoder = m_mpv->getProperty("option-info/ad-lavc-atmos/name").toString() == QLatin1String("ad-lavc-atmos");
#endif
  setVideoConfiguration();
  setSubtitleConfiguration();
  setMpvPreset();
  ensureScreenshotDirectory();
  publishProfileMenu();
  if (qEnvironmentVariableIsSet("TIGEREST_MPV_CONFIG_FALLBACK_USED"))
    MpvConfigManager::addNotice(QStringLiteral("fallback"), QStringLiteral("mpv 配置没能加载"),
                                QStringLiteral("mpv 无法用你的 mpv.conf 启动，本次已改用默认配置。请到「设置 → MPV 画质与插件」检查编辑器里标红的行。"));
  // The editor checks option names and values against this player's own
  // option table; refresh the cached copy after the event loop starts.
  QTimer::singleShot(0, this, &PlayerComponent::storeMpvOptionTable);

  // Preserve non-authentication headers supplied by the active mpv config.
  // Per-stream Emby credentials are appended at load time and never placed in
  // the URL, where stats.lua and verbose logs can expose them.
  const QVariantList configuredHeaders = m_mpv->getProperty("http-header-fields").toList();
  for (const QVariant& header : configuredHeaders)
    m_baseHttpHeaders.append(header.toString());

  // Host-critical keys are forced in both backends. In native gpu-next the
  // child window receives keyboard input directly, so QML cannot provide
  // these fallbacks itself. The keys a user can rebind (F11, Ctrl+J, Esc and
  // q stopping playback) are in the section "tigerest-shortcuts" below.
  QString hostBindings = QStringLiteral("# Tigerest Theater host keys\n");
#ifdef Q_OS_WIN
  hostBindings += QStringLiteral(
      "Alt+F4 script-message tigerest-application-quit\n"
      "CLOSE_WIN script-message tigerest-application-quit\n");
#endif
#if defined(Q_OS_MAC)
  if (m_nativeVideoOutput)
  {
    // Cocoa emits CLOSE_WIN when the red title-bar button is clicked. mpv's
    // default maps it to quit, which destroys the libmpv core owned by the
    // application. Stop only the current file so the native window closes,
    // Emby receives a cancellation, and the same core can be reused.
    hostBindings += QStringLiteral("CLOSE_WIN stop\n");
  }
#endif
  m_mpv->command(QStringList()
                 << "define-section" << "tigerest-host"
                 << hostBindings << "force");
  // A section covers the whole window for mouse purposes unless it allows
  // cursor hiding. These bindings are keys only; without the flag mpv keeps
  // the cursor visible over native Mac playback, where cursor-autohide is mpv's.
  m_mpv->command(QStringList() << "enable-section" << "tigerest-host" << "allow-hide-cursor");

  // Scripts are loaded once, from the settings at startup.
  m_shortcutFeatures.uosc = SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "enableUosc").toBool();
  m_shortcutFeatures.danmaku = SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "enableDanmaku").toBool();
  // The user's own key file: read now and again whenever it is saved.
  m_customShortcutsWatcher = new QFileSystemWatcher(this);
  m_customShortcutsReload = new QTimer(this);
  m_customShortcutsReload->setSingleShot(true);
  // Editors save in steps (truncate and write, or write and rename).
  m_customShortcutsReload->setInterval(200);
  connect(m_customShortcutsReload, &QTimer::timeout, this, [this] {
    if (!loadCustomShortcuts())
      return;
    applyPlaybackShortcuts();
    emit customShortcutsChanged();
  });
  connect(m_customShortcutsWatcher, &QFileSystemWatcher::fileChanged, m_customShortcutsReload, qOverload<>(&QTimer::start));
  connect(m_customShortcutsWatcher, &QFileSystemWatcher::directoryChanged, m_customShortcutsReload, qOverload<>(&QTimer::start));
  loadCustomShortcuts();
  applyPlaybackShortcuts();
  // Enabled once, right after the host keys: an open uosc menu or stats page
  // enables its own section later and stays above this one.
  m_mpv->command(QStringList() << "enable-section" << "tigerest-shortcuts" << "allow-hide-cursor");
  if (auto* s = SettingsComponent::Get().getSection(SETTINGS_SECTION_SHORTCUTS))
    connect(s, &SettingsSection::valuesUpdated, this, [this] { applyPlaybackShortcuts(); });

  if (auto* s = SettingsComponent::Get().getSection(SETTINGS_SECTION_AUDIO))
    connect(s, &SettingsSection::valuesUpdated, this, &PlayerComponent::updateAudioConfiguration);

  if (auto* s = SettingsComponent::Get().getSection(SETTINGS_SECTION_VIDEO))
    connect(s, &SettingsSection::valuesUpdated, this, &PlayerComponent::updateVideoConfiguration);

  if (auto* s = SettingsComponent::Get().getSection(SETTINGS_SECTION_SUBTITLES))
    connect(s, &SettingsSection::valuesUpdated, this, &PlayerComponent::updateSubtitleConfiguration);

  if (auto* s = SettingsComponent::Get().getSection(SETTINGS_SECTION_MPV))
    connect(s, &SettingsSection::valuesUpdated, this, &PlayerComponent::updateMpvConfiguration);

  if (auto* s = SettingsComponent::Get().getSection(QStringLiteral("appearance")))
    connect(s, &SettingsSection::valuesUpdated, this, &PlayerComponent::publishAccent);

  connect(this, &PlayerComponent::onMpvEvents, this, &PlayerComponent::handleMpvEvents, Qt::QueuedConnection);
  emit onMpvEvents();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// The accent the pages use (Settings > 主题色) for uosc's progress, volume and chosen menu
// item. Only a checked #RRGGBB goes to mpv; anything else is the default orange.
void PlayerComponent::publishAccent()
{
  if (!m_mpv)
    return;
  static const QRegularExpression hex(QStringLiteral("^#[0-9A-Fa-f]{6}$"));
  const QString value = SettingsComponent::Get().value(QStringLiteral("appearance"), QStringLiteral("accent")).toString().trimmed();
  m_mpv->setPropertyAsync(QStringLiteral("user-data/tigerest/accent"),
                          hex.match(value).hasMatch() ? value.toUpper() : QStringLiteral("#FFB638"));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::applyPlaybackShortcuts()
{
  const QString json = SettingsComponent::Get().value(SETTINGS_SECTION_SHORTCUTS, "bindings").toString();
  m_shortcutKeys = PlaybackShortcuts::keyMap(json);
  // A key from input-custom.conf runs its own command in mpv, never the host's action.
  for (const auto& binding : m_customShortcuts.bindings)
    m_shortcutKeys.remove(binding.key);
  if (!m_mpv)
    return;
  // Redefining keeps the section's place among the enabled ones. Asynchronous:
  // the page saves while mpv may be busy opening a file.
  m_mpv->commandAsync(QStringList{QStringLiteral("define-section"), QStringLiteral("tigerest-shortcuts"),
                                  PlaybackShortcuts::sectionContents(json, m_shortcutFeatures, m_customShortcuts.bindings),
                                  QStringLiteral("force")});
}

QString PlayerComponent::customShortcutsPath() const
{
  const QString dir = MpvConfigManager::activeConfigDir();
  return dir.isEmpty() ? QString() : QDir(dir).filePath(QStringLiteral("input-custom.conf"));
}

bool PlayerComponent::loadCustomShortcuts()
{
  const QString path = customShortcutsPath();
  if (path.isEmpty())
    return false;
  QFile file(path);
  const QString text = file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
  if (m_customShortcutsWatcher)
  {
    // An editor that replaces the file drops it from the watch; the folder
    // shows a file being created.
    if (QFileInfo::exists(path) && !m_customShortcutsWatcher->files().contains(path))
      m_customShortcutsWatcher->addPath(path);
    const QString dir = QFileInfo(path).absolutePath();
    if (!m_customShortcutsWatcher->directories().contains(dir))
      m_customShortcutsWatcher->addPath(dir);
  }
  if (m_customShortcutsRead && text == m_customShortcutsText)
    return false;
  m_customShortcutsRead = true;
  m_customShortcutsText = text;
  m_customShortcuts = PlaybackShortcuts::parseCustom(text);
  if (!text.isEmpty())
    qInfo() << "input-custom.conf:" << m_customShortcuts.bindings.size() << "keys,"
            << m_customShortcuts.problems.size() << "lines left out";
  return true;
}

QVariantMap PlayerComponent::shortcutOpenCustomFile()
{
  const QString path = customShortcutsPath();
  if (path.isEmpty())
    return {{QStringLiteral("ok"), false}, {QStringLiteral("error"), QStringLiteral("找不到 mpv 配置文件夹")}};
  if (!QFileInfo::exists(path))
  {
    QString text = PlaybackShortcuts::customTemplate();
#ifdef Q_OS_WIN
    text.replace(QStringLiteral("\n"), QStringLiteral("\r\n"));
#endif
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(text.toUtf8()) < 0 || !file.commit())
      return {{QStringLiteral("ok"), false}, {QStringLiteral("path"), path}, {QStringLiteral("error"), file.errorString()}};
    if (m_customShortcutsReload)
      m_customShortcutsReload->start();
  }
#if defined(Q_OS_WIN)
  const bool opened = QProcess::startDetached(QStringLiteral("notepad.exe"), {QDir::toNativeSeparators(path)});
#elif defined(Q_OS_MAC)
  const bool opened = QProcess::startDetached(QStringLiteral("/usr/bin/open"), {QStringLiteral("-e"), path});
#else
  const bool opened = QDesktopServices::openUrl(QUrl::fromLocalFile(path));
#endif
  return {{QStringLiteral("ok"), opened}, {QStringLiteral("path"), QDir::toNativeSeparators(path)},
          {QStringLiteral("error"), opened ? QString() : QStringLiteral("没能打开文本编辑器")}};
}

void PlayerComponent::scaleWindowToVideo(double factor, bool osd)
{
  if (!m_mpv)
    return;
  const QString note = QStringLiteral("窗口缩放：%1 倍").arg(factor);
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput)
  {
    // mpv's own playback window: the option resizes it.
    m_mpv->setPropertyAsync(QStringLiteral("window-scale"), factor);
    if (osd)
      m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), note});
    return;
  }
#endif
  const QVariantMap params = m_mpv->getProperty(QStringLiteral("video-out-params")).toMap();
  int width = params.value(QStringLiteral("dw")).toInt(), height = params.value(QStringLiteral("dh")).toInt();
  if (width <= 0 || height <= 0)
    return;
  if (params.value(QStringLiteral("rotate")).toInt() % 180 == 90)
    std::swap(width, height);
  // As in mpv: with hidpi-window-scale the video size counts in the window
  // system's units, otherwise in device pixels.
  double scale = factor;
  if (!m_mpv->getProperty(QStringLiteral("hidpi-window-scale")).toBool() && m_window)
    scale /= m_window->devicePixelRatio();
  WindowManager::Get().resizeClientForVideo(QSize(qRound(width * scale), qRound(height * scale)));
  if (osd)
    m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), note});
}

QVariantMap PlayerComponent::shortcutState() const
{
  QVariantMap state = PlaybackShortcuts::describe(
      SettingsComponent::Get().value(SETTINGS_SECTION_SHORTCUTS, "bindings").toString(), m_shortcutFeatures,
      m_customShortcuts);
  state.insert(QStringLiteral("customPath"), QDir::toNativeSeparators(customShortcutsPath()));
  state.insert(QStringLiteral("customExists"), QFileInfo::exists(customShortcutsPath()));
#ifdef Q_OS_MAC
  state.insert(QStringLiteral("platform"), QStringLiteral("mac"));
  // The editor names a pressed key as the playback window will.
  state.insert(QStringLiteral("keyNames"), MpvVideoItem::macKeyNames());
#else
  state.insert(QStringLiteral("platform"), QStringLiteral("windows"));
#endif
  return state;
}

QString PlayerComponent::shortcutAction(const QString& key) const
{
  return m_shortcutKeys.value(PlaybackShortcuts::normalizeKey(key));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setVideoRectangle(int x, int y, int w, int h)
{
  QRect rc(x, y, w, h);
  if (rc != m_videoRectangle)
  {
    m_videoRectangle = rc;
    emit onVideoRecangleChanged();
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setQtQuickWindow(QQuickWindow* window)
{
  qDebug() << "PlayerComponent::setQtQuickWindow called";
  MpvVideoItem* video = window->findChild<MpvVideoItem*>("video");
  if (!video) {
    qCritical() << "Failed to find MpvVideoItem with objectName 'video'";
    throw FatalException(tr("Failed to load video element."));
  }

  qDebug() << "Found MpvVideoItem, calling setPlayerComponent";
  video->setPlayerComponent(this);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setWindow(QQuickWindow* window)
{
  QString vo = "libmpv";

#ifdef TARGET_RPI
  window->setFlags(Qt::FramelessWindowHint);
  vo = "rpi";
#endif

  m_window = window;
  if (!window)
    return;

  QString forceVo = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "debug.force_vo").toString();
  if (forceVo.size())
    vo = forceVo;

  // MpvQt sets vo=libmpv in MpvVideoItem constructor
  // Don't set it here since m_mpv may be null (MpvQt not ready yet)

  // Both Render API and native gpu-next reuse the same mpv controller item.
  setQtQuickWindow(window);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::load(const QString& url, const QVariantMap& options, const QVariantMap &metadata, const QVariant& audioStream , const QVariant& subtitleStream)
{
  // Replace atomically while a file is active, but append-and-play from mpv's
  // idle/EOF state.  libmpv accepts loadfile=replace immediately after EOF yet
  // can leave the replacement dormant in the finished playlist; append-play
  // is the documented operation that starts a newly appended idle item.  This
  // avoids both that EOF stall and the old stop()+append-play race.
  const QString loadMode = m_inPlayback ? QStringLiteral("replace")
                                        : QStringLiteral("append-play");
  qInfo() << "Primary media load mode:" << loadMode
          << "active playback:" << m_inPlayback;
  // The previous item's intro. The page publishes this item's after the
  // load, which can be before a deferred load reaches mpv.
  m_introSkip.clear();
  if (m_seekPreviews)
    m_seekPreviews->setSource({});
  return loadMedia(url, options, metadata, audioStream, subtitleStream,
                   loadMode);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::queueMedia(const QString& url, const QVariantMap& options, const QVariantMap &metadata, const QVariant& audioStream, const QVariant& subtitleStream)
{
  loadMedia(url, options, metadata, audioStream, subtitleStream,
            QStringLiteral("append-play"));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
/////////////////////////////////////////////////////////////////////////////////////////
static QString rangePrimaries(const QString& name)
{
  static const QHash<QString, QString> names{{"bt.709", "BT.709"}, {"bt.2020", "BT.2020"}, {"display-p3", "Display P3"},
      {"dci-p3", "DCI-P3"}, {"bt.601-525", "BT.601"}, {"bt.601-625", "BT.601"}, {"apple", "Apple RGB"}, {"adobe", "Adobe RGB"}};
  return names.value(name, name.isEmpty() ? QStringLiteral("未知") : name.toUpper());
}

static QString rangeTransfer(const QString& name)
{
  static const QHash<QString, QString> names{{"pq", "PQ"}, {"hlg", "HLG"}, {"srgb", "sRGB"}, {"bt.1886", "BT.1886"},
      {"gamma2.2", "Gamma 2.2"}, {"gamma2.4", "Gamma 2.4"}, {"linear", QStringLiteral("线性")}};
  return names.value(name, name.isEmpty() ? QStringLiteral("未知") : name);
}

static QString rangeColorspace(const QVariantMap& params)
{
  return rangePrimaries(params.value("primaries").toString()) + " / " + rangeTransfer(params.value("gamma").toString());
}

static int rangeNits(const QVariant& value)
{
  // Mastering peaks are coded with small offsets (1000.6); report 10-nit steps.
  const double nits = value.toDouble();
  return std::isfinite(nits) && nits > 0 ? qRound(nits / 10) * 10 : 0;
}

// Once per file, after the VO reports its target: is the display receiving
// HDR or SDR, and from what source.
void PlayerComponent::reportDynamicRange()
{
#ifndef Q_OS_MAC
  // Introduced for the Apple clients; Windows/Linux behaviour is the PC side's call.
  return;
#endif
  const QString sourceGamma = m_rangeSource.value("gamma").toString(), targetGamma = m_rangeTarget.value("gamma").toString();
  if (m_rangeReported || sourceGamma.isEmpty() || targetGamma.isEmpty())
    return;
  m_rangeReported = true;
  const QStringList hdr{"pq", "hlg"};
  const bool sourceHdr = hdr.contains(sourceGamma), targetHdr = hdr.contains(targetGamma);
  const QString format = m_rangeDolbyVisionProfile > 0 ? QStringLiteral("杜比视界 Profile %1").arg(m_rangeDolbyVisionProfile)
      : sourceGamma == "hlg" ? QStringLiteral("HLG") : QStringLiteral("HDR10");
  const QString mode = targetHdr ? QStringLiteral("HDR 输出 · ") + format
      : sourceHdr ? QStringLiteral("SDR 输出 · %1 已色调映射（%2）").arg(format, m_rangeToneMapping.isEmpty() ? QStringLiteral("自动") : m_rangeToneMapping)
      : QStringLiteral("SDR 播放");
  QStringList input;
  const int width = m_rangeSource.value("w").toInt(), height = m_rangeSource.value("h").toInt();
  if (width > 0 && height > 0)
    input << QStringLiteral("%1×%2").arg(width).arg(height);
  input << rangeColorspace(m_rangeSource);
  if (sourceHdr && rangeNits(m_rangeSource.value("max-luma")))
    input << QStringLiteral("母版 %1 nits").arg(rangeNits(m_rangeSource.value("max-luma")));
  // A PQ target's max-luma is the signal's 10000-nit ceiling, not the screen;
  // macOS maps HDR to the display's current EDR headroom.
  QStringList output{rangeColorspace(m_rangeTarget)};
  if (targetHdr)
    output << QStringLiteral("由系统按屏幕能力映射亮度");
  const QString text = mode + QStringLiteral("\n片源 ") + input.join(QStringLiteral(" · ")) + QStringLiteral("\n输出 ") + output.join(QStringLiteral(" · "));
  qInfo() << "Dynamic range:" << QString(text).replace('\n', QStringLiteral(" | "));
  m_rangeNotice = text;
  showRangeNotice();
  const quint64 generation = ++m_rangeNoticeGeneration;
  QTimer::singleShot(4000, this, [this, generation]() {
    if (generation != m_rangeNoticeGeneration)
      return;
    m_rangeNotice.clear();
    if (m_mpv)
      m_mpv->commandAsync(QStringList() << QStringLiteral("osd-overlay") << QStringLiteral("47") << QStringLiteral("none") << QString());
  });
}

void PlayerComponent::showRangeNotice()
{
  const int height = m_osdHeight > 0 ? m_osdHeight : 1080, width = m_osdWidth > 0 ? m_osdWidth : height * 16 / 9;
  m_mpv->commandAsync(rangeNoticeOverlay(m_rangeNotice, width, height, m_stageRect));
}

bool PlayerComponent::loadMedia(const QString& url, const QVariantMap& options,
                                const QVariantMap& metadata, const QVariant& audioStream,
                                const QVariant& subtitleStream, const QString& loadMode)
{
  if (!m_mpv) {
    qWarning() << "PlayerComponent::loadMedia: mpv not initialized yet";
    return false;
  }

#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  if (m_shuttingDown)
    return false;
#endif
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput && m_nativeVoTeardownPending)
  {
    // mpv can report idle before macvk has finished closing its Cocoa window.
    // A synchronous property write here would wait on the mpv core while its
    // VO thread waits on this Qt main thread.
    m_deferredMediaLoads.append({url, options, metadata, audioStream, subtitleStream, loadMode});
    return true;
  }
#endif

  InputComponent::Get().cancelAutoRepeat();

#if defined(Q_OS_MAC)
  if (m_nativeVideoOutput)
  {
    // The Cocoa window is recreated whenever gpu-next configures a new VO.
    // Set fullscreen before load so it opens directly on the target Space
    // without briefly flashing a normal-sized window. A replace load in
    // professional mode keeps that window attached to the page, which owns
    // fullscreen until the mode ends (restorePlaybackFullScreen); a write
    // here would read as a request to toggle the page. The same film in
    // another quality leaves the window as the viewer has it: the page begins
    // no session for it, as it does for every other film of a server. Local
    // films have one session for the whole list.
    const bool begun = WindowManager::Get().takePlaybackBegun();
    if (!m_proMode && (begun || !m_inPlayback || metadata["localPlayback"].toBool()))
      m_mpv->setProperty("fullscreen", true);
    m_mpv->setProperty("force-window", false);
    // The profile's automatic ICC profile describes an SDR display. On an EDR
    // display it became the colorspace hint target, so HDR and Dolby Vision
    // got an SDR P3 swapchain without highlights; there macOS ColorSync maps
    // the hinted layer colorspace itself. SDR displays keep libplacebo's
    // ICC-managed tone mapping. Explicit advanced overrides are respected.
    m_systemColor = OSXUtils::ScreenSupportsEDR(m_window ? m_window->screen() : nullptr) ? QStringLiteral("edr") : QString();
    applyIccSetting(true);
  }
#endif

  m_mediaFrameRate = metadata["frameRate"].toFloat(); // returns 0 on failure
  m_serverMediaInfo = metadata["media"].toMap();
  QString mediaId = metadata["metadata"].toMap().value(QStringLiteral("Id")).toString();
  if (mediaId.isEmpty())
    mediaId = QUrl(url).adjusted(QUrl::RemoveQuery).toString();
  // The same film in another quality, or as the server converts it: nothing begins anew.
  const bool anotherStream = loadMode == QStringLiteral("replace") && m_inPlayback && m_pictureOut && m_voConfigured && mediaId == m_mediaId;
  // One that comes after what plays is not the film yet: its own go with its entry (START_FILE).
  const bool next = loadMode == QStringLiteral("replace") || !m_inPlayback;
  if (next)
    m_mediaId = mediaId;
#ifdef Q_OS_WIN
  const QSize mediaSize(metadata["videoWidth"].toInt(), metadata["videoHeight"].toInt());
  if (next)
    m_mediaSize = mediaSize;
#endif
  readSubtitleFiles(m_serverMediaInfo.value(QStringLiteral("subtitleFiles")).toList());
#ifdef Q_OS_WIN
  // Dolby Vision without an HDR10 base layer is still HDR once libplacebo applies it.
  const QString dynamicRange = metadata["dynamicRange"].toString();
  m_mediaHdr = dynamicRange == QLatin1String("hdr") || dynamicRange == QLatin1String("dovi");
#endif

  updateVideoConfiguration();

  QUrl qurl = sanitizeMediaUrl(url);
  QString host = qurl.host();

  QVariantList command;
  command << QStringLiteral("loadfile") << LocalMedia::address(qurl);
  command << loadMode;

#if MPV_CLIENT_API_VERSION >= MPV_MAKE_VERSION(2, 3)
  command << -1; // insert_at_idx
#endif

  QVariantMap fileOptions;

  quint64 startMilliseconds = options["startMilliseconds"].toLongLong();
  if (startMilliseconds != 0)
    fileOptions.insert(QStringLiteral("start"),
                       QStringLiteral("+") + QString::number(startMilliseconds / 1000.0));

  // we're going to select these streams later, in the preloaded hook
  fileOptions.insert(QStringLiteral("aid"), QStringLiteral("no"));
  fileOptions.insert(QStringLiteral("sid"), QStringLiteral("no"));

  // A local file has no server stream choice: mpv picks the tracks, including
  // subtitles beside the file.
  const bool localPlayback = metadata.value(QStringLiteral("localPlayback")).toBool();
  const QVariant selectedSubtitle = localPlayback ? QVariant(QStringLiteral("auto")) : subtitleStream;
  const QVariant selectedAudio = localPlayback ? QVariant(QStringLiteral("auto")) : audioStream;
  m_currentSubtitleStream = selectedSubtitle;
  m_currentAudioStream = selectedAudio;

  if (metadata["type"] == "music")
    fileOptions.insert(QStringLiteral("vid"), QStringLiteral("no"));

  QString pause = options["autoplay"].toBool() ? "no" : "yes";
  fileOptions.insert(QStringLiteral("pause"), pause);

  QString userAgent = metadata["headers"].toMap()["User-Agent"].toString();
  if (userAgent.size())
    fileOptions.insert(QStringLiteral("user-agent"), userAgent);

  // Make sure the list of requested codecs is reset.
  fileOptions.insert(QStringLiteral("ad"), QString());
  fileOptions.insert(QStringLiteral("vd"), QString());
#ifdef Q_OS_MAC
  // Dolby Atmos belongs to the film as it opens: another decoder in the middle
  // would drop the sound that is already waiting.
  if (m_atmosDecoder)
    fileOptions.insert(QStringLiteral("ad-lavc-atmos"),
                       SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "atmos").toBool() && atmosFits()
                         ? QStringLiteral("yes") : QStringLiteral("no"));
#endif

  const QVariantMap jellyfinMetadata = metadata["metadata"].toMap();
  const Tigerest::PlaybackIdentity playbackIdentity =
    Tigerest::makePlaybackIdentity(jellyfinMetadata);
  if (!playbackIdentity.mediaTitle.isEmpty())
    fileOptions.insert(QStringLiteral("force-media-title"), playbackIdentity.mediaTitle);

  const auto setIdentityProperty = [this](const QString& name, const QVariant& value) {
    const int result = m_mpv->setProperty(name, value);
    if (result < 0)
      qWarning() << "Unable to publish MPV playback identity property" << name
                 << mpv_error_string(result);
    return result >= 0;
  };

  const QString identityRoot = QStringLiteral("user-data/tigerest/emby/");
  auto& settings = SettingsComponent::Get();
  // Only a private filename is published; the credential is never an MPV option,
  // setting, log field or web/bootstrap property. Absence enables read-only mapping.
  updateDanmakuAuthorization(SystemComponent::Get().communityMappingAuthFile(),
                            SystemComponent::Get().communityAuthGeneration());
  updateDanmakuUser(SystemComponent::Get().communityUserAuthFile());
  setIdentityProperty(QStringLiteral("user-data/tigerest/danmaku/api-server"),
    MpvConfigManager::danmakuApiServer(
      settings.value(SETTINGS_SECTION_MAIN, "userWebClient").toString(),
      settings.value(SETTINGS_SECTION_MAIN, "serverConnectionMode").toString()));
  // 弹幕服务地址: the user's own Dandanplay-compatible providers, read by the
  // script for this playback. Empty keeps our service.
  setIdentityProperty(QStringLiteral("user-data/tigerest/danmaku/custom-api-servers"),
                      settings.value(SETTINGS_SECTION_DANMAKU, "apiServer").toString().trimmed());
  // The script sends these only to our own danmaku service.
  setIdentityProperty(QStringLiteral("user-data/tigerest/danmaku/client-headers"),
                      CommunityBridge::clientHeaders());
  setIdentityProperty(identityRoot + QStringLiteral("valid"), false);
  // Local playback uses no online service; the danmaku script stays idle.
  setIdentityProperty(QStringLiteral("user-data/tigerest/local-playback"), localPlayback);
  setIdentityProperty(QStringLiteral("user-data/tigerest/intro-skip"), m_introSkip);
  setIdentityProperty(QStringLiteral("user-data/tigerest/seek-picture"), m_seekPicture);
  setIdentityProperty(QStringLiteral("user-data/tigerest/subtitle-files"), m_subtitleFiles);
  bool identityReady = true;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("item-id"),
                                      playbackIdentity.itemId) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("server-id"),
                                      playbackIdentity.serverId) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("series-name"),
                                      playbackIdentity.seriesName) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("episode-name"),
                                      playbackIdentity.episodeName) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("premiere-date"),
                                      jellyfinMetadata.value(QStringLiteral("PremiereDate")).toString()) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("season-number"),
                                      playbackIdentity.seasonNumber) && identityReady;
  identityReady = setIdentityProperty(identityRoot + QStringLiteral("episode-number"),
                                      playbackIdentity.episodeNumber) && identityReady;
  if (playbackIdentity.validEpisode && identityReady)
    setIdentityProperty(identityRoot + QStringLiteral("valid"), true);

  command << fileOptions;

  m_localPlayback = localPlayback;
  m_songPlays = metadata["type"] == "music" || metadata["background"].toBool();
  // The song of a page may come after the viewer has asked for a film there.
  if (!m_songPlays)
    m_filmAsked = false;
  if (!m_songPlays && next)
  {
    m_startSignLoaded = false;
    beginStart(!anotherStream, localPlayback ? StartSign::Stage::LocalFile : StartSign::Stage::Server);
    // Before the file: the first picture has to find it there.
    closeCurtain();
  }

  const QVariant commandResult = m_mpv->command(command);
  if (commandResult.metaType() == QMetaType::fromType<ErrorReturn>())
  {
    m_startSign->end();
    const ErrorReturn error = commandResult.value<ErrorReturn>();
    qWarning() << "Unable to load media with mode" << loadMode
               << ":" << m_mpv->getError(error.error);
    return false;
  }

  m_playbackCanceled = false;
  m_playbackError.clear();
  m_networkError.clear();
  m_loadedUrl = QUrl(url);
  m_filmEnd.expect(m_loadedUrl, !m_songPlays && !metadata["background"].toBool());
#ifdef Q_OS_MAC
  m_nativeFilmComing = metadata["type"] != "music";   // a theme song has no window
#endif
  m_lastPositionUpdate = 0.0;
  m_replacementPending = loadMode == QStringLiteral("replace") && m_inPlayback;
#ifdef Q_OS_WIN
  if(loadMode==QStringLiteral("replace")) {
    if(m_windowsRifePlayback)m_windowsRifePlayback->endItem();
    m_rifeStartup.cancel();publishInterpolationPause();
    ++m_windowsPlaybackGeneration;m_windowsReplacementTargetEntryId=-1;m_windowsRifeReloaded=false;
    m_windowsRecoveryLoads.clear();
  }
  const auto loaded=commandResult.toMap();
  if(loadMode==QStringLiteral("replace")&&loaded.contains("playlist_entry_id")) {
    m_replacementPending=true;
    m_windowsReplacementTargetEntryId=loaded["playlist_entry_id"].toLongLong();
  }
  if(loaded.contains("playlist_entry_id"))
    m_windowsRecoveryLoads.insert(loaded["playlist_entry_id"].toLongLong(),
        WindowsRecoveryLoad{command,m_mpv->getProperty("http-header-fields").toList(),selectedAudio,selectedSubtitle,{},{},false,false,mediaSize,mediaId});
  if(loadMode==QStringLiteral("append-play")&&m_inPlayback&&!m_windowsCurrentLoad.command.isEmpty()) {
    m_currentAudioStream=m_windowsCurrentLoad.audioStream;m_currentSubtitleStream=m_windowsCurrentLoad.subtitleStream;
    m_mpv->setProperty("http-header-fields",m_windowsCurrentLoad.httpHeaders);
  }
#endif

  QUrl jellyfinBaseUrl = qurl.adjusted(QUrl::RemovePath | QUrl::RemoveQuery);
  emit onMetaData(jellyfinMetadata, jellyfinBaseUrl);

  // Request album art from the provider
  if (m_albumArtProvider)
    m_albumArtProvider->requestArtwork(jellyfinMetadata, jellyfinBaseUrl);

  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QString PlayerComponent::sanitizeMediaUrl(const QString& url, bool retainExistingCredential)
{
  QUrl sanitized(url);
  QUrlQuery query(sanitized);
  QUrlQuery retained;
  QString accessToken;

  const auto items = query.queryItems(QUrl::FullyDecoded);
  for (const auto& item : items)
  {
    const QString key = item.first.toLower();
    const bool isCredential = key == "api_key" || key == "apikey" ||
                              key == "x-emby-token" || key == "x-mediabrowser-token";
    if (isCredential)
    {
      if (accessToken.isEmpty())
        accessToken = item.second;
      continue;
    }
    retained.addQueryItem(item.first, item.second);
  }

  sanitized.setQuery(retained);
  if (!accessToken.isEmpty() || !retainExistingCredential)
    applyMediaAccessToken(accessToken);
  return sanitized.toString(QUrl::FullyEncoded);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::applyMediaAccessToken(const QString& token)
{
  QVariantList headers;
  for (const QString& header : m_baseHttpHeaders)
    headers.append(header);

  // libcurl drops a custom Authorization header when a redirect leaves the
  // original host, port or scheme, so a 302 to a CDN never receives the Emby
  // token. X-Emby-Token would be forwarded to every redirect target.
  if (!token.isEmpty())
    headers.append(QString("Authorization: MediaBrowser Token=\"%1\"").arg(token));

  m_mpv->setProperty("http-header-fields", headers);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::streamSwitch()
{
  m_streamSwitchImminent = true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// 设置 → 视频 → NVIDIA RTX 视频超分辨率 and NVIDIA RTX Video HDR, as bits 1 and 2. Off everywhere but on Windows.
static int rtxSettings()
{
  return (SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "rtxVsr").toBool() ? 1 : 0) |
         (SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "rtxHdr").toBool() ? 2 : 0);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::switchDisplayFrameRate()
{
  qDebug() << "Video framerate:" << m_mediaFrameRate << "fps";

  if (!SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "refreshrate.auto_switch").toBool())
  {
    qDebug() << "Not switching refresh-rate (disabled by settings).";
    return false;
  }

  bool fs = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "fullscreen").toBool();
#ifdef KONVERGO_OPENELEC
  fs = true;
#endif
  if (!fs || WindowManager::Get().awaitsFullScreen())
  {
    qDebug() << "Not switching refresh-rate (not in fullscreen mode).";
    return false;
  }

  if (m_mediaFrameRate < 1)
  {
    qDebug() << "Not switching refresh-rate (no known video framerate).";
    return false;
  }

  // Make sure a timer started by the previous file ending isn't accidentally
  // still in-flight. It could switch the display back after we've switched.
  m_restoreDisplayTimer.stop();

  DisplayComponent* display = &DisplayComponent::Get();
  // At 23.976 Hz the output spends nearly all its time waiting for the screen, with the graphics device held; the RTX
  // filter needs the same device for every picture and playback stood still for minutes (reports of 3.2.0.2). The
  // same PC was well at 120 Hz.
  if (!display->switchToBestVideoMode(m_mediaFrameRate, rtxSettings() != 0))
  {
    qDebug() << "Switching refresh-rate failed or unnecessary.";
    return false;
  }

  // Make sure settings dependent on the display refresh rate are updated properly.
  updateVideoConfiguration();
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::switchDisplayDynamicRange()
{
#ifdef Q_OS_WIN
  m_restoreHdrTimer.stop();
  // The libmpv Render API draws into Qt's SDR OpenGL scene, which cannot carry HDR.
  const bool allowed = m_nativeVideoOutput &&
      SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "hdr.auto_switch").toBool();
  // RTX Video HDR (updateRtx) turns SDR into HDR, which shows only in HDR mode.
  const auto result = m_hdrSwitch->prepare(m_window ? m_window->winId() : 0, m_mediaHdr || m_rtxHdr, allowed);
  // In HDR mode Windows reports the HDR calibration (MHC2) profile, which the
  // compositor already applies. As mpv's ICC target it turned HDR into a
  // 416-nit SDR image on an SDR swapchain; without it mpv hints HDR10 and
  // tone maps to the display's own peak. With Auto Color Management the
  // compositor applies the display's profile to the SDR desktop as well, so an
  // ICC transform in mpv would be a second one. Explicit advanced overrides win.
  m_systemColor = result.hdrActive ? QStringLiteral("hdr") : result.autoColorManaged ? QStringLiteral("acm") : QString();
  applyIccSetting(true);
  // The D3D11 context reads the output's colour space once, when it opens. A
  // replacement keeps the previous item's video output, so reopen it.
  const QString vo = m_mpv->getProperty("current-vo").toString();
  if (result.switched && m_nativeVideoOutput && !vo.isEmpty())
  {
    qInfo() << "Reopening video output" << vo << "for the new display mode";
    m_mpv->setProperty("vo", "null");
    m_mpv->setProperty("vo", vo);
  }
  return result.switched;
#else
  return false;
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::onRestoreDisplay()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
#if defined(Q_OS_MAC)
  if (m_nativeVideoOutput)
  {
    // Cocoa closes the native mpv window on the main thread. Querying an mpv
    // property from the zero-delay END_FILE timer can then wait for VO teardown,
    // while that teardown is itself waiting for the close action to return.
    // END_FILE already cleared m_inPlayback, and replace transitions never arm
    // this timer, so the local state is sufficient on this macOS-only path.
    if (!m_inPlayback)
      DisplayComponent::Get().restorePreviousVideoMode();
    return;
  }
#endif

  // The next episode most likely wants the same rate.
  if (WindowManager::Get().awaitsNextPlayback())
  {
    m_restoreDisplayTimer.start(300);
    return;
  }

  // If the player will in fact start another file (or is playing one), don't restore.
  if (m_mpv->getProperty( "idle-active").toBool())
    DisplayComponent::Get().restorePreviousVideoMode();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::onRefreshRateChange()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
#if defined(Q_OS_MAC)
  if (m_nativeVideoOutput && (!m_inPlayback || m_nativeVoTeardownPending || m_shuttingDown))
  {
    // Restoring the display after a native Cocoa close emits this signal from
    // the close button's nested run loop. Avoid synchronous mpv_set_property()
    // calls until that VO teardown has returned. The next load reapplies the
    // video configuration after its own display-mode decision.
    return;
  }
#endif

  // Make sure settings dependent on the display refresh rate are updated properly.
  updateVideoConfiguration();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updatePlaybackState()
{
  State newState = m_state;

  if (m_inPlayback) {
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
    if(m_rifeStartup.waitingToPlay())
      newState=State::buffering;
    else
#endif
#ifdef Q_OS_WIN
    // Resuming: mpv is held while the interpolation graph refills.
    if(m_rifeResumePrime.pending())
      newState=State::buffering;
    else
#endif
    if (m_paused)
    {
      newState = State::paused;
    }
    else if (m_playbackActive)
    {
      newState = State::playing;
    }
    else
    {
      // Playback not active, but also not buffering means we're in some "other"
      // waiting state. Pretend to web-client that we're buffering.
      if (m_bufferingPercentage == 100)
        m_bufferingPercentage = 0;
      newState = State::buffering;
    }
  }
  else
  {
    if (!m_playbackError.isEmpty())
      newState = State::error;
    else if (m_playbackCanceled)
      newState = State::canceled;
    else
      newState = State::finished;
  }

  // A load that fails at once (no DNS answer, say) can put START_FILE and
  // END_FILE in one event batch, so the state goes from error to error. The web
  // player is still waiting for that load and has to hear that it ended.
  const bool endedAgain = m_endFileUnreported && !m_inPlayback && newState == m_state;
  m_endFileUnreported = false;
  // Another stream of a film that is paused stays paused: no change, but the page
  // starts over with every load and has to hear it of the new file too.
  const bool pausedAgain = m_tellPaused && newState == State::paused && newState == m_state;
  m_tellPaused = false;

  if (newState != m_state || endedAgain || pausedAgain)
  {
    m_stateUntold = false;
    switch (newState) {
    case State::paused:
      qInfo() << "Entering state: paused";
      emit paused();
      break;
    case State::playing:
      qInfo() << "Entering state: playing";
      emit playing();
      break;
    case State::buffering:
      qInfo() << "Entering state: buffering";
      m_lastBufferingPercentage = -1; /* force update below */
      break;
    case State::finished:
      qInfo() << "Entering state: finished";
      emit finished();
      emit stopped();
      break;
    case State::canceled:
      qInfo() << "Entering state: canceled";
      emit canceled();
      emit stopped();
      break;
    case State::error:
      // "loading failed" alone does not tell a server that never answered from a file
      // that is not there. The log line with the reason came before the end of the file.
      if (!m_networkError.isEmpty() && m_playbackError == QLatin1String(mpv_error_string(MPV_ERROR_LOADING_FAILED)))
      {
        m_playbackError += QStringLiteral(": ") + m_networkError;
        if (ConnectionCheck::isConnectionFault(m_networkError))
          ConnectionCheck::run(m_loadedUrl, this, [](const QString& result) { qInfo().noquote() << result; });
      }
      m_networkError.clear();
      qInfo() << ("Entering state: error (" + m_playbackError + ")");
      emit error(m_playbackError);
      break;
    }
    emit stateChanged(newState, m_state);
    m_state = newState;
  }

  if (m_state == State::buffering && m_lastBufferingPercentage != m_bufferingPercentage)
    emit buffering(m_bufferingPercentage);
  m_lastBufferingPercentage = m_bufferingPercentage;

  bool is_videoPlaybackActive = m_state == State::playing && m_windowVisible;
  if (m_videoPlaybackActive != is_videoPlaybackActive)
  {
    m_videoPlaybackActive = is_videoPlaybackActive;
    emit videoPlaybackActive(m_videoPlaybackActive);
  }
}

#ifdef Q_OS_WIN
///////////////////////////////////////////////////////////////////////////////////////////////////
namespace {
// NVIDIA Video Frame Generation's files: the VapourSynth plugin, its script
// and NVIDIA's runtime, installed in vfg/ next to the program. For
// development, "vfg-test.json" in the data directory names other ones
// ({plugin, script, runtime}, any of them) and optionally debug_log, a file
// the script appends its decisions and counters to.
struct VfgFiles {
  QString plugin, script, runtime;
  QString debugLog;
  // The first piece that is not there, empty when all are.
  QString missing() const
  {
    if (!QFileInfo(plugin).isFile())
      return plugin;
    if (!QFileInfo(script).isFile())
      return script;
    for (const char* name : {"NVVideoEffects.dll", "NVCVImage.dll", "nvVFXVideoFrameGeneration.dll", "cudart64_12.dll"})
      if (!QFileInfo(QDir(runtime).filePath(QLatin1String(name))).isFile())
        return QDir(runtime).filePath(QLatin1String(name));
    return {};
  }
  bool complete() const { return missing().isEmpty(); }
};

VfgFiles vfgFiles()
{
  const QDir installed(QCoreApplication::applicationDirPath() + QStringLiteral("/vfg"));
  VfgFiles files{installed.filePath(QStringLiteral("tigerest-vfg-vs.dll")), installed.filePath(QStringLiteral("interpolate_vfg.vpy")),
                 installed.filePath(QStringLiteral("nvidia")), {}};
  QFile file(Paths::globalDataDir(QStringLiteral("vfg-test.json")));
  if (file.open(QIODevice::ReadOnly))
  {
    const QJsonObject paths = QJsonDocument::fromJson(file.readAll()).object();
    const auto take = [&](const char* key, QString& target) {
      const QString value = paths.value(QLatin1String(key)).toString();
      if (!value.isEmpty())
        target = value;
    };
    take("plugin", files.plugin);
    take("script", files.script);
    take("runtime", files.runtime);
    take("debug_log", files.debugLog);
  }
  return files;
}

// mpv's quoting for a filter argument of any content: %<bytes>%<text>.
QString mpvQuoted(const QString& text)
{
  return QLatin1Char('%') + QString::number(text.toUtf8().size()) + QLatin1Char('%') + text;
}

// 设置 → 视频 → NVIDIA 帧生成: -1 where it is off, otherwise the model's mode.
int vfgSettingMode()
{
  static const QStringList modes{QStringLiteral("low"), QStringLiteral("medium"), QStringLiteral("high")};
  return modes.indexOf(SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "vfg").toString());
}

// 设置 → 视频 → VFG 倍数: 0 where it follows the RIFE target frame rate.
double vfgSettingFactor()
{
  bool number = false;
  const double factor = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "vfgFactor").toString().toDouble(&number);
  return number && factor >= 1.5 && factor <= 5 ? std::round(factor * 2) / 2 : 0;
}
}
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::handleMpvEvent(mpv_event *event)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown && event->event_id != MPV_EVENT_LOG_MESSAGE) {
    // Do not run normal playback callbacks while the native VO is being
    // removed: several of them synchronously enter mpv from the GUI thread.
    if (event->event_id == MPV_EVENT_COMMAND_REPLY && event->reply_userdata == ApplicationQuitStop) {
      m_applicationStopAcknowledged = event->error >= 0;
      if (event->error < 0) qWarning() << "Application shutdown stop failed:" << mpv_error_string(event->error);
      checkApplicationQuit();
    } else if (event->event_id == MPV_EVENT_GET_PROPERTY_REPLY && event->reply_userdata == ApplicationQuitIdle) {
      m_applicationQuitQueryPending = false;
      const auto* property = static_cast<mpv_event_property*>(event->data);
      if (event->error >= 0 && property && property->format == MPV_FORMAT_FLAG &&
          property->data && *static_cast<int*>(property->data)) {
        m_applicationQuitQueryPending = mpv_get_property_async(m_mpv->mpv(), ApplicationQuitVo,
                                                               "current-vo", MPV_FORMAT_STRING) >= 0;
      }
    } else if (event->event_id == MPV_EVENT_GET_PROPERTY_REPLY && event->reply_userdata == ApplicationQuitVo) {
      m_applicationQuitQueryPending = false;
      // idle-active alone can precede VO teardown. current-vo is unavailable
      // only after uninit_video_out has returned, including already-idle exits.
      if (event->error == MPV_ERROR_PROPERTY_UNAVAILABLE)
        finishApplicationQuit();
    } else if (event->event_id == MPV_EVENT_IDLE) {
      checkApplicationQuit();
#if MPV_CLIENT_API_VERSION >= MPV_MAKE_VERSION(1, 100)
    } else if (event->event_id == MPV_EVENT_HOOK) {
      const auto* hook = static_cast<mpv_event_hook*>(event->data);
      mpv_hook_continue(m_mpv->mpv(), hook->id);
#endif
    } else if (event->event_id == MPV_EVENT_CLIENT_MESSAGE) {
      const auto* message = static_cast<mpv_event_client_message*>(event->data);
      if (message->num_args >= 1 && !strcmp(message->args[0], "tigerest-application-quit"))
        requestApplicationQuit();
      else if (message->num_args >= 3 && !strcmp(message->args[0], "hook_run"))
        m_mpv->commandAsync(QStringList() << "hook-ack" << QString::fromUtf8(message->args[2]));
    }
    return;
  }
#endif
  if ((event->event_id == MPV_EVENT_COMMAND_REPLY || event->event_id == MPV_EVENT_SET_PROPERTY_REPLY ||
       event->event_id == MPV_EVENT_GET_PROPERTY_REPLY) &&
      (event->reply_userdata & ~uint64_t(0xffffff)) == ProfileReply)
  {
    handleProfileReply(event);
    return;
  }
  if (event->event_id == MPV_EVENT_GET_PROPERTY_REPLY && (event->reply_userdata & ~uint64_t(0xffffff)) == ProfileResetReply)
  {
    const QString key = m_profileResets.take(event->reply_userdata);
    const auto* property = static_cast<mpv_event_property*>(event->data);
    if (!key.isEmpty() && event->error >= 0 && property && property->format == MPV_FORMAT_NODE && property->data)
      m_mpv->setPropertyAsync(key, mpv::qt::node_to_variant(static_cast<mpv_node*>(property->data)));
    return;
  }
  if ((event->event_id == MPV_EVENT_COMMAND_REPLY || event->event_id == MPV_EVENT_SET_PROPERTY_REPLY) &&
      (event->reply_userdata & ~uint64_t(0xffffff)) == ProReply)
  {
    const QString key = m_proRequests.take(event->reply_userdata);
#ifdef Q_OS_WIN
    if (event->error < 0 && key == QStringLiteral("vfg"))
    {
      vfgFailed(QString::fromUtf8(mpv_error_string(event->error)));
      return;
    }
    if (m_vfgStart == VfgStart::Sent && key == QStringLiteral("vfg"))
      m_vfgStart = VfgStart::Taken;
#endif
    if (event->error < 0 && !key.isEmpty())
      emit proSetFailed(key, QString::fromUtf8(mpv_error_string(event->error)));
    return;
  }
#ifdef Q_OS_WIN
  if (event->event_id == MPV_EVENT_COMMAND_REPLY && (event->reply_userdata & ~uint64_t(0xffffff)) == RtxReply)
  {
    if (m_rtxCommands > 0)
      --m_rtxCommands;
    // An add mpv refused (no D3D11 video output, say) must not be retried by
    // the order check of every later chain change.
    if (event->error < 0 && event->reply_userdata == m_rtxAddReply)
    {
      qWarning() << "RTX video filter was not accepted:" << m_rtxFilter << mpv_error_string(event->error);
      m_rtxRefused = m_rtxFilter;
      m_rtxFilter.clear();
      updateRtx(); // records why, adds nothing
    }
    // Chain changes reported while these commands ran were not checked.
    else if (m_rtxCommands == 0)
      keepRtxLast(m_mpv->getProperty(QStringLiteral("vf")).toList());
    return;
  }
#endif
  switch (event->event_id)
  {
    case MPV_EVENT_COMMAND_REPLY:
      if (isStreamAddReply(event->reply_userdata))
        completeStreamAdd(event->reply_userdata, event->error);
      else if (event->reply_userdata == KeyframeSeekReply)
        m_keyframeSeek = event->error >= 0 ? KeyframeSeek::Sent : KeyframeSeek::None;
      else if ((event->reply_userdata & ~uint64_t(0xffffff)) == CurtainReply)
      {
        m_curtainPictures.remove(event->reply_userdata);
        if (event->error < 0)
          qWarning() << "The black of the start was not drawn:" << mpv_error_string(event->error);
      }
      break;
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
    case MPV_EVENT_SET_PROPERTY_REPLY:
      if(m_rifeAccess)m_rifeAccess->completeTaggedSet(int(event->reply_userdata),event->error);
      if(m_rife&&m_rifeAccess){
        auto polling=m_rifeAccess->enterPolling();
        m_rife->onClockSetReply(event->reply_userdata,event->error);
      }
      if(m_rifeResumeRequest&&event->reply_userdata==uint64_t(m_rifeResumeRequest)&&
          m_rifeStartup.waiting()&&m_rifeResumeGeneration==m_rifeStartup.generation()){
        if(event->error<0){failInterpolationResume();break;}
        m_rifeResumeRequest=0;
        m_rifeStartup.finish();publishInterpolationPause();
      }
      break;
    case MPV_EVENT_GET_PROPERTY_REPLY:
#ifdef Q_OS_MAC
      if(event->reply_userdata==NativeStatsReply){
        auto *property=static_cast<mpv_event_property*>(event->data);
        QVariantMap stats;
        if(event->error>=0&&property&&property->format==MPV_FORMAT_NODE&&property->data)
          stats=mpv::qt::node_to_variant(static_cast<mpv_node*>(property->data)).toMap();
        if(m_nativeFilter.isEmpty())break;
        const QString status=stats.value(QStringLiteral("status")).toString();
        if(status!=m_nativeStats.value(QStringLiteral("status")).toString())
          qInfo().noquote()<<"Native interpolation status:"<<status<<"source"<<stats.value(QStringLiteral("sourceFps")).toString()
                           <<"output"<<stats.value(QStringLiteral("outputFps")).toString()<<"error"<<stats.value(QStringLiteral("error")).toString();
        m_nativeStats=stats;
        // Tell once per item why the filter keeps the video's own frames.
        // The quality mode handing over to the efficient one is news too.
        const QString shown=stats.value(QStringLiteral("fallback")).toString()==QLatin1String("efficient")&&
                            status==QLatin1String("active")?QStringLiteral("fallback-efficient"):status;
        const QString notice=native::notice(shown);
        if(!notice.isEmpty()&&m_nativeNoticeShown!=shown){
          m_nativeNoticeShown=shown;
          qInfo()<<"Native interpolation:"<<status<<stats.value(QStringLiteral("error")).toString();
          m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),notice,QStringLiteral("5000")});
        }
        break;
      }
#endif
      if(m_rife&&m_rifeAccess){
        auto *property=static_cast<mpv_event_property*>(event->data);
        QVariant value;
        if(event->error>=0&&property&&property->format==MPV_FORMAT_NODE&&property->data)
          value=mpv::qt::node_to_variant(static_cast<mpv_node*>(property->data));
        auto polling=m_rifeAccess->enterPolling();
        m_rife->onClockReadReply(event->reply_userdata,event->error,value);
      }
      break;
#endif
    case MPV_EVENT_FILE_LOADED:
      m_tellPaused = m_stateUntold;
      break;
    case MPV_EVENT_START_FILE:
    {
      m_stateUntold = true;
      m_pictureOut = false;
      m_startGuard.stop();
      // A film that was replaced before it had begun is still told of here.
      m_startSignLoaded = m_startSign->loading();
#ifdef Q_OS_WIN
      if (m_windowsReplacementTargetEntryId >= 0 &&
          static_cast<mpv_event_start_file*>(event->data)->playlist_entry_id != m_windowsReplacementTargetEntryId)
        m_startSignLoaded = false;
#endif
      if (m_startSignLoaded)
        m_startSign->forgetSpeed();
      m_startNotices.clear();
      m_startNoticeKept.clear();
      m_keyframeSeek = KeyframeSeek::None;
#ifdef Q_OS_MAC
      m_keyframeLandingPending = false;
      m_keyframeLandingTimer.stop();
#endif
      setSeeking(false);
#ifdef Q_OS_WIN
      // Frame generation is set up for one item's frame rate; left in the
      // chain it would also keep RIFE away from the next item.
      if (m_proVfgMode >= 0)
      {
        m_proVfgMode = -1;
        m_mpv->commandAsync(QStringList{QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-vfg")});
        publishVfg();
      }
      // The next item starts it again where the setting asks for it.
      m_vfgStartPending = vfgSettingMode() >= 0;
      m_vfgStart = VfgStart::None;
      m_pictureUnchecked = true;
      m_largePicture = false;
      m_vfgLag.reset();
      m_vfgGaveUpAt = -1;
      // RTX video is sized for one item's picture: it comes back once the next
      // one's video parameters are known, with the saved choices.
      readRtxSettings(true);
      m_rtxRefused.clear();
      m_rtxDriverVsr.clear();
      m_rtxDriverHdr.clear();
      m_rtxMoves = 0;
      m_rtxRetries = 0;
      if (!m_rtxFilter.isEmpty())
      {
        m_rtxFilter.clear();
        ++m_rtxCommands;
        m_mpv->commandAsync(QStringList{QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-rtx")},
                            int(RtxReply | (++m_rtxSerial & 0xffffff)));
      }
      syncRtxToneMapping();
#endif
      m_rangeReported = false; m_rangeSource.clear(); m_rangeTarget.clear(); m_rangeDolbyVisionProfile = 0;
#ifdef Q_OS_WIN
      ++m_windowsPlaybackGeneration;
      m_windowsCurrentEntryId=static_cast<mpv_event_start_file*>(event->data)->playlist_entry_id;
      m_windowsCurrentLoad=m_windowsRecoveryLoads.take(m_windowsCurrentEntryId);
      if(!m_windowsCurrentLoad.command.isEmpty()) {
        m_currentAudioStream=m_windowsCurrentLoad.audioStream;m_currentSubtitleStream=m_windowsCurrentLoad.subtitleStream;
        m_mpv->setProperty("http-header-fields",m_windowsCurrentLoad.httpHeaders);
        m_mediaSize=m_windowsCurrentLoad.mediaSize;m_mediaId=m_windowsCurrentLoad.mediaId;
      }
      m_windowsRifeReloaded=m_windowsCurrentLoad.recovery;
      if(m_windowsCurrentEntryId==m_windowsReplacementTargetEntryId)m_windowsReplacementTargetEntryId=-1;
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
      if(m_rifeAccess)m_rifeAccess->clearMedia();
#endif
#ifdef Q_OS_WIN
      if(m_windowsReplacementTargetEntryId<0)m_replacementPending=false;
#else
      m_replacementPending=false;
#endif
      m_inPlayback = true;
      m_nativeVideoReady = false;
#ifdef Q_OS_MAC
      m_nativeFilmRanOut = false;
      // A queued playlist item can start without entering mpv's idle loop.
      // The previous VO has been released or is being reused by this point.
      completeNativeVoTransition();
#endif
      m_playbackCanceled = false;
      m_playbackError.clear();
      m_networkError.clear();
      m_filmEnd.begin();
      m_lastPositionUpdate = 0.0;
      m_audioOutputWarningShown = false;
      // A file mpv switches to by itself (a uosc directory entry, a dropped
      // file) follows an END_FILE that hid the window, and a VO kept across
      // the switch reports no vo-configured change to show it again.
      m_windowVisible = m_voConfigured;
      m_startCurtain->setSeen(m_windowVisible);
      // An in-scene Render API target must be visible before VO reconfigure
      // can finish; native windows can wait for the actual VO readiness.
      emit windowVisible(!m_nativeVideoOutput || m_windowVisible);
      break;
    }
    case MPV_EVENT_END_FILE:
    {
      m_nativeVideoReady = false;
#ifdef Q_OS_WIN
      m_vfgStartPending = false;
      m_vfgStart = VfgStart::None;
#endif
      // A seek cut short by the end of the item never restarts.
      setSeeking(false);
      // mpv aborts an add still fetching when its item ends; the reply must
      // not select a track for the next item.
      for (auto& add : m_pendingStreamAdds)
        add.stale = true;
#ifdef Q_OS_WIN
      if(recoverWindowsRifeError(*static_cast<mpv_event_end_file*>(event->data)))break;
#endif
      // Ending the wait for interpolation must not look like its first picture.
      const bool hadPicture = std::exchange(m_pictureOut, m_pictureOut && m_replacementPending);
#ifdef Q_OS_WIN
      if(m_windowsRifePlayback)m_windowsRifePlayback->endItem();
      m_rifeStartup.cancel();publishInterpolationPause();
      m_rifeResumePrime.cancel();
#endif
#ifdef Q_OS_MAC
      if(m_rife)m_rife->stopOnEndFile();
      endNativeInterpolation(true);
      m_rifeStartup.cancel();
      publishInterpolationPause();
      // mpv sends END_FILE before releasing the native VO. MPV_EVENT_IDLE is
      // sent after handle_force_window() has destroyed it.
      if(m_nativeVideoOutput && !m_replacementPending)
        m_nativeVoTeardownPending=true;
#endif
      auto *endFile = static_cast<mpv_event_end_file*>(event->data);

      // loadfile=replace ends the old entry before START_FILE for the new one.
      // That transition belongs to one logical web playback session and must
      // not emit a terminal state or briefly reveal WebEngine in between.
      if (m_replacementPending)
      {
        qDebug() << "Ignoring terminal state for atomically replaced media";
        break;
      }

#ifdef Q_OS_MAC
      m_nativeFilmComing = false;
      m_nativeFilmRanOut = endFile->reason != MPV_END_FILE_REASON_STOP;
#endif
      m_inPlayback = false;
      m_startNotices.clear();
      const QString cutShort = endFile->reason == MPV_END_FILE_REASON_EOF ? m_filmEnd.notice() : QString();
      // The next one often follows at once, and the page would flash up between the two.
      m_startDark = hadPicture && !m_songPlays && cutShort.isEmpty();
      if (m_startDark && endFile->reason == MPV_END_FILE_REASON_EOF)
      {
        emit startBlackChanged(true, 0);
        m_startLinger.start();
      }
      m_startGuard.stop();
      // The next film may have been asked for while this one played, or while
      // a song did: then it is being told already, and goes on. A question
      // that has had no answer for long is about nothing that comes now.
      const bool asked = std::exchange(m_filmAsked, false) && m_filmAskedSince.elapsed() < StartSign::AskedLimitMs;
      if (m_startSign->stage() != StartSign::Stage::Asked)
      {
        m_startSign->end();
        if (asked)
          expectPlayback(true, m_filmFollows);
      }
      m_startDark = m_startDark && m_startSign->running();
      m_startCurtain->drop();
      m_startCurtain->setSeen(false);
      m_endFileUnreported = true;
      m_audioOutputWarningTimer.stop();
      m_audioOutputWarningShown = false;
      m_windowVisible = false;
      emit windowVisible(false);
      // The panels belong to the item that was playing.
      setProMode(false);
      m_playbackCanceled = false;
      m_playbackError = "";

      switch (endFile->reason)
      {
        case MPV_END_FILE_REASON_ERROR:
        {
          m_playbackError = mpv_error_string(endFile->error);
          break;
        }
        case MPV_END_FILE_REASON_STOP:
        {
          m_playbackCanceled = true;
          break;
        }
        case MPV_END_FILE_REASON_QUIT:
        {
          // A quit request is a user cancellation in an embedded player, not
          // natural EOF. Treating it as finished makes Emby auto-start the
          // next queue item against an mpv core that is already shutting down,
          // which leaves the web UI spinning until its startup watchdog fires.
          qWarning() << "Embedded mpv received quit; treating playback as canceled";
          m_playbackCanceled = true;
          break;
        }
        case MPV_END_FILE_REASON_EOF:
          // Not the end of the film: nothing follows, neither the page's next episode nor
          // the next file of a list that mpv has itself, and a room stays where it is.
          if (!cutShort.isEmpty())
          {
            qWarning().noquote() << m_filmEnd.report();
            m_playbackCanceled = true;
            m_mpv->commandAsync(QStringList{QStringLiteral("stop")});
            emit endedEarly(cutShort);
          }
          break;
        case MPV_END_FILE_REASON_REDIRECT:
          break;
      }

      // Switching the display takes the better part of a second, in which nothing else happens. The window leaves
      // full screen first, once the page has heard of the end.
#ifdef Q_OS_MAC
      constexpr int restoreDisplayDelay = 0;
#else
      constexpr int restoreDisplayDelay = 300;
#endif
      if (!m_streamSwitchImminent)
        m_restoreDisplayTimer.start(restoreDisplayDelay);
      m_streamSwitchImminent = false;
      break;
    }
    case MPV_EVENT_PROPERTY_CHANGE:
    {
      auto *prop = static_cast<mpv_event_property*>(event->data);
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
      const bool onControl = strcmp(prop->name, "user-data/tigerest/pointer-on-control") == 0;
      if (onControl || strcmp(prop->name, "user-data/tigerest/cursor-autohide") == 0)
      {
        const QVariant value = prop->format == MPV_FORMAT_NODE
          ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)) : QVariant();
        if (onControl)
          emit pointerOnControlChanged(value.toBool());
        else if (value.isValid())
          emit cursorAutohideChanged(value);
        break;
      }
#endif
      const bool consoleOpen = strcmp(prop->name, "user-data/mpv/console/open") == 0;
      if (consoleOpen || strcmp(prop->name, "user-data/tigerest/text-input") == 0)
      {
        // Without a node: the property is gone, and with it the box.
        const QVariant value = prop->format == MPV_FORMAT_NODE
          ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)) : QVariant();
        if (consoleOpen)
          emit consoleOpenChanged(value.toBool());
        else
          emit textInputChanged(value.toMap());
        break;
      }
      if (strncmp(prop->name, "user-data/tigerest/pro/", 23) == 0)
      {
        if (m_proMode && prop->format == MPV_FORMAT_NODE)
        {
          QVariantMap data = mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap();
          if (strcmp(prop->name + 23, "stats") == 0)
          {
#ifdef Q_OS_WIN
            addDisplaySignal(data);
#endif
            emit proStats(data);
            if (m_proStatsSeen++ % 10 == 0)
            {
              const QVariantMap video = data.value(QStringLiteral("video")).toMap(), frames = data.value(QStringLiteral("frames")).toMap(),
                  display = data.value(QStringLiteral("display")).toMap(), passes = data.value(QStringLiteral("passes")).toMap();
              const int bits = display.value(QStringLiteral("bits")).toInt();
              const QString signal = bits > 0 ? QStringLiteral(", %1 bit %2").arg(bits).arg(display.value(QStringLiteral("encoding")).toString()).trimmed() : QString();
              qInfo().noquote() << QStringLiteral("Professional mode: %1 fps out, display %2 of %3 Hz%9, video-sync %4, dropped %5, delayed %6, mistimed %7, render %8 ms")
                  .arg(video.value(QStringLiteral("output_fps")).toDouble(), 0, 'f', 2).arg(display.value(QStringLiteral("measured")).toDouble(), 0, 'f', 1)
                  .arg(display.value(QStringLiteral("fps")).toDouble(), 0, 'f', 1).arg(display.value(QStringLiteral("sync")).toString())
                  .arg(frames.value(QStringLiteral("dropped")).toLongLong()).arg(frames.value(QStringLiteral("delayed")).toLongLong())
                  .arg(frames.value(QStringLiteral("mistimed")).toLongLong()).arg(passes.value(QStringLiteral("fresh_total")).toDouble() / 1e6, 0, 'f', 2)
                  .arg(signal);
            }
          }
          else if (strcmp(prop->name + 23, "options") == 0)
            emit proOptions(data);
        }
        break;
      }
      {
        const bool source = strcmp(prop->name, "video-params") == 0, target = strcmp(prop->name, "video-target-params") == 0;
        if (source || target)
        {
          (source ? m_rangeSource : m_rangeTarget) = prop->format == MPV_FORMAT_NODE
            ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap() : QVariantMap();
          reportDynamicRange();
#ifdef Q_OS_WIN
          if (source)
            updateRtx();
          const bool made = m_rtxFilter.contains(QLatin1String("nvidia-true-hdr=yes"));
#else
          const bool made = false;
#endif
          if (source)
            m_startCurtain->setComing(made ? QStringLiteral("pq") : m_rangeSource.value(QStringLiteral("gamma")).toString());
        }
#ifdef Q_OS_WIN
        else if (strcmp(prop->name, "vf") == 0)
          keepRtxLast(prop->format == MPV_FORMAT_NODE
            ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toList() : QVariantList());
#endif
        else if (strcmp(prop->name, "current-tracks/video/dolby-vision-profile") == 0)
          m_rangeDolbyVisionProfile = prop->format == MPV_FORMAT_INT64 ? *static_cast<int64_t*>(prop->data) : 0;
        else if (strcmp(prop->name, "tone-mapping") == 0 && prop->format == MPV_FORMAT_STRING)
        {
          m_rangeToneMapping = QString::fromUtf8(*static_cast<char**>(prop->data));
#ifdef Q_OS_WIN
          // A profile switch or the panel while RTX converts: that value is
          // what comes back later; the picture keeps clip.
          if (m_rtxToneOverride && m_rangeToneMapping != QLatin1String("clip"))
          {
            m_rtxToneRestore = m_rangeToneMapping;
            m_mpv->setPropertyAsync(QStringLiteral("tone-mapping"), QStringLiteral("clip"));
          }
#endif
        }
        else if (strcmp(prop->name, "video-out-params") == 0)
        {
          const QString gamma = prop->format == MPV_FORMAT_NODE
            ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap().value("gamma").toString() : QString();
#ifdef Q_OS_MACOS
          double white = 150; // macOS shows PQ of so many nits as bright as the white of the pages (measured on a MacBook's own screen)
#else
          double white = 203;
#endif
#ifdef Q_OS_WIN
          if (gamma == QLatin1String("pq") && gamma != m_startTransfer && m_window)
            m_startWhite = WindowsHdr::forWindow(m_window->winId()).sdrWhite;
          if (m_startWhite > 0)
            white = m_startWhite;
#endif
          m_startTransfer = gamma;
          m_startCurtain->setTransfer(gamma, white);
        }
        else if (strcmp(prop->name, "image-subs-hdr-peak") == 0)
        {
          if (prop->format == MPV_FORMAT_STRING)
            m_startCurtain->setImagePeak(QString::fromUtf8(*static_cast<char**>(prop->data)));
        }
        else if (strcmp(prop->name, "osd-dimensions") == 0 && prop->format == MPV_FORMAT_NODE)
        {
          const QVariantMap size = mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap();
          m_osdWidth = size.value("w").toInt(); m_osdHeight = size.value("h").toInt();
          placeCurtain();
        }
        else if (strcmp(prop->name, "user-data/tigerest/stage/rect") == 0 && prop->format == MPV_FORMAT_NODE)
        {
          m_stageRect = mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap();
          if (!m_rangeNotice.isEmpty())
            showRangeNotice();
        }
      }
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
      if(m_rifeAccess) {
        static const QSet<QByteArray> watched={"vf","hwdec","video-params",
            "video-frame-info","container-fps","seeking","paused-for-cache",
            "frame-drop-count","decoder-frame-drop-count","glsl-shaders",
            "current-gpu-context","current-vo","hwdec-current","scale",
            "cscale","dscale","tscale","interpolation","deband",
            "scripts","load-scripts","video-out-params","aid","sid",
            "audio-params","audio-device","audio-device-list","current-ao","gpu-api",
            "vo","fullscreen","playback-time","audio-pts","audio-delay","duration","avsync","speed","display-fps","video-sync",
            "mistimed-frame-count","vid","current-tracks/video/albumart"};
        if(watched.contains(prop->name)) {
          QVariant value;
          switch(prop->format) {
          case MPV_FORMAT_NODE:
            value=mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data));break;
          case MPV_FORMAT_FLAG:
            value=!!*static_cast<int*>(prop->data);break;
          case MPV_FORMAT_INT64:
            value=qlonglong(*static_cast<int64_t*>(prop->data));break;
          case MPV_FORMAT_DOUBLE:
            value=*static_cast<double*>(prop->data);break;
          case MPV_FORMAT_STRING: {
            auto **raw=static_cast<char**>(prop->data);
            value=raw&&*raw?QString::fromUtf8(*raw):QString();break;
          }
          default:break;
          }
          m_rifeAccess->observe(QString::fromUtf8(prop->name),value);
#ifdef Q_OS_MAC
          if (m_keyframeLandingPending && strcmp(prop->name, "playback-time") == 0)
            finishKeyframeLanding();
#endif
          if(m_rife&&strcmp(prop->name,"video-sync")==0) {
            auto polling=m_rifeAccess->enterPolling();
            m_rife->onVideoSyncChanged(value.toString());
          }
        }
      }
#endif
      if (strcmp(prop->name, "pause") == 0 && prop->format == MPV_FORMAT_FLAG)
      {
        const bool wasPaused = m_paused;
        m_paused = !!*static_cast<int*>(prop->data);
#ifdef Q_OS_WIN
        if (m_paused != wasPaused) onInterpolationPauseChanged();
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
        if(!m_paused&&m_rifeStartup.waiting()&&
            (!m_rifeResumeRequest||m_rifeResumeGeneration!=m_rifeStartup.generation())) {
          // Intent comes from dedicated controls, never from a racing physical
          // pause edge. External changes cannot release an unfinished graph.
          if(m_rifeAccess)m_rifeAccess->interface().setAsync("pause",true);
          else if(m_mpv)m_mpv->setPropertyAsync("pause",true);
        }
#endif
      }
      else if (strcmp(prop->name, "volume") == 0 && prop->format == MPV_FORMAT_DOUBLE && prop->data)
      {
        emit volumeChanged(*static_cast<double*>(prop->data));
      }
      else if (strcmp(prop->name, "core-idle") == 0 && prop->format == MPV_FORMAT_FLAG)
      {
        m_playbackActive = !*static_cast<int*>(prop->data);
      }
      else if (strcmp(prop->name, "cache-speed") == 0 && prop->format == MPV_FORMAT_INT64)
      {
        if (m_startSignLoaded && !m_localPlayback)
          m_startSign->readSpeed(*static_cast<int64_t*>(prop->data));
      }
      else if (strcmp(prop->name, "cache-buffering-state") == 0)
      {
        m_bufferingPercentage = prop->format == MPV_FORMAT_INT64 ? static_cast<int>(*static_cast<int64_t*>(prop->data)) : 100;
      }
      else if (strcmp(prop->name, "playback-time") == 0 && prop->format == MPV_FORMAT_DOUBLE)
      {
        double pos = *static_cast<double*>(prop->data);
        m_filmEnd.setPlace(pos);
        if (fabs(pos - m_lastPositionUpdate) > 0.015)
        {
          quint64 ms = static_cast<quint64>(qMax(pos * 1000.0, 0.0));
          emit positionUpdate(ms);
          // The film goes on: whatever the player has not said, the black does not stay over it.
          if (m_startSignLoaded && m_playbackActive && m_lastPositionUpdate > 0 && m_startSign->running() && !m_startGuard.isActive())
            m_startGuard.start();
          m_lastPositionUpdate = pos;
        }
      }
      else if (strcmp(prop->name, "vo-configured") == 0)
      {
        int state = prop->format == MPV_FORMAT_FLAG ? *static_cast<int*>(prop->data) : 0;
        m_voConfigured = state;
        m_windowVisible = state;
        m_startCurtain->setSeen(m_inPlayback && m_windowVisible);
        emit windowVisible(m_inPlayback && (!m_nativeVideoOutput || m_windowVisible));
        // The two are told in either order.
        if (m_pictureOut)
          pictureOut();
      }
      else if (strcmp(prop->name, "stream-pos") == 0)
      {
        m_filmEnd.setRead(prop->format == MPV_FORMAT_INT64 ? *static_cast<int64_t*>(prop->data) : -1);
      }
      else if (strcmp(prop->name, "file-size") == 0)
      {
        m_filmEnd.setSize(prop->format == MPV_FORMAT_INT64 ? *static_cast<int64_t*>(prop->data) : 0);
      }
      else if (strcmp(prop->name, "duration") == 0)
      {
        m_filmEnd.setLength(prop->format == MPV_FORMAT_DOUBLE ? *static_cast<double*>(prop->data) : 0);
        if (prop->format == MPV_FORMAT_DOUBLE)
          emit updateDuration(*static_cast<double*>(prop->data) * 1000.0);
      }
      else if (strcmp(prop->name, "audio-device-list") == 0)
      {
        updateAudioDeviceList();
      }
#ifdef Q_OS_MAC
      else if (strcmp(prop->name, "audio-device") == 0 && prop->format == MPV_FORMAT_STRING)
      {
        m_audioDevice = QString::fromUtf8(*static_cast<char**>(prop->data));
        keepAtmosFitting();
      }
#endif
      else if (strcmp(prop->name, "current-ao") == 0)
      {
        auto **raw = prop->format == MPV_FORMAT_STRING ? static_cast<char**>(prop->data) : nullptr;
        const QString currentAo = raw && *raw ? QString::fromUtf8(*raw) : QString();
        if (currentAo == QStringLiteral("null"))
          m_audioOutputWarningTimer.start();
        else if (!currentAo.isEmpty())
        {
          m_audioOutputWarningTimer.stop();
          m_audioOutputWarningShown = false;
        }
      }
      else if (strcmp(prop->name, "demuxer-cache-state") == 0 && prop->format == MPV_FORMAT_NODE)
      {
        constexpr double ticksPerSecond = 10000000.0; // 100ns ticks (Jellyfin's internal unit)
        auto *node = static_cast<mpv_node*>(prop->data);
        QVariantMap cacheState = mpv::qt::node_to_variant(node).toMap();
        QVariantList seekableRanges = cacheState[QStringLiteral("seekable-ranges")].toList();
        QVariantList ranges;
        for (const QVariant &entry : seekableRanges)
        {
          QVariantMap rangeMap = entry.toMap();
          QVariantMap r;
          r[QStringLiteral("start")] = static_cast<qint64>(rangeMap[QStringLiteral("start")].toDouble() * ticksPerSecond);
          r[QStringLiteral("end")] = static_cast<qint64>(rangeMap[QStringLiteral("end")].toDouble() * ticksPerSecond);
          ranges.append(r);
        }
        emit bufferedRangesUpdated(ranges);
      }
      else if (strcmp(prop->name, "video-dec-params") == 0)
      {
        m_decodedVideoParams = prop->format == MPV_FORMAT_NODE
          ? mpv::qt::node_to_variant(static_cast<mpv_node*>(prop->data)).toMap() : QVariantMap();
        // Aspect might be known now (or it changed during playback), so update settings
        // dependent on the aspect ratio.
        updateVideoAspectSettings();
      }
      else if (strcmp(prop->name, "fullscreen") == 0 && prop->format == MPV_FORMAT_FLAG)
      {
        const bool fullscreen = !!*static_cast<int*>(prop->data);
#ifdef Q_OS_MAC
        m_mpvFullscreen = fullscreen;
        // In professional mode mpv's window is a part of the page's window:
        // uosc's button or F11 toggle the page's window instead. libmpv
        // never takes an attached window fullscreen and leaves the option as
        // requested, so set it back here, also while the window is still
        // attached after the mode ended (the page leaving fullscreen): a
        // later restorePlaybackFullScreen would otherwise write no change.
        // mpv's own state must not move the page's window. It reports each
        // change once per observation, and MpvVideoItem observes fullscreen
        // as well: act once, on this one's report.
        if (m_nativeVideoOutput && (m_proMode || MpvVideoItem::macPlaybackWindowAttached()))
        {
          if (fullscreen && event->reply_userdata == 0)
          {
            m_mpv->setPropertyAsync(QStringLiteral("fullscreen"), false);
            if (m_proMode)
              QMetaObject::invokeMethod(&WindowManager::Get(), "toggleFullscreen", Qt::QueuedConnection);
          }
          break;
        }
#endif
        emit fullscreenRequested(fullscreen);
      }
      else if (!m_nativeVideoOutput && strcmp(prop->name, "vo") == 0 &&
               prop->format == MPV_FORMAT_STRING)
      {
        auto **raw = static_cast<char**>(prop->data);
        const QString vo = raw && *raw ? QString::fromUtf8(*raw) : QString();
        if (vo != QStringLiteral("libmpv"))
        {
          qWarning() << "Rejected MPV profile attempt to leave the Render API:" << vo;
          m_mpv->setProperty("vo", "libmpv");
        }
      }
      else if (!m_nativeVideoOutput && strcmp(prop->name, "gpu-api") == 0 &&
               prop->format == MPV_FORMAT_STRING)
      {
        auto **raw = static_cast<char**>(prop->data);
        const QString api = raw && *raw ? QString::fromUtf8(*raw) : QString();
        if (api != QStringLiteral("opengl"))
          m_mpv->setProperty("gpu-api", "opengl");
      }
      else if (!m_nativeVideoOutput && strcmp(prop->name, "gpu-context") == 0 &&
               prop->format == MPV_FORMAT_STRING)
      {
        auto **raw = static_cast<char**>(prop->data);
        const QString context = raw && *raw ? QString::fromUtf8(*raw) : QString();
        if (!context.isEmpty() && context != QStringLiteral("auto"))
          m_mpv->setProperty("gpu-context", "auto");
      }
      break;
    }
    case MPV_EVENT_LOG_MESSAGE:
    {
      auto *msg = static_cast<mpv_event_log_message*>(event->data);
      m_filmEnd.hear(msg->prefix, msg->text);
      if (msg->log_level <= MPV_LOG_LEVEL_ERROR)
        if (const QString cause = ConnectionCheck::cause(msg->prefix, msg->text); !cause.isEmpty())
          m_networkError = cause;
#ifdef Q_OS_WIN
      // mpv can disable a failed VS graph without updating the configured vf
      // list's enabled flag. Its pinned frame-error notification is the native
      // failure signal; do not keep reporting stale monitor frames as Active.
      if(m_rife&&m_rife->ownsFilter()&&msg->log_level<=MPV_LOG_LEVEL_ERROR&&
         ((strcmp(msg->prefix,"vapoursynth")==0&&strncmp(msg->text,"Filter error at frame ",22)==0)||
          strncmp(msg->text,"Disabling filter tigerest-rife",30)==0||
          strncmp(msg->text,"Disabling filter vapoursynth",28)==0)) {
        const auto generation=m_windowsPlaybackGeneration;
        const auto graph=m_rife->generation();
        QTimer::singleShot(0,this,[this,generation,graph]{
          if(generation==m_windowsPlaybackGeneration&&m_inPlayback&&m_rife&&m_rife->ownsFilter()&&m_rife->generation()==graph){
            auto polling=m_rifeAccess->enterPolling();
            m_rife->bypassCurrentItem("filter-error");
          }
        });
      }
      // The same of frame generation, which mpv took in before its script had run once.
      if (m_proVfgMode >= 0 && !(m_rife && m_rife->ownsFilter()) && msg->log_level <= MPV_LOG_LEVEL_ERROR &&
          (strncmp(msg->text, "Disabling filter vapoursynth", 28) == 0 || strncmp(msg->text, "Disabling filter tigerest-vfg", 29) == 0 ||
           (strcmp(msg->prefix, "vapoursynth") == 0 && strncmp(msg->text, "Filter error at frame ", 22) == 0)))
      {
        const auto generation = m_windowsPlaybackGeneration;
        QTimer::singleShot(0, this, [this, generation] {
          if (generation == m_windowsPlaybackGeneration && m_inPlayback)
            vfgFailed(QStringLiteral("滤镜没能运行，详情见客户端日志"));
        });
      }
#endif
      // mpv warns once per file or seek without saying which side drifted.
      // Record the numbers then and a little later: a start-up jump settles,
      // a real drift does not.
      if (msg->log_level == MPV_LOG_LEVEL_WARN && strcmp(msg->prefix, "cplayer") == 0 &&
          strncmp(msg->text, "Audio/Video desynchronisation", 29) == 0)
      {
        logAudioVideoSync();
        QTimer::singleShot(3000, this, [this] {
          if (m_mpv && m_inPlayback)
            logAudioVideoSync();
        });
      }
#ifdef Q_OS_WIN
      // d3d11vpp says so when the driver turns an NVIDIA extension down; the
      // filter then passes the picture on unchanged.
      if (msg->log_level <= MPV_LOG_LEVEL_WARN)
      {
        if (strstr(msg->text, "Failed to enable NVIDIA RTX Super Resolution"))
          m_rtxDriverVsr = QStringLiteral("显卡或驱动没有接受 RTX 超分辨率（需要 RTX 20 系或更新的 NVIDIA 显卡）");
        else if (strstr(msg->text, "Failed to enable NVIDIA RTX Video HDR") || strstr(msg->text, "NVIDIA RTX Video HDR not supported"))
          m_rtxDriverHdr = QStringLiteral("显卡或驱动不支持 RTX Video HDR（需要 RTX 20 系或更新的 NVIDIA 显卡）");
      }
#endif
      // uosc takes screenshots without an OSD message, so a failed write would
      // otherwise show up only in the log.
      if (msg->log_level <= MPV_LOG_LEVEL_ERROR && strcmp(msg->prefix, "cplayer") == 0 &&
          strncmp(msg->text, "Error writing screenshot", 24) == 0)
        m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),
                                        QStringLiteral("截图保存失败，请检查截图目录是否可以写入"),
                                        QStringLiteral("5000")});
      // Strip the trailing '\n'
      size_t len = strlen(msg->text);
      if (len > 0 && msg->text[len - 1] == '\n')
        len -= 1;
      // Professional mode publishes its statistics twice a second; mpv echoes
      // every one of them, a kilobyte and a half each.
      if (msg->log_level >= MPV_LOG_LEVEL_V && strncmp(msg->text, "Set property: user-data/tigerest/pro/", 37) == 0)
        break;
      QString logline = QString::fromUtf8(msg->prefix) + ": " + QString::fromUtf8(msg->text, static_cast<int>(len));
      if (msg->log_level >= MPV_LOG_LEVEL_V)
        qDebug() << qUtf8Printable(logline);
      else if (msg->log_level >= MPV_LOG_LEVEL_INFO)
        qInfo() << qUtf8Printable(logline);
      else if (msg->log_level >= MPV_LOG_LEVEL_WARN)
        qWarning() << qUtf8Printable(logline);
      else
        qCritical() << qUtf8Printable(logline);
      break;
    }
    case MPV_EVENT_CLIENT_MESSAGE:
    {
      auto *msg = static_cast<mpv_event_client_message*>(event->data);
#ifdef Q_OS_WIN
      if (msg->num_args >= 1 && !strcmp(msg->args[0], "tigerest-application-quit")) {
        requestApplicationQuit();
        break;
      }
#endif
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-apply-profile") == 0)
      {
        applyQualityProfile(QString::fromUtf8(msg->args[1]), true);
        break;
      }
#ifdef Q_OS_WIN
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-vfg") == 0)
      {
        // Chosen in the player's menu, for this film: -1, or a mode of proSetVfg.
        bool ok = false;
        const int mode = QString::fromUtf8(msg->args[1]).toInt(&ok);
        if (!ok || mode < -1 || mode > 2)
          break;
        const QVariantMap result = proSetVfg(mode, vfgSettingFactor());
        const QString name = QStringLiteral("NVIDIA 帧生成");
        const QString text = !result.value(QStringLiteral("ok")).toBool()
            ? name + QStringLiteral("没有打开：") + result.value(QStringLiteral("error")).toString()
            : mode < 0 ? name + QStringLiteral("已关闭")
            : name + QStringLiteral("已打开（%1 倍）").arg(m_proVfgEffectiveFactor) +
              (m_largePicture ? QStringLiteral("\n4K 的开销极高，画面跟不上声音时会自动关闭") : QString());
        m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), text, QStringLiteral("5000")});
        break;
      }
#endif
      if (msg->num_args >= 2 && strcmp(msg->args[0], "tigerest-window-scale") == 0)
      {
        bool ok = false;
        const double factor = QString::fromUtf8(msg->args[1]).toDouble(&ok);
        if (ok && factor > 0)
          scaleWindowToVideo(factor, !(msg->num_args >= 3 && strcmp(msg->args[2], "no-osd") == 0));
        break;
      }
      if (msg->num_args >= 1 && strcmp(msg->args[0], "tigerest-pro-toggle") == 0)
      {
        setProMode(!m_proMode);
        break;
      }
      if (msg->num_args >= 1 && strcmp(msg->args[0], "tigerest-pro-escape") == 0)
      {
        if (m_proMode)
          emit proEscape();
        break;
      }
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-stills") == 0)
      {
        if (m_episodeStills)
          m_episodeStills->request(QByteArray(msg->args[1]));
        break;
      }
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-page-ground") == 0)
      {
        if (!m_pageGround)
        {
          m_pageGround = new PageGround(ProfileManager::activeProfile().cacheDir("stills"), this);
          connect(m_pageGround, &PageGround::changed, this, [this](const QJsonObject& ground) {
            if (m_mpv)
              m_mpv->setPropertyAsync("user-data/tigerest/page-ground", QString::fromUtf8(QJsonDocument(ground).toJson(QJsonDocument::Compact)));
          });
        }
        m_pageGround->request(QByteArray(msg->args[1]));
        break;
      }
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-seek-picture") == 0)
      {
        if (m_seekPreviews)
          m_seekPreviews->request(QByteArray(msg->args[1]));
        break;
      }
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-subtitle-file") == 0)
      {
        bool valid = false;
        const int index = QString::fromUtf8(msg->args[1]).toInt(&valid);
        // A menu can outlive the item it was made for.
        for (const QVariant& file : std::as_const(m_subtitleFiles))
        {
          if (!valid || file.toMap().value(QStringLiteral("index")).toInt() != index)
            continue;
          m_subtitleAsked = true;
          emit subtitleStreamRequested(index);
          break;
        }
        break;
      }
      if (msg->num_args == 2 && strcmp(msg->args[0], "tigerest-playlist-item") == 0)
      {
        const QString itemId = QString::fromUtf8(msg->args[1]);
        // Use the queue identity, not the media Id: one episode can occur more
        // than once in an Emby queue. Reject selections from an outdated menu.
        if (!itemId.isEmpty() && itemId != m_currentWebPlaylistItemId)
        {
          for (const auto& item : m_webPlaylist)
          {
            if (item.toMap().value(QStringLiteral("PlaylistItemId")).toString() == itemId)
            {
              InputComponent::Get().sendAction(QStringLiteral("playlist-item:") + itemId);
              break;
            }
          }
        }
        break;
      }
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
      if(msg->num_args>=1&&strcmp(msg->args[0],"tigerest-rife-toggle-pause")==0) {
        togglePause();
        break;
      }
#endif
      if (msg->num_args >= 2 && strcmp(msg->args[0], "tigerest-stream-quality") == 0)
      {
        bool valid = false;
        const qint64 bitrate = QString::fromUtf8(msg->args[1]).toLongLong(&valid);
        // Emby accepts bits per second. Zero requests its automatic bandwidth
        // detector; the upper bound keeps malformed script messages harmless.
        if (valid && bitrate >= 0 && bitrate <= 1000000000LL)
        {
          qInfo() << "UOSC requested Emby streaming bitrate:" << bitrate;
          emit streamingBitrateRequested(bitrate);
        }
        else
        {
          qWarning() << "Rejected invalid UOSC streaming bitrate:" << msg->args[1];
          notifyStreamingBitrateResult(0, false, QStringLiteral("无效的码率档位"));
        }
        break;
      }
      if (msg->num_args < 3 || strcmp(msg->args[0], "hook_run") != 0)
        break;
      QString resumeId = QString::fromUtf8(msg->args[2]);
      // Start "on_load" hook.
      // This happens when the player is about to load the file, but no actual loading has taken part yet.
      // We use this to block loading until we explicitly tell it to continue.
      if (!strcmp(msg->args[1], "1"))
      {
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
        beginInterpolationItem();
#endif
        // Calling this lambda will instruct mpv to continue loading the file.
        auto resume = [=] {
          qInfo() << "resuming loading";
          if (m_startSign->stage() == StartSign::Stage::Display)
            startStage(m_localPlayback ? StartSign::Stage::LocalFile : StartSign::Stage::Server);
          m_mpv->commandAsync(QStringList() << "hook-ack" << resumeId);
        };
        const bool rangeSwitched = switchDisplayDynamicRange();
        const bool rateSwitched = switchDisplayFrameRate();
        if (rateSwitched || rangeSwitched)
        {
          // Now wait for some time for mode change - this is needed because mode changing can take some
          // time, during which the screen is black, and initializing hardware decoding could fail due
          // to various strange OS-related reasons.
          // (Better hope the user doesn't try to exit Konvergo during mode change.)
          int pause = rateSwitched ? SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "refreshrate.delay").toInt() * 1000
                                   : HdrSwitchDelayMs;
          qInfo() << "waiting" << pause << "msec after display mode switch before loading";
          startStage(StartSign::Stage::Display);
          QTimer::singleShot(pause, resume);
        }
        else
        {
          resume();
        }
        break;
      }
      // Start "on_preloaded" hook.
      // Used to initialize stream selections.
      if (!strcmp(msg->args[1], "2"))
      {
        holdPreloadedHook([=] { m_mpv->commandAsync(QStringList() << "hook-ack" << resumeId); });
        break;
      }
      break;
    }
#if MPV_CLIENT_API_VERSION >= MPV_MAKE_VERSION(1, 100)
    case MPV_EVENT_HOOK:
    {
      auto *hook = static_cast<mpv_event_hook*>(event->data);
      uint64_t id = hook->id;

      if (!strcmp(hook->name, "on_load"))
      {
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
        beginInterpolationItem();
#endif
        // Calling this lambda will instruct mpv to continue loading the file.
        auto resume = [=] {
          qInfo() << "resuming loading";
          if (m_startSign->stage() == StartSign::Stage::Display)
            startStage(m_localPlayback ? StartSign::Stage::LocalFile : StartSign::Stage::Server);
          mpv_hook_continue(m_mpv->mpv(), id);
        };
        const bool rangeSwitched = switchDisplayDynamicRange();
        const bool rateSwitched = switchDisplayFrameRate();
        if (rateSwitched || rangeSwitched)
        {
          // Now wait for some time for mode change - this is needed because mode changing can take some
          // time, during which the screen is black, and initializing hardware decoding could fail due
          // to various strange OS-related reasons.
          // (Better hope the user doesn't try to exit Konvergo during mode change.)
          int pause = rateSwitched ? SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "refreshrate.delay").toInt() * 1000
                                   : HdrSwitchDelayMs;
          qInfo() << "waiting" << pause << "msec after display mode switch before loading";
          startStage(StartSign::Stage::Display);
          QTimer::singleShot(pause, resume);
        }
        else
        {
          resume();
        }
        break;
      }
      if (!strcmp(hook->name, "on_preloaded"))
      {
        holdPreloadedHook([=] { mpv_hook_continue(m_mpv->mpv(), id); });
        break;
      }
      break;
    }
#endif

    case MPV_EVENT_PLAYBACK_RESTART:
#ifdef Q_OS_MAC
      m_nativeVideoReady = m_inPlayback && !m_nativeVoTeardownPending;
#else
      m_nativeVideoReady = m_inPlayback;
#endif
#ifdef Q_OS_WIN
      // Sound without a picture has nothing to wait for.
      if (m_rifeStartup.waiting() && playsNoPicture())
      {
        m_vfgStart = VfgStart::None;
        finishInterpolationStartup();
      }
      if (m_vfgStart != VfgStart::None)
      {
        // mpv shows the picture it stands at once more when it takes a filter in.
        if (m_vfgStart == VfgStart::Taken)
          m_vfgStart = VfgStart::Awaited;
        checkPictureSize();
        startConfiguredVfg();
        releaseVfgStart();
      }
#endif
      pictureOut();
#if !defined(Q_OS_MAC) && !defined(Q_OS_WIN)
      tellStartNotices();   // elsewhere pollInterpolation() does, with what it finds of the picture
#endif
#ifdef Q_OS_WIN
      releaseInterpolationResumePrime();
#endif
      // Only the restart that follows this seek's own SEEK event: one of an
      // earlier seek can still be in the queue when seekToKeyframe is called.
      if (m_keyframeSeek == KeyframeSeek::Running)
      {
        m_keyframeSeek = KeyframeSeek::None;
#ifdef Q_OS_MAC
        // Native output reads the positions mpv has reported, and at this
        // restart the last one is still the seek's target (20.009 s for a
        // keyframe at 20.042 s). The frame's own position is the next
        // playback-time change: the landing, and the end of the seek, wait
        // for it.
        if (m_nativeVideoOutput)
        {
          m_keyframeLandingPending = true;
          m_keyframeLandingTimer.start();
          break;
        }
#endif
        emit keyframeSeekLanded(getPosition());
      }
      setSeeking(false);
      break;
#ifdef Q_OS_MAC
    case MPV_EVENT_IDLE:
      // macOS refuses full screen to a new window while it still leaves the
      // Space of the last one: the next episode would stay in a small window.
      if (m_nativeVoTeardownPending && !m_shuttingDown && MpvVideoItem::macLeavingFullScreenSpace())
        m_nativeSpaceTimer.start();
      else
        completeNativeVoTransition();
      break;
#endif
#ifdef Q_OS_WIN
    case MPV_EVENT_IDLE:
      // Counted from idle, not END_FILE: Windows replaces items internally,
      // and an earlier END_FILE would cut the grace short. An idle event
      // queued behind the next START_FILE is stale.
      if (!m_inPlayback)
      {
        qDebug() << "Idle; Windows HDR restore in" << m_restoreHdrTimer.interval() << "ms if still idle";
        m_restoreHdrTimer.start();
      }
      break;
#endif
    case MPV_EVENT_SEEK:
      m_filmEnd.jump();
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
      m_nativeVideoReady = false;
#ifdef Q_OS_WIN
      // Its positions before and after a seek say nothing of the picture's speed, and a quick one is over before the timer looks.
      m_vfgLag.reset();
      if(m_windowsRifePlayback)m_windowsRifePlayback->onSeek();
#else
      if(m_rife)m_rife->onSeek();
#endif
#endif
      if (m_keyframeSeek == KeyframeSeek::Sent)
        m_keyframeSeek = KeyframeSeek::Running;
#ifdef Q_OS_MAC
      // A newer seek: the pending landing is not where the player will be.
      m_keyframeLandingPending = false;
      m_keyframeLandingTimer.stop();
#endif
      setSeeking(true);
      break;
    default:; /* ignore */
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
#ifdef Q_OS_MAC
void PlayerComponent::finishKeyframeLanding()
{
  if (!m_keyframeLandingPending) return;
  m_keyframeLandingPending = false;
  m_keyframeLandingTimer.stop();
  emit keyframeSeekLanded(getPosition());
  setSeeking(false);
}
#endif

void PlayerComponent::setSeeking(bool seeking)
{
  // MPV_EVENT_SEEK and MPV_EVENT_PLAYBACK_RESTART are queued events, so they
  // reach the page in order with the position reports between them. The
  // "seeking" property can flip twice between two reads and report nothing.
  if (m_seeking == seeking) return;
  m_seeking = seeking;
  emit seekingChanged(seeking);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::handleMpvEvents()
{
  // Process all events, until the event queue is empty.
  while (1)
  {
    mpv_event *event = mpv_wait_event(m_mpv->mpv(), 0);
    if (event->event_id == MPV_EVENT_NONE)
      break;
    handleMpvEvent(event);
  }
  // Once we got all status updates, determine the new canonical state.
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  updatePlaybackState();
}

#ifdef Q_OS_WIN
void PlayerComponent::updateInterpolationPreparationOverlay()
{
  if(!m_rifeAccess)return;
  const auto elapsed=m_rifeStartup.elapsed(m_rifeClock.elapsed());
  // The start of a film tells it on its black (showStartSign).
  const bool visible=m_inPlayback&&m_rifeStartup.waiting()&&elapsed>=350&&m_vfgStart==VfgStart::None&&!(m_startBlack&&m_startSign->running());
  if(m_startBlack&&m_startSign->running())showStartSign();
  if(!visible&&!m_windowsPreparationOverlayVisible)return;
  const bool compiling=m_windowsRifePlayback&&m_windowsRifePlayback->preparingEngine();
  m_rifeAccess->interface().commandAsync(rife::preparationOverlay(visible,compiling,m_rifeStartup.waitingToPlay(),elapsed));
  m_windowsPreparationOverlayVisible=visible;
}
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
void PlayerComponent::publishInterpolationPause()
{
  const bool waiting=m_rifeStartup.waiting();
  if(!waiting||m_rifeResumeGeneration!=m_rifeStartup.generation())m_rifeResumeRequest=0;
  if(m_rifeAccess&&waiting!=m_rifePauseBindings){
    const auto mpv=m_rifeAccess->interface();
    if(waiting){
      mpv.commandAsync({"define-section","tigerest-rife-startup",
          "SPACE script-message tigerest-rife-toggle-pause\np script-message tigerest-rife-toggle-pause","force"});
      mpv.commandAsync({"enable-section","tigerest-rife-startup","allow-hide-cursor"});
    }else mpv.commandAsync({"disable-section","tigerest-rife-startup"});
    m_rifePauseBindings=waiting;
  }
  const auto value=m_rifeStartup.waiting()?QVariant(!m_rifeStartup.waitingToPlay()):QVariant(QString());
  if(m_rifeAccess)m_rifeAccess->interface().setAsync("user-data/tigerest/rife-startup-pause",value);
  else if(m_mpv)m_mpv->setPropertyAsync("user-data/tigerest/rife-startup-pause",value);
#ifdef Q_OS_WIN
  updateInterpolationPreparationOverlay();
#endif
  if(!waiting&&m_pictureOut)pictureOut();
}
void PlayerComponent::finishInterpolationStartup()
{
  if(!m_rifeStartup.waiting())return;
#ifdef Q_OS_WIN
  // The startup hold kept the graph busy; only a later user pause can idle it.
  const qint64 now=m_rifeClock.isValid()?m_rifeClock.elapsed():0;
  m_rifeResumePrime.cancel(m_rifeStartup.waitingToPlay()?-1:now);
#endif
  if(!m_rifeStartup.waitingToPlay()){
    m_rifeStartup.finish();publishInterpolationPause();return;
  }
  if(m_rifeResumeRequest&&m_rifeResumeGeneration==m_rifeStartup.generation())return;
  m_rifeResumeGeneration=m_rifeStartup.generation();
  m_rifeResumeRequest=0x52000000+(++m_rifeResumeSequence&0x00ffffff);
  m_rifeResumeSince=m_rifeClock.isValid()?m_rifeClock.elapsed():0;
  bool accepted=false;
  if(m_rifeAccess)accepted=m_rifeAccess->interface().setAsyncTagged("pause",false,m_rifeResumeRequest);
  else if(m_mpv)accepted=m_mpv->setPropertyAsync("pause",false,m_rifeResumeRequest)>=0;
  if(!accepted){failInterpolationResume();return;}
  publishInterpolationPause();
}
void PlayerComponent::checkInterpolationResume(qint64 now)
{
  if(m_rifeResumeRequest&&m_rifeStartup.waiting()&&m_rifeResumeGeneration==m_rifeStartup.generation()&&
      now-m_rifeResumeSince>=5000)failInterpolationResume();
}
void PlayerComponent::failInterpolationResume()
{
  m_rifeResumeRequest=0;m_rifeStartup.cancel();publishInterpolationPause();
  if(m_rifeAccess)m_rifeAccess->interface().commandAsync({"stop"});
  else if(m_mpv)m_mpv->commandAsync({"stop"});
  m_playbackError=QStringLiteral("补帧准备完成，但播放器恢复播放失败，请重新播放");
  m_inPlayback=false;updatePlaybackState();
}
#endif
#ifdef Q_OS_WIN
void PlayerComponent::onInterpolationPauseChanged()
{
  const qint64 now=m_rifeClock.isValid()?m_rifeClock.elapsed():0;
  if(m_paused){m_rifeResumePrime.paused(now);return;}
  // Every resume passes here, including mpv's own SPACE binding.
  const bool eligible=m_inPlayback&&m_rife&&m_rifeAccess&&m_rife->state()==rife::State::Active&&
      !m_rifeStartup.waiting()&&!m_rifeResumeRequest;
  if(!m_rifeResumePrime.resumed(now,eligible))return;
  if(m_roomTimeline){
    // Held for the refill, this member starts 0.6 s to several seconds after
    // the room, plays out of step and is stopped again for a seek back onto
    // it (Windows log of 2026-11-16: six room resumes, six times). Its first
    // frames stall instead, as they did before the prime.
    m_rifeResumePrime.cancel();
    qInfo() << "Resuming interpolation after a long pause without a refill: a room times this start";
    return;
  }
  qInfo() << "Resuming interpolation after a long pause: refilling the graph first";
  const auto mpv=m_rifeAccess->interface();
  mpv.setAsync("pause",true);
  mpv.commandAsync({"no-osd","seek","0","relative+exact"});
}
void PlayerComponent::watchDisplaySync()
{
  if(m_shuttingDown||m_displaySyncUnreliable||!m_mpv||!m_rife||!m_rifeAccess)return;
  // Interpolation watches its own display sync (FrameInterpolationController).
  const auto state=m_rife->state();
  const QString mode=m_rifeAccess->value("video-sync").toString();
  const QVariant avsync=m_rifeAccess->value("avsync");
  // Nor is a filter that falls behind what this is for: with frame
  // generation asked for more than the card can generate,
  // the video lagged 0.8 s and every later item played on the audio clock
  // (trial of 2026-11-17). Professional mode shows that as its own load.
  const bool watching=m_inPlayback&&m_nativeVideoReady&&!m_paused&&mode.startsWith(QLatin1String("display-"))&&
      state!=rife::State::Preparing&&state!=rife::State::Active&&m_proVfgMode<0&&
      // Nor while the picture runs after the sound once that was switched off.
      (m_vfgGaveUpAt<0||m_rifeClock.elapsed()-m_vfgGaveUpAt>10000)&&avsync.isValid()&&
      !m_rifeAccess->value("seeking").toBool()&&!m_rifeAccess->value("paused-for-cache").toBool();
  if(!watching){m_displaySyncDrift.reset();return;}
  if(!m_displaySyncDrift.update(m_rifeClock.elapsed(),avsync.toDouble(),
                                m_rifeAccess->value("mistimed-frame-count").toULongLong()))return;
  m_displaySyncDrift.reset();
  m_displaySyncUnreliable=true;
  m_displaySyncFallbackSetting=SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"sync_mode").toString();
  qWarning()<<"Display sync cannot keep audio and video together: avsync"<<avsync.toDouble()<<"s with video-sync"<<mode
            <<"; pacing by the audio clock until the sync mode setting changes";
  logAudioVideoSync();
  // The danmaku script would turn audio into display-vdrop, which counts the
  // same refreshes. The marker is queued first, so the script sees it.
  m_mpv->setPropertyAsync("user-data/tigerest/display-sync-fallback",true);
  {auto polling=m_rifeAccess->enterPolling();m_rife->configureVideoSync(QStringLiteral("audio"));}
  m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),
      QStringLiteral("画面刷新与垂直同步对不上，音画出现偏差，已改为跟随音频时钟"),QStringLiteral("6000")});
}
void PlayerComponent::updateInterpolationPresentation()
{
  if(m_shuttingDown||!m_rife||!m_rifeAccess)return;
  // The window is changing state; queue mpv writes instead of waiting on them.
  auto polling=m_rifeAccess->enterPolling();
  m_rife->setFullScreen(WindowManager::Get().isFullScreen());
}
void PlayerComponent::startConfiguredVfg()
{
  // Waits for the first frame: the frame rate and the decoder are known then.
  if(!m_vfgStartPending||m_pictureUnchecked||m_shuttingDown||!m_mpv||!m_inPlayback||!m_nativeVideoReady)return;
  m_vfgStartPending=false;
  const int mode=vfgSettingMode();
  if(mode<0||m_proVfgMode>=0||m_largePicture||!(m_mpv->getProperty("container-fps").toDouble()>1))return;
  const QVariantMap result=proSetVfg(mode,vfgSettingFactor());
  if(result.value(QStringLiteral("ok")).toBool()){
    if(m_vfgStart==VfgStart::Awaited)m_vfgStart=VfgStart::Sent;
    return;
  }
  const QString reason=result.value(QStringLiteral("error")).toString();
  qInfo()<<"Frame generation not started for this item:"<<reason;
  // A frame rate already near the target is no fault; the rest needs a word.
  if(!reason.contains(QStringLiteral("目标帧率")))
    m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),QStringLiteral("NVIDIA 帧生成没有启动：")+reason,QStringLiteral("6000")});
}
bool PlayerComponent::rifeTakesSize(int width,int height)const
{
  return !rife::largePicture(width,height)||SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRife4k").toBool();
}
void PlayerComponent::checkPictureSize()
{
  if(!m_pictureUnchecked||m_shuttingDown||!m_mpv||!m_rifeAccess||!m_inPlayback||!m_nativeVideoReady)return;
  const auto params=m_rifeAccess->value("video-params").toMap();
  const int width=params.value("w").toInt(),height=params.value("h").toInt();
  if(width<=0||height<=0)return;
  m_pictureUnchecked=false;
  m_largePicture=rife::largePicture(width,height);
  // Whether the card can do it is asked of the driver, once and beside the window.
  if(vfgFiles().complete()&&!m_vapoursynthRoot.isEmpty())
    QThreadPool::globalInstance()->start([this,self=QPointer<PlayerComponent>(this)]{
      rife::cudaComputeCapability();
      QMetaObject::invokeMethod(qApp,[this,self]{
        if(!self||m_shuttingDown)return;
        m_vfgOffered=vfgUnavailable().isEmpty();
        publishVfg();
      });
    });
  if(!m_largePicture)return;
  auto& settings=SettingsComponent::Get();
  const bool generation=vfgSettingMode()>=0&&vfgUnavailable().isEmpty();
  const bool rife=settings.value(SETTINGS_SECTION_VIDEO,"aiRife").toBool();
  // Its size was not known before it was opened.
  if(rife&&!rifeTakesSize(width,height)&&m_rife){
    auto polling=m_rifeAccess->enterPolling();
    m_rife->bypassCurrentItem("large-picture");
  }
  const bool interpolates=rife&&rifeTakesSize(width,height);
  if(interpolates||(!generation&&!rife))return;
  qInfo()<<"A 4K picture:"<<width<<"x"<<height<<"; interpolation is left to the viewer";
  if(m_largePictureTold.contains(m_mediaId))return;
  m_largePictureTold.insert(m_mediaId);
  m_startNotices<<(generation?QStringLiteral("4K 视频不自动补帧。想试的话，点控制栏的设置，打开「NVIDIA 帧生成」")
      :m_rangeDolbyVisionProfile>0?QStringLiteral("杜比视界视频保持原帧播放")
      :QStringLiteral("4K 视频不自动补帧。想试的话，在「设置 → 视频」里打开「4K 视频也用 RIFE 补帧」"));
}
void PlayerComponent::watchFrameGeneration()
{
  if(m_proVfgMode<0||m_shuttingDown||!m_mpv||!m_rifeAccess||!m_inPlayback||!m_nativeVideoReady||m_paused||
      m_rifeAccess->value("seeking").toBool()||m_rifeAccess->value("paused-for-cache").toBool()||
      !m_rifeAccess->value("playback-time").isValid()){m_vfgLag.reset();return;}
  const QVariant audio=m_rifeAccess->value("audio-pts"),speed=m_rifeAccess->value("speed");
  // A delay of the sound sets the two apart by just that. Changed while it plays, it takes a moment to arrive in both.
  const double delay=m_rifeAccess->value("audio-delay").toDouble();
  if(delay!=m_vfgLagDelay){m_vfgLagDelay=delay;m_vfgLagFrom=m_rifeClock.elapsed()+3000;}
  if(m_rifeClock.elapsed()<m_vfgLagFrom){m_vfgLag.reset();return;}
  if(!m_vfgLag.update(m_rifeClock.elapsed(),m_rifeAccess->value("playback-time").toDouble(),
                      audio.isValid()?audio.toDouble()+delay:std::numeric_limits<double>::quiet_NaN(),
                      speed.isValid()?speed.toDouble():1.))return;
  qWarning()<<"Frame generation does not keep up: the picture is"<<m_vfgLag.seconds()<<"s behind; mode"<<m_proVfgMode
            <<"factor"<<m_proVfgEffectiveFactor<<"; switched off for this film";
  m_vfgLag.reset();
  proSetVfg(-1,0);
  m_vfgGaveUpAt=m_rifeClock.elapsed();
  m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),QStringLiteral("显卡跟不上，已关闭补帧"),QStringLiteral("6000")});
}
// Frame generation goes into a film that stands at its first picture, as RIFE does (beginInterpolationItem): put into one
// that runs, it stops the picture for half a second, and mpv drops pictures for two more to be with the sound again.
void PlayerComponent::releaseVfgStart()
{
  if(m_vfgStart==VfgStart::None)return;
  if(m_vfgStartPending||m_vfgStart!=VfgStart::Awaited){
    if(!m_nativeVideoReady)return;
    if(m_vfgStartSince<0)m_vfgStartSince=m_rifeClock.elapsed();
    if(m_rifeClock.elapsed()-m_vfgStartSince<3000)return;
    qWarning()<<"Frame generation did not answer within three seconds; the film begins";
  }
  m_vfgStart=VfgStart::None;
  finishInterpolationStartup();
}
// mpv answers the wish for it at once; whether it runs shows only with the next picture.
void PlayerComponent::vfgFailed(const QString& reason)
{
  if(m_proVfgMode<0)return;
  qWarning().noquote()<<"Frame generation failed:"<<reason;
  proSetVfg(-1,0);
  if(m_vfgStart!=VfgStart::None){m_vfgStart=VfgStart::Awaited;releaseVfgStart();}
  emit proSetFailed(QStringLiteral("vfg"),reason);
  if(!m_proMode)
    m_mpv->commandAsync(QStringList{QStringLiteral("show-text"),
        QStringLiteral("NVIDIA 帧生成没能启动，这个视频按原来的帧率播放"),QStringLiteral("6000")});
}
void PlayerComponent::publishVfg()
{
  if(m_mpv)m_mpv->setPropertyAsync("user-data/tigerest/vfg",QVariantMap{{QStringLiteral("available"),m_vfgOffered},
      {QStringLiteral("mode"),m_proVfgMode},{QStringLiteral("factor"),m_proVfgMode>=0?m_proVfgEffectiveFactor:0.}});
}
void PlayerComponent::releaseInterpolationResumePrime()
{
  if(!m_rifeResumePrime.ready(m_rifeClock.isValid()?m_rifeClock.elapsed():0))return;
  if(m_rifeAccess)m_rifeAccess->interface().setAsync("pause",false);
  else if(m_mpv)m_mpv->setPropertyAsync("pause",false);
}
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
// mpv gives "no" back as a boolean, not as the word it was set with.
static bool noTrack(const QVariant& track)
{
  return track.typeId()==QMetaType::Bool?!track.toBool():track.toString()=="no";
}
bool PlayerComponent::playsNoPicture() const
{
  return noTrack(m_mpv->getProperty("vid"));
}
void PlayerComponent::beginInterpolationItem()
{
  if(!m_rife)return;
  const bool enabled=SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRife").toBool();
  if(MpvConfigManager::ownsDefaultSvpIpc()) {
    const auto endpoint=m_mpv->getProperty("input-ipc-server").toString();
#ifdef Q_OS_WIN
    const QString managedEndpoint=QStringLiteral("mpvpipe");
    if(enabled&&endpoint==managedEndpoint) {
      m_rifeSuppressedSvp=m_mpv->setProperty("input-ipc-server",QString())>=0;
    } else if(!enabled&&m_rifeSuppressedSvp&&endpoint.isEmpty()) {
      QLocalSocket existing;existing.connectToServer(managedEndpoint);
      if(!existing.waitForConnected(100))m_mpv->setProperty("input-ipc-server",managedEndpoint);
      m_rifeSuppressedSvp=false;
    }
#else
    if(enabled&&endpoint=="/tmp/mpvsocket") {
      m_rifeSuppressedSvp=m_mpv->setProperty("input-ipc-server",QString())>=0;
    } else if(!enabled&&m_rifeSuppressedSvp&&endpoint.isEmpty()) {
      QLocalSocket existing;existing.connectToServer("/tmp/mpvsocket");
      const QFileInfo file("/tmp/mpvsocket");
      if(!existing.waitForConnected(100)&&!file.isFile()&&!file.isDir())
        m_mpv->setProperty("input-ipc-server","/tmp/mpvsocket");
      m_rifeSuppressedSvp=false;
    }
#endif
  }
#ifdef Q_OS_WIN
  m_windowsRifeRuntime->select(SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeModel").toString(),
      SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRifeTarget").toInt());
  // Frame generation takes the item where its setting is on and it can run.
  // Neither of them starts by itself on a 4K picture; RIFE has a setting for it.
  const bool generation=!rife::largePicture(m_mediaSize.width(),m_mediaSize.height())&&vfgSettingMode()>=0&&vfgUnavailable().isEmpty();
  const bool fits=rifeTakesSize(m_mediaSize.width(),m_mediaSize.height());
  // A fatal END_FILE has already stopped playback. Never retry a failed
  // TensorRT fallback during the single recovery reload.
  const bool failedTensorRT=m_windowsRifeReloaded&&!m_windowsCurrentLoad.failedRifeCpp;
  if(m_windowsRifePlayback){
    updateRifeEnginePreference(failedTensorRT);
    m_rife->setEngineDownloading(m_rifeExtension&&m_rifeExtension->status().value("state")=="downloading");
    m_windowsRifePlayback->beginItem(enabled&&!generation&&fits,false,
        m_mpv->getProperty("speed").toDouble(),m_windowsCurrentLoad.failedRifeCpp);
  }
  // A window restored as fullscreen at startup emits no switch.
  m_rife->setFullScreen(WindowManager::Get().isFullScreen());
  if(failedTensorRT)m_rife->bypassCurrentItem("filter-error");
#else
  // Apple-native interpolation takes the item where its setting is on.
  const bool native=beginNativeInterpolation(
      SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"nativeInterpolation").toString(),
      SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"nativeInterpolationTarget").toString());
  m_rife->beginItem(enabled&&!native,false);
#endif
  bool prepare=m_rife->state()==rife::State::Preparing;
#ifdef Q_OS_WIN
  prepare=prepare||(generation&&m_vfgStartPending);
#endif
  prepare=prepare&&!playsNoPicture();
#ifdef Q_OS_WIN
  m_vfgStart=prepare&&generation?VfgStart::Awaited:VfgStart::None;
  m_vfgStartSince=-1;
  m_rifeResumePrime.cancel();
#endif
  m_rifeStartup.begin(prepare,m_mpv->getProperty("pause").toBool(),m_rifeClock.elapsed());
  if(prepare&&m_mpv->setProperty("pause",true)<0)m_rifeStartup.cancel();
  publishInterpolationPause();
}
void PlayerComponent::pollInterpolation()
{
#ifdef Q_OS_MAC
  requestNativeStats();
#endif
  if(m_rife)m_rife->serviceClock();
  checkInterpolationResume(m_rifeClock.isValid()?m_rifeClock.elapsed():0);
#ifdef Q_OS_WIN
  if(m_rifeResumePrime.expired(m_rifeClock.elapsed())){
    // The seek never restarted playback: play without the prime. A release
    // whose edge never arrived leaves mpv's pause state as it is.
    if(m_rifeResumePrime.priming())releaseInterpolationResumePrime();
    else{m_rifeResumePrime.cancel(m_paused?m_rifeClock.elapsed():-1);updatePlaybackState();}
  }
  m_rifeStartup.setEnginePreparing(m_windowsRifePlayback&&m_windowsRifePlayback->preparingEngine(),m_rifeClock.elapsed());
  updateInterpolationPreparationOverlay();
  watchDisplaySync();
  checkPictureSize();
  if(m_vfgStartPending)startConfiguredVfg();
  releaseVfgStart();
  watchFrameGeneration();
#endif
  if(m_nativeVideoReady)tellStartNotices();
  // This path must stay asynchronous even while Cocoa creates the VO. An
  // audio-only/failed load must never be left paused waiting for video metrics.
  if(m_mpv&&!m_rifeResumeRequest&&m_rifeStartup.expired(m_rifeClock.elapsed())) {
#ifdef Q_OS_WIN
    // A first-frame timeout must also remove a pending graph; otherwise a
    // late callback could attach interpolation after the hold was released.
    if(m_rife&&m_rifeAccess){auto polling=m_rifeAccess->enterPolling();m_rife->bypassCurrentItem("filter-error");}
#endif
    finishInterpolationStartup();
  }
  // macvk can synchronously dispatch window setup to the main thread while
  // mpv's core waits for its VO. Querying that core here would deadlock both.
  // Render API also reports provisional color metadata during a replacement;
  // wait for its first ready frame before fixing this item's source identity.
  if(!m_rife||!m_mpv||!m_rifeAccess||!m_inPlayback||!m_nativeVideoReady)return;
#ifdef Q_OS_MAC
  // Sound without a picture has nothing to wait for, and the cover of a song stands still.
  if(m_rifeStartup.waiting()&&(noTrack(m_rifeAccess->value("vid"))||m_rifeAccess->value("current-tracks/video/albumart").toBool()))
    finishInterpolationStartup();
#endif
  // Property-change events are delivered by libmpv without waiting for its
  // core. The timer must never use mpv_get_property or mpv_command while
  // macvk can be waiting for this same Cocoa main thread to remove its VO.
  if(!m_rifeAccess->value("vf").isValid()||
      !m_rifeAccess->value("video-params").isValid()||
      !m_rifeAccess->value("video-frame-info").isValid()||
      !m_rifeAccess->value("container-fps").isValid())return;
  auto polling=m_rifeAccess->enterPolling();
#ifdef Q_OS_WIN
  // Speed is a global mpv property. Wait for its observed value rather than
  // making a blocking request from this timer, including during VO transitions.
  if(!m_rifeAccess->value("speed").isValid()||!m_rifeAccess->value("video-sync").isValid())return;
  m_windowsRifePlayback->onPlaybackSpeed(m_rifeAccess->value("speed").toDouble());
#endif
  auto params=m_rifeAccess->value("video-params").toMap();
  // Dolby Vision is never interpolated: the filter drops its per-frame metadata.
  if(m_rangeDolbyVisionProfile>0)params.insert(QStringLiteral("dolby-vision"),true);
  const auto frame=m_rifeAccess->value("video-frame-info").toMap();
  const double fps=m_rifeAccess->value("container-fps").toDouble();
  if(!params.isEmpty()&&frame.contains("interlaced")&&fps>0){
#ifdef Q_OS_WIN
    m_windowsRifePlayback->onFormatChanged(rife::sourceInfo(params,frame,fps));
#else
    m_rife->onFormatChanged(rife::sourceInfo(params,frame,fps));
#endif
  }
  // A busy video filter can make the core idle between frames. That is part
  // of the work being measured, not evidence of a user/network suspension.
  // updatePlaybackState may set the UI buffering percentage to zero when a
  // busy filter makes core-idle true. That isn't a real cache pause and must
  // not continuously reset Windows' performance guard.
  const bool suspended=m_paused||
#ifdef Q_OS_MAC
      m_bufferingPercentage<100||
#endif
      m_rifeAccess->value("seeking").toBool()||m_rifeAccess->value("paused-for-cache").toBool();
  m_rife->poll(m_rifeClock.elapsed(),suspended);
#ifdef Q_OS_WIN
  m_rifeStartup.setEnginePreparing(m_windowsRifePlayback&&m_windowsRifePlayback->preparingEngine(),m_rifeClock.elapsed());
#endif
  if(m_rifeStartup.waiting()&&m_rife->state()!=rife::State::Preparing
#ifdef Q_OS_WIN
      &&m_vfgStart==VfgStart::None
#endif
      ) {
    finishInterpolationStartup();
  }
}
#endif

#ifdef Q_OS_MAC
/////////////////////////////////////////////////////////////////////////////////////////
// Runs in mpv's on_load hook, before the file opens: the filter goes into the
// chain while nothing decodes yet. Returns whether it took the item.
bool PlayerComponent::beginNativeInterpolation(const QString& setting, const QString& target)
{
  // A filter END_FILE could not remove (a failed load) goes first.
  endNativeInterpolation(false);
  const native::Mode mode = native::modeFromSetting(setting);
  if (mode == native::Mode::Off || !m_mpv)
    return false;
  const QString filter = native::filterText(mode, target, DisplayComponent::Get().currentRefreshRate());
  // hwdec is a list option ("auto-copy" reads back as ["auto-copy"]).
  const QVariant current = m_mpv->getProperty(QStringLiteral("hwdec"));
  QStringList entries;
  for (const QVariant& entry : current.toList())
    entries << entry.toString();
  const QString hwdec = current.typeId() == QMetaType::QVariantList ? entries.join(QLatin1Char(',')) : current.toString();
  const QString replacement = native::hardwareDecoding(hwdec);
  if (!replacement.isEmpty() && m_mpv->setProperty(QStringLiteral("hwdec"), replacement) >= 0)
  {
    m_nativeSavedHwdec = hwdec;
    m_nativeOwnsHwdec = true;
  }
  const QVariant added = m_mpv->command(QStringList{QStringLiteral("vf"), QStringLiteral("add"), filter});
  if (added.metaType() == QMetaType::fromType<ErrorReturn>())
  {
    qWarning() << "Native interpolation filter not added:" << filter;
    endNativeInterpolation(false);
    return false;
  }
  m_nativeFilter = filter;
  m_nativeStats.clear();
  m_nativeNoticeShown.clear();
  m_nativeStatsRequestedAt = -1;
  qInfo() << "Native interpolation for this item:" << filter << "hwdec" << (m_nativeOwnsHwdec ? replacement : hwdec);
  return true;
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::endNativeInterpolation(bool asynchronous)
{
  if (!m_mpv)
    return;
  // END_FILE can arrive while macvk's VO waits for the main thread; nothing
  // here may block on mpv then.
  if (!m_nativeFilter.isEmpty())
  {
    const QStringList remove{QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@") + QLatin1String(native::FilterLabel)};
    if (asynchronous)
      m_mpv->commandAsync(remove);
    else
      m_mpv->command(remove);
    m_nativeFilter.clear();
  }
  if (m_nativeOwnsHwdec)
  {
    if (asynchronous)
      m_mpv->setPropertyAsync(QStringLiteral("hwdec"), m_nativeSavedHwdec);
    else
      m_mpv->setProperty(QStringLiteral("hwdec"), m_nativeSavedHwdec);
    m_nativeOwnsHwdec = false;
  }
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::requestNativeStats()
{
  // An asynchronous read: the timer must not wait on mpv's core.
  if (m_nativeFilter.isEmpty() || !m_mpv || !m_inPlayback || !m_rifeClock.isValid())
    return;
  const qint64 now = m_rifeClock.elapsed();
  if (m_nativeStatsRequestedAt >= 0 && now - m_nativeStatsRequestedAt < 1000)
    return;
  m_nativeStatsRequestedAt = now;
  m_mpv->getPropertyAsync(QStringLiteral("vf-metadata/") + QLatin1String(native::FilterLabel), int(NativeStatsReply));
}

/////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::nativeInterpolationState() const
{
  QVariantMap state = native::diagnostics(m_nativeStats, m_nativeFilter);
  state.insert(QStringLiteral("setting"), SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "nativeInterpolation"));
  state.insert(QStringLiteral("target"), SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "nativeInterpolationTarget"));
  state.insert(QStringLiteral("ownsHardwareDecoding"), m_nativeOwnsHwdec);
  return state;
}
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setVideoOnlyMode(bool enable)
{
  m_videoOnlyMode = enable;
  updateWebVisibility();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateWebVisibility()
{
  if (!m_window)
    return;
  // Video-only playback (a local file) hides the page; professional mode
  // draws its panels in that page, so the page shows again while it is on.
  if (QQuickItem* web = m_window->findChild<QQuickItem*>("web"))
    web->setVisible(!m_videoOnlyMode || m_proMode);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::play()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  if(m_rifeStartup.requestPause(false)){publishInterpolationPause();return;}
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::play: mpv not initialized yet";
    return;
  }
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput) { setNativePause(false); return; }
#endif
  QStringList args = (QStringList() << "set" << "pause" << "no");
  m_mpv->command( args);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyShuffleChange(bool enabled)
{
  emit shuffleChanged(enabled);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyRepeatChange(const QString& mode)
{
  emit repeatChanged(mode);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyFullscreenChange(bool isFullscreen)
{
  emit fullscreenChanged(isFullscreen);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyRateChange(double rate)
{
  emit rateChanged(rate);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyQueueChange(bool canNext, bool canPrevious)
{
  emit queueChanged(canNext, canPrevious);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyPlaybackStop(bool isNavigating)
{
  emit playbackStopped(isNavigating);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyDurationChange(qint64 durationMs)
{
  emit durationChanged(durationMs);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyPlaybackState(const QString& state)
{
  emit playbackStateChanged(state);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyPosition(qint64 positionMs)
{
  emit positionChanged(positionMs);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifySeek(qint64 positionMs)
{
  emit seekPerformed(positionMs);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyMetadata(const QVariantMap& metadata)
{
  emit metadataChanged(metadata);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyVolumeChange(double volume)
{
  // Web media notifications use a ratio; mpv observations and web player
  // consumers share this signal in percent. Mixing units feeds the saved
  // volume back through inputPlugin at 1/100 on every notification.
  emit volumeChanged(volume * 100.0);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::notifyStreamingBitrateResult(qint64 bitrate, bool success, const QString& message)
{
  if (!m_mpv)
    return;

  const QStringList args = {QStringLiteral("script-message-to"),
                            QStringLiteral("emby_quality"),
                            QStringLiteral("tigerest-stream-quality-result"),
                            QString::number(bitrate),
                            success ? QStringLiteral("yes") : QStringLiteral("no"),
                            message};
  m_mpv->commandAsync(args);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::expectPlayback(bool coming, bool follows)
{
  m_filmFollows = coming && follows;
  // While a film plays, its end is not in sight yet. The theme song of a page
  // covers nothing.
  m_filmAsked = coming && m_inPlayback;
  m_filmAskedSince.start();
  if (coming && (!m_inPlayback || m_songPlays) && !m_startSign->running())
  {
    m_startSignLoaded = false;
    beginStart(true, StartSign::Stage::Asked);
  }
  else if (!coming && m_startSign->stage() == StartSign::Stage::Asked)
    m_startSign->end();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::leaveStart()
{
  if (!m_startSign->running())
    return false;
  qInfo() << "The viewer left before the first picture";
  if (m_startSign->loading())
    stop();
  else
  {
    m_startSign->end();
    emit startLeft(false);
  }
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setStartLook(double unit, bool still, bool calm)
{
  m_startStill = still;
  m_startCalm = calm;
  m_startUnit = unit > 0 ? unit : 1;
  placeCurtain();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::startStill() const
{
  return m_startStill || StartCurtain::systemKeepsStill() ||
      SettingsComponent::Get().value(QStringLiteral("appearance"), QStringLiteral("motion")).toString() == QLatin1String("off");
}

int PlayerComponent::startMs(int ms) const
{
  return startStill() ? qMin(ms, StartStillMs) : ms;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::beginStart(bool black, StartSign::Stage stage)
{
  m_startDark = m_startDark || m_startLinger.isActive();
  m_startLinger.stop();
  m_startGuard.stop();
  const bool began = !m_startSign->running();
  if (black && (began || !m_startBlack))
  {
    m_startBlack = true;
    m_startBlackSince.start();
    if (m_startSignTurn.isActive() && m_mpv)
      m_mpv->commandAsync(StartSign::overlay({}, 0));
    m_startSignTurn.stop();
    emit startBlackChanged(true, startMs(StartCloseMs));
  }
  else if (began)
    m_startBlack = false;
  m_startSign->enter(stage, std::exchange(m_filmFollows, false));
}

void PlayerComponent::startStage(StartSign::Stage stage)
{
  if (m_startSignLoaded && m_startSign->loading())
    m_startSign->enter(stage);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// The page darkens from the click on; mpv's window goes on from there.
void PlayerComponent::closeCurtain()
{
  if (!m_startBlack || !m_nativeVideoOutput)
    return;
  placeCurtain();
  m_startCurtain->close(startMs(StartCloseMs), int(m_startBlackSince.elapsed()) + (m_startDark ? StartCloseMs : 0));
  m_startDark = false;
  showStartSign();
}

void PlayerComponent::placeCurtain()
{
  QSize size(m_osdWidth, m_osdHeight);
#ifndef Q_OS_MAC
  // mpv has no window yet; it will have the size of its place among the pages. On the Mac it is one of its own.
  if (const auto* video = size.isEmpty() && m_window ? m_window->findChild<QQuickItem*>(QStringLiteral("video")) : nullptr)
    size = (QSizeF(video->width(), video->height()) * m_window->effectiveDevicePixelRatio()).toSize();
#endif
  m_startCurtain->setMovement(startStill() ? 0 : m_startCalm ? 0.5 : 1);
  m_startCurtain->setPlace(size, m_startUnit);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::pictureOut()
{
  m_pictureOut = m_inPlayback;
  if (!m_pictureOut || !m_startSignLoaded || !m_startSign->running())
    return;
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  // It stands still until interpolation is ready.
  if (m_rifeStartup.waiting())
    return showStartSign();
#endif
  if (m_nativeVideoOutput && !m_windowVisible)
  {
    // Its window comes next; a film without a picture has none.
    m_startGuard.start();
    return;
  }
  m_startSign->end();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// The start is over: the film is there, or the pages come back.
void PlayerComponent::endStart()
{
  m_startGuard.stop();
  m_startDark = false;
  if (!std::exchange(m_startBlack, false))
    return;
  const bool film = m_pictureOut && m_inPlayback;
  if (film)
    m_startCurtain->open(startMs(StartOpenMs));
  else
    m_startCurtain->drop();
  qInfo() << "The black of the start ends after" << m_startBlackSince.elapsed() << "ms," << (film ? "the film is there" : "without a film");
  emit startBlackChanged(false, startMs(film ? StartOpenMs : StartLeaveMs));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::showStartSign()
{
  StartWords words = m_startSign->words();
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  // The file is there and stands at its first picture.
  if (m_startBlack && !words.title.isEmpty() && m_startSignLoaded && m_pictureOut && m_rifeStartup.waiting())
  {
    words.detail = WaitWords::engine();
    words.progress.clear();
#ifdef Q_OS_WIN
    if (m_vfgStart == VfgStart::None)
    {
      const auto preparation = rife::preparationWords(m_windowsRifePlayback && m_windowsRifePlayback->preparingEngine(),
                                                      m_rifeStartup.elapsed(m_rifeClock.elapsed()));
      words.detail = preparation.title;
      words.progress = preparation.progress;
    }
#endif
    if (!m_rifeStartup.waitingToPlay())
      words.progress += (words.progress.isEmpty() ? QString() : QStringLiteral(" · ")) + QStringLiteral("准备完成后保持暂停");
  }
#endif
  if (m_startBlack || words.title.isEmpty())
  {
    m_startCurtain->setSign(words);
    if (words != m_startWords)
    {
      m_startWords = words;
      emit startSignChanged(words.title.isEmpty() ? QVariantMap()
                                                  : QVariantMap{{"title", words.title}, {"progress", words.progress}, {"detail", words.detail},
                                                                {"leave", WaitWords::leavePage()}, {"opening", words.opening}, {"since", words.since}});
    }
  }
  if (!m_startBlack && !words.title.isEmpty())
    m_startSignTurn.start();
  drawStartSign();
}

void PlayerComponent::drawStartSign()
{
  if (!m_startSignTurn.isActive() || !m_mpv)
    return;
  bool shown = !m_startSign->words().title.isEmpty();
  if (!shown)
    m_startSignTurn.stop();
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  // That one covers the whole picture and says what it waits for.
  shown = shown && !m_rifeStartup.waiting();
#endif
  StartWords said = shown ? m_startSign->words() : StartWords();
  // The card has no room for more, and the page has a word of its own when this takes long.
  if (!said.detail.isEmpty())
    said.detail = StartSign::waitingFor(m_startSign->stage());
  m_mpv->commandAsync(StartSign::overlay(said, m_startSignTurns));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::stop()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  // The page may stop one film because it has asked for another.
  if (m_startSign->loading())
  {
    m_pictureOut = false;
    m_startSign->end();
  }
#ifdef Q_OS_WIN
  ++m_windowsPlaybackGeneration;m_windowsReplacementTargetEntryId=-1;
  m_replacementPending=false;m_windowsRecoveryLoads.clear();
  if(m_windowsRifePlayback)m_windowsRifePlayback->endItem();
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  m_rifeStartup.cancel();
  publishInterpolationPause();
#endif
#ifdef Q_OS_MAC
  // An item that still waits for the last one's window has not begun: it ends
  // here, and the page hears of it as of any other stop.
  if (!m_deferredMediaLoads.isEmpty())
  {
    m_deferredMediaLoads.clear();
    m_startSign->end();
    if (!m_inPlayback)
    {
      QTimer::singleShot(0, this, [this] {
        emit canceled();
        emit stopped();
      });
      return;
    }
  }
  if (m_nativeVideoOutput && m_inPlayback) {
    // The stop command returns before END_FILE is delivered. Block main-thread
    // mpv queries as soon as teardown is requested, not when its event arrives.
    m_nativeVoTeardownPending = true;
    m_nativeVideoReady = false;
    m_audioOutputWarningTimer.stop();
    m_reloadAudioTimer.stop();
  }
#endif
#ifndef Q_OS_WIN     // done above
  // What was to take the film's place is stopped with it: the film's end is an end.
  m_replacementPending = false;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::stop: mpv not initialized yet";
    return;
  }
  // mpv answers an add it aborts before END_FILE arrives. The item ends by
  // request: that answer is not a failed subtitle and selects nothing.
  for (auto& add : m_pendingStreamAdds)
    add.stale = true;
  QStringList args("stop");
#if defined(Q_OS_MAC)
  if (m_nativeVideoOutput)
  {
    // Native macOS CLOSE_WIN/keyboard stop can synchronously deliver END_FILE.
    // Web cleanup may request stop again from that signal; queueing the command
    // prevents Qt's main thread from waiting on mpv while its VO is tearing down.
    m_mpv->commandAsync(args);
  }
  else
#endif
  {
    m_mpv->command(args);
  }
}

#ifdef Q_OS_WIN
void PlayerComponent::requestApplicationQuit()
{
  if (m_applicationQuitReady || (m_shuttingDown && m_applicationQuitTimer.isActive())) return;
  qInfo() << "Application shutdown requested; waiting for native video output";
  m_shuttingDown = true;
  m_nativeVideoReady = false;
  m_applicationStopAcknowledged = false;
  m_applicationQuitQueryPending = false;
  m_applicationQuitElapsed.start();
  m_rifeTimer.stop();
  m_restoreDisplayTimer.stop();
  m_restoreHdrTimer.stop();
  m_reloadAudioTimer.stop();
  m_audioOutputWarningTimer.stop();
  InputComponent::Get().cancelAutoRepeat();
  ++m_windowsPlaybackGeneration;
  m_windowsReplacementTargetEntryId = -1;
  m_replacementPending = false;
  m_windowsRecoveryLoads.clear();
  if (m_windowsRifePlayback) m_windowsRifePlayback->endItem();
  m_rifeStartup.cancel();
  publishInterpolationPause();
  m_pendingStreamAdds.clear();
  if (!m_mpv) {
    m_preloadedResume = nullptr;
    finishApplicationQuit();
    return;
  }
  // The shutdown event path ignores stream-add replies; a held on_preloaded
  // hook would keep mpv from stopping.
  if (m_preloadedResume) {
    auto resume = std::move(m_preloadedResume);
    m_preloadedResume = nullptr;
    resume();
  }
  // Keep the main HWND and its event loop alive while mpv's Windows VO thread
  // removes the embedded window. Never synchronously wait for the core here.
  m_mpv->setPropertyAsync("force-window", false);
  const int result = m_mpv->commandAsync(QStringList() << "stop", ApplicationQuitStop);
  if (result < 0) qWarning() << "Unable to queue application shutdown stop:" << mpv_error_string(result);
  m_applicationQuitTimer.start();
}

void PlayerComponent::checkApplicationQuit()
{
  if (!m_shuttingDown || m_applicationQuitReady) return;
  if (m_applicationQuitElapsed.elapsed() >= 10000) {
    // A hung driver must not destroy the live host HWND. Leave the application
    // responsive and permit another exit attempt instead of freezing Qt.
    m_applicationQuitTimer.stop();
    m_applicationQuitQueryPending = false;
    qWarning() << "Application shutdown timed out waiting for native video output";
    return;
  }
  if (!m_applicationStopAcknowledged || m_applicationQuitQueryPending) return;
  m_applicationQuitQueryPending = mpv_get_property_async(m_mpv->mpv(), ApplicationQuitIdle,
                                                        "idle-active", MPV_FORMAT_FLAG) >= 0;
}

void PlayerComponent::finishApplicationQuit()
{
  if (!m_shuttingDown || m_applicationQuitReady) return;
  m_applicationQuitReady = true;
  m_applicationQuitTimer.stop();
  m_applicationQuitQueryPending = false;
  m_inPlayback = false;
  m_windowVisible = false;
  emit windowVisible(false);
  DisplayComponent::Get().restorePreviousVideoMode();
  WindowManager::Get().endPlaybackSession();
  PowerComponent::Get().setScreensaverEnabled(true);
  qInfo() << "Native video output released; exiting application";
  // quit() sends another close request, which the tray/async close handler can
  // veto. VO teardown is complete now, so end the event loop directly.
  QTimer::singleShot(0, qApp, [] { QCoreApplication::exit(0); });
}
#endif

#ifdef Q_OS_MAC
/////////////////////////////////////////////////////////////////////////////////////////
// While macvk closes its Cocoa window the mpv core waits for the VO thread and
// the VO thread for this main thread, so a synchronous write from the page
// (it sets the subtitle delay, volume and speed as the next item starts)
// would block both. Queue such writes until the window is gone.
bool PlayerComponent::queueDuringNativeTeardown(const QString& property, const QVariant& value)
{
  if (!m_nativeVideoOutput || !m_nativeVoTeardownPending)
    return false;
  m_mpv->setPropertyAsync(property, value);
  return true;
}

/////////////////////////////////////////////////////////////////////////////////////////
// The page may ask at any moment, also when the video has just ended and mpv already waits for
// this thread to close its window, before END_FILE has been handled here. So never wait for mpv.
void PlayerComponent::setNativePause(bool paused)
{
  // Said of the next item, which waits for that window: its load sets the pause itself.
  if (!m_deferredMediaLoads.isEmpty())
    m_deferredMediaLoads.last().options[QStringLiteral("autoplay")] = !paused;
  else
    m_mpv->setPropertyAsync(QStringLiteral("pause"), paused);
}

#ifdef Q_OS_MAC
/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::nativeFilmComing() const
{
  // The theme song of a work's page waits for the closed window as a film does, but has none of its own.
  return m_nativeFilmComing || std::any_of(m_deferredMediaLoads.cbegin(), m_deferredMediaLoads.cend(),
    [](const DeferredMediaLoad& load) { return load.metadata["type"] != "music"; });
}

#endif
/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::completeNativeVoTransition()
{
  if (!m_nativeVideoOutput || !m_nativeVoTeardownPending)
    return;
  m_nativeVoTeardownPending = false;
#ifdef Q_OS_MAC
  m_nativeSpaceTimer.stop();
#endif
  QList<DeferredMediaLoad> pending;
  pending.swap(m_deferredMediaLoads);
  for (const auto& request : pending)
    loadMedia(request.url, request.options, request.metadata,
              request.audioStream, request.subtitleStream, request.mode);
}

bool PlayerComponent::prepareForShutdown()
{
  if (!m_mpv || !m_nativeVideoOutput)
    return true;

  m_shuttingDown = true;
  m_deferredMediaLoads.clear();
  m_rifeTimer.stop();
  m_reloadAudioTimer.stop();
  m_audioOutputWarningTimer.stop();
  if (m_inPlayback)
    stop();

  // mpv's macvk destructor synchronously dispatches window removal to Cocoa.
  // Keep the main queue running until MPV_EVENT_IDLE confirms that the native
  // VO has been released; then QML can safely destroy MpvVideoItem.
  QElapsedTimer elapsed;
  elapsed.start();
  while ((m_inPlayback || m_nativeVoTeardownPending) && elapsed.elapsed() < 10000) {
    QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    QThread::msleep(2);
  }
  if (m_inPlayback || m_nativeVoTeardownPending) {
    qCritical() << "Timed out waiting for native video output before shutdown";
    return false;
  }
  return true;
}
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::clearQueue()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::clearQueue: mpv not initialized yet";
    return;
  }
  QStringList args("playlist_clear");
  const auto result=m_mpv->command(args);
#ifdef Q_OS_WIN
  if(result.metaType()!=QMetaType::fromType<ErrorReturn>()) {
    QSet<qint64> retained;
    for(const auto& item:m_mpv->getProperty("playlist").toList())retained.insert(item.toMap()["id"].toLongLong());
    for(auto it=m_windowsRecoveryLoads.begin();it!=m_windowsRecoveryLoads.end();)
      if(retained.contains(it.key()))++it;else it=m_windowsRecoveryLoads.erase(it);
    if(m_windowsReplacementTargetEntryId>=0&&!retained.contains(m_windowsReplacementTargetEntryId)) {
      m_windowsReplacementTargetEntryId=-1;m_replacementPending=false;
    }
  }
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::togglePause()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  if(m_rifeStartup.waiting()){
    if(m_rifeStartup.waitingToPlay())pause();else play();
    return;
  }
  // A queued input message may arrive just after the startup reply. Let the
  // core toggle its current state; the last pause observation can be stale.
  if(m_rifeAccess){m_rifeAccess->interface().commandAsync({"cycle","pause"});return;}
#endif
  if(m_mpv)m_mpv->commandAsync(QStringList{"cycle","pause"});
}

void PlayerComponent::pause()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  m_rifeResumeRequest=0;
  m_rifeStartup.requestPause(true);
  publishInterpolationPause();
#ifdef Q_OS_WIN
  if(m_rifeResumePrime.pending()){
    // mpv is still held for the prime; the pause starts now.
    m_rifeResumePrime.cancel(m_rifeClock.elapsed());
    updatePlaybackState();
  }
#endif
  if(m_rifeStartup.waiting()) {
    if(m_rifeAccess)m_rifeAccess->interface().setAsync("pause",true);
    else if(m_mpv)m_mpv->setPropertyAsync("pause",true);
    return;
  }
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::pause: mpv not initialized yet";
    return;
  }
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput) { setNativePause(true); return; }
#endif
  QStringList args = (QStringList() << "set" << "pause" << "yes");
  m_mpv->command( args);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::seekTo(qint64 ms)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::seekTo: mpv not initialized yet";
    return;
  }
  double timeSecs = ms / 1000.0;
  QStringList args = (QStringList() << "seek" << QString::number(timeSecs) << "absolute+exact");
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput) { m_mpv->commandAsync(args); return; } // see setNativePause
#endif
  m_mpv->command( args);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::seekToKeyframe(qint64 ms, bool after)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::seekToKeyframe: mpv not initialized yet";
    return;
  }
  // mpv looks for the keyframe after a position only on a relative seek
  // forwards; an absolute one takes the keyframe before it.
  const double target = ms / 1000.0, current = getPosition() / 1000.0;
  QStringList args{QStringLiteral("seek")};
  if (after && target > current)
    args << QString::number(target - current, 'f', 3) << QStringLiteral("relative+keyframes");
  else
    args << QString::number(target, 'f', 3) << QStringLiteral("absolute+keyframes");
  // The reply says where this seek stands among the events. A seek sent just
  // before it can still report its SEEK and its restart, and at that restart
  // the position already reads as this seek's target.
  m_keyframeSeek = KeyframeSeek::None;
  if (m_mpv->commandAsync(args, KeyframeSeekReply) < 0)
    qWarning() << "PlayerComponent::seekToKeyframe: the seek was not accepted";
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariant PlayerComponent::getAudioDeviceList()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return {};
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::getAudioDeviceList: mpv not initialized yet";
    return QVariant();
  }
#ifdef Q_OS_MAC
  if(m_nativeVideoOutput)
    return m_rifeAccess?m_rifeAccess->value("audio-device-list"):QVariant();
#endif
  return m_mpv->getProperty( "audio-device-list");
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setAudioDevice(const QString& name)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::setAudioDevice: mpv not initialized yet";
    return;
  }
  m_mpv->setProperty( "audio-device", name);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setVolume(double volume)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::setVolume: mpv not initialized yet";
    return;
  }
#ifdef Q_OS_MAC
  if (queueDuringNativeTeardown(QStringLiteral("volume"), volume))
    return;
#endif
  m_mpv->setProperty( "volume", volume);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
double PlayerComponent::volume()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return 0;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::volume: mpv not initialized yet";
    return 0;
  }
  QVariant volume = m_mpv->getProperty( "volume");
  if (volume.isValid())
    return volume.toDouble();
  return 0;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setMuted(bool muted)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::setMuted: mpv not initialized yet";
    return;
  }
#ifdef Q_OS_MAC
  if (queueDuringNativeTeardown(QStringLiteral("mute"), muted))
    return;
#endif
  // Will fail if no audio output opened (i.e. no file playing)
  m_mpv->setProperty( "mute", muted);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::muted()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return false;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::muted: mpv not initialized yet";
    return false;
  }
  QVariant mute = m_mpv->getProperty( "mute");
  if (mute.isValid())
    return mute.toBool();
  return false;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantList PlayerComponent::findStreamsForURL(const QString &url)
{
  if (!m_mpv) {
    qWarning() << "PlayerComponent::findStreamsForURL: mpv not initialized yet";
    return QVariantList();
  }
  bool isExternal = !url.isEmpty();
  QVariantList res;

  auto tracks = m_mpv->getProperty( "track-list");
  for (auto track : tracks.toList())
  {
    QVariantMap map = track.toMap();

    if (map["external"].toBool() != isExternal)
      continue;

    if (!isExternal || map["external-filename"].toString() == url)
      res += map;
  }

  return res;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// The query can hold the key of the account. Scripts and mpv's log get the address without it.
static QString addressWithoutQuery(const QString& url)
{
  return QUrl(url).adjusted(QUrl::RemoveQuery | QUrl::RemoveFragment).toString(QUrl::FullyEncoded);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::readSubtitleFiles(const QVariantList& given)
{
  m_subtitleFiles.clear();
  m_subtitleAsked = false;
  for (const QVariant& value : given)
  {
    const QVariantMap file = value.toMap();
    bool valid = false;
    const int index = file.value(QStringLiteral("index")).toInt(&valid);
    const QString address = addressWithoutQuery(file.value(QStringLiteral("url")).toString());
    if (!valid || index < 0 || address.isEmpty())
      continue;
    m_subtitleFiles.append(QVariantMap{{QStringLiteral("index"), index},
                                       {QStringLiteral("title"), file.value(QStringLiteral("title")).toString()},
                                       {QStringLiteral("lang"), file.value(QStringLiteral("language")).toString()},
                                       {QStringLiteral("file"), address}});
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::subtitleFile(const QString& url) const
{
  const QString address = addressWithoutQuery(url);
  for (const QVariant& value : m_subtitleFiles)
  {
    const QVariantMap file = value.toMap();
    if (file.value(QStringLiteral("file")).toString() == address)
      return file;
  }
  return {};
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::reselectStream(const QVariant &streamSelection, MediaType target)
{
  if (!m_mpv) {
    qWarning() << "PlayerComponent::reselectStream: mpv not initialized yet";
    return;
  }

  QString streamIdPropertyName;
  QString streamAddCommandName;

  switch (target)
  {
  case MediaType::Subtitle:
    streamIdPropertyName = "sid";
    streamAddCommandName = "sub-add";
    break;
  case MediaType::Audio:
    streamIdPropertyName = "aid";
    streamAddCommandName = "audio-add";
    break;
  }

  // Check for string format first (handles "#,URL" and "#index")
  QString streamSelectionStr = streamSelection.toString();
  if (streamSelectionStr == QLatin1String("auto"))
  {
    m_mpv->setProperty(streamIdPropertyName, "auto");
    return;
  }
  bool isStringFormat = streamSelectionStr.startsWith("#") || !streamSelection.canConvert<int>();

  // Handle integer Jellyfin stream index (new format)
  if (!isStringFormat && streamSelection.canConvert<int>()) {
    int index = streamSelection.toInt();
    if (index < 0) {
      m_mpv->setProperty(streamIdPropertyName, "no");
    } else {
      // Jellyfin stream index is the MPV track ID (already 1-based)
      m_mpv->setProperty(streamIdPropertyName, index);
    }
    return;
  }

  // Handle legacy string format "#1" or "#,http://..."
  QString streamName;
  QString streamID;

  if (streamSelectionStr.startsWith("#"))
  {
    qsizetype splitPos = streamSelectionStr.indexOf(",");
    if (splitPos < 0)
    {
      // Stream from the main file
      streamID = streamSelectionStr.mid(1);
      streamName = "";
    }
    else
    {
      // Stream from an external file
      streamID = streamSelectionStr.mid(1, splitPos - 1);
      streamName = streamSelectionStr.mid(splitPos + 1);
    }
  }
  else if (streamSelectionStr.isEmpty() || !streamSelection.isValid())
  {
    m_mpv->setProperty( streamIdPropertyName, "no");
    return;
  }

  if (!streamName.isEmpty())
  {
    streamName = sanitizeMediaUrl(streamName, true);
    auto streams = findStreamsForURL(streamName);
    if (streams.isEmpty())
    {
      // Emby can take seconds to extract an external subtitle. mpv fetches it
      // on its own thread and the track is selected when the reply arrives,
      // so the GUI thread never waits for the server.
      const uint64_t reply = StreamAddReply | (++m_streamAddSerial & 0xffffff);
      m_pendingStreamAdds.insert(reply, {target, streamSelection, streamID, streamName});
      QStringList args = (QStringList() << streamAddCommandName << streamName << "auto");
      // The server's name for it. mpv would call every one of them "Stream.ass".
      const QVariantMap file = target == MediaType::Subtitle ? subtitleFile(streamName) : QVariantMap();
      if (!file.isEmpty())
        args << file.value(QStringLiteral("title")).toString() << file.value(QStringLiteral("lang")).toString();
      if (m_mpv->commandAsync(args, int(reply)) >= 0)
        return;
      m_pendingStreamAdds.remove(reply);
    }
  }

  selectStream(target, streamID, streamName);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::selectStream(MediaType target, const QString& streamID, const QString& streamName)
{
  const QString mpvStreamTypeName = target == MediaType::Subtitle ? "sub" : "audio";
  const QString streamIdPropertyName = target == MediaType::Subtitle ? "sid" : "aid";
  QString selection = "no";

  if (!streamID.isEmpty())
  {
    selection = streamID;
  } else {
    for (auto stream : findStreamsForURL(streamName))
    {
      auto map = stream.toMap();

      if (map["type"].toString() != mpvStreamTypeName)
      {
        continue;
      } else if (map["external-filename"].toString() == streamName) {
        selection = map["id"].toString();
        break;
      }
    }
  }

  // Fallback to the first stream if none could be found.
  // Useful if web-client uses wrong stream IDs when e.g. transcoding.
  if ((target == MediaType::Audio || !streamID.isEmpty()) && selection == "no")
    selection = "1";

  m_mpv->setProperty( streamIdPropertyName, selection);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::holdPreloadedHook(std::function<void()> resume)
{
  // on_preloaded sets the item's initial tracks. External adds keep the hook
  // (mpv waits for it) until they answer; the GUI thread keeps running.
  m_preloadedResume = std::move(resume);
  const quint64 hold = ++m_preloadedHold;
  reselectStream(m_currentSubtitleStream, MediaType::Subtitle);
  reselectStream(m_currentAudioStream, MediaType::Audio);
  finishPreloadedStreams();
  if (!m_preloadedResume)
    return;
  const bool sound = std::any_of(m_pendingStreamAdds.cbegin(), m_pendingStreamAdds.cend(),
                                 [](const PendingStreamAdd& add) { return !add.stale && add.target == MediaType::Audio; });
  startStage(sound ? StartSign::Stage::Audio : StartSign::Stage::Subtitle);
  QTimer::singleShot(m_subtitleWaitMs, this, [this, hold] { startWithoutPendingStreams(hold, MediaType::Subtitle); });
  QTimer::singleShot(m_soundWaitMs, this, [this, hold] { startWithoutPendingStreams(hold, MediaType::Audio); });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::startWithoutPendingStreams(quint64 hold, MediaType target)
{
  // Reports: Emby had not answered a subtitle of a 24 GB file after 73 s, the
  // item never left the hook and the startup watchdog stopped it; with a limit
  // of ten seconds a film stood black for all of them. The add keeps running
  // in mpv; its reply selects the track during playback.
  if (hold != m_preloadedHold || !m_preloadedResume || !m_mpv)
    return;
  for (auto& add : m_pendingStreamAdds)
    if (!add.stale && add.target == target)
      add.late = true;
  finishPreloadedStreams();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::tellStartNotices()
{
  if (!m_mpv || !m_inPlayback || !m_nativeVideoReady)
    return;
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  // The picture is still behind the notice that interpolation gets ready.
  if (m_rifeStartup.waiting())
    return;
#endif
  QStringList waiting;
  for (auto& add : m_pendingStreamAdds)
  {
    if (add.stale || !add.late || add.told)
      continue;
    add.told = true;
    const QString words = add.target == MediaType::Subtitle ? WaitWords::subtitleComes() : WaitWords::audio();
    if (!waiting.contains(words))
      waiting << words;
  }
  if (waiting.isEmpty() && m_startNotices.isEmpty())
    return;
  // What stays to be read when the track comes a moment later.
  m_startNoticeKept = m_startNotices.join(QLatin1Char('\n'));
  m_startNoticeSince.start();
  m_startNotices.clear();
  QStringList lines = waiting + QStringList{m_startNoticeKept};
  lines.removeAll(QString());
  qInfo().noquote() << "Told at the first picture:" << lines.join(QStringLiteral(" / "));
  m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), lines.join(QLatin1Char('\n')),
                                  lines.size() > 1 ? QStringLiteral("8000") : QStringLiteral("6000")});
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::completeStreamAdd(uint64_t reply, int error)
{
  const auto it = m_pendingStreamAdds.constFind(reply);
  if (it == m_pendingStreamAdds.cend())
    return;
  const PendingStreamAdd add = *it;
  m_pendingStreamAdds.erase(it);
  if (error < 0)
    qWarning() << "Unable to add external" << (add.target == MediaType::Subtitle ? "subtitle" : "audio")
               << "stream:" << mpv_error_string(error);

  // The item ended or a newer selection replaced this one while mpv waited
  // for the server.
  const QVariant& current = add.target == MediaType::Subtitle ? m_currentSubtitleStream : m_currentAudioStream;
  if (!add.stale && current == add.selection)
  {
    selectStream(add.target, add.streamID, add.streamName);
    const QString name = add.target == MediaType::Subtitle ? QStringLiteral("字幕") : QStringLiteral("音轨");
    const QString failed = QStringLiteral("%1加载失败，可以在菜单里重新选择").arg(name);
    if (add.late || add.asked)
      qInfo() << (add.late ? "Late external" : "Chosen external") << (add.target == MediaType::Subtitle ? "subtitle" : "audio")
              << "stream" << (error < 0 ? "failed" : "loaded");
    // The viewer was told this track would follow, or chose it in a menu that
    // closed at once; say how that ended. A failure is said in any case, before
    // the first picture together with whatever else is to be told then.
    if (add.told || add.asked || (error < 0 && add.late && m_nativeVideoReady))
    {
      QString text = error < 0 ? failed : QStringLiteral("%1已加载").arg(name);
      if (!m_startNoticeKept.isEmpty() && m_startNoticeSince.elapsed() < 6000)
        text += QLatin1Char('\n') + m_startNoticeKept;
      m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), text, QStringLiteral("4000")});
    }
    else if (error < 0 && (add.late || m_preloadedResume))
      m_startNotices << failed;
  }
  finishPreloadedStreams();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::finishPreloadedStreams()
{
  if (!m_preloadedResume)
    return;
  int late = 0;
  for (const auto& add : std::as_const(m_pendingStreamAdds))
  {
    if (add.stale)
      continue;
    if (!add.late)
      return;
    ++late;
  }
  if (late)
    qInfo() << "External streams still loading:" << late << "; starting playback without them";
  resumePreloadedHook();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::resumePreloadedHook()
{
  if (!m_preloadedResume)
    return;
  auto resume = std::move(m_preloadedResume);
  m_preloadedResume = nullptr;
  startStage(StartSign::Stage::Reading);
#ifdef Q_OS_WIN
  if(m_windowsRifeReloaded) {
    if(m_windowsCurrentLoad.restoreAudioId.isValid())m_mpv->setProperty("aid",m_windowsCurrentLoad.restoreAudioId);
    if(m_windowsCurrentLoad.restoreSubtitleId.isValid())m_mpv->setProperty("sid",m_windowsCurrentLoad.restoreSubtitleId);
  }
#endif
  resume();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setSubtitleStream(const QVariant &subtitleStream)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  m_currentSubtitleStream = subtitleStream;
#ifdef Q_OS_WIN
  m_windowsCurrentLoad.subtitleStream=subtitleStream;
#endif
  const bool asked = std::exchange(m_subtitleAsked, false);
  reselectStream(m_currentSubtitleStream, MediaType::Subtitle);
  if (!asked)
    return;
  for (auto& add : m_pendingStreamAdds)
    if (!add.stale && add.target == MediaType::Subtitle && add.selection == m_currentSubtitleStream)
      add.asked = true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setAudioStream(const QVariant &audioStream)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  m_currentAudioStream = audioStream;
#ifdef Q_OS_WIN
  m_windowsCurrentLoad.audioStream=audioStream;
#endif
  reselectStream(m_currentAudioStream, MediaType::Audio);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setAudioDelay(qint64 milliseconds)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  m_playbackAudioDelay = milliseconds;

  double displayFps = DisplayComponent::Get().currentRefreshRate();
  const char *audioDelaySetting = "audio_delay.normal";
  if (fabs(displayFps - 24) < 0.5) // cover 24Hz, 23.976Hz, and values very close
    audioDelaySetting = "audio_delay.24hz";
  else if (fabs(displayFps - 25) < 0.5)
    audioDelaySetting = "audio_delay.25hz";
  else if (fabs(displayFps - 50) < 0.5)
    audioDelaySetting = "audio_delay.50hz";

  double fixedDelay = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, audioDelaySetting).toFloat();
#ifdef Q_OS_MAC
  if (queueDuringNativeTeardown(QStringLiteral("audio-delay"), (fixedDelay + m_playbackAudioDelay) / 1000.0))
    return;
#endif
  m_mpv->setProperty( "audio-delay", (fixedDelay + m_playbackAudioDelay) / 1000.0);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setSubtitleDelay(qint64 milliseconds)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::setSubtitleDelay: mpv not initialized yet";
    return;
  }
#ifdef Q_OS_MAC
  if (queueDuringNativeTeardown(QStringLiteral("sub-delay"), milliseconds / 1000.0))
    return;
#endif
  m_mpv->setProperty( "sub-delay", milliseconds / 1000.0);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setPlaybackRate(int rate)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::setPlaybackRate: mpv not initialized yet";
    return;
  }
  double speed = rate / 1000.0;
#ifdef Q_OS_MAC
  if (!queueDuringNativeTeardown(QStringLiteral("speed"), speed))
#endif
  m_mpv->setProperty( "speed", speed);
  emit playbackRateChanged(speed);
}

/////////////////////////////////////////////////////////////////////////////////////////
qint64 PlayerComponent::filmPosition()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return -1;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::filmPosition: mpv not initialized yet";
    return -1;
  }
  // mpv has no playback-time before the file is open and its external tracks are there (on_preloaded).
#ifdef Q_OS_MAC
  const QVariant time = !m_nativeVideoOutput ? m_mpv->getProperty("playback-time")
      : m_rifeAccess ? m_rifeAccess->value("playback-time") : QVariant();
#else
  const QVariant time = m_mpv->getProperty("playback-time");
#endif
  return time.canConvert<double>() ? static_cast<qint64>(qMax(time.toDouble() * 1000.0, 0.0)) : -1;
}

/////////////////////////////////////////////////////////////////////////////////////////
qint64 PlayerComponent::getPosition()
{
  return qMax<qint64>(filmPosition(), 0);
}

/////////////////////////////////////////////////////////////////////////////////////////
qint64 PlayerComponent::getFilmPosition()
{
  // The file that is being replaced can still be the open one.
  return m_replacementPending ? -1 : filmPosition();
}

/////////////////////////////////////////////////////////////////////////////////////////
qint64 PlayerComponent::getDuration()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return 0;
#endif
  if (!m_mpv) {
    qWarning() << "PlayerComponent::getDuration: mpv not initialized yet";
    return 0;
  }
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput)
  {
    const QVariant time=m_rifeAccess?m_rifeAccess->value("duration"):QVariant();
    return time.canConvert<double>()
      ? static_cast<qint64>(qMax(time.toDouble()*1000.0,0.0)) : 0;
  }
#endif
  QVariant time = m_mpv->getProperty( "duration");
  if (time.canConvert<double>())
    return static_cast<qint64>(qMax(time.toDouble() * 1000.0, 0.0));
  return 0;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::checkAudioOutput()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv || !m_inPlayback || m_audioOutputWarningShown)
    return;
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput && m_nativeVoTeardownPending)
    return;
#endif

  const auto read=[this](const QString& key){
#ifdef Q_OS_MAC
    if(m_nativeVideoOutput)return m_rifeAccess?m_rifeAccess->value(key):QVariant();
#endif
    return m_mpv->getProperty(key);
  };
  const QString currentAo = read("current-ao").toString();
  const QString selectedAudio = read("aid").toString();
  const QVariantMap audioParameters = read("audio-params").toMap();
  if (currentAo != QStringLiteral("null") || selectedAudio == QStringLiteral("no") ||
      selectedAudio.isEmpty() || audioParameters.isEmpty())
    return;

  m_audioOutputWarningShown = true;
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  m_rifeStartup.requestPause(true);
  publishInterpolationPause();
#endif
  if(m_nativeVideoOutput)m_mpv->setPropertyAsync("pause",true);
  else m_mpv->setProperty("pause",true);
  const QStringList warningCommand=QStringList()
                 << "show-text"
                 << QStringLiteral("音频设备不可用或正被独占，已暂停播放。请在 UOSC 菜单或 MPV 设置中选择可用的音频设备。")
                 << "8000";
  if(m_nativeVideoOutput)m_mpv->commandAsync(warningCommand);
  else m_mpv->command(warningCommand);
  // UOSC normally filters its device menu by current-ao. When initialization
  // failed current-ao is literally "null", which incorrectly hides every
  // WASAPI/OpenAL device. Build the menu from mpv's unfiltered property so the
  // user can recover without leaving playback. The show-text above remains the
  // fallback for configurations that do not load UOSC's open-menu handler.
  QJsonArray deviceItems;
  const QString configuredDevice = read("audio-device").toString();
  const QVariantList availableDevices = read("audio-device-list").toList();
  for (const QVariant& deviceValue : availableDevices)
  {
    const QVariantMap device = deviceValue.toMap();
    const QString name = device.value("name").toString();
    if (name.isEmpty())
      continue;

    QJsonArray action;
    action.append(QStringLiteral("set"));
    action.append(QStringLiteral("audio-device"));
    action.append(name);

    QJsonObject item;
    item.insert(QStringLiteral("title"), device.value("description").toString());
    item.insert(QStringLiteral("hint"), name == QStringLiteral("auto")
                                       ? QStringLiteral("自动选择") : name);
    item.insert(QStringLiteral("active"), name == configuredDevice);
    item.insert(QStringLiteral("value"), action);
    deviceItems.append(item);
  }

  if (!deviceItems.isEmpty())
  {
    QJsonObject menu;
    menu.insert(QStringLiteral("type"), QStringLiteral("tigerest-audio-recovery"));
    menu.insert(QStringLiteral("title"), QStringLiteral("选择可用音频设备"));
    menu.insert(QStringLiteral("hint"), QStringLiteral("默认设备不可用，选择后会立即重试输出"));
    menu.insert(QStringLiteral("items"), deviceItems);
    const QString menuJson = QString::fromUtf8(QJsonDocument(menu).toJson(QJsonDocument::Compact));
    const QStringList menuCommand=QStringList()
                   << "script-message-to"
                   << "uosc"
                   << "open-menu"
                   << menuJson;
    if(m_nativeVideoOutput)m_mpv->commandAsync(menuCommand);
    else m_mpv->command(menuCommand);
  }
  qWarning() << "Audio output fell back to null; paused playback so the failure is not silent";
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::mpvDiagnostics()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return {};
#endif
  QVariantMap result;
  const auto read=[this](const QString& key){
#ifdef Q_OS_MAC
    if(m_nativeVideoOutput)return m_rifeAccess?m_rifeAccess->value(key):QVariant();
#endif
    return m_mpv->getProperty(key);
  };
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  if(m_rife)result["rife"]=m_rife->diagnostics();
  result["rifeSetting"]=SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO,"aiRife");
#ifdef Q_OS_MAC
  result["native"]=nativeInterpolationState();
#endif
#ifdef Q_OS_WIN
  result["vfg"]=proVfgState();
  result["rtx"]=proRtxState();
#endif
#endif
  const QString configDir = MpvConfigManager::activeConfigDir();
  result["configDir"] = configDir;
  result["configMode"] = "single";
  result["renderBackend"] = m_nativeVideoOutput ? "gpu-next-native" : "libmpv-render-api";

  const QString configuredProfile = m_appliedProfile.isEmpty()
      ? MpvConfigManager::profileName(SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "shaderPreset").toString())
      : m_appliedProfile;
  result["configuredProfile"] = configuredProfile;

  QStringList shaderFiles;
  if (m_mpv)
  {
    const QVariant shaders = read("glsl-shaders");
    for (const QVariant& shader : shaders.toList())
    {
      const QString shaderPath = shader.toString().trimmed();
      if (!shaderPath.isEmpty())
        shaderFiles << shaderPath;
    }
    if (shaderFiles.isEmpty() && !shaders.toString().trimmed().isEmpty())
      shaderFiles << shaders.toString();

    result["gpuApi"] = read("gpu-api");
    result["gpuContext"] = read("current-gpu-context").toString();
    result["currentVo"] = read("current-vo");
    result["configuredVo"] = read("vo").toString();
    result["hwdecCurrent"] = read("hwdec-current");
    result["scale"] = read("scale").toString();
    result["cscale"] = read("cscale").toString();
    result["dscale"] = read("dscale").toString();
    result["tscale"] = read("tscale").toString();
    result["interpolation"] = read("interpolation").toBool();
    result["deband"] = read("deband").toBool();
    result["fullscreen"] = read("fullscreen").toBool();

    QStringList scriptFiles;
    const QVariant configuredScripts = read("scripts");
    for (const QVariant& entry : configuredScripts.toList())
    {
      const QString file = entry.toString();
      if (!file.isEmpty()) scriptFiles << file;
    }
    if (scriptFiles.isEmpty() && !configuredScripts.toString().isEmpty())
      scriptFiles << configuredScripts.toString();
    result["scriptFiles"] = scriptFiles;
    result["autoScripts"] = read("load-scripts").toBool();

    const QVariantMap videoParams = read("video-params").toMap();
    const QVariantMap outputParams = read("video-out-params").toMap();
    result["sourceWidth"] = videoParams.value("w").toInt();
    result["sourceHeight"] = videoParams.value("h").toInt();
    result["outputWidth"] = outputParams.value("dw").toInt();
    result["outputHeight"] = outputParams.value("dh").toInt();

    // vo-passes contains the exact Fresh/Redraw render pass list consumed by
    // stats.lua page 2. It is populated while video is rendering when the
    // libmpv render context uses advanced control.
    const QVariantMap passes = read("vo-passes").toMap();
    const qsizetype freshPassCount = passes.value("fresh").toList().size();
    const qsizetype redrawPassCount = passes.value("redraw").toList().size();
    result["voPassesAvailable"] = freshPassCount > 0 || redrawPassCount > 0;
    result["freshPassCount"] = freshPassCount;
    result["redrawPassCount"] = redrawPassCount;
  }
  result["shaderFiles"] = shaderFiles;

  // The video filter chain in order, e.g. user filters then @tigerest-rife.
  QStringList videoFilters;
  if (m_mpv)
  {
    for (const QVariant& entry : read("vf").toList())
    {
      const QVariantMap filter = entry.toMap();
      const QString label = filter.value(QStringLiteral("label")).toString();
      videoFilters << (label.isEmpty() ? QString() : QStringLiteral("@%1:").arg(label)) +
                          filter.value(QStringLiteral("name")).toString();
    }
  }
  result["videoFilters"] = videoFilters;
  result["shaderCount"] = shaderFiles.size();
  return result;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// This is called with the set of previous audio devices that were detected, and the set of current
// audio devices. From this we guess whether we should reopen the audio device. If the user-selected
// device went away previously, and now comes back, reinitializing the player's audio output will
// force the player and/or the OS to move audio output back to the user-selected device.
void PlayerComponent::checkCurrentAudioDevice(const QSet<QString>& old_devs, const QSet<QString>& new_devs)
{
  QString userDevice = SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "device").toString();

  QSet<QString> removed = old_devs - new_devs;
  QSet<QString> added = new_devs - old_devs;

  qDebug() << "Audio devices removed:" << removed;
  qDebug() << "Audio devices added:" << added;
  qDebug() << "Audio device selected:" << userDevice;

  if (userDevice.length())
  {
    if (added.contains(userDevice) || removed.contains(userDevice))
    {
      // The timer is for debouncing the reload. Several change notifications could
      // come in quick succession. Also, it's possible that trying to open the
      // reappeared audio device immediately can fail.
      m_reloadAudioTimer.start(500);
    }
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateAudioDeviceList()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  QString userDevice = SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "device").toString();
  bool userDeviceFound = false;

  QVariantList settingList;
  QVariant list = getAudioDeviceList();
  QSet<QString> devices;
  for(const QVariant& d : list.toList())
  {
    Q_ASSERT(d.typeId() == QMetaType::QVariantMap);
    QVariantMap dmap = d.toMap();

    QString device = dmap["name"].toString();
    QString description = dmap["description"].toString();

    devices.insert(device);

    if (userDevice == device)
      userDeviceFound = true;

    QVariantMap entry;
    entry["value"] = device;
    entry["title"] = description;

    settingList << entry;
  }

  if (!userDeviceFound)
  {
    QVariantMap entry;
    entry["value"] = userDevice;
    entry["title"] = "[Disconnected device: " + userDevice + "]";

    settingList << entry;
  }

  SettingsComponent::Get().updatePossibleValues(SETTINGS_SECTION_AUDIO, "device", settingList);

  checkCurrentAudioDevice(m_audioDevices, devices);
  m_audioDevices = devices;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateAudioDevice()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  QString device = SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "device").toString();

  if (!m_audioDevices.contains(device))
  {
    qWarning() << "Not using audio device" << device << "because it's not present.";
    device = "auto";
  }

  // Device-list notifications can fire while macvk waits for the Cocoa main
  // thread. Queue this timer update so it cannot wait on mpv's busy core.
  m_mpv->setPropertyAsync("audio-device",device);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateAudioConfiguration()
{
  setAudioConfiguration();
  refreshMpvConf();
}

#ifdef Q_OS_MAC
///////////////////////////////////////////////////////////////////////////////////////////////////
// Does this layout name more than two speakers? A device that has not been set up names none.
static bool namesSurround(const AudioChannelLayout* layout)
{
  if (layout->mChannelLayoutTag == kAudioChannelLayoutTag_UseChannelBitmap)
    return qPopulationCount(quint32(layout->mChannelBitmap)) > 2;
  if (layout->mChannelLayoutTag != kAudioChannelLayoutTag_UseChannelDescriptions)
    return AudioChannelLayoutTag_GetNumberOfChannels(layout->mChannelLayoutTag) > 2;
  int speakers = 0;
  for (UInt32 i = 0; i < layout->mNumberChannelDescriptions; i++)
  {
    const AudioChannelLabel label = layout->mChannelDescriptions[i].mChannelLabel;
    speakers += label != kAudioChannelLabel_Unused && label < kAudioChannelLabel_Discrete;
  }
  return speakers > 2;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// A receiver, or another device with speakers of its own: 5.1 goes to it channel by channel, as ever.
// The Mac's own speakers, Apple's displays, Bluetooth and AirPlay are the system's to fill.
static bool speakersOfItsOwn(const QString& mpvDevice)
{
  const auto read = [](AudioObjectID object, AudioObjectPropertySelector selector, auto& value) {
    const AudioObjectPropertyAddress address{selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 size = sizeof value;
    return AudioObjectGetPropertyData(object, &address, 0, nullptr, &size, &value) == noErr;
  };
  AudioObjectID device = kAudioObjectUnknown;
  const qsizetype slash = mpvDevice.indexOf(QLatin1Char('/'));
  if (slash > 0)
  {
    CFStringRef uid = mpvDevice.mid(slash + 1).toCFString();
    const AudioObjectPropertyAddress address{kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal,
                                             kAudioObjectPropertyElementMain};
    UInt32 size = sizeof device;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, sizeof uid, &uid, &size, &device);
    CFRelease(uid);
  }
  else
    read(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice, device);
  if (device == kAudioObjectUnknown)
    return false;

  UInt32 transport = 0;
  read(device, kAudioDevicePropertyTransportType, transport);
  if (transport == kAudioDeviceTransportTypeBuiltIn || transport == kAudioDeviceTransportTypeBluetooth ||
      transport == kAudioDeviceTransportTypeBluetoothLE || transport == kAudioDeviceTransportTypeAirPlay)
    return false;
  CFStringRef maker = nullptr;
  if (transport == kAudioDeviceTransportTypeUSB && read(device, kAudioObjectPropertyManufacturer, maker) && maker)
  {
    const bool apple = QString::fromCFString(maker).startsWith(QLatin1String("Apple"));
    CFRelease(maker);
    if (apple)
      return false;
  }

  const AudioObjectPropertyAddress address{kAudioDevicePropertyPreferredChannelLayout, kAudioObjectPropertyScopeOutput,
                                           kAudioObjectPropertyElementMain};
  UInt32 size = 0;
  if (AudioObjectGetPropertyDataSize(device, &address, 0, nullptr, &size) != noErr || size < sizeof(AudioChannelLayout))
    return false;
  std::vector<AudioChannelLayout> layout(size / sizeof(AudioChannelLayout) + 1);
  return AudioObjectGetPropertyData(device, &address, 0, nullptr, &size, layout.data()) == noErr && namesSurround(layout.data());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// 7.1.4 is for the system to place: no layout of the user's own, no device taken for ourselves,
// no receiver with speakers of its own.
bool PlayerComponent::atmosFits() const
{
  if (speakersOfItsOwn(m_audioDevice))
    return false;
  const auto options = MpvConfigManager::audioOptions();
  return std::all_of(options.begin(), options.end(), [](const auto& option) {
    return (option.key != QLatin1String("audio-channels") || option.value.toString() == QLatin1String("auto")) &&
           (option.key != QLatin1String("audio-exclusive") || !option.value.toBool());
  });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// Of 7.1.4 in a smaller layout mpv drops the two speakers above the back: such a choice during a
// film has it decoded to 5.1 again.
void PlayerComponent::keepAtmosFitting()
{
  if (m_atmosDecoder && m_inPlayback && !atmosFits())
    m_mpv->setPropertyAsync(QStringLiteral("ad-lavc-atmos"), QStringLiteral("no"));
}

#endif
///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setAudioConfiguration()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  QString deviceType = SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "devicetype").toString();

  updateAudioDevice();

  // The audio page decides these options; the managed tail of mpv.conf
  // shows the same values.
  QString passthroughCodecs;
  QVariant layout;
  for (const auto& option : MpvConfigManager::audioOptions())
  {
    m_mpv->setProperty(option.key, option.value);
    if (option.key == QStringLiteral("audio-spdif"))
      passthroughCodecs = option.value.toString();
    else if (option.key == QStringLiteral("audio-channels"))
      layout = option.value;
  }
  m_passthroughCodecs = passthroughCodecs.split(',', Qt::SkipEmptyParts);

#ifdef Q_OS_MAC
  keepAtmosFitting();
#endif

  // if the user has indicated that PCM only works for stereo, and that
  // the receiver supports AC3, set this extra option that allows us to transcode
  // 5.1 audio into a usable format, note that we only support AC3
  // here for now. We might need to add support for DTS transcoding
  // if we see user requests for it.
  //
  bool wasAc3Transcoding = m_doAc3Transcoding;
  m_doAc3Transcoding =
  (deviceType == AUDIO_DEVICE_TYPE_SPDIF &&
   SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "passthrough.ac3").toBool());
  if (m_doAc3Transcoding && !wasAc3Transcoding)
  {
    m_mpv->command( QStringList() << "af" << "add" << "@ac3:lavcac3enc");
  }
  else if (!m_doAc3Transcoding && wasAc3Transcoding)
  {
    m_mpv->command( QStringList() << "af" << "remove" << "@ac3");
  }

  QVariant device = SettingsComponent::Get().value(SETTINGS_SECTION_AUDIO, "device");

  // Make a informational log message.
  QString audioConfig = QString(QString("Audio Config - device: %1, ") +
                                        "channel layout: %2, " +
                                        "passthrough codecs: %3, " +
                                        "ac3 transcoding: %4").arg(device.toString(),
                                                                   layout.toString(),
                                                                   passthroughCodecs.isEmpty() ? "none" : passthroughCodecs,
                                                                   m_doAc3Transcoding ? "yes" : "no");
  qInfo() << qUtf8Printable(audioConfig);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateSubtitleConfiguration()
{
  setSubtitleConfiguration();
  refreshMpvConf();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setSubtitleConfiguration()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  // The subtitles page decides these options; the managed tail of mpv.conf
  // shows the same values.
  for (const auto& option : MpvConfigManager::subtitleOptions())
    m_mpv->setProperty(option.key, option.value);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateVideoAspectSettings()
{
  QVariant mode = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "aspect").toString();
  bool disableScaling = false;
  bool keepAspect = true;
  QString forceAspect = "no";
  double panScan = 0.0;
  if (mode == "custom")
  {
    // in particular, do not restore anything - the intention is not to touch the user's mpv.conf settings, or whatever
    return;
  }
  else if (mode == "zoom")
  {
    panScan = 1.0;
  }
  else if (mode == "force_4_3")
  {
    forceAspect = "4:3";
  }
  else if (mode == "force_16_9")
  {
    forceAspect = "16:9";
  }
  else if (mode == "force_16_9_if_4_3")
  {
    auto aspect = m_decodedVideoParams.value("aspect").toFloat();
    if (fabs(aspect - 4.0/3.0) < 0.1)
      forceAspect = "16:9";
  }
  else if (mode == "stretch")
  {
    keepAspect = false;
  }
  else if (mode == "noscaling")
  {
    disableScaling = true;
  }

  // Decoder notification precedes macvk's window configuration. Keep Cocoa's
  // main thread available while mpv finishes that work.
  m_mpv->setPropertyAsync( "video-unscaled", disableScaling);
  m_mpv->setPropertyAsync( "video-aspect-override", forceAspect);
  m_mpv->setPropertyAsync( "keepaspect", keepAspect);
  m_mpv->setPropertyAsync( "panscan", panScan);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateVideoConfiguration()
{
  setVideoConfiguration();
  applyIccSetting(false);
#ifdef Q_OS_WIN
  // A change of the RTX settings applies at once; other video settings leave
  // a choice made in professional mode alone.
  readRtxSettings(false);
  updateRtx();
#endif
  refreshMpvConf();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setVideoConfiguration()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv)
    return;

  // The video page decides these options; the managed tail of mpv.conf
  // shows the same values. RIFE owns video-sync and hwdec while active.
  for (auto option : MpvConfigManager::videoOptions())
  {
#ifdef Q_OS_WIN
    if (m_displaySyncUnreliable && option.key == QStringLiteral("video-sync"))
    {
      // Choosing another mode is the user's call to try display sync again.
      if (option.value.toString() != m_displaySyncFallbackSetting)
      {
        m_displaySyncUnreliable = false;
        m_displaySyncDrift.reset();
        m_mpv->setPropertyAsync("user-data/tigerest/display-sync-fallback", false);
      }
      else
        option.value = QStringLiteral("audio");
    }
#endif
#ifdef Q_OS_MAC
    if (m_nativeOwnsHwdec && option.key == QStringLiteral("hwdec"))
    {
      // Native interpolation keeps zero-copy frames for the playing item and
      // restores this value when it ends; software decoding applies at once.
      m_nativeSavedHwdec = option.value.toString();
      if (native::hardwareDecoding(m_nativeSavedHwdec).isEmpty())
      {
        m_nativeOwnsHwdec = false;
        m_mpv->setProperty(option.key, option.value);
      }
      continue;
    }
#endif
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
    if (m_rife && option.key == QStringLiteral("video-sync"))
    {
      m_rife->configureVideoSync(option.value.toString());
      continue;
    }
    if (m_rife && option.key == QStringLiteral("hwdec"))
    {
      m_rife->configureHardwareDecoding(option.value.toString());
      continue;
    }
#endif
    m_mpv->setProperty(option.key, option.value);
  }

#ifndef TARGET_RPI
  double displayFps = DisplayComponent::Get().currentRefreshRate();
#ifdef Q_OS_WIN
  // DEVMODE has whole hertz only (59 for 59.94, 60 for 59.997). Until mpv
  // trusts its own vsync estimate, display-resample bends audio by that error.
  if (m_window)
  {
    const double exact = WindowsHdr::forWindow(m_window->winId()).refreshRate;
    if (exact > 0 && std::abs(exact - displayFps) < 1)
      displayFps = exact;
  }
#endif
  m_mpv->setProperty( "display-fps-override", displayFps);
#endif

  setAudioDelay(m_playbackAudioDelay);

  updateVideoAspectSettings();
}


///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setMpvPreset()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) return;
  const QString profile = MpvConfigManager::startupProfile(MpvConfigManager::readConfig().user);
  // Settings changes unrelated to the preset must not re-run the profile.
  if (!profile.isEmpty() && profile != m_appliedProfile)
    applyQualityProfile(profile, false);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// The options the steps of a profile set, those of mpv's own profiles in it too.
QSet<QString> PlayerComponent::profileKeys(const QList<MpvConf::ProfileStep>& steps)
{
  // First asked for while the player is set up, before there is a picture to wait for.
  if (m_mpvProfiles.isEmpty())
    for (const QVariant& entry : m_mpv->getProperty("profile-list").toList())
      m_mpvProfiles.insert(entry.toMap().value("name").toString(), entry.toMap().value("options").toList());
  const MpvConf::Rules& rules = MpvConfigManager::rules();
  QSet<QString> keys;
  const std::function<void(const QString&, int)> add = [&](const QString& name, int depth) {
    for (const QVariant& entry : m_mpvProfiles.value(name))
    {
      const QString key = entry.toMap().value("key").toString();
      if (key != QStringLiteral("profile"))
        keys.insert(rules.baseKey(key));
      else if (depth < 8)
        add(entry.toMap().value("value").toString(), depth + 1);
    }
  };
  for (const MpvConf::ProfileStep& step : steps)
    if (step.builtin)
      add(step.value, 0);
    else
      keys.insert(rules.baseKey(step.key));
  return keys;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::applyQualityProfile(const QString& profile, bool announce)
{
  if (!m_mpv)
    return false;
  const QList<MpvConf::Line> lines = MpvConf::parse(MpvConfigManager::readConfig().user);
  QString error;
  const QList<MpvConf::ProfileStep> steps = MpvConf::resolveProfile(lines, profile, &error);
  QString title = profile;
  for (const MpvConf::ProfileInfo& info : MpvConf::profiles(lines))
    if (info.name == profile && !info.description.isEmpty())
      title = info.description;
  if (!error.isEmpty())
  {
    qWarning() << "Unable to apply MPV profile" << profile << error;
    if (announce)
      m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), QStringLiteral("滤镜切换失败: %1").arg(error),
                                      QStringLiteral("3200")});
    return false;
  }

  // The profile comes from the current mpv.conf, so edits made in the
  // settings page apply without restarting. List-valued options accumulate
  // across runtime switches; start from an empty shader list.
  // While paused, every option makes the VO redraw and recompile its shaders
  // (up to ~0.6 s each), so nothing here waits for mpv on the GUI thread.
  const uint32_t batch = ++m_profileBatchSerial;
  m_profileApplications.insert(batch, {title, announce, MpvConf::shaderCount(steps), {}});
  const auto request = [&](const QString& key) {
    const uint64_t reply = ProfileReply | (++m_profileRequestSerial & 0xffffff);
    m_profileRequests.insert(reply, {batch, key, false});
    return reply;
  };
  // Whether mpv reads the display's ICC profile is the client's decision
  // (applyIccSetting): a profile applied during playback turned it back on
  // where Windows HDR had it off, until the next item. Advanced overrides
  // leave it to mpv.conf.
  const MpvConf::Rules& rules = MpvConfigManager::rules();
  const bool ownIcc = !SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "advancedProfileOverrides").toBool();
  const auto clientOwned = [&](const QString& key) { return ownIcc && rules.baseKey(key) == QStringLiteral("icc-profile-auto"); };

  // The player's own page stands aside meanwhile (TigerestStage.lua): what it
  // read on the way would be half of one profile and half of the other.
  m_mpv->setPropertyAsync("user-data/profile_menu/switching", true);

  // Options the profile in use sets and this one does not go back to the
  // global value of mpv.conf, or to mpv's own default: a saturation saved in
  // one profile must not follow the viewer into the next. The default arrives
  // after this profile is in place, so an option of mpv's own high-quality
  // profile counts as set by whoever names that, and an answer that is still
  // on its way for the profile before must not write over this one.
  const QSet<QString> staying = profileKeys(steps);
  m_profileResets.removeIf([&](QHash<uint64_t, QString>::iterator reset) { return staying.contains(reset.value()); });
  if (!m_appliedProfile.isEmpty() && m_appliedProfile != profile)
  {
    const QSet<QString> leaving = profileKeys(MpvConf::resolveProfile(lines, m_appliedProfile));
    for (const QString& key : leaving - staying)
    {
      if (key == QStringLiteral("glsl-shaders") || key == QStringLiteral("script-opts") || key == QStringLiteral("profile-desc") ||
          MpvConf::isFilterKey(key) || clientOwned(key))
        continue;
      const MpvConf::ResolvedValue global = MpvConf::resolveValue(lines, QStringLiteral("default"), key);
      if (global.found)
      {
        requestMpvConfOption(key, global.value, 0);
        continue;
      }
      const uint64_t reply = ProfileResetReply | (++m_profileRequestSerial & 0xffffff);
      m_profileResets.insert(reply, key);
      if (mpv_get_property_async(m_mpv->mpv(), reply, QStringLiteral("option-info/%1/default-value").arg(key).toUtf8().constData(),
                                 MPV_FORMAT_NODE) < 0)
        m_profileResets.remove(reply);
    }
  }
  const uint64_t clear = request(QString());
  if (m_mpv->commandAsync(QStringList() << "change-list" << "glsl-shaders" << "clr" << "", int(clear)) < 0)
    m_profileRequests.remove(clear);
  for (const MpvConf::ProfileStep& step : steps)
  {
    if (!step.builtin && clientOwned(step.key))
      continue;
    const uint64_t reply = request(step.key);
    if (requestMpvConfOption(step.builtin ? QStringLiteral("profile") : step.key, step.value, reply) < 0)
    {
      m_profileRequests.remove(reply);
      m_profileApplications[batch].failed << step.key;
    }
  }
  const uint64_t count = request(QString());
  m_profileRequests[count].shaderCount = true;
  if (mpv_get_property_async(m_mpv->mpv(), count, "glsl-shaders", MPV_FORMAT_NODE) < 0)
  {
    m_profileRequests.remove(count);
    m_profileApplications.remove(batch);
  }
  m_appliedProfile = profile;
  m_mpv->setPropertyAsync("user-data/profile_menu/current", profile);
  m_mpv->setPropertyAsync("user-data/profile_menu/switching", false);

  // Switching in the player (uosc menu, Alt+1..3) also moves the settings
  // page's preset, so the page always edits the profile that is playing.
  const QString preset = MpvConfigManager::presetForProfile(profile);
  if (SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "shaderPreset").toString() != preset)
    SettingsComponent::Get().setValue(SETTINGS_SECTION_MPV, "shaderPreset", preset);
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::handleProfileReply(const mpv_event* event)
{
  const auto found = m_profileRequests.constFind(event->reply_userdata);
  if (found == m_profileRequests.cend())
    return;
  const ProfileRequest request = *found;
  m_profileRequests.erase(found);
  const auto application = m_profileApplications.find(request.batch);
  if (application == m_profileApplications.end())
    return;
  if (!request.shaderCount)
  {
    if (event->error < 0 && !request.key.isEmpty())
      application->failed << request.key;
    return;
  }

  // Every option of the batch has answered before its shader count.
  int actual = 0;
  const auto* property = static_cast<const mpv_event_property*>(event->data);
  if (event->error >= 0 && property && property->format == MPV_FORMAT_NODE && property->data)
    for (const QVariant& shader : mpv::qt::node_to_variant(static_cast<const mpv_node*>(property->data)).toList())
      if (!shader.toString().trimmed().isEmpty())
        ++actual;
  const ProfileApplication done = *application;
  m_profileApplications.erase(application);
  if (!done.failed.isEmpty())
    qWarning() << "MPV profile" << done.title << "options were rejected:" << done.failed;
  if (done.announce)
  {
    const bool ok = actual == done.expectedShaders;
    const QString message = ok
        ? QStringLiteral("已切换滤镜: %1（%2 个 shader）").arg(done.title).arg(actual)
        : QStringLiteral("滤镜切换失败: %1（预期 %2，实际 %3 个 shader）").arg(done.title).arg(done.expectedShaders).arg(actual);
    m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), message,
                                    ok ? QStringLiteral("2400") : QStringLiteral("3200")});
  }
  return;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
namespace {
// One mpv.conf option as an mpv request: a command, or a property write when
// the command is empty.
struct MpvConfRequest {
  QStringList command;
  QString property;
  QString value;
};

// On Windows mpv's own cursor-autohide stays off and the client follows the
// value, so an edit goes to the client.
QString mpvConfProperty(const QString& option)
{
#ifdef Q_OS_WIN
  if (option == QStringLiteral("cursor-autohide"))
    return QStringLiteral("user-data/tigerest/cursor-autohide");
#endif
  return option;
}

MpvConfRequest mpvConfRequest(const QString& key, const QString& value)
{
  static const QStringList listSuffixes = {
    QStringLiteral("-append"), QStringLiteral("-add"), QStringLiteral("-pre"), QStringLiteral("-set"),
    QStringLiteral("-clr"), QStringLiteral("-remove"), QStringLiteral("-del"), QStringLiteral("-toggle")};
  if (key == QStringLiteral("profile"))
    return {QStringList() << "apply-profile" << value, {}, {}};
  if (key == QStringLiteral("glsl-shader"))
    return {QStringList() << "change-list" << "glsl-shaders" << "append" << value, {}, {}};
  // Written as a property an empty value is a list of one shader without a name.
  if (key == QStringLiteral("glsl-shaders") && value.isEmpty())
    return {QStringList() << "change-list" << "glsl-shaders" << "clr" << "", {}, {}};
  const QString base = MpvConfigManager::rules().baseKey(key);
  if (base != key)
  {
    if (key == QStringLiteral("no-") + base)
      return {{}, mpvConfProperty(base), QStringLiteral("no")};
    for (const QString& suffix : listSuffixes)
      if (key == base + suffix)
        return {QStringList() << "change-list" << base << suffix.mid(1) << value, {}, {}};
  }
  return {{}, mpvConfProperty(key), value};
}
}

bool PlayerComponent::applyMpvConfOption(const QString& key, const QString& value)
{
  const MpvConfRequest request = mpvConfRequest(key, value);
  if (!request.command.isEmpty())
    return m_mpv->command(request.command).metaType() != QMetaType::fromType<ErrorReturn>();
  return m_mpv->setProperty(request.property, request.value) >= 0;
}

int PlayerComponent::requestMpvConfOption(const QString& key, const QString& value, uint64_t reply)
{
  const MpvConfRequest request = mpvConfRequest(key, value);
  if (!request.command.isEmpty())
    return m_mpv->commandAsync(request.command, int(reply));
  return m_mpv->setPropertyAsync(request.property, request.value, int(reply));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::resetMpvConfOption(const QString& key, const QList<MpvConf::Line>& lines)
{
  const QString base = MpvConfigManager::rules().baseKey(key);
  const MpvConf::ResolvedValue global = MpvConf::resolveValue(lines, QStringLiteral("default"), base);
  if (global.found)
  {
    applyMpvConfOption(base, global.value);
    return;
  }
  const QVariant fallback = m_mpv->getProperty(QStringLiteral("option-info/%1/default-value").arg(base));
  if (fallback.isValid() && fallback.metaType() != QMetaType::fromType<ErrorReturn>())
    m_mpv->setProperty(mpvConfProperty(base), fallback);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::applyUserConfLive(const QString& previous, const QString& current)
{
  if (!m_mpv || previous == current)
    return;
  const QList<MpvConf::Line> oldLines = MpvConf::parse(previous);
  const QList<MpvConf::Line> newLines = MpvConf::parse(current);
  const MpvConf::Rules& rules = MpvConfigManager::rules();
  const auto globals = [&rules](const QList<MpvConf::Line>& lines) {
    QMap<QString, QString> values;
    for (const MpvConf::Line& line : lines)
    {
      if (line.kind != MpvConf::Line::Option || line.section != QStringLiteral("default"))
        continue;
      const QString base = rules.baseKey(line.key);
      const bool listOperation = base != line.key && !line.key.startsWith(QStringLiteral("no-"));
      if (MpvConf::isFilterKey(base) || base == QStringLiteral("glsl-shaders") || listOperation)
        continue;
      values.insert(line.key, line.hasValue ? line.value : QStringLiteral("yes"));
    }
    return values;
  };

  // Global options: set what changed, reset what was removed.
  const QMap<QString, QString> before = globals(oldLines);
  const QMap<QString, QString> after = globals(newLines);
  for (auto it = after.begin(); it != after.end(); ++it)
    if (!before.contains(it.key()) || before.value(it.key()) != it.value())
      applyMpvConfOption(it.key(), it.value());
  for (auto it = before.begin(); it != before.end(); ++it)
    if (!after.contains(it.key()))
      resetMpvConfOption(it.key(), newLines);

  // User filters: rebuild the @user- entries at the front of the chain, so
  // they stay ahead of @tigerest-rife and SVP.
  QStringList filters;
  for (const MpvConf::Line& line : newLines)
    if (line.kind == MpvConf::Line::Option && line.section == QStringLiteral("default") &&
        MpvConf::isFilterKey(rules.baseKey(line.key)) && !line.key.endsWith(QStringLiteral("-remove")))
      for (const MpvConf::FilterEntry& filter : MpvConf::parseFilters(line.value))
        filters << filter.text;
  for (const QVariant& entry : m_mpv->getProperty("vf").toList())
  {
    const QString label = entry.toMap().value(QStringLiteral("label")).toString();
    if (label.startsWith(QStringLiteral("user-")))
      m_mpv->command(QStringList() << "vf" << "remove" << QStringLiteral("@") + label);
  }
  for (auto it = filters.crbegin(); it != filters.crend(); ++it)
    m_mpv->command(QStringList() << "change-list" << "vf" << "pre" << *it);

  // The active profile: options it no longer sets fall back to the global
  // value, then the profile runs again from the new text.
  if (!m_appliedProfile.isEmpty())
  {
    QSet<QString> previousKeys;
    for (const MpvConf::ProfileStep& step : MpvConf::resolveProfile(oldLines, m_appliedProfile))
      if (!step.builtin)
        previousKeys.insert(rules.baseKey(step.key));
    QSet<QString> currentKeys;
    for (const MpvConf::ProfileStep& step : MpvConf::resolveProfile(newLines, m_appliedProfile))
      if (!step.builtin)
        currentKeys.insert(rules.baseKey(step.key));
    for (const QString& key : previousKeys - currentKeys)
      if (key != QStringLiteral("glsl-shaders"))
        resetMpvConfOption(key, newLines);
    bool exists = false;
    for (const MpvConf::ProfileInfo& info : MpvConf::profiles(newLines))
      exists = exists || info.name == m_appliedProfile;
    applyQualityProfile(exists ? m_appliedProfile : QStringLiteral("tigerest-default"), false);
  }
  ensureScreenshotDirectory();
  publishProfileMenu();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::logAudioVideoSync()
{
  // print-text runs inside mpv and writes to the log, so nothing waits on the core.
  m_mpv->commandAsync(QStringList{
      QStringLiteral("expand-properties"), QStringLiteral("print-text"),
      QStringLiteral("A/V sync: avsync=${avsync} total-change=${total-avsync-change} "
                     "audio-pts=${=audio-pts} time-pos=${=time-pos} speed=${speed} "
                     "display-fps=${display-fps} estimated-display-fps=${estimated-display-fps} "
                     "vsync-ratio=${vsync-ratio} vsync-jitter=${vsync-jitter} "
                     "video-correction=${video-speed-correction} audio-correction=${audio-speed-correction} "
                     "mistimed=${mistimed-frame-count} delayed=${vo-delayed-frame-count} "
                     "dropped=${frame-drop-count} decoder-dropped=${decoder-frame-drop-count}")});
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::ensureScreenshotDirectory()
{
  // Without a directory mpv writes to the working directory. That is the
  // program folder, which an installed client cannot write to. mpv creates
  // the folder on the first screenshot; a path in mpv.conf takes precedence.
  if (!m_mpv->getProperty("screenshot-dir").toString().isEmpty())
    return;
  const QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
  if (!pictures.isEmpty())
    m_mpv->setProperty("screenshot-dir", QDir(pictures).filePath(QStringLiteral("Tigerest Theater")));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::refreshMpvConf()
{
  const QString before = MpvConfigManager::readConfig().user;
  const MpvConfigManager::WriteResult result = MpvConfigManager::refresh();
  if (!result.ok)
    return;
  applyUserConfLive(before, result.user);
  if (!result.suspended.isEmpty())
    emit mpvConfMessage(QStringLiteral("RIFE 已开启：你在 mpv.conf 里写的 %1 行冲突配置已暂停执行，关闭 RIFE 后自动恢复。")
                            .arg(result.suspended.size()));
  if (!result.restored.isEmpty())
    emit mpvConfMessage(QStringLiteral("RIFE 已关闭：mpv.conf 里暂停的 %1 行配置已恢复执行。").arg(result.restored.size()));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::publishProfileMenu()
{
  if (!m_mpv)
    return;
  const QList<MpvConf::Line> lines = MpvConf::parse(MpvConfigManager::readConfig().user);
  QVariantList items;
  for (const MpvConf::ProfileInfo& info : MpvConf::profiles(lines))
  {
    // The shared base is an inheritance helper, not a choice.
    if (info.name == QStringLiteral("tigerest-quality-base"))
      continue;
    const int shaders = MpvConf::shaderCount(MpvConf::resolveProfile(lines, info.name));
    items << QVariantMap{{QStringLiteral("profile"), info.name},
                         {QStringLiteral("title"), info.description.isEmpty() ? info.name : info.description},
                         {QStringLiteral("hint"), QStringLiteral("%1 个着色器").arg(shaders)}};
  }
  m_mpv->setProperty("user-data/profile_menu/profiles",
                     QString::fromUtf8(QJsonDocument::fromVariant(items).toJson(QJsonDocument::Compact)));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::storeMpvOptionTable()
{
  if (!m_mpv)
    return;
  const QString version = m_mpv->getProperty("mpv-version").toString();
  if (version.isEmpty() || MpvConfigManager::cachedOptionTableVersion() == version)
    return;
  // Reading option-info of a renamed option logs a deprecation warning for
  // each alias; keep those out of the user's log during the scan.
  m_mpv->setProperty("msg-level", "all=v,cplayer=error");
  const auto restoreLog = qScopeGuard([this] { m_mpv->setProperty("msg-level", "all=v"); });
  QJsonObject options;
  for (const QString& name : m_mpv->getProperty("options").toStringList())
  {
    const QVariantMap info = m_mpv->getProperty(QStringLiteral("option-info/%1").arg(name)).toMap();
    QJsonObject entry{{QStringLiteral("type"), info.value(QStringLiteral("type")).toString()}};
    for (const char* fieldName : {"choices", "min", "max"})
    {
      const QString field = QString::fromLatin1(fieldName);
      if (info.contains(field))
        entry.insert(field, QJsonValue::fromVariant(info.value(field)));
    }
    options.insert(name, entry);
  }
  MpvConfigManager::storeOptionTable(QJsonObject{{QStringLiteral("mpvVersion"), version},
                                                 {QStringLiteral("options"), options}});
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::mpvConfState()
{
  QString profile = m_appliedProfile;
  if (profile.isEmpty())
    profile = MpvConfigManager::profileName(SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "shaderPreset").toString());
  return MpvConfEditor::state(profile);
}

QVariantMap PlayerComponent::mpvConfAnalyze(const QString& user, const QString& section)
{
  return MpvConfEditor::analyze(user, section);
}

QVariantMap PlayerComponent::mpvConfEdit(const QString& user, const QVariantMap& operation)
{
  return MpvConfEditor::edit(user, operation);
}

QVariantMap PlayerComponent::mpvConfPaste(const QString& text)
{
  return MpvConfEditor::paste(text);
}

QVariantMap PlayerComponent::mpvConfSave(const QString& user, bool force)
{
  const QString section = m_appliedProfile.isEmpty() ? QStringLiteral("tigerest-default") : m_appliedProfile;
  const QVariantMap analysis = MpvConfEditor::analyze(user, section);
  if (!force && analysis.value(QStringLiteral("errors")).toInt() > 0)
    return {{QStringLiteral("saved"), false}, {QStringLiteral("analysis"), analysis}};
  const QString before = MpvConfigManager::readConfig().user;
  const MpvConfigManager::WriteResult result = MpvConfigManager::saveUser(user);
  if (result.ok)
    applyUserConfLive(before, result.user);
  return {{QStringLiteral("saved"), result.ok},
          {QStringLiteral("user"), result.user},
          {QStringLiteral("suspended"), result.suspended.size()},
          {QStringLiteral("ignored"), result.ignored.size()},
          {QStringLiteral("analysis"), MpvConfEditor::analyze(result.user, section)}};
}

QVariantMap PlayerComponent::mpvConfRestoreDefault()
{
  const QString before = MpvConfigManager::readConfig().user;
  const MpvConfigManager::WriteResult result = MpvConfigManager::restoreDefault();
  if (result.ok)
    applyUserConfLive(before, result.user);
  return mpvConfState();
}

void PlayerComponent::mpvConfAcknowledgeDefault()
{
  MpvConfigManager::acknowledgeDefaultUpdate();
}

bool PlayerComponent::mpvConfOpenShaderFolder()
{
  QDir().mkpath(MpvConfigManager::userShaderDir());
  return QDesktopServices::openUrl(QUrl::fromLocalFile(MpvConfigManager::userShaderDir()));
}

// Where mpv looks for fonts beside those the system has (~~/fonts), for subtitles as for its own text.
bool PlayerComponent::mpvConfOpenFontFolder()
{
  const QString folder = QDir(MpvConfigManager::activeConfigDir()).filePath(QStringLiteral("fonts"));
  return QDir().mkpath(folder) && QDesktopServices::openUrl(QUrl::fromLocalFile(folder));
}

bool PlayerComponent::mpvConfCopyText(const QString& text)
{
  QClipboard* clipboard = QGuiApplication::clipboard();
  if (!clipboard)
    return false;
  clipboard->setText(text);
  return clipboard->text() == text;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateMpvConfiguration()
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  setMpvPreset();
  refreshMpvConf();
  emit SystemComponent::Get().settingsMessage(
    "MPV",
    "画质档位已应用；uosc、弹幕与控制台开关将在重启后生效");
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::updateConfiguration()
{
  setAudioConfiguration();
  setVideoConfiguration();
  setSubtitleConfiguration();
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::runMpvCommand(const QString& command)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return false;
#endif
  if (!m_mpv)
    return false;
  QByteArray cmdUtf8 = command.toUtf8();
  return mpv_command_string(m_mpv->mpv(), cmdUtf8.data()) >= 0;
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::userCommand(QString command)
{
  static const bool allowed = qEnvironmentVariableIsSet("TIGEREST_MPV_TEST_COMMANDS");
  if (!allowed)
  {
    qWarning() << "A page asked for a raw mpv command; those are for automated tests only";
    return false;
  }
  return runMpvCommand(command);
}

/////////////////////////////////////////////////////////////////////////////////////////
// Emby's page asks "are you still watching" after four hours without input, and stops a minute later. The video covers
// that question and takes every input itself, so the page is told of it, once a minute at most. "unknown" is what the
// web players of Emby and Jellyfin send themselves for any input.
void PlayerComponent::viewerThere()
{
  if (!m_inPlayback || (m_viewerTold.isValid() && m_viewerTold.elapsed() < 60000)) return;
  m_viewerTold.start();
  InputComponent::Get().sendAction(QStringLiteral("unknown"));
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::showOsdText(const QString& text, int durationMs)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return false;
#endif
  if (!m_mpv)
    return false;
  // An argument list, not a command line: the text is never read as more commands. Not waited
  // for: the page takes its notice back while playback ends, when on a Mac mpv's core waits for
  // the VO, which waits for this main thread to close the window. Both then hung for good.
  m_mpv->commandAsync(QStringList{QStringLiteral("show-text"), text.left(500), QString::number(qBound(0, durationMs, 60000))});
  return true;
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::addDroppedFiles(const QStringList& subtitles, const QStringList& danmaku)
{
  for (const QString& file : subtitles)
    if (m_mpv)
      m_mpv->commandAsync(QStringList{QStringLiteral("sub-add"), file});
  for (const QString& file : danmaku)
    danmakuMessage({QStringLiteral("add-source-event"), file});
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::danmakuMessage(const QStringList& words)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return false;
#endif
  if (!m_mpv || words.isEmpty() || words.size() > 8)
    return false;
  QStringList command{"script-message-to", "uosc_danmaku"};
  for (const QString& word : words)
    command << word.left(4096);
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput) { m_mpv->commandAsync(command); return true; } // see setNativePause
#endif
  const auto result = m_mpv->command(command);
  return result.metaType() != QMetaType::fromType<ErrorReturn>();
}

/////////////////////////////////////////////////////////////////////////////////////////
static QString get_mpv_osd(mpv_handle *ctx, const QString& property)
{
  char *s = mpv_get_property_osd_string(ctx, property.toUtf8().data());
  if (!s)
    return "-";
  QString r = QString::fromUtf8(s);
  mpv_free(s);
  if (r.size() > 400)
    r = r.mid(0, 400) + "...";
  Log::CensorAuthTokens(r);
  return r;
}

#define MPV_PROPERTY(p) get_mpv_osd(m_mpv->mpv(), p)
#define MPV_PROPERTY_BOOL(p) (m_mpv->getProperty(p).toBool())

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::appendAudioFormat(QTextStream& info, const QString& property) const
{
  // Guess if it's a passthrough format. Don't show the channel layout in this
  // case, because it's confusing.
  QString audioFormat = MPV_PROPERTY(property + "/format");
  if (audioFormat.startsWith("spdif-"))
  {
    info << "passthrough (" << audioFormat.mid(6) << ")";
  }
  else
  {
    QString hr = MPV_PROPERTY(property + "/hr-channels");
    QString full = MPV_PROPERTY(property + "/channels");
    info << hr;
    if (hr != full)
      info << " (" << full << ")";
  }
}

/////////////////////////////////////////////////////////////////////////////////////////
QString PlayerComponent::videoInformation() const
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return {};
#endif
  QString infoStr;
  QTextStream info(&infoStr);

  // check if video is playing
  if (m_mpv->getProperty( "idle-active").toBool())
    return "";

  info << "File:\n";
  info << "URL: " << MPV_PROPERTY("path") << "\n";
  info << "Container: " << MPV_PROPERTY("file-format") << "\n";
  info << "Native seeking: " << ((MPV_PROPERTY_BOOL("seekable") &&
                                  !MPV_PROPERTY_BOOL("partially-seekable"))
                                 ? "yes" : "no") << "\n";
  info << "\n";
  info << "Video:\n";
#if defined(Q_OS_MAC) || defined(Q_OS_WIN)
  if(m_rife)info << m_rife->status() << "\n";
#endif
  info << "Codec: " << MPV_PROPERTY("video-codec") << "\n";
  info << "Size: " << MPV_PROPERTY("video-params/dw") << "x"
                   << MPV_PROPERTY("video-params/dh") << "\n";
  info << "FPS (container): " << MPV_PROPERTY("container-fps") << "\n";
  info << "FPS (filters): " << MPV_PROPERTY("estimated-vf-fps") << "\n";
  info << "Aspect: " << MPV_PROPERTY("video-params/aspect") << "\n";
  info << "Bitrate: " << MPV_PROPERTY("video-bitrate") << "\n";
  double displayFps = DisplayComponent::Get().currentRefreshRate();
  info << "Display FPS: " << MPV_PROPERTY("override-display-fps")
                          << " (" << displayFps << ")" << "\n";
  info << "Hardware Decoding: " << MPV_PROPERTY("hwdec-current")
                                << " (" << MPV_PROPERTY("hwdec-interop") << ")\n";
  info << "\n";
  info << "Audio:\n";
  info << "Codec: " << MPV_PROPERTY("audio-codec") << "\n";
  info << "Bitrate: " << MPV_PROPERTY("audio-bitrate") << "\n";
  info << "Channels: ";
  appendAudioFormat(info, "audio-params");
  info << " -> ";
  appendAudioFormat(info, "audio-out-params");
  info << "\n";
  info << "Output driver: " << MPV_PROPERTY("current-ao") << "\n";
  info << "\n";
  info << "Performance:\n";
  info << "A/V: " << MPV_PROPERTY("avsync") << "\n";
  info << "Dropped frames: " << MPV_PROPERTY("vo-drop-frame-count") << "\n";
  bool dispSync = MPV_PROPERTY_BOOL("display-sync-active");
  info << "Display Sync: ";
  if (!dispSync)
  {
     info << "no\n";
  }
  else
  {
    info << "yes (ratio " << MPV_PROPERTY("vsync-ratio") << ")\n";
    info << "Mistimed frames: " << MPV_PROPERTY("mistimed-frame-count")
                                << "/" << MPV_PROPERTY("vo-delayed-frame-count") << "\n";
    info << "Measured FPS: " << MPV_PROPERTY("estimated-display-fps")
                             << " (" << MPV_PROPERTY("vsync-jitter") << ")\n";
    info << "V. speed corr.: " << MPV_PROPERTY("video-speed-correction") << "\n";
    info << "A. speed corr.: " << MPV_PROPERTY("audio-speed-correction") << "\n";
  }
  info << "\n";
  info << "Cache:\n";
  info << "Seconds: " << MPV_PROPERTY("demuxer-cache-duration") << "\n";
  info << "Extra readahead: " << MPV_PROPERTY("cache-used") << "\n";
  info << "Buffering: " << MPV_PROPERTY("cache-buffering-state") << "\n";
  info << "Speed: " << MPV_PROPERTY("cache-speed") << "\n";
  info << "\n";
  info << "Misc:\n";
  info << "Time: " << MPV_PROPERTY("playback-time") << " / "
                   << MPV_PROPERTY("duration")
                   << " (" << MPV_PROPERTY("percent-pos") << "%)\n";
  info << "State: " << (MPV_PROPERTY_BOOL("pause") ? "paused " : "")
                    << (MPV_PROPERTY_BOOL("paused-for-cache") ? "buffering " : "")
                    << (MPV_PROPERTY_BOOL("core-idle") ? "waiting " : "playing ")
                    << (MPV_PROPERTY_BOOL("seeking") ? "seeking " : "")
                    << "\n";

  info.flush();
  return infoStr;
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setWebPlaylist(const QVariantList& playlist, const QString& currentItemId)
{
  m_webPlaylist = playlist;
  m_currentWebPlaylistItemId = currentItemId;
  if (m_mpv)
  {
    QJsonArray items;
    for (const auto& entry : playlist)
    {
      const auto item = entry.toMap();
      if (item.value(QStringLiteral("PlaylistItemId")).toString().isEmpty())
        continue;
      QJsonObject lean;
      // UOSC needs names and queue identities, never stream URLs or paths.
      for (const auto& key : {QStringLiteral("PlaylistItemId"), QStringLiteral("Id"),
                             QStringLiteral("Name"), QStringLiteral("IndexNumber"),
                             QStringLiteral("ParentIndexNumber")})
      {
        if (item.contains(key))
          lean.insert(key, QJsonValue::fromVariant(item.value(key)));
      }
      items.append(lean);
    }
    const QJsonObject data{{QStringLiteral("currentItemId"), currentItemId},
                           {QStringLiteral("items"), items}};
    // Queue updates can arrive while the macOS native VO is tearing down.
    // Publish asynchronously so the Qt UI never waits for that transition.
    m_mpv->setPropertyAsync("user-data/tigerest/web-playlist",
                            QString::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact)));
  }
  publishPlaylistDetails();
  emit webPlaylistChanged(playlist, currentItemId);
}

/////////////////////////////////////////////////////////////////////////////////////////
static void prepareServerRequest(QNetworkRequest& request)
{
  raceAddressFamilies(request);
  request.setRawHeader("User-Agent", SystemComponent::Get().getUserAgent().toUtf8());
  request.setSslConfiguration(SystemComponent::Get().getSSLConfiguration());
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setSeekPreviews(const QString& address)
{
  if (!m_seekPreviews)
  {
    if (address.isEmpty())
      return;
    m_seekPreviews = new SeekPreviews(ProfileManager::activeProfile().cacheDir("stills"), prepareServerRequest, this);
    m_seekPreviews->setIgnoreTlsErrors([]() { return SettingsComponent::Get().ignoreSSLErrors(); });
    connect(m_seekPreviews, &SeekPreviews::changed, this, [this](const QJsonObject& state) {
      // A deferred load sets it again, as it does the intro marker.
      m_seekPicture = state.isEmpty() ? QString() : QString::fromUtf8(QJsonDocument(state).toJson(QJsonDocument::Compact));
      if (m_mpv)
        m_mpv->setPropertyAsync("user-data/tigerest/seek-picture", m_seekPicture);
    });
  }
  m_seekPreviews->setSource(address);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setPlaylistDetails(const QVariantMap& details)
{
  m_playlistDetails = details;
  if (!m_mpv)
    return;
  QJsonObject items;
  const auto given = details.value(QStringLiteral("items")).toMap();
  for (auto entry = given.cbegin(); entry != given.cend(); ++entry)
  {
    const auto item = entry.value().toMap();
    QJsonObject lean;
    // As for the queue: no addresses.
    for (const auto& key : {QStringLiteral("plot"), QStringLiteral("minutes"), QStringLiteral("played"), QStringLiteral("date")})
    {
      if (item.contains(key))
        lean.insert(key, QJsonValue::fromVariant(item.value(key)));
    }
    items.insert(entry.key(), lean);
  }
  const QJsonObject data{{QStringLiteral("series"), details.value(QStringLiteral("series")).toString()},
                         {QStringLiteral("offer_next"), details.value(QStringLiteral("offerNext")).toBool()},
                         {QStringLiteral("auto_next"), details.value(QStringLiteral("autoNext"), true).toBool()},
                         {QStringLiteral("items"), items}};
  m_mpv->setPropertyAsync("user-data/tigerest/episodes",
                          QString::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact)));
  publishPlaylistDetails();
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::publishPlaylistDetails()
{
  if (m_webPlaylist.isEmpty() || m_playlistDetails.isEmpty())
  {
    if (m_episodeStills)
      m_episodeStills->clear();
    return;
  }
  if (!m_episodeStills)
  {
    m_episodeStills = new EpisodeStills(ProfileManager::activeProfile().cacheDir("stills"), prepareServerRequest, this);
    m_episodeStills->setIgnoreTlsErrors([]() { return SettingsComponent::Get().ignoreSSLErrors(); });
    connect(m_episodeStills, &EpisodeStills::ready, this, [this](const QJsonObject& stills) {
      if (m_mpv)
        m_mpv->setPropertyAsync("user-data/tigerest/stills",
                                QString::fromUtf8(QJsonDocument(stills).toJson(QJsonDocument::Compact)));
    });
  }
  const auto details = m_playlistDetails.value(QStringLiteral("items")).toMap();
  QVector<EpisodeStills::Picture> pictures;
  int current = -1;
  for (const auto& entry : std::as_const(m_webPlaylist))
  {
    const QString id = entry.toMap().value(QStringLiteral("PlaylistItemId")).toString();
    if (id.isEmpty())
      continue;
    if (id == m_currentWebPlaylistItemId)
      current = int(pictures.size());
    const auto detail = details.value(id).toMap();
    pictures.append({id, detail.value(QStringLiteral("picture")).toString(), detail.value(QStringLiteral("large")).toString()});
  }
  m_episodeStills->setPictures(pictures, current);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setRoomTimeline(bool active)
{
  if (m_roomTimeline == active)
    return;
  m_roomTimeline = active;
  qInfo() << "Watch-together room timeline:" << active;
  // UOSC's timeline pauses while it is held and plays again on release. In
  // a room that reached the others as a pause and a play around the seek;
  // the sync stops the player for a seek itself.
  if (m_mpv)
    m_mpv->setPropertyAsync("user-data/tigerest/room-timeline", active);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setIntroSkip(const QVariantMap& intro)
{
  if (!m_mpv)
    return;
  bool hasStart = false, hasEnd = false;
  const double start = intro.value(QStringLiteral("start")).toDouble(&hasStart);
  const double end = intro.value(QStringLiteral("end")).toDouble(&hasEnd);
  m_introSkip.clear();
  if (hasStart && hasEnd && std::isfinite(start) && std::isfinite(end) && start >= 0 && end > start)
  {
    const QJsonObject data{{QStringLiteral("start"), start}, {QStringLiteral("end"), end},
                           {QStringLiteral("auto"), intro.value(QStringLiteral("auto")).toBool()}};
    m_introSkip = QString::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact));
  }
  // As for the queue: never wait for a native VO that is tearing down.
  m_mpv->setPropertyAsync("user-data/tigerest/intro-skip", m_introSkip);
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::proModeAvailable() const
{
#if defined(Q_OS_WIN) || defined(Q_OS_MAC)
  // The page needs the native video window beside it (embedded on Windows,
  // a child window on the Mac), and uosc to keep the playback controls
  // inside that window.
  return m_mpv && m_nativeVideoOutput &&
         SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "enableUosc").toBool();
#else
  return false;
#endif
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setProMode(bool active)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (m_proMode == active || (active && (!proModeAvailable() || !m_inPlayback)))
    return;
  m_proMode = active;
  m_proVideoRect = QRect();
#ifdef Q_OS_WIN
  m_proDisplayChecked.invalidate();
#endif
  qInfo() << "Professional mode:" << active;
  updateWebVisibility();
#if defined(Q_OS_WIN) || defined(Q_OS_MAC)
  if (active && !m_proLoadSampler)
  {
    m_proLoadSampler = new SystemLoad(this);
    connect(m_proLoadSampler, &SystemLoad::sampled, this, [this](QVariantMap load) {
      if (!m_proMode)
        return;
      if (m_rife)
        load.insert(QStringLiteral("rife"), m_rife->diagnostics());
#ifdef Q_OS_WIN
      // Display sync that drifted earlier keeps later items on the audio clock.
      load.insert(QStringLiteral("syncFallback"), m_displaySyncUnreliable);
      // What the frame-generation script counted in its last half second.
      if (m_proVfgMode >= 0 && !m_vfgStatsPath.isEmpty())
      {
        QFile counters(m_vfgStatsPath);
        if (counters.open(QIODevice::ReadOnly))
        {
          const QJsonObject counted = QJsonDocument::fromJson(counters.readAll()).object();
          if (!counted.isEmpty())
            load.insert(QStringLiteral("vfg"), counted.toVariantMap());
        }
      }
#else
      load.insert(QStringLiteral("native"), nativeInterpolationState());
#endif
      emit proLoad(load);
    });
  }
  if (active)
    m_proLoadSampler->start();
  else if (m_proLoadSampler)
    m_proLoadSampler->stop();
#endif
#ifdef Q_OS_MAC
  if (m_nativeVideoOutput)
  {
    // mpv's window becomes a borderless part of the page's window (see
    // WindowManager::beginMacProMode): it must not resize itself to the
    // video or keep the video's aspect, and leaves fullscreen to the page.
    if (active)
    {
      m_proStartedFullScreen = m_mpvFullscreen;
      m_proSavedAutoResize = m_mpv->getProperty(QStringLiteral("auto-window-resize"));
      m_proSavedKeepAspect = m_mpv->getProperty(QStringLiteral("keepaspect-window"));
      if (m_mpvFullscreen)
        m_mpv->setPropertyAsync(QStringLiteral("fullscreen"), false);
      m_mpv->setPropertyAsync(QStringLiteral("auto-window-resize"), false);
      m_mpv->setPropertyAsync(QStringLiteral("keepaspect-window"), false);
      m_mpv->setPropertyAsync(QStringLiteral("border"), false);
    }
    else
    {
      m_mpv->setPropertyAsync(QStringLiteral("border"), true);
      if (m_proSavedAutoResize.isValid())
        m_mpv->setPropertyAsync(QStringLiteral("auto-window-resize"), m_proSavedAutoResize);
      if (m_proSavedKeepAspect.isValid())
        m_mpv->setPropertyAsync(QStringLiteral("keepaspect-window"), m_proSavedKeepAspect);
    }
  }
#endif
  m_mpv->setPropertyAsync("user-data/tigerest/pro/active", active);
  // The video keeps the whole window until the page reports its video area.
  emit proLayoutChanged(active, 0, 0, 0, 0);
  emit proModeChanged(active);
}

#ifdef Q_OS_MAC
/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::restorePlaybackFullScreen(bool fullscreen)
{
  if (m_mpv && m_inPlayback && m_nativeVideoOutput && fullscreen)
    m_mpv->setPropertyAsync(QStringLiteral("fullscreen"), true);
}

/////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::proNativeState()
{
  QVariantMap state = nativeInterpolationState();
  state.insert(QStringLiteral("available"), m_nativeVideoOutput);
  state.insert(QStringLiteral("playing"), m_inPlayback);
  return state;
}

/////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::proSetNative(const QString& mode, const QString& target)
{
  if (!m_mpv || !m_inPlayback)
    return proRefusal(QStringLiteral("播放视频后可用"));
  if (native::modeFromSetting(mode) == native::Mode::Off && mode != QLatin1String("off"))
    return proRefusal(QStringLiteral("没有这个选项"));
  // RIFE and the native filter both replace frames; one at a time.
  if (m_rife && m_rife->ownsFilter() && mode != QLatin1String("off"))
    m_rife->bypassCurrentItem(QStringLiteral("external-filter"));
  endNativeInterpolation(false);
  if (mode != QLatin1String("off") && !beginNativeInterpolation(mode, target))
    return proRefusal(QStringLiteral("mpv 没有接受原生补帧滤镜"));
  return {{QStringLiteral("ok"), true}, {QStringLiteral("state"), proNativeState()}};
}
#endif

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::setProVideoRect(int x, int y, int w, int h)
{
  const QRect rect(x, y, w, h);
  if (!m_proMode || rect == m_proVideoRect)
    return;
  m_proVideoRect = rect;
  emit proLayoutChanged(true, x, y, w, h);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::proFocus(bool video)
{
  if (m_proMode)
    emit proFocusRequested(video);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::proWatch(const QStringList& properties)
{
  if (!m_mpv)
    return;
  m_mpv->commandAsync(QStringList{
      QStringLiteral("script-message-to"), QStringLiteral("tigerest_pro"), QStringLiteral("watch"),
      QString::fromUtf8(QJsonDocument(QJsonArray::fromStringList(properties)).toJson(QJsonDocument::Compact))});
}

/////////////////////////////////////////////////////////////////////////////////////////
static QVariantMap proRefusal(const QString& message)
{
  return {{QStringLiteral("ok"), false}, {QStringLiteral("error"), message}};
}

QVariantMap PlayerComponent::proSet(const QString& key, const QString& value)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return proRefusal(QStringLiteral("播放器正在退出"));
#endif
  if (!m_mpv)
    return proRefusal(QStringLiteral("播放器还没有准备好"));
  const MpvConf::Rules& rules = MpvConfigManager::rules();
  const QString base = rules.baseKey(key);
  if (base == QStringLiteral("profile") || base == QStringLiteral("glsl-shaders") || MpvConf::isFilterKey(base))
    return proRefusal(QStringLiteral("档位、着色器和滤镜不通过这个接口设置"));
  // mpv.conf may not hold these four: the playback interface adjusts them.
  static const QSet<QString> playbackInterface = {
    QStringLiteral("volume"), QStringLiteral("mute"), QStringLiteral("audio-delay"), QStringLiteral("sub-delay")};
  if (!playbackInterface.contains(key))
  {
    // Otherwise the same boundary as the user area of mpv.conf.
    if (!rules.knownOption(key))
      return proRefusal(QStringLiteral("mpv 没有 %1 这个选项").arg(key));
    const QVariantMap settings = MpvConfigManager::settingsContext();
    const MpvConf::Ownership owner = rules.ownership(key, settings);
    if (owner.kind == MpvConf::Ownership::Locked)
      return proRefusal(owner.reason);
    const QStringList reasons = rules.suspendReasons(key, value, settings);
    if (!reasons.isEmpty())
      return proRefusal(QStringLiteral("%1 已开启，暂时不能调整这一项").arg(reasons.join(QStringLiteral("、"))));
  }
#ifdef Q_OS_WIN
  if (key == QStringLiteral("video-sync") && m_displaySyncUnreliable)
  {
    // A mode chosen here is the viewer's call to try display sync again,
    // as a change of the setting is: later items follow the setting again.
    m_displaySyncUnreliable = false;
    m_displaySyncDrift.reset();
    m_mpv->setPropertyAsync("user-data/tigerest/display-sync-fallback", false);
    qInfo() << "Display sync fallback ended by a sync mode chosen in professional mode:" << value;
  }
#endif
  const uint64_t reply = ProReply | (++m_proRequestSerial & 0xffffff);
  m_proRequests.insert(reply, key);
  if (requestMpvConfOption(key, value, reply) < 0)
  {
    m_proRequests.remove(reply);
    return proRefusal(QStringLiteral("mpv 没有接受这个值"));
  }
  return {{QStringLiteral("ok"), true}};
}

/////////////////////////////////////////////////////////////////////////////////////////
QVariantMap PlayerComponent::proSetShaders(const QStringList& shaders)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return proRefusal(QStringLiteral("播放器正在退出"));
#endif
  if (!m_mpv)
    return proRefusal(QStringLiteral("播放器还没有准备好"));
  for (const QString& shader : shaders)
    if (!shader.startsWith(QStringLiteral("~~/shaders/")) || shader.contains(QStringLiteral("..")))
      return proRefusal(QStringLiteral("着色器必须位于客户端的 shaders 目录"));
  // As a profile switch does: empty the list, then append in order.
  const auto request = [this](const QStringList& command, const QString& key) {
    const uint64_t reply = ProReply | (++m_proRequestSerial & 0xffffff);
    m_proRequests.insert(reply, key);
    if (m_mpv->commandAsync(command, int(reply)) < 0)
      m_proRequests.remove(reply);
  };
  request(QStringList() << "change-list" << "glsl-shaders" << "clr" << "", QString());
  for (const QString& shader : shaders)
    request(QStringList() << "change-list" << "glsl-shaders" << "append" << shader, QStringLiteral("glsl-shader"));
  return {{QStringLiteral("ok"), true}};
}

/////////////////////////////////////////////////////////////////////////////////////////
bool PlayerComponent::proApplyProfile(const QString& profile)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return false;
#endif
  return applyQualityProfile(profile, false);
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::proTogglePause()
{
  togglePause();
}

/////////////////////////////////////////////////////////////////////////////////////////
// 设置 → 视频 → 显示器 ICC 色彩配置.
static QString iccSetting()
{
  const QString mode = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "iccProfile").toString();
  return mode == QLatin1String("on") || mode == QLatin1String("off") ? mode : QStringLiteral("auto");
}

bool PlayerComponent::iccWanted(const QString& mode) const
{
  // "auto": not where the system manages colour on this display already.
  // In HDR mode Windows reports the HDR calibration (MHC2) profile, which its
  // compositor applies; with Auto Color Management it applies the display's
  // profile to the SDR desktop as well. A transform in mpv would be a second
  // one (and as an ICC target the HDR calibration profile turned the picture
  // into a 416-nit SDR image).
  return mode == QLatin1String("on") || (mode != QLatin1String("off") && m_systemColor.isEmpty());
}

void PlayerComponent::applyIccSetting(bool wait)
{
  if (!m_mpv || SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "advancedProfileOverrides").toBool())
    return;
  const bool wanted = iccWanted(iccSetting());
  if (wait)
    m_mpv->setProperty("icc-profile-auto", wanted);
  else
    m_mpv->setPropertyAsync("icc-profile-auto", wanted);
}

#ifdef Q_OS_WIN
// The panel's 显示 row: the bit depth and encoding the driver sends the
// display the window is on. The DisplayConfig query takes well under a
// millisecond; two seconds keeps it off the half-second statistics.
void PlayerComponent::addDisplaySignal(QVariantMap& stats)
{
  if (!m_proDisplayChecked.isValid() || m_proDisplayChecked.hasExpired(2000))
  {
    m_proDisplayChecked.start();
    const WindowsHdr::Display display = WindowsHdr::forWindow(m_window ? m_window->winId() : 0);
    m_proDisplaySignal.clear();
    if (display.bitsPerColor > 0)
    {
      m_proDisplaySignal.insert(QStringLiteral("bits"), display.bitsPerColor);
      m_proDisplaySignal.insert(QStringLiteral("encoding"), display.colorEncoding);
    }
  }
  if (m_proDisplaySignal.isEmpty())
    return;
  QVariantMap display = stats.value(QStringLiteral("display")).toMap();
  display.insert(m_proDisplaySignal);
  stats.insert(QStringLiteral("display"), display);
}
#endif

QVariantMap PlayerComponent::proIccState()
{
  return {{QStringLiteral("setting"), iccSetting()}, {QStringLiteral("managed"), m_systemColor},
          {QStringLiteral("overridden"), SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "advancedProfileOverrides").toBool()}};
}

QVariantMap PlayerComponent::proSetIcc(const QString& mode)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return proRefusal(QStringLiteral("播放器正在退出"));
#endif
  if (!m_mpv)
    return proRefusal(QStringLiteral("播放器还没有准备好"));
  if (SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "advancedProfileOverrides").toBool())
    return proRefusal(QStringLiteral("「高级覆盖」已开启，这一项由 mpv.conf 决定"));
  if (mode != QLatin1String("auto") && mode != QLatin1String("on") && mode != QLatin1String("off"))
    return proRefusal(QStringLiteral("没有这个选项"));
  m_mpv->setPropertyAsync("icc-profile-auto", iccWanted(mode));
  return {{QStringLiteral("ok"), true}, {QStringLiteral("applied"), iccWanted(mode)}};
}

/////////////////////////////////////////////////////////////////////////////////////////
QStringList PlayerComponent::proFontFamilies()
{
  QStringList families;
  // Names that start with "@" are Windows' vertical-writing variants, those
  // with "." fonts a system keeps for its own interface.
  for (const QString& family : QFontDatabase::families())
    if (!family.startsWith(QLatin1Char('@')) && !family.startsWith(QLatin1Char('.')))
      families << family;
  return families;
}

#ifdef Q_OS_WIN
/////////////////////////////////////////////////////////////////////////////////////////
// NVIDIA's frame generation needs Ada (8.9) or newer: the RIFE extension's
// probe tells, or else the driver.
QString PlayerComponent::vfgComputeCapability() const
{
  const QString probed = m_windowsRifeRuntime ? m_windowsRifeRuntime->diagnostics().value(QStringLiteral("gpu")).toMap()
                                                    .value(QStringLiteral("computeCapability")).toString() : QString();
  return probed.isEmpty() ? rife::cudaComputeCapability() : probed;
}

QString PlayerComponent::vfgUnavailable() const
{
  const VfgFiles files = vfgFiles();
  if (!files.complete())
    return QStringLiteral("缺少 VFG 的文件：%1").arg(QDir::toNativeSeparators(files.missing()));
  if (m_vapoursynthRoot.isEmpty())
    return QFileInfo(QCoreApplication::applicationDirPath() + QStringLiteral("/vapoursynth")).isDir()
        ? QStringLiteral("VFG 用的 VapourSynth 运行库没能加载（%1）：请重启客户端").arg(m_vapoursynthError)
        : QStringLiteral("这个安装包没有带 VFG 用的 VapourSynth 运行库：请安装 RIFE 扩展并重启客户端");
  const QString capability = vfgComputeCapability();
  if (capability.isEmpty())
    return QStringLiteral("VFG 需要 NVIDIA 的 RTX 40 或 RTX 50 系显卡（没有找到 NVIDIA 的 CUDA 驱动）");
  const QStringList parts = capability.split(QLatin1Char('.'));
  if (parts.size() == 2 && parts[0].toInt() * 10 + parts[1].toInt() < 89)
    return QStringLiteral("VFG 需要 RTX 40 或 RTX 50 系显卡（这块显卡的 CUDA 算力是 %1）").arg(capability);
  return {};
}

QVariantMap PlayerComponent::proVfgState()
{
  const bool configured = vfgFiles().complete();
  QString reason = vfgUnavailable();
  if (reason.isEmpty() && !m_inPlayback)
    reason = QStringLiteral("播放视频后可用");
  const QString capability = vfgComputeCapability();
  const QStringList parts = capability.split(QLatin1Char('.'));
  const QVariant gpuSupported = parts.size() == 2 ? QVariant(parts[0].toInt() * 10 + parts[1].toInt() >= 89)
                                                  : QVariant(false);
  return {{QStringLiteral("configured"), configured}, {QStringLiteral("available"), reason.isEmpty()},
          {QStringLiteral("reason"), reason}, {QStringLiteral("mode"), m_proVfgMode},
          {QStringLiteral("factor"), m_proVfgMode >= 0 ? m_proVfgFactor : 0.0},
          {QStringLiteral("effectiveFactor"), m_proVfgMode >= 0 ? m_proVfgEffectiveFactor : 0.0},
          {QStringLiteral("runtime"), !m_vapoursynthRoot.isEmpty()},
          {QStringLiteral("runtimeSource"), m_vapoursynthSource}, {QStringLiteral("setting"), vfgSettingMode()},
          {QStringLiteral("settingFactor"), vfgSettingFactor()},
          {QStringLiteral("computeCapability"), capability}, {QStringLiteral("gpuSupported"), gpuSupported}};
}

QVariantMap PlayerComponent::proSetVfg(int mode, double requestedFactor)
{
  if (m_shuttingDown || !m_mpv)
    return proRefusal(QStringLiteral("播放器还没有准备好"));
  const QStringList remove{QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-vfg")};
  if (mode < 0)
  {
    if (m_proVfgMode >= 0)
      m_mpv->commandAsync(remove);
    m_proVfgMode = -1;
    publishVfg();
    if (!m_vfgStatsPath.isEmpty())
      QFile::remove(m_vfgStatsPath);
    return {{QStringLiteral("ok"), true}};
  }
  const QVariantMap state = proVfgState();
  if (!state.value(QStringLiteral("available")).toBool())
    return proRefusal(state.value(QStringLiteral("reason")).toString());
  if (mode > 2)
    return proRefusal(QStringLiteral("没有这个档位"));

  const double fps = m_mpv->getProperty("container-fps").toDouble();
  if (!(fps > 1))
    return proRefusal(QStringLiteral("还不知道这个视频的帧率"));
  // A factor of its own in half steps from 1.5 to 5, or RIFE's choice: the
  // half step closest to the target rate, the lower of two equally close, at
  // most 5 like the settings' own choices; a target of 0 doubles.
  const int target = SettingsComponent::Get().value(SETTINGS_SECTION_VIDEO, "aiRifeTarget").toInt();
  double factor = 2;
  if (requestedFactor > 0)
  {
    requestedFactor = std::clamp(std::round(requestedFactor * 2) / 2, 1.5, 5.0);
    factor = requestedFactor;
  }
  else if (target > 0)
  {
    requestedFactor = 0;
    const double lower = std::floor(target / fps * 2) / 2;
    factor = std::clamp(target / fps - lower <= lower + 0.5 - target / fps ? lower : lower + 0.5, 1.0, 5.0);
  }
  if (factor < 1.5)
    return proRefusal(QStringLiteral("这个视频的帧率（%1）已经接近目标帧率（%2）").arg(fps, 0, 'f', 3).arg(target));
  // The filter takes frames from system memory.
  const QString hwdec = m_mpv->getProperty("hwdec-current").toString();
  if (!hwdec.isEmpty() && hwdec != QStringLiteral("no") && !hwdec.endsWith(QStringLiteral("-copy")))
    return proRefusal(QStringLiteral("VFG 需要软件解码或「复制」方式的硬件解码（设置 → 视频 → 硬件解码），当前是 %1").arg(hwdec));

  // 23.976 and its kin are NTSC rates, n × 1000 / 1001.
  const bool ntsc = std::abs(fps * 1.001 - std::round(fps * 1.001)) < 0.005;
  const VfgFiles files = vfgFiles();
  QJsonObject options{
    {QStringLiteral("runtime_path"), m_vapoursynthRoot},
    {QStringLiteral("vfg_runtime_path"), files.runtime},
    {QStringLiteral("vfg_plugin_path"), files.plugin},
    {QStringLiteral("mode"), mode},
    {QStringLiteral("fps_num"), ntsc ? std::round(fps * 1.001) * 1000 : std::round(fps * 1000)},
    {QStringLiteral("fps_den"), ntsc ? 1001 : 1000},
    {QStringLiteral("factor"), factor},
    {QStringLiteral("streaming"), true}};
  if (!files.debugLog.isEmpty())
    options.insert(QStringLiteral("debug_log"), files.debugLog);
  if (m_vfgStatsPath.isEmpty())
    m_vfgStatsPath = QDir::temp().filePath(QStringLiteral("tigerest-vfg-%1.json").arg(QCoreApplication::applicationPid()));
  QFile::remove(m_vfgStatsPath);
  options.insert(QStringLiteral("stats_path"), m_vfgStatsPath);
  // RIFE leaves the item to it, as it does for any other interpolation filter.
  if (m_rife && m_rife->ownsFilter())
    m_rife->bypassCurrentItem(QStringLiteral("external-filter"));
  if (m_proVfgMode >= 0)
    m_mpv->commandAsync(remove);
  // A 4K frame spends most of its time being converted, which the processor
  // does for several frames side by side: with two at a time an RTX 4090 made
  // 15 new frames a second where 36 were due, with six 30 to 40.
  const QVariantMap picture = m_mpv->getProperty("video-params").toMap();
  const bool large = rife::largePicture(picture.value(QStringLiteral("w")).toInt(), picture.value(QStringLiteral("h")).toInt());
  const QString filter = QStringLiteral("@tigerest-vfg:vapoursynth=file=") + mpvQuoted(files.script) +
      (large ? QStringLiteral(":buffered-frames=8:concurrent-frames=6") : QStringLiteral(":buffered-frames=4:concurrent-frames=2")) +
      QStringLiteral(":eof-aware=yes:user-data=") +
      mpvQuoted(QString::fromUtf8(QJsonDocument(options).toJson(QJsonDocument::Compact)));
  const uint64_t reply = ProReply | (++m_proRequestSerial & 0xffffff);
  m_proRequests.insert(reply, QStringLiteral("vfg"));
  if (!addBeforeRtx([&] { return m_mpv->commandAsync(QStringList{QStringLiteral("vf"), QStringLiteral("add"), filter}, int(reply)) >= 0; }))
  {
    m_proRequests.remove(reply);
    return proRefusal(QStringLiteral("mpv 没有接受这个滤镜"));
  }
  m_proVfgMode = mode;
  m_proVfgFactor = requestedFactor;
  m_proVfgEffectiveFactor = factor;
  m_vfgLag.reset();
  publishVfg();
  qInfo() << "Frame generation: mode" << mode << "factor" << factor << "source fps" << fps;
  return {{QStringLiteral("ok"), true}, {QStringLiteral("factor"), factor}};
}

/////////////////////////////////////////////////////////////////////////////////////////
void PlayerComponent::readRtxSettings(bool force)
{
  const int settings = rtxSettings();
  if (!force && settings == m_rtxSettings)
    return;
  m_rtxSettings = settings;
  m_rtxVsr = settings & 1;
  m_rtxHdr = settings & 2;
}

// The d3d11vpp options for the playing item's picture, and why a choice
// adds nothing to them.
QString PlayerComponent::rtxFilterText(QString* vsrReason, QString* hdrReason, double* scale) const
{
  vsrReason->clear();
  hdrReason->clear();
  *scale = 0;
  if (!m_rtxVsr && !m_rtxHdr)
    return {};
  const int width = m_rangeSource.value(QStringLiteral("w")).toInt();
  const int height = m_rangeSource.value(QStringLiteral("h")).toInt();
  // The driver works inside the D3D11 video processor of the native output.
  const QString waiting = !m_nativeVideoOutput ? QStringLiteral("需要客户端的原生视频输出（D3D11）")
      : width <= 0 || height <= 0 ? QStringLiteral("视频开始播放后生效") : QString();
  QStringList options;
  if (m_rtxVsr)
  {
    // Up to the screen's resolution, from the size the picture is shown at
    // (anamorphic video is wider on screen than stored), at most 4×. The VO
    // scales the result to the window like any picture.
    const QScreen* screen = m_window ? m_window->screen() : nullptr;
    const QSize pixels = screen ? screen->size() * screen->devicePixelRatio() : QSize();
    const int shownWidth = std::max(width, m_rangeSource.value(QStringLiteral("dw")).toInt());
    const int shownHeight = std::max(height, m_rangeSource.value(QStringLiteral("dh")).toInt());
    const double fit = waiting.isEmpty() && !pixels.isEmpty()
        ? std::min(pixels.width() / double(shownWidth), pixels.height() / double(shownHeight)) : 0;
    if (!waiting.isEmpty())
      *vsrReason = waiting;
    else if (fit < 1.05)
      *vsrReason = QStringLiteral("视频（%1×%2）不比屏幕（%3×%4）小，不需要放大")
          .arg(shownWidth).arg(shownHeight).arg(pixels.width()).arg(pixels.height());
    else
    {
      *scale = std::min(fit, 4.0);
      options << QStringLiteral("scaling-mode=nvidia") << QStringLiteral("scale=%1").arg(*scale, 0, 'f', 4);
    }
  }
  if (m_rtxHdr)
  {
    const QString gamma = m_rangeSource.value(QStringLiteral("gamma")).toString();
    if (!waiting.isEmpty())
      *hdrReason = waiting;
    else if (m_mediaHdr || gamma == QStringLiteral("pq") || gamma == QStringLiteral("hlg"))
      *hdrReason = QStringLiteral("片源本身就是 HDR，不需要转换");
    else if (m_systemColor != QStringLiteral("hdr"))
      *hdrReason = QStringLiteral("屏幕没有开着 Windows HDR。打开「设置 → 视频 → 播放 HDR 时自动开启系统 HDR」后，"
                                  "下一个视频起会自动开启（屏幕需要支持 HDR）");
    else
      options << QStringLiteral("nvidia-true-hdr=yes");
  }
  return options.isEmpty() ? QString() : QStringLiteral("d3d11vpp=") + options.join(QLatin1Char(':'));
}

uint64_t PlayerComponent::sendRtxCommand(const QStringList& command)
{
  ++m_rtxCommands;
  const uint64_t reply = RtxReply | (++m_rtxSerial & 0xffffff);
  m_mpv->commandAsync(command, int(reply));
  return reply;
}

void PlayerComponent::updateRtx()
{
  if (m_shuttingDown || !m_mpv)
    return;
  QString filter = rtxFilterText(&m_rtxVsrReason, &m_rtxHdrReason, &m_rtxScale);
  if (!filter.isEmpty() && filter == m_rtxRefused)
  {
    const QString refused = QStringLiteral("mpv 没有接受 d3d11vpp 滤镜，详情见客户端日志");
    if (m_rtxVsr && m_rtxVsrReason.isEmpty())
      m_rtxVsrReason = refused;
    if (m_rtxHdr && m_rtxHdrReason.isEmpty())
      m_rtxHdrReason = refused;
    m_rtxScale = 0;
    filter.clear();
  }
  if (filter == m_rtxFilter)
  {
    syncRtxToneMapping(); // a refused filter was cleared before this call
    return;
  }
  if (!m_rtxFilter.isEmpty())
    sendRtxCommand({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-rtx")});
  m_rtxFilter = filter;
  if (!filter.isEmpty())
    m_rtxAddReply = sendRtxCommand({QStringLiteral("vf"), QStringLiteral("add"), QStringLiteral("@tigerest-rtx:") + filter});
  syncRtxToneMapping();
  QStringList notes;
  if (m_rtxVsr && !m_rtxVsrReason.isEmpty())
    notes << QStringLiteral("super resolution: ") + m_rtxVsrReason;
  if (m_rtxHdr && !m_rtxHdrReason.isEmpty())
    notes << QStringLiteral("HDR: ") + m_rtxHdrReason;
  qInfo().noquote() << "RTX video:" << (filter.isEmpty() ? QStringLiteral("off") : filter) << notes.join(QStringLiteral("; "));
}

// RTX Video HDR maps the SDR picture to the display's peak itself, and mpv's
// peak detection then measures that peak or a little more than the display
// reports. A tone-mapping curve would map the picture a second time: bt.2446a
// lifts the mid tones by about 1.45x and, as it scales intensity only, washes
// out saturated colours (red at 0.581 instead of 0.614 x, measured 2026-12-03).
// clip leaves the driver's picture as it is. The value before, or one a
// profile switch sets meanwhile, comes back once RTX stops converting.
void PlayerComponent::syncRtxToneMapping()
{
  if (m_shuttingDown || !m_mpv)
    return;
  const bool want = m_rtxFilter.contains(QLatin1String("nvidia-true-hdr=yes"));
  if (want == m_rtxToneOverride)
    return;
  const QString clip = QStringLiteral("clip");
  const QString current = m_mpv->getProperty(QStringLiteral("tone-mapping")).toString();
  m_rtxToneOverride = want;
  if (want)
  {
    m_rtxToneRestore = current;
    if (current != clip)
      m_mpv->setPropertyAsync(QStringLiteral("tone-mapping"), clip);
    qInfo().noquote() << "RTX video HDR: tone-mapping clip while the driver converts, was" << current;
  }
  else
  {
    if (!m_rtxToneRestore.isEmpty() && m_rtxToneRestore != current)
      m_mpv->setPropertyAsync(QStringLiteral("tone-mapping"), m_rtxToneRestore);
    qInfo().noquote() << "RTX video HDR: tone-mapping back to" << (m_rtxToneRestore.isEmpty() ? current : m_rtxToneRestore);
  }
}

// An interpolating filter must never see the RTX filter's output. It would
// keep frames of that size and HDR tagging in its buffer, and an RTX filter
// moved behind it gets those as its first input: d3d11vpp then finds HDR
// full-range YCbCr it cannot write and mpv disables it for the item. So RTX
// leaves the chain before RIFE or VFG goes in, and returns at its end.
bool PlayerComponent::addsInterpolation(const QStringList& command)
{
  return command.size() >= 3 && command[0] == QLatin1String("vf") && command[1] == QLatin1String("add") &&
      (command[2].startsWith(QLatin1String("@tigerest-rife:")) || command[2].startsWith(QLatin1String("@tigerest-vfg:")));
}

bool PlayerComponent::addBeforeRtx(const std::function<bool()>& add)
{
  if (m_shuttingDown || !m_mpv || m_rtxFilter.isEmpty())
    return add();
  // mpv runs a client's commands in the order they were sent.
  sendRtxCommand({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-rtx")});
  const bool added = add();
  m_rtxAddReply = sendRtxCommand({QStringLiteral("vf"), QStringLiteral("add"), QStringLiteral("@tigerest-rtx:") + m_rtxFilter});
  return added;
}

// SVP and other filters added from outside append to the chain. They take
// frames from memory, and d3d11vpp hands its frames on in video memory, so the
// RTX filter moves back to the end of the chain. If mpv disabled it (it got
// frames such a filter had made from its earlier output), it is put back.
void PlayerComponent::keepRtxLast(const QVariantList& chain)
{
  if (m_shuttingDown || !m_mpv || m_rtxCommands > 0)
    return;
  int index = -1;
  bool failed = false;
  for (int i = 0; i < chain.size(); ++i)
  {
    const QVariantMap filter = chain.at(i).toMap();
    if (filter.value(QStringLiteral("label")).toString() == QStringLiteral("tigerest-rtx"))
    {
      index = i;
      failed = filter.contains(QStringLiteral("enabled")) && !filter.value(QStringLiteral("enabled")).toBool();
    }
  }
  if (m_rtxFilter.isEmpty() ? index < 0 : index == chain.size() - 1 && !failed)
    return;
  if (failed && !m_rtxFilter.isEmpty())
  {
    // Twice per item at most, after the frames made before the move have
    // passed; a filter that keeps failing stays off (the panel says so).
    if (m_rtxRetryPending || m_rtxRetries >= 2)
      return;
    ++m_rtxRetries;
    m_rtxRetryPending = true;
    qWarning() << "RTX video: mpv disabled the filter, adding it again" << m_rtxFilter;
    QTimer::singleShot(500, this, [this, generation = m_windowsPlaybackGeneration] {
      m_rtxRetryPending = false;
      if (m_shuttingDown || !m_mpv || m_rtxFilter.isEmpty() || generation != m_windowsPlaybackGeneration)
        return;
      sendRtxCommand({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-rtx")});
      m_rtxAddReply = sendRtxCommand({QStringLiteral("vf"), QStringLiteral("add"), QStringLiteral("@tigerest-rtx:") + m_rtxFilter});
    });
    return;
  }
  // Someone else keeps changing the chain: leave it rather than fight.
  if (++m_rtxMoves > 20)
  {
    if (m_rtxMoves == 21)
      qWarning() << "RTX video: the filter chain keeps changing, no longer moving the RTX filter to its end";
    return;
  }
  if (index >= 0)
    sendRtxCommand({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@tigerest-rtx")});
  if (!m_rtxFilter.isEmpty())
    m_rtxAddReply = sendRtxCommand({QStringLiteral("vf"), QStringLiteral("add"), QStringLiteral("@tigerest-rtx:") + m_rtxFilter});
}

QVariantMap PlayerComponent::proRtxState()
{
  const int settings = rtxSettings();
  // Reasons the driver gave (in mpv's log) count once the filter is in place.
  const QString vsrReason = !m_rtxVsr ? QString() : !m_rtxVsrReason.isEmpty() ? m_rtxVsrReason : m_rtxDriverVsr;
  const QString hdrReason = !m_rtxHdr ? QString() : !m_rtxHdrReason.isEmpty() ? m_rtxHdrReason : m_rtxDriverHdr;
  return {{QStringLiteral("vsr"), m_rtxVsr}, {QStringLiteral("hdr"), m_rtxHdr}, {QStringLiteral("filter"), m_rtxFilter},
          {QStringLiteral("scale"), m_rtxScale}, {QStringLiteral("vsrReason"), vsrReason}, {QStringLiteral("hdrReason"), hdrReason},
          {QStringLiteral("settingVsr"), bool(settings & 1)}, {QStringLiteral("settingHdr"), bool(settings & 2)},
          {QStringLiteral("toneOverride"), m_rtxToneOverride}, {QStringLiteral("toneRestore"), m_rtxToneRestore},
          {QStringLiteral("available"), m_nativeVideoOutput}};
}

QVariantMap PlayerComponent::proSetRtx(bool vsr, bool hdr)
{
  if (m_shuttingDown || !m_mpv)
    return proRefusal(QStringLiteral("播放器还没有准备好"));
  m_rtxVsr = vsr;
  m_rtxHdr = hdr;
  m_rtxMoves = 0;
  m_rtxRetries = 0;
  updateRtx();
  return {{QStringLiteral("ok"), true}, {QStringLiteral("filter"), m_rtxFilter}};
}
#endif

/////////////////////////////////////////////////////////////////////////////////////////
QVariantList PlayerComponent::getWebPlaylist() const
{
  return m_webPlaylist;
}

/////////////////////////////////////////////////////////////////////////////////////////
QString PlayerComponent::getCurrentWebPlaylistItemId() const
{
  return m_currentWebPlaylistItemId;
}

// The comment account that danmaku are asked for with. The path of a private file, never the token. This and the
// next come whenever a token is renewed or ends, also while mpv opens or closes its window: see setNativePause.
void PlayerComponent::updateDanmakuUser(const QString& path)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (m_mpv) m_mpv->setPropertyAsync(QStringLiteral("user-data/tigerest/danmaku/user-auth-file"), path);
}

void PlayerComponent::updateDanmakuAuthorization(const QString& path, const QString& generation)
{
#ifdef Q_OS_WIN
  if (m_shuttingDown) return;
#endif
  if (!m_mpv) return;
  m_mpv->setPropertyAsync(QStringLiteral("user-data/tigerest/danmaku/mapping-auth-file"), path);
  m_mpv->setPropertyAsync(QStringLiteral("user-data/tigerest/danmaku/auth-generation"), generation);
}

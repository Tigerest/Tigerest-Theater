#include <QGuiApplication>
#include <QApplication>
#include <QFileInfo>
#include <QScopeGuard>
#include <QIcon>
#include <QtQml>
#include <optional>
#include <Qt>
#include <QtWebEngineQuick>
#include <qtwebenginecoreglobal.h>
#include <QtWebEngineCore/QWebEngineProfile>
#include <QtWebEngineCore/QWebEngineScript>
#include <QCommandLineOption>
#include <QDebug>
#include <QSettings>
#ifdef Q_OS_WIN
#include <QJsonDocument>
#include "ui/RifeStartupDialog.h"
#include "utils/win/ThreadSampler.h"
#include "utils/win/WindowBuffers.h"
#endif

#include "shared/Names.h"
#include "system/MainThreadWatchdog.h"
#include "system/SystemComponent.h"
#include "system/AddressPage.h"
#include "system/LocalMedia.h"
#include "Paths.h"
#include "core/ProfileManager.h"
#include "player/PlayerComponent.h"
#include "player/MpvVideoItem.h"
#include "player/OpenGLDetect.h"
#include "display/DisplayComponent.h"
#include "Version.h"
#include "settings/SettingsComponent.h"
#include "settings/SettingsSection.h"
#include "ui/EventFilter.h"
#include "ui/NativePages.h"
#ifdef TIGEREST_NATIVE_PAGES
#include "NativeKit.h"
#endif
#include "ui/WindowManager.h"
#include "Globals.h"
#include "ui/ErrorMessage.h"
#include "UniqueApplication.h"
#include "utils/Log.h"

#ifdef Q_OS_MAC
#include "PFMoveApplication.h"
#include <QFileOpenEvent>
#endif

#if defined(Q_OS_MAC) || defined(Q_OS_LINUX) || defined(Q_OS_FREEBSD)
#include "SignalManager.h"
#endif

#if defined(Q_OS_WIN) && defined(_M_X64)
#include <windows.h>
#include <cstdio>

/////////////////////////////////////////////////////////////////////////////////////////
// Check AVX2 support and swap libmpv DLL if needed (before delay-load triggers)
// Only relevant for x64 - ARM64 doesn't have AVX2
static void setupMpvFallback()
{
  // Check if AVX2 is available (PF_AVX2_INSTRUCTIONS_AVAILABLE = 40)
  if (IsProcessorFeaturePresent(40))
  {
    fprintf(stderr, "AVX2 supported, using primary libmpv\n");
    return;
  }

  fprintf(stderr, "AVX2 not supported, checking for fallback libmpv\n");

  // Get application directory
  wchar_t exePath[MAX_PATH];
  GetModuleFileNameW(nullptr, exePath, MAX_PATH);
  std::wstring appDir(exePath);
  size_t lastSlash = appDir.find_last_of(L"\\/");
  if (lastSlash != std::wstring::npos)
    appDir = appDir.substr(0, lastSlash + 1);

  std::wstring fallbackPath = appDir + L"libmpv-fallback.dll";
  std::wstring primaryPath = appDir + L"libmpv-2.dll";

  // Check if fallback exists
  if (GetFileAttributesW(fallbackPath.c_str()) == INVALID_FILE_ATTRIBUTES)
  {
    fprintf(stderr, "No fallback libmpv available\n");
    return;
  }

  // Delete primary and rename fallback
  DeleteFileW(primaryPath.c_str());
  if (MoveFileW(fallbackPath.c_str(), primaryPath.c_str()))
    fprintf(stderr, "Switched to fallback libmpv (non-AVX2)\n");
  else
    fprintf(stderr, "Failed to switch to fallback libmpv\n");
}
#endif

/////////////////////////////////////////////////////////////////////////////////////////
static void preinitQt()
{
  QCoreApplication::setApplicationName(Names::DataName());
  QCoreApplication::setApplicationVersion(Version::GetVersionString());
  QCoreApplication::setOrganizationDomain("tigerest.top");

#ifdef Q_OS_WIN32
  // Qt 6 uses desktop OpenGL by default on Windows
  // AA_UseOpenGLES and AA_UseDesktopOpenGL are deprecated and ignored
  // No need to set any attributes
#endif
}

/////////////////////////////////////////////////////////////////////////////////////////
char** appendCommandLineArguments(int argc, char **argv, const QStringList& args)
{
  size_t newSize = static_cast<size_t>(argc + args.length() + 1) * sizeof(char*);
  char** newArgv = static_cast<char**>(calloc(1, newSize));
  memcpy(newArgv, argv, static_cast<size_t>(argc) * sizeof(char*));

  int pos = argc;
  for(const QString& str : args)
    newArgv[pos++] = qstrdup(str.toUtf8().data());

  return newArgv;
}

/////////////////////////////////////////////////////////////////////////////////////////
void ShowLicenseInfo()
{
  QFile licenses(":/misc/licenses.txt");
  if (!licenses.open(QIODevice::ReadOnly | QIODevice::Text))
  {
    fprintf(stderr, "Error: Could not open license file\n");
    return;
  }
  QByteArray contents = licenses.readAll();
  printf("%.*s\n", static_cast<int>(contents.size()), contents.data());
}

#ifdef Q_OS_MAC
/////////////////////////////////////////////////////////////////////////////////////////
// Finder hands files over with an Apple Event, not argv, and opens them in the
// running process instead of starting a second one. Files that arrive while the
// client is launching are startup files, so the server picker does not connect;
// they wait until the components exist. Later files play in the running window.
class LocalFileOpenFilter : public QObject
{
public:
  explicit LocalFileOpenFilter(QGuiApplication* app) : QObject(app)
  {
    app->installEventFilter(this);
    // AppKit delivers the launch documents before the application first becomes active.
    connect(app, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
      if (state == Qt::ApplicationActive)
        m_launching = false;
    });
  }
  void componentsReady()
  {
    m_ready = true;
    SystemComponent::Get().openLocalFiles(m_pending, true);
    m_pending.clear();
  }

protected:
  bool eventFilter(QObject* watched, QEvent* event) override
  {
    if (event->type() != QEvent::FileOpen)
      return QObject::eventFilter(watched, event);
    // Composed, as Qt lists the folder: otherwise the same file is two.
    const QString file = static_cast<QFileOpenEvent*>(event)->file().normalized(QString::NormalizationForm_C);
    if (file.isEmpty())
      return QObject::eventFilter(watched, event);
    if (!m_ready)
      m_pending << file;
    else
    {
      if (!m_launching)
        WindowManager::Get().raiseWindow();
      SystemComponent::Get().openLocalFiles({file}, m_launching);
    }
    return true;
  }

private:
  bool m_ready = false;
  bool m_launching = true;
  QStringList m_pending;
};
#endif

/////////////////////////////////////////////////////////////////////////////////////////
QStringList g_qtFlags = {
  "--enable-gpu-rasterization",
  "--disable-features=MediaSessionService"
};

#ifdef Q_OS_WIN
/////////////////////////////////////////////////////////////////////////////////////////
// A trial (issue 55), on with TIGEREST_COMPOSED_WINDOW=1. With variable refresh the graphics driver can let the display
// follow this window, and leaves it at its lowest rate for some seconds after the last frame: the pointer moves at that
// rate too. It does not do so with a window that Windows composes itself. An alpha channel in the format makes Qt present
// that way; the content stays opaque.
class ComposedWindow : public QObject
{
public:
  using QObject::QObject;
  bool eventFilter(QObject* object, QEvent* event) override
  {
    if (event->type() == QEvent::PlatformSurface && object->objectName() == QLatin1String("mainWindow") &&
        static_cast<QPlatformSurfaceEvent*>(event)->surfaceEventType() == QPlatformSurfaceEvent::SurfaceCreated)
      if (auto* window = qobject_cast<QWindow*>(object))
      {
        QSurfaceFormat format = window->requestedFormat();
        format.setAlphaBufferSize(8);
        window->setFormat(format);
        qInfo() << "The main window is composed by Windows (trial)";
      }
    return false;
  }
};
#endif

/////////////////////////////////////////////////////////////////////////////////////////
int main(int argc, char *argv[])
{
#if defined(Q_OS_WIN) && defined(_M_X64)
  // Must run before any mpv code triggers delay-load
  setupMpvFallback();
#endif

  try
  {
    QCommandLineParser parser;
    parser.setApplicationDescription("Tigerest Theater / 大河影院");
    parser.addVersionOption();
    parser.addOptions({{{"h", "help"},              "Show this help"},
                       {{"l", "licenses"},          "Show license information"},
                       {"desktop",                  "Start in desktop mode"},
                       {"tv",                       "Start in TV mode"},
                       {"windowed",                 "Start in windowed mode"},
                       {"fullscreen",               "Start in fullscreen"},
                       {"disable-gpu",              "Disable QtWebEngine gpu accel"},
                       {"ignore-certificate-errors", "Ignore certificate errors"}});
    parser.addPositionalArgument("files", "Local video files to play without a media server.", "[files...]");
    QStringList localFiles;
    QString programDirectory;

    auto scaleOption = QCommandLineOption("scale-factor", "Set to a integer or default auto which controls" \
                                                          "the scale (DPI) of the desktop interface.");
    scaleOption.setValueName("scale");
    scaleOption.setDefaultValue("auto");

    auto platformOption = QCommandLineOption("platform", "Equivalent to QT_QPA_PLATFORM.");
    platformOption.setValueName("platform");
    platformOption.setDefaultValue("default");

    auto devOption = QCommandLineOption("remote-debugging-port", "Port number for devtools.");
    devOption.setValueName("port");

    auto configDirOption = QCommandLineOption("config-dir", "Override config directory path.");
    configDirOption.setValueName("path");

    auto logLevelOption = QCommandLineOption("log-level", "Log level: debug, info, warn, error, fatal (default: error)");
    logLevelOption.setValueName("level");

    auto profileOption = QCommandLineOption("profile", "Use specific profile for this session.");
    profileOption.setValueName("name");

    auto setDefaultProfileOption = QCommandLineOption("set-default-profile", "Set the default profile and exit.");
    setDefaultProfileOption.setValueName("name");

    auto listProfilesOption = QCommandLineOption("list-profiles", "List all profiles and exit.");

    auto deleteProfileOption = QCommandLineOption("delete-profile", "Delete a profile and exit.");
    deleteProfileOption.setValueName("name");

    auto createProfileOption = QCommandLineOption("create-profile", "Create a new profile and exit.");
    createProfileOption.setValueName("name");

    parser.addOption(scaleOption);
    parser.addOption(devOption);
    parser.addOption(platformOption);
    parser.addOption(configDirOption);
    parser.addOption(logLevelOption);
    parser.addOption(profileOption);
    parser.addOption(setDefaultProfileOption);
    parser.addOption(listProfilesOption);
    parser.addOption(deleteProfileOption);
    parser.addOption(createProfileOption);

    char **newArgv = appendCommandLineArguments(argc, argv, g_qtFlags);
    int newArgc = argc + static_cast<int>(g_qtFlags.size());

    preinitQt();

    {
      // This is kinda dumb. But in order for the QCommandLineParser
      // to work properly we need to init if before we call process
      // but we don't want to do that for the main application since
      // we need to set the scale factor before we do that. So it becomes
      // a small chicken-or-egg problem, which we "solve" by making
      // this temporary console app.
      //
      QCoreApplication core(argc, argv);

      // Now parse the command line.
      // An unmodified argv lets Qt reconstruct Unicode arguments from the
      // native Windows command line. Chromium flags are appended only for the
      // final QApplication, so they cannot disable that native decoding here.
      parser.process(core.arguments());
      localFiles = LocalMedia::filesFromArguments(parser.positionalArguments(), QDir::currentPath());
      programDirectory = QCoreApplication::applicationDirPath();

      // Detect portable mode while QCoreApplication exists (needed for applicationDirPath)
      Paths::detectAndEnablePortableMode();

#ifdef Q_OS_WIN
      // Disable pipeline cache in portable mode to avoid writing to user's AppData
      if (Paths::isPortableMode())
        qputenv("QSG_RHI_DISABLE_DISK_CACHE", "1");
#endif
    }

    detectOpenGLEarly();
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);

    if (parser.isSet("help"))
    {
      // Get Qt's generated help, insert section header before profile options
      QString help = parser.helpText();
      help.replace("  --profile", "\nProfile Options:\n  --profile");
      printf("%s", qPrintable(help));
      return EXIT_SUCCESS;
    }

    if (parser.isSet("licenses"))
    {
      ShowLicenseInfo();
      return EXIT_SUCCESS;
    }

    // Set QSettings path for portable mode
    if (Paths::isPortableMode())
    {
      QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope,
                         Paths::globalDataDir());
    }

    // Handle config-dir (overrides portable mode if explicitly set)
    auto configDir = parser.value("config-dir");
    if (!configDir.isEmpty())
    {
      QFileInfo fi(configDir);
      QString absPath = fi.absoluteFilePath();
      QDir parentDir = fi.dir();

      if (!parentDir.exists())
      {
        fprintf(stderr, "Config directory parent does not exist: %s\n", qPrintable(parentDir.absolutePath()));
        return EXIT_FAILURE;
      }

      Paths::setConfigDir(absPath);
      QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope, absPath);
    }

#ifdef Q_OS_WIN
    // Explorer's "Open with" starts the client in System32, where QtWebEngine
    // fails a check while it starts. The files and the config directory are
    // absolute by now; run from the program's folder, as the shortcut does.
    QDir::setCurrent(programDirectory);
#endif

    // Handle --list-profiles
    if (parser.isSet("list-profiles"))
    {
      auto allProfiles = ProfileManager::profiles();
      auto defaultProf = ProfileManager::defaultProfile();
      if (allProfiles.isEmpty())
      {
        printf("No profiles found.\n");
      }
      else
      {
        for (const Profile& p : allProfiles)
        {
          QString marker = (defaultProf && p.name() == defaultProf->name()) ? " *" : "";
          printf("%s%s\n", qPrintable(p.name()), qPrintable(marker));
        }
      }
      return EXIT_SUCCESS;
    }

    // Handle --create-profile
    if (parser.isSet("create-profile"))
    {
      QString name = parser.value("create-profile");
      if (name.isEmpty())
      {
        fprintf(stderr, "Profile name is required\n");
        return EXIT_FAILURE;
      }
      if (ProfileManager::profileByName(name))
      {
        fprintf(stderr, "Profile already exists: %s\n", qPrintable(name));
        return EXIT_FAILURE;
      }
      ProfileManager::createProfile(name);
      printf("Created profile: %s\n", qPrintable(name));
      return EXIT_SUCCESS;
    }

    // Handle --delete-profile
    if (parser.isSet("delete-profile"))
    {
      QString name = parser.value("delete-profile");
      auto profile = ProfileManager::profileByName(name);
      if (!profile)
      {
        fprintf(stderr, "Profile not found: %s\n", qPrintable(name));
        return EXIT_FAILURE;
      }
      if (!ProfileManager::deleteProfile(*profile))
      {
        fprintf(stderr, "Failed to delete profile: %s\n", qPrintable(name));
        return EXIT_FAILURE;
      }
      printf("Deleted profile: %s\n", qPrintable(name));
      return EXIT_SUCCESS;
    }

    // Handle --set-default-profile
    if (parser.isSet("set-default-profile"))
    {
      QString name = parser.value("set-default-profile");
      auto profile = ProfileManager::profileByName(name);
      if (!profile)
      {
        fprintf(stderr, "Profile not found: %s\n", qPrintable(name));
        return EXIT_FAILURE;
      }
      ProfileManager::setDefaultProfile(*profile);
      printf("Default profile set to: %s\n", qPrintable(name));
      return EXIT_SUCCESS;
    }

    // Determine which profile to use for this session
    std::optional<Profile> activeProfile;

    // --profile overrides everything
    if (parser.isSet("profile"))
    {
      QString name = parser.value("profile");
      activeProfile = ProfileManager::profileByName(name);
      if (!activeProfile)
      {
        fprintf(stderr, "Profile not found: %s\n", qPrintable(name));
        return EXIT_FAILURE;
      }
    }
    else
    {
      // Try default profile
      activeProfile = ProfileManager::defaultProfile();

      // Try first available profile
      if (!activeProfile)
      {
        auto allProfiles = ProfileManager::profiles();
        if (!allProfiles.isEmpty())
          activeProfile = allProfiles.first();
      }

      // Create new profile if none exist
      if (!activeProfile)
        activeProfile = ProfileManager::createProfile("Default");

      // Update default
      ProfileManager::setDefaultProfile(*activeProfile);
    }

    ProfileManager::Get().setActiveProfile(*activeProfile);

    // Only the libmpv Render API needs a shared OpenGL scene. Native GPU-Next
    // playback owns a separate window, allowing the web UI to use the platform
    // graphics API without an OpenGL texture bridge.
    auto graphicsApi = QSGRendererInterface::OpenGL;
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    const QString renderBackend = SettingsComponent::readPreinitValue(
        SETTINGS_SECTION_MPV, "renderBackend").toString();
    if (MpvVideoItem::shouldUseNativeGpuNext(renderBackend))
#ifdef Q_OS_WIN
      graphicsApi = QSGRendererInterface::Direct3D11;
#else
      graphicsApi = QSGRendererInterface::Metal;
#endif
#endif
    QQuickWindow::setGraphicsApi(graphicsApi);

    // Now everything else - all paths are profile-specific from here on
    QString logLevel = parser.value("log-level");
    if (parser.isSet("log-level") && (logLevel.isEmpty() || Log::ParseLogLevel(logLevel) == -1))
    {
      fprintf(stderr, "Error: invalid log level '%s'. Valid levels: debug, info, warn, error, fatal\n", qPrintable(logLevel));
      return EXIT_FAILURE;
    }

    if (parser.isSet("log-level"))
      Log::SetLogLevel(logLevel);

    Log::Init();
    const auto logCleanup=qScopeGuard([]{Log::Cleanup();});

    auto scale = parser.value("scale-factor");
    if (scale.isEmpty() || scale == "auto")
    {
#if QT_VERSION < QT_VERSION_CHECK(5, 14, 0)
      QCoreApplication::setAttribute(Qt::AA_EnableHighDpiScaling);
#endif
    }
    else if (scale != "none")
    {
      qputenv("QT_SCALE_FACTOR", scale.toUtf8());
    }

    auto platform = parser.value("platform");
    if (!(platform.isEmpty() || platform == "default"))
    {
      qputenv("QT_QPA_PLATFORM", platform.toUtf8());
    }
#if defined(Q_OS_UNIX) && !defined(Q_OS_DARWIN) && !defined(Q_OS_ANDROID) && QT_VERSION < QT_VERSION_CHECK(6, 5, 0)
    // Force xcb on Qt < 6.5 due to mpvqt wayland requiring >=6.5
    else if (platform.isEmpty() || platform == "default")
    {
      qputenv("QT_QPA_PLATFORM", "xcb");
    }
#endif

    QStringList chromiumFlags;
#ifdef Q_OS_LINUX
    // Disable QtWebEngine's automatic MPRIS registration - we handle it ourselves
    chromiumFlags << "--disable-features=MediaSessionService,HardwareMediaKeyHandling";
#endif
    // Disable pinch-to-zoom if browser zoom is not allowed
    QVariant allowZoom = SettingsComponent::readPreinitValue(SETTINGS_SECTION_MAIN, "allowBrowserZoom");
    if (allowZoom.isValid() && !allowZoom.toBool())
      chromiumFlags << "--disable-pinch";

    if (parser.isSet("ignore-certificate-errors"))
      chromiumFlags << "--ignore-certificate-errors";

    // Qt 6 only consumes Chromium arguments after --webEngineArgs, or from
    // this environment variable. Merely accepting --disable-gpu in our own
    // parser does not disable WebEngine's GPU compositor.
    if (parser.isSet("disable-gpu"))
      chromiumFlags << "--disable-gpu";

    if (!chromiumFlags.isEmpty())
    {
      const QByteArray inheritedFlags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS");
      const QByteArray separator = inheritedFlags.isEmpty() ? QByteArray() : QByteArray(" ");
      qputenv("QTWEBENGINE_CHROMIUM_FLAGS",
              inheritedFlags + separator + chromiumFlags.join(" ").toUtf8());
    }

    if (parser.isSet("remote-debugging-port"))
      qputenv("QTWEBENGINE_REMOTE_DEBUGGING", parser.value("remote-debugging-port").toUtf8());

    // The patched WebEngine keeps compiled GPU programs here, per profile, so
    // the first transitions after a start do not wait for shader compilation.
    if (!qEnvironmentVariableIsSet("TIGEREST_WEBENGINE_SHADER_CACHE"))
      qputenv("TIGEREST_WEBENGINE_SHADER_CACHE", ProfileManager::activeProfile().cacheDir("GPUCache").toLocal8Bit());

    QtWebEngineQuick::initialize();
    QApplication app(newArgc, newArgv);
#ifdef Q_OS_WIN
    ThreadSampler::startFromEnvironment();
#endif
#ifdef Q_OS_MAC
    // Before anything that can run the event loop (the move-to-Applications alert).
    auto* fileOpenFilter = new LocalFileOpenFilter(&app);
#endif

#if defined(Q_OS_WIN) 
    // Setting window icon on OSX will break user ability to change it
    app.setWindowIcon(QIcon(":/images/icon.png"));
#endif

#if defined(Q_OS_LINUX) || defined(Q_OS_FREEBSD)
  	// Set window icon on Linux using system icon theme
  	app.setWindowIcon(QIcon::fromTheme("org.jellyfin.JellyfinDesktop", QIcon(":/images/icon.png")));
    // Set app id for Wayland compositor window icon
    app.setDesktopFileName("org.jellyfin.JellyfinDesktop");
#endif

#if defined(Q_OS_MAC) && defined(NDEBUG)
    // A run on a config folder of its own (the test harness, a trial profile)
    // is not the installed app: the move prompt would only block it.
    if (configDir.isEmpty())
      PFMoveToApplicationsFolderIfNecessary();
#endif

    // A later launch only hands its files over, before it starts a second
    // WebEngine on the running instance's profile and caches.
    UniqueApplication* uniqueApp = new UniqueApplication(&app);
    if (!uniqueApp->ensureUnique(localFiles))
    {
      Log::Cleanup();
      return EXIT_SUCCESS;
    }

    // Configure default WebEngineProfile paths early (profile is already set)
    {
      QWebEngineProfile* defaultProfile = QWebEngineProfile::defaultProfile();
      defaultProfile->setCachePath(ProfileManager::activeProfile().cacheDir("QtWebEngine"));
      defaultProfile->setPersistentStoragePath(ProfileManager::activeProfile().dataDir("QtWebEngine"));
    }

#ifdef Q_OS_UNIX
    // install signals handlers for proper app closing.
    SignalManager signalManager(&app);
    Q_UNUSED(signalManager);
#endif

    detectOpenGLLate();

    // Initialize all the components. This needs to be done
    // early since most everything else relies on it
    //
    ComponentManager::Get().initialize();
    SystemComponent::Get().openLocalFiles(localFiles, true);
#ifdef Q_OS_MAC
    fileOpenFilter->componentsReady();
#endif

    // Rotate temp log to main log file and rotate old logs
    Log::RotateLog();

    qInfo() << "Config directory:" << qUtf8Printable(ProfileManager::activeProfile().dataDir());

    Log::ApplyConfigLogLevel();

    SettingsComponent::Get().setCommandLineValues(parser.optionNames());

    // Set user agent now that SystemComponent is available
    QWebEngineProfile::defaultProfile()->setHttpUserAgent(SystemComponent::Get().getUserAgent());

    // load QtWebChannel so that we can register our components with it.
    QQmlApplicationEngine *engine = Globals::Engine();

    Globals::SetContextProperty("components", &ComponentManager::Get().getQmlPropertyMap());
    // QML only: the web channel never sees it (see SettingsComponent::setValue).
    Globals::SetContextProperty("hostSettings", new HostSettings(engine));
    Globals::SetContextProperty("addressPage", SystemComponent::Get().addressPage());
    auto* nativePages = NativePages::Get().host();
    Globals::SetContextProperty("nativePages", nativePages);
#ifdef TIGEREST_NATIVE_PAGES
    NativeKit::Options pictures;
    pictures.folder = ProfileManager::activeProfile().cacheDir("pictures");
    pictures.userAgent = SystemComponent::Get().getUserAgent().toUtf8();
    pictures.ignoreTlsErrors = [] { return SettingsComponent::Get().ignoreSSLErrors(); };
    // As the client's other requests. Read again only when a setting has changed: a bundle holds some hundred certificates.
    pictures.tls = [] {
      static int told = -1;
      static QSslConfiguration tls;
      const int now = (SettingsComponent::Get().ignoreSSLErrors() ? 1 : 0) | (SettingsComponent::Get().autodetectCertBundle() ? 2 : 0);
      if (now != told) { told = now; tls = SystemComponent::Get().getSSLConfiguration(); }
      return tls;
    };
    NativeKit::install(engine, pictures);
    for (const QString& topic : NativeKit::topics())
      NativePages::Get().setRawConsumer(topic, &NativeKit::consume);
    QObject::connect(nativePages, &NativePagesHost::reset, nativePages, &NativeKit::forget);
#else
    nativePages->fail(QStringLiteral("this build has no native pages"));
#endif

    // the only way to detect if QML parsing fails is to hook to this signal and then see
    // if we get a valid object passed to it. Any error messages will be reported on stderr
    // but since no normal user should ever see this it should be fine
    //
    QObject::connect(engine, &QQmlApplicationEngine::objectCreated, [&](QObject* object, const QUrl& url)
    {
      Q_UNUSED(url);

      if (object == nullptr)
        throw FatalException(QObject::tr("Failed to parse application engine script."));

      QQuickWindow* window = Globals::MainWindow();
      QObject::connect(window, &QQuickWindow::frameSwapped, window, [] { MainThreadWatchdog::countFrame(); }, Qt::DirectConnection);
#ifdef Q_OS_WIN
      ThreadSampler::recordFramesFromEnvironment(window);
#endif

      // Set window flags for proper popup handling (e.g., WebEngineView dropdowns)
      window->setFlags(window->flags() | Qt::WindowFullscreenButtonHint);

      // Install event filter for proper event handling
      window->installEventFilter(new EventFilter(window));

      // Install application event filter to catch popup window creation early
      class PopupFixer : public QObject {
        QQuickWindow* m_mainWindow;
      public:
        PopupFixer(QQuickWindow* mainWin) : m_mainWindow(mainWin) {}
        bool eventFilter(QObject* obj, QEvent* event) override {
          auto* win = qobject_cast<QWindow*>(obj);
          if (!win || win == m_mainWindow) {
            return QObject::eventFilter(obj, event);
          }

          // Fix WebEngineView popup flags to accept focus
          if (event->type() == QEvent::Show) {
            Qt::WindowFlags flags = win->flags();

            // Only fix WebEngineView dropdowns (Tool + FramelessWindowHint + WindowStaysOnTopHint)
            // Don't touch other windows (e.g., MPV-related)
            bool isWebEnginePopup = (flags & Qt::Tool) &&
                                     (flags & Qt::FramelessWindowHint) &&
                                     (flags & Qt::WindowStaysOnTopHint);

            if (!isWebEnginePopup) {
              return QObject::eventFilter(obj, event);
            }

            if (win->transientParent() == nullptr) {
              win->setTransientParent(m_mainWindow);
            }

            if (win->modality() != Qt::NonModal) {
              win->setModality(Qt::NonModal);
            }

            // WebEngineView creates popups with Qt::Tool | WindowDoesNotAcceptFocus
            // which prevents interaction. Change to Qt::Popup to accept focus.
            flags &= ~Qt::Tool;
            flags |= Qt::Popup;
            flags &= ~Qt::WindowDoesNotAcceptFocus;
            win->setFlags(flags);
          }

          return QObject::eventFilter(obj, event);
        }
      };
      app.installEventFilter(new PopupFixer(window));

      QObject* webChannel = qvariant_cast<QObject*>(window->property("webChannel"));
      Q_ASSERT(webChannel);
      ComponentManager::Get().setWebChannel(qobject_cast<QWebChannel*>(webChannel));

      // Initialize WindowManager with window reference
      WindowManager::Get().initializeWindow(window);

      // Handle other app focus by raising window
      QObject::connect(uniqueApp, &UniqueApplication::otherApplicationStarted, [](const QStringList& files) {
        WindowManager::Get().raiseWindow();
        SystemComponent::Get().openLocalFiles(files);
      });
    });
#ifdef Q_OS_WIN
    if (graphicsApi == QSGRendererInterface::Direct3D11)
      WindowBuffers::install();
    if (graphicsApi == QSGRendererInterface::Direct3D11 && qEnvironmentVariableIntValue("TIGEREST_COMPOSED_WINDOW") == 1)
      app.installEventFilter(new ComposedWindow(&app));

    // No QML MpvVideoItem may create mpv before the verified VSScript runtime
    // is activated. Failures finish this gate and retain base playback.
    app.setQuitOnLastWindowClosed(false);
    RifeStartupDialog rifeStartup;
    rifeStartup.begin();
    auto& rifePlayer=PlayerComponent::Get();
    QObject::connect(&rifePlayer,&PlayerComponent::rifeExtensionStatusChanged,&rifeStartup,
        &RifeStartupDialog::updateStatus);
    // The extension finishes before configure() starts the runtime probe, and
    // that probe has no progress events. Refresh only while this gate is held.
    QTimer rifeStartupStatus;
    rifeStartupStatus.setInterval(250);
    QObject::connect(&rifeStartupStatus,&QTimer::timeout,&rifeStartup,[&]{
      rifeStartup.updateStatus(rifePlayer.rifeExtensionStatus());
    });
    rifeStartupStatus.start();
    QObject::connect(&rifePlayer,&PlayerComponent::windowsRifeStartupFinished,engine,[&]{
      rifeStartupStatus.stop();
      rifeStartup.finish();
      engine->load(QUrl(QStringLiteral("qrc:/webview.qml")));
      app.setQuitOnLastWindowClosed(true);
    },Qt::SingleShotConnection);
    QFile rifeCatalog(QStringLiteral(":/rife/windows-catalog.json"));
    const auto catalog=rifeCatalog.open(QIODevice::ReadOnly)?QJsonDocument::fromJson(rifeCatalog.readAll()).object():QJsonObject();
    rifePlayer.initializeWindowsRife(Paths::globalDataDir("extensions/rife"),catalog);
#else
    engine->load(QUrl(QStringLiteral("qrc:/webview.qml")));
#endif

    // run our application
    int ret = app.exec();

#ifdef Q_OS_MAC
    if (!PlayerComponent::Get().prepareForShutdown())
      return ret;
#endif

    delete uniqueApp;
    Globals::EngineDestroy();

    return ret;
  }
  catch (FatalException& e)
  {
    qFatal("Unhandled FatalException: %s", qUtf8Printable(e.message()));
    QApplication errApp(argc, argv);

    auto  msg = new ErrorMessage(e.message(), true);
    msg->show();

    errApp.exec();

    return 1;
  }
}

#include "WindowManager.h"
#include "NativePages.h"
#include "core/Globals.h"
#include "settings/SettingsComponent.h"
#include "settings/SettingsSection.h"
#include "player/PlayerComponent.h"
#include "player/MpvVideoItem.h"
#include "display/DisplayComponent.h"
#include "taskbar/TaskbarComponent.h"
#include "input/InputComponent.h"
#include "utils/Utils.h"
#include "system/SystemComponent.h"
#include "system/LocalMedia.h"

#include <QCursor>
#include <QDropEvent>
#include <QEvent>
#include <QMimeData>
#include <QGuiApplication>
#include <QScreen>
#include <QDebug>
#include <QQmlProperty>
#include <utility>

#include <QOpenGLContext>
#include <QOpenGLFunctions>
#if defined(Q_OS_WIN)
#include <qpa/qplatformwindow_p.h>
#include <QLibrary>
#include <QPlatformSurfaceEvent>
#include <windows.h>
#include <shellapi.h>

namespace {
void applyWindowsTitleBar(QWindow* window)
{
  if (!window || !window->handle()) return;
  using SetAttribute = HRESULT (WINAPI *)(HWND, DWORD, LPCVOID, DWORD);
  static const auto setAttribute = reinterpret_cast<SetAttribute>(
      QLibrary::resolve(QStringLiteral("dwmapi"), "DwmSetWindowAttribute"));
  if (!setAttribute) return;
  const auto handle = reinterpret_cast<HWND>(window->winId());
  const BOOL dark = TRUE;
  // Windows 10 before 20H1 uses attribute 19; unsupported colors are ignored.
  if (FAILED(setAttribute(handle, 20, &dark, sizeof(dark))))
    setAttribute(handle, 19, &dark, sizeof(dark));
  const COLORREF caption = RGB(17, 20, 27);
  const COLORREF text = RGB(240, 242, 247);
  setAttribute(handle, 35, &caption, sizeof(caption));
  setAttribute(handle, 36, &text, sizeof(text));
}
}
#endif


///////////////////////////////////////////////////////////////////////////////////////////////////
WindowManager& WindowManager::Get()
{
  static WindowManager instance;
  return instance;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
WindowManager::WindowManager(QObject* parent)
  : ComponentBase(parent),
    m_window(nullptr),
    m_webView(nullptr),
    m_enforcingZoom(false),
    m_ignoreFullscreenSettingsChange(0),
    m_cursorVisible(true),
    m_cursorInsideWindow(true),
    m_cursorOverrideActive(false),
    m_previousVisibility(QWindow::Windowed),
    m_isFullScreen(false),
    m_playbackSessionActive(false),
    m_playbackSessionStartedFullScreen(false),
    m_playbackSessionEnteredFullScreen(false),
    m_mainWindowHiddenForNativePlayback(false),
    m_nativePlaybackPreviousVisibility(QWindow::Windowed),
    m_geometrySaveTimer(nullptr),
    m_initialSize(),
    m_initialScreenSize()
{
  m_playbackSessionEnding.setSingleShot(true);
  m_playbackSessionEnding.setInterval(3000);
  connect(&m_playbackSessionEnding, &QTimer::timeout, this, [this] {
    const QElapsedTimer expected = m_nextPlaybackExpected;
    const bool full = isFullScreen();
    endPlaybackSession();
    m_nextPlaybackExpected = expected;   // a slow server: it may still follow
    if (full)
      m_fullScreenGivenUp.start();
  });
#if defined(Q_OS_WIN)
  qApp->installNativeEventFilter(this);
#endif
#if defined(Q_OS_MAC)
  // A window shown while mpv's full screen is still in front is taken into
  // full screen by macOS, and stays there when the session is over by then; a
  // film that follows opens in a small window beside it. So the library waits,
  // also for a film that is on its way, but not for long.
  connect(&m_nativeLibraryReturn, &QTimer::timeout, this, [this] {
    m_nativeLibraryReturn.setInterval(20);
    if (m_nativeLibraryReturnSince.elapsed() < 2000 &&
        (MpvVideoItem::macPlaybackWindowFullScreen() || MpvVideoItem::macLeavingFullScreenSpace() ||
         PlayerComponent::Get().nativeFilmComing()))
      return;
    m_nativeLibraryReturn.stop();
    showLibraryAgain();
  });
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
WindowManager::~WindowManager()
{
#if defined(Q_OS_WIN)
  if (qApp)
    qApp->removeNativeEventFilter(this);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::componentPostInitialize()
{
  // Window not available yet - will be initialized via initializeWindow()
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::initializeWindow(QQuickWindow* window)
{
  m_window = window;

  if (!m_window)
  {
    qCritical() << "WindowManager: Failed to get main window";
    return;
  }

  // Initialize components that need window reference
  PlayerComponent::Get().setWindow(m_window);
  DisplayComponent::Get().setApplicationWindow(m_window);
  TaskbarComponent::Get().setWindow(m_window);

#if defined(Q_OS_MAC)
  connect(&PlayerComponent::Get(), &PlayerComponent::windowVisible,
          this, &WindowManager::updateNativePlaybackWindow,
          Qt::UniqueConnection);
  connect(&PlayerComponent::Get(), &PlayerComponent::proModeChanged, this, [this](bool active) {
    if (active)
      beginMacProMode();
    else
      endMacProMode();
  });
  OSXUtils::InstallSettingsMenuItem(m_window);
#endif

  // Install event filter to track cursor enter/leave
  m_window->installEventFilter(this);
#if defined(Q_OS_WIN)
  configureNativeWindowFrame();
  applyWindowsTitleBar(m_window);
#endif

  // Register host command for fullscreen toggle
  InputComponent::Get().registerHostCommand("fullscreen", this, "toggleFullscreen");

  // Load and apply saved geometry
  loadGeometry();

  // Connect to settings
  connectSettings();

  // Apply initial settings
  applySettings();

  // Setup screen management
  updateScreens();

  // Debounced disk sync timer (30s)
  // Values are written to memory immediately, timer syncs to disk
  m_geometrySaveTimer = new QTimer(this);
  m_geometrySaveTimer->setSingleShot(true);
  m_geometrySaveTimer->setInterval(30000);
  connect(m_geometrySaveTimer, &QTimer::timeout, this, []() {
    // STATE section is storage, so use saveStorage()
    SettingsComponent::Get().saveStorage();
  });

  // Connect to window visibility changes (for fullscreen tracking)
  const QWindow::Visibility initialVisibility = m_window->visibility();
  m_wasShown = initialVisibility != QWindow::Hidden;
  m_isFullScreen = initialVisibility == QWindow::FullScreen;
  if (initialVisibility != QWindow::FullScreen && initialVisibility != QWindow::Hidden)
    m_previousVisibility = initialVisibility;
  connect(m_window, &QQuickWindow::visibilityChanged,
          this, &WindowManager::onVisibilityChanged);
  // The bar of the native pages was made before this window was known, and took it for one that is not full screen.
  if (m_isFullScreen)
  {
    letTaskbarMinimize();
    emit fullScreenSwitched();
  }

  // Separate handlers for size and position
  // Use deferred save to ensure windowState is updated before checking
  // (geometry signals fire before state signals during maximize transition)
  // One save for the width, height and state that change together: while the window is being resized each of them
  // comes with every step.
  auto scheduleSizeSave = [this]() {
    if (std::exchange(m_sizeSaveQueued, true))
      return;
    QTimer::singleShot(0, this, [this]() {
      m_sizeSaveQueued = false;
      if (m_window) {
        saveWindowSize();
        m_geometrySaveTimer->start();  // Debounced disk sync
      }
    });
  };

  auto schedulePositionSave = [this]() {
    if (std::exchange(m_positionSaveQueued, true))
      return;
    QTimer::singleShot(0, this, [this]() {
      m_positionSaveQueued = false;
      if (m_window) {
        saveWindowPosition();
        m_geometrySaveTimer->start();  // Debounced disk sync
      }
    });
  };

  // Connect to window state changes (for maximize tracking)
  connect(m_window, &QWindow::windowStateChanged, this, scheduleSizeSave);

  // Size tracking
  connect(m_window, &QQuickWindow::widthChanged, this, scheduleSizeSave);
  connect(m_window, &QQuickWindow::heightChanged, this, scheduleSizeSave);

  // Position tracking only on non-Wayland (Wayland compositor controls positioning)
  if (!isWayland())
  {
    connect(m_window, &QQuickWindow::xChanged, this, schedulePositionSave);
    connect(m_window, &QQuickWindow::yChanged, this, schedulePositionSave);
  }

  // Connect to application shutdown
  connect(qApp, &QGuiApplication::aboutToQuit,
          this, &WindowManager::saveGeometrySlot);

  // Find web view and connect to zoom changes
  m_webView = m_window->findChild<QQuickItem*>("web");
  if (m_webView)
  {
    connect(m_webView, SIGNAL(zoomFactorChanged(qreal)), this, SLOT(onZoomFactorChanged()));
    enforceZoom();
    // Of the pages, only the bundled server chooser may change which server the client opens.
    QPointer<QQuickItem> view = m_webView;
    SettingsComponent::Get().setChooserPageCheck([view] {
      return view && view->property("url").toUrl().scheme() == QLatin1String("qrc");
    });
    NativePages::Get().setPageAddress([view] { return view ? view->property("url").toUrl() : QUrl(); });
  }

  m_infoTimer = new QTimer(this);
  m_infoTimer->setInterval(1000);

  m_systemDebugInfo = SystemComponent::Get().debugInformation();

  connect(m_infoTimer, &QTimer::timeout, this, &WindowManager::updateDebugInfo);
  connect(m_window, &QQuickWindow::beforeSynchronizing, this, &WindowManager::updateOpenGLInfo, static_cast<Qt::ConnectionType>(Qt::DirectConnection|Qt::SingleShotConnection));

  QQmlProperty(m_window, "showDebugLayer").connectNotifySignal(this, SLOT(onShowDebugLayerChanged()));
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::setAlwaysOnTop(bool enable)
{
  if (!m_window)
    return;

  Qt::WindowFlags flags = m_window->flags();
  Qt::WindowFlags onTopFlags = Qt::WindowStaysOnTopHint;

#if defined(Q_OS_LINUX) || defined(Q_OS_FREEBSD)
  // X11 needs bypass hint, Wayland doesn't support it
  if (QGuiApplication::platformName() == "xcb")
    onTopFlags |= Qt::X11BypassWindowManagerHint;
#endif

  if (enable)
    m_window->setFlags(flags | onTopFlags);
  else
    m_window->setFlags(flags & ~onTopFlags);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::isAlwaysOnTop() const
{
  if (!m_window)
    return false;

  Qt::WindowFlags checkFlags = Qt::WindowStaysOnTopHint;

#if defined(Q_OS_LINUX) || defined(Q_OS_FREEBSD)
  if (QGuiApplication::platformName() == "xcb")
    checkFlags |= Qt::X11BypassWindowManagerHint;
#endif

  return (m_window->flags() & checkFlags) == checkFlags;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::toggleAlwaysOnTop()
{
  setAlwaysOnTop(!isAlwaysOnTop());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::isWayland() const
{
  return QGuiApplication::platformName() == "wayland";
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::setFullScreen(bool enable)
{
  if (!m_window)
    return;

  if (enable)
    prepareFullscreenComposition();

  // It must not come up over what somebody is doing: the next episode begins, or the last one ends.
  if (isAway())
  {
    if (enable == isFullScreen())
      return;
    m_fullScreenWhenBack = enable;
    onVisibilityChanged(m_window->visibility());
    return;
  }

  m_fullScreenWhenBack.reset();
  if (enable == isFullScreen())
  {
    if (m_isFullScreen != enable)
      onVisibilityChanged(m_window->visibility());
    return;
  }

  if (enable)
  {
    // Use showFullScreen()
    m_window->showFullScreen();
    updateForcedScreen();
  }
  else
  {
    returnFromForcedScreen();
    const QSize pending = m_pendingClientSize;
    m_pendingClientSize = QSize();
    if (pending.isValid())
    {
      m_previousVisibility = QWindow::Windowed;
      // Once the window is back in its normal place.
      QTimer::singleShot(0, this, [this, pending] {
        if (m_window && !isFullScreen())
          resizeClientForVideo(pending);
      });
    }
    // Exit fullscreen: restore to previous state
    qDebug() << "setFullScreen(false): m_previousVisibility=" << m_previousVisibility
             << "(Maximized=" << QWindow::Maximized << ")";
    if (m_previousVisibility == QWindow::Maximized)
    {
      // show() + showMaximized()
      qDebug() << "setFullScreen(false): show + showMaximized";
      m_window->show();
      m_window->showMaximized();
    }
    else
    {
      qDebug() << "setFullScreen(false): restoring to windowed";
      m_window->showNormal();
    }
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::resizeClientForVideo(const QSize& wanted)
{
  if (!m_window || wanted.isEmpty())
    return;
  if (isFullScreen() || (m_window->windowStates() & Qt::WindowFullScreen))
  {
    m_pendingClientSize = wanted;
    return;
  }
  if (m_window->visibility() == QWindow::Maximized)
    m_window->showNormal();

  QSize size = wanted;
  QRect area;
  if (QScreen* screen = m_window->screen())
  {
    // The frame (title bar, borders) has to fit on the screen too.
    area = screen->availableGeometry().marginsRemoved(m_window->frameMargins());
    if (size.width() > area.width() || size.height() > area.height())
      size = size.scaled(area.size(), Qt::KeepAspectRatio);
  }
  size = size.expandedTo(WINDOWW_MIN_SIZE);
  QRect rect(QPoint(), size);
  rect.moveCenter(m_window->geometry().center());
  if (area.isValid())
  {
    if (rect.right() > area.right())
      rect.moveRight(area.right());
    if (rect.bottom() > area.bottom())
      rect.moveBottom(area.bottom());
    if (rect.left() < area.left())
      rect.moveLeft(area.left());
    if (rect.top() < area.top())
      rect.moveTop(area.top());
  }
  qInfo() << "window-scale: client area" << wanted << "->" << rect;
  if (isWayland())
    m_window->resize(rect.size());
  else
    m_window->setGeometry(rect);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::prepareFullscreenComposition()
{
#if defined(Q_OS_WIN)
  if (!m_window || !PlayerComponent::Get().usingNativeVideoOutput() ||
      QGuiApplication::platformName() != QStringLiteral("windows"))
    return;

  // Native GPU-Next now uses a D3D11 Qt scene. Forcing that scene through the
  // OpenGL border workaround breaks fullscreen presentation pacing on NVIDIA
  // (including with a single display and no WebEngine surface).
  if (m_window->rendererInterface()->graphicsApi() != QSGRendererInterface::OpenGL)
    return;

  // An OpenGL Qt/Emby surface and embedded mpv use separate native
  // swapchains. Borderless OpenGL fullscreen can bypass DWM and present the
  // browser over the video after an NVIDIA display-mode transition. Qt's
  // Windows workaround keeps WS_BORDER (one physical pixel) in fullscreen.
  // Set Qt's own flag before entering fullscreen so it also accounts for the
  // border in geometry/state detection and restores normal styles on exit.
  // https://doc.qt.io/qt-6/windows-issues.html#fullscreen-opengl-based-windows
  m_window->setProperty("_q_has_border_in_fullscreen", true);
  if (auto* nativeWindow = m_window->nativeInterface<QNativeInterface::Private::QWindowsWindow>()) {
    if (!nativeWindow->hasBorderInFullScreen()) {
      nativeWindow->setHasBorderInFullScreen(true);
      qInfo() << "Enabled Windows composed fullscreen for native playback";
    }
  }
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::isFullScreen() const
{
  if (!m_window)
    return false;

  if (m_fullScreenWhenBack)
    return *m_fullScreenWhenBack;
  if (isAway())
    return m_window->windowStates().testFlag(Qt::WindowFullScreen);

  return m_window->visibility() == QWindow::FullScreen;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::isFullScreen(const QWindow* window)
{
  const WindowManager& manager = Get();
  if (window && manager.m_window == window)
    return manager.isFullScreen();
  return window && window->visibility() == QWindow::FullScreen;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::awaitsFullScreen() const
{
  return m_window && isFullScreen() && !(m_window->windowStates() & Qt::WindowFullScreen);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::isAway() const
{
#if defined(Q_OS_MAC)
  // Full screen cannot be minimized there, and the window is hidden while mpv plays in its own.
  return false;
#else
  const QWindow::Visibility visibility = m_window->visibility();
  return visibility == QWindow::Minimized || (visibility == QWindow::Hidden && m_wasShown);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::requestPlaybackFullScreen()
{
#if defined(Q_OS_MAC)
  // Native mpv owns a separate Cocoa window and enters fullscreen on load.
  // Fullscreening the browser here creates an extra Space and overwrites the
  // visibility saved before the browser is hidden for native playback.
  if (PlayerComponent::Get().usingNativeVideoOutput())
    return;
#endif
  // Off: it plays in the window as it is. In full screen it stays there, which is somebody's own choice too,
  // also when the server took so long for the next episode that the window had become small meanwhile.
  const bool goesOn = m_fullScreenGivenUp.isValid() && !m_fullScreenGivenUp.hasExpired(30000);
  m_fullScreenGivenUp.invalidate();
  if (goesOn || SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "playbackFullscreen").toBool())
    setFullScreen(true);
  // Somebody else has begun it, in a room or with a remote control: without the window there is only a sound.
  if (std::exchange(m_playbackIsFirst, false) && m_window && isAway())
    raiseWindow();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::beginPlaybackSession()
{
  m_playbackSessionEnding.stop();   // the session goes on, and remembers what the window was before the first one
  // The next episode follows within seconds, longer when the server is slow.
  m_playbackIsFirst = !m_nextPlaybackExpected.isValid() || m_nextPlaybackExpected.hasExpired(30000);
#if defined(Q_OS_MAC)
  m_playbackBegun = true;
#endif
  if (!m_window || m_playbackSessionActive)
    return;

  prepareFullscreenComposition();

  m_playbackSessionActive = true;
  m_playbackSessionStartedFullScreen = isFullScreen();
  m_playbackSessionEnteredFullScreen = false;
  if (nativePlaybackOwnsCursor())
  {
    releaseCursorOverrideForNativePlayback();
    m_cursorVisible = true;
  }
  qDebug() << "Playback window session started; initially fullscreen="
           << m_playbackSessionStartedFullScreen;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::endPlaybackSessionSoon(bool ended)
{
  if (m_playbackSessionActive && !m_playbackSessionStartedFullScreen && isFullScreen())
    m_playbackSessionEnding.start();
  else
    endPlaybackSession();
  if (ended)
    m_nextPlaybackExpected.start();
  else
    m_nextPlaybackExpected.invalidate();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::endPlaybackSession()
{
  m_playbackSessionEnding.stop();
  m_nextPlaybackExpected.invalidate();
  m_fullScreenGivenUp.invalidate();
  if (!m_playbackSessionActive)
    return;

  const bool nativeCursorWasOwned = nativePlaybackOwnsCursor();
  const bool restorePreviousState = !m_playbackSessionStartedFullScreen &&
                                    (m_playbackSessionEnteredFullScreen || isFullScreen());
  m_playbackSessionActive = false;
  m_playbackSessionStartedFullScreen = false;
  m_playbackSessionEnteredFullScreen = false;

  if (restorePreviousState)
    setFullScreen(false);

  if (nativeCursorWasOwned)
  {
    releaseCursorOverrideForNativePlayback();
    m_cursorVisible = true;
  }

  // windowVisible(false) normally restores the main window first. Keep this
  // fallback for startup errors and cancellation paths where no VO appeared.
  updateNativePlaybackWindow(false);

  qDebug() << "Playback window session ended; restored previous state="
           << restorePreviousState;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateNativePlaybackWindow(bool visible)
{
#if defined(Q_OS_MAC)
  if (!m_window || !PlayerComponent::Get().usingNativeVideoOutput())
    return;

  if (visible)
    m_nativeLibraryReturn.stop();   // the next film has come first
  if (visible && !m_mainWindowHiddenForNativePlayback)
  {
    const QWindow::Visibility current = m_window->visibility();
    m_nativePlaybackPreviousVisibility = current == QWindow::Hidden
        ? QWindow::Windowed : current;
    m_mainWindowHiddenForNativePlayback = true;
    m_window->hide();
    qInfo() << "macOS native playback visible; Emby window hidden";
    return;
  }

  if (!visible && m_mainWindowHiddenForNativePlayback && !m_nativeLibraryReturn.isActive())
  {
    // After a film that ran to its end the session goes on for the next one,
    // in the full screen that macOS gives the library, and is ended there.
    // A library that was in full screen goes back to it at once, too.
    if (PlayerComponent::Get().nativeFilmRanOut() || m_nativePlaybackPreviousVisibility == QWindow::FullScreen)
    {
      showLibraryAgain();
      return;
    }
    m_nativeLibraryReturnSince.start();
    m_nativeLibraryReturn.start(0);
  }
#else
  Q_UNUSED(visible)
#endif
}

#if defined(Q_OS_MAC)
///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::showLibraryAgain()
{
  const QWindow::Visibility restoreVisibility = m_nativePlaybackPreviousVisibility;
  m_mainWindowHiddenForNativePlayback = false;
  QTimer::singleShot(0, this, [this, restoreVisibility]() {
    if (!m_window || m_mainWindowHiddenForNativePlayback)
      return;
    m_window->setVisibility(restoreVisibility);
    m_window->raise();
    m_window->requestActivate();
    qInfo() << "macOS native playback ended; Emby window restored";
  });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::waitForMacProStep(quint64 serial, int attempts, std::function<bool()> ready,
                                      std::function<void()> then)
{
  if (serial != m_macProSerial)
    return;
  if (ready() || attempts <= 0)
  {
    then();
    return;
  }
  QTimer::singleShot(50, this, [=]() { waitForMacProStep(serial, attempts - 1, ready, then); });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::beginMacProMode()
{
  if (!m_window || !PlayerComponent::Get().usingNativeVideoOutput() || m_macProMode)
    return;
  auto* video = m_window->findChild<MpvVideoItem*>(QStringLiteral("video"));
  if (!video)
    return;
  m_macProMode = true;
  const quint64 serial = ++m_macProSerial;
  m_macProSavedGeometry = m_window->geometry();
  // PlayerComponent::setProMode has asked mpv to leave fullscreen.
  const bool fullscreen = PlayerComponent::Get().proStartedFullScreen();
  MpvVideoItem::macFullScreenTransitionActive();  // starts observing transitions
  waitForMacProStep(serial, 80, [video]() {
    return !video->macPlaybackWindowFullScreen() && !MpvVideoItem::macFullScreenTransitionActive();
  }, [=]() {
    if (serial != m_macProSerial)
      return;
    const QRect frame = video->macPlaybackWindowGeometry();
    if (fullscreen)
    {
      m_window->showFullScreen();
    }
    else
    {
      if (frame.width() > 200 && frame.height() > 150)
        m_window->setGeometry(frame);
      m_window->show();
    }
    m_window->raise();
    m_window->requestActivate();
    qInfo() << "Professional mode: page window shown" << (fullscreen ? "fullscreen" : "windowed") << frame;
    // Attach after the page's window has finished entering fullscreen: a
    // child added during the transition keeps the window where it was.
    waitForMacProStep(serial, 80, [=]() {
      return m_window->isExposed() && !MpvVideoItem::macFullScreenTransitionActive() &&
             (!fullscreen || MpvVideoItem::macWindowFullScreen(m_window));
    }, [=]() {
      if (serial == m_macProSerial && m_macProMode)
        video->setMacProAttached(true);
    });
  });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::settleLibraryAfterMacProMode()
{
  // Playback still runs in mpv's window: the library stays hidden. When
  // playback ended meanwhile, updateNativePlaybackWindow restores it; the
  // page's window is on the screen already, and stays there.
  if (m_nativeLibraryReturn.isActive() && !PlayerComponent::Get().nativeFilmComing())
  {
    m_nativeLibraryReturn.stop();
    showLibraryAgain();
  }
  else if (m_mainWindowHiddenForNativePlayback)
  {
    m_window->hide();
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::endMacProMode()
{
  if (!m_macProMode || !m_window)
    return;
  m_macProMode = false;
  const quint64 serial = ++m_macProSerial;
  auto* video = m_window->findChild<MpvVideoItem*>(QStringLiteral("video"));
  const bool fullscreen = isFullScreen();
  // The child window leaves after the page's window left its fullscreen
  // Space, so mpv's window comes back on the desktop it played on.
  if (fullscreen)
    m_window->showNormal();
  waitForMacProStep(serial, 80, [this]() {
    return !MpvVideoItem::macWindowFullScreen(m_window) && !MpvVideoItem::macFullScreenTransitionActive();
  }, [=]() {
    if (video)
      video->setMacProAttached(false);
    settleLibraryAfterMacProMode();
    if (m_macProSavedGeometry.isValid())
      m_window->setGeometry(m_macProSavedGeometry);
    PlayerComponent::Get().restorePlaybackFullScreen(fullscreen);
    qInfo() << "Professional mode: page window released; playback fullscreen" << fullscreen;
  });
}
#endif

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::toggleFullscreen()
{
  setFullScreen(!isFullScreen());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::setCursorVisibility(bool visible)
{
  if (nativePlaybackOwnsCursor())
  {
    m_cursorVisible = visible;
    releaseCursorOverrideForNativePlayback();
    return;
  }

  // The covered web page no longer sees the mouse and may take it for idle.
  if (!visible && NativePages::Get().host()->active())
    return;

  if (visible == m_cursorVisible)
    return;

  m_cursorVisible = visible;

  if (visible)
  {
    if (m_cursorOverrideActive)
    {
      qApp->restoreOverrideCursor();
      m_cursorOverrideActive = false;
    }
  }
  else
  {
    qApp->setOverrideCursor(QCursor(Qt::BlankCursor));
    m_cursorOverrideActive = true;
  }

#ifdef Q_OS_MAC
  // Only apply macOS global cursor hiding when cursor is inside window
  if (m_cursorInsideWindow)
    OSXUtils::SetCursorVisible(visible);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::nativePlaybackOwnsCursor() const
{
  return m_playbackSessionActive && PlayerComponent::Get().usingNativeVideoOutput();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::releaseCursorOverrideForNativePlayback()
{
  if (m_cursorOverrideActive)
  {
    qApp->restoreOverrideCursor();
    m_cursorOverrideActive = false;
  }

#ifdef Q_OS_MAC
  if (m_cursorInsideWindow)
    OSXUtils::SetCursorVisible(true);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::configureNativeWindowFrame()
{
#if defined(Q_OS_WIN)
  if (!m_window || QGuiApplication::platformName() != QStringLiteral("windows") ||
      !m_window->property("customTitleBarEnabled").toBool())
    return;

  // FramelessWindowHint removes WS_THICKFRAME and makes Qt emulate maximize
  // with MoveWindow. Keep the real Windows frame/state for Snap and drag-to-
  // restore; nativeEventFilter removes only its non-client appearance.
  const Qt::WindowFlags flags = m_window->flags();
  if (flags & Qt::FramelessWindowHint)
    m_window->setFlags((flags & ~Qt::FramelessWindowHint) | Qt::WindowTitleHint);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::nativeEventFilter(const QByteArray& eventType, void* message, qintptr* result)
{
#if defined(Q_OS_WIN)
  if (eventType != "windows_generic_MSG" || !m_window || !m_window->handle() ||
      !m_window->property("customTitleBarEnabled").toBool())
    return false;
  const MSG* msg = static_cast<MSG*>(message);
  if (msg->hwnd != reinterpret_cast<HWND>(m_window->winId()) ||
      msg->message != WM_NCCALCSIZE)
    return false;

  // Qt deliberately removes WS_THICKFRAME for fullscreen. Leave that path
  // untouched, including its one-pixel OpenGL composition workaround.
  if (!(GetWindowLongPtr(msg->hwnd, GWL_STYLE) & WS_THICKFRAME))
    return false;

  RECT* client = msg->wParam
      ? &reinterpret_cast<NCCALCSIZE_PARAMS*>(msg->lParam)->rgrc[0]
      : reinterpret_cast<RECT*>(msg->lParam);
  if (IsZoomed(msg->hwnd)) {
    // Windows includes an invisible resize border around a maximized window.
    // Use this monitor's physical work area so neither content nor taskbar is
    // covered, also with negative monitor origins and per-monitor DPI.
    MONITORINFO monitor{sizeof(MONITORINFO)};
    if (GetMonitorInfo(MonitorFromRect(client, MONITOR_DEFAULTTONEAREST), &monitor)) {
      *client = monitor.rcWork;
      if (EqualRect(&monitor.rcWork, &monitor.rcMonitor)) {
        // Qt 6.9 infers fullscreen solely from the client rectangle. Without
        // a reserved taskbar area, an edge-maximized custom frame therefore
        // loses its title bar. Keep one physical pixel for the autohide
        // taskbar (or the bottom edge on a screen without its own appbar).
        UINT edge = ABE_BOTTOM;
        APPBARDATA appbar{sizeof(APPBARDATA)};
        appbar.rc = monitor.rcMonitor;
        for (const UINT candidate : {ABE_LEFT, ABE_TOP, ABE_RIGHT, ABE_BOTTOM}) {
          appbar.uEdge = candidate;
          if (SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &appbar)) {
            edge = candidate;
            break;
          }
        }
        switch (edge) {
        case ABE_LEFT: ++client->left; break;
        case ABE_TOP: ++client->top; break;
        case ABE_RIGHT: --client->right; break;
        default: --client->bottom; break;
        }
      }
    }
  }
  *result = 0;
  return true;
#else
  Q_UNUSED(eventType);
  Q_UNUSED(message);
  Q_UNUSED(result);
  return false;
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
MpvVideoItem* WindowManager::shownVideo() const
{
  auto* video = m_window->findChild<MpvVideoItem*>(QStringLiteral("video"));
  return video && video->isVisible() && video->player() ? video : nullptr;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// Videos dropped on the window play in it, whatever page is shown. A playing video takes subtitles and danmaku
// too and refuses the rest, which the page behind it would leave for. Without one the page gets everything else.
bool WindowManager::takesDrop(QEvent* event)
{
  const QEvent::Type type = event->type();
  if (type != QEvent::DragEnter && type != QEvent::DragMove && type != QEvent::DragLeave && type != QEvent::Drop)
    return false;
  if (type == QEvent::DragEnter)
  {
    const QList<QUrl> urls = static_cast<QDropEvent*>(event)->mimeData()->urls();
    m_droppedVideos = LocalMedia::droppedVideos(urls);
    const MpvVideoItem* video = m_droppedVideos.isEmpty() ? shownVideo() : nullptr;
    m_droppedOnVideo = video ? LocalMedia::droppedOnVideo(urls, video->player()->danmakuLoaded()) : LocalMedia::ForVideo();
    m_dropRefused = video && m_droppedOnVideo.isEmpty();
  }
  const bool taken = !m_droppedVideos.isEmpty() || !m_droppedOnVideo.isEmpty(), refused = m_dropRefused;
  if (!taken && !refused)
    return false;
  if (type != QEvent::DragLeave)
  {
    static_cast<QDropEvent*>(event)->setDropAction(taken ? Qt::CopyAction : Qt::IgnoreAction);
    event->setAccepted(taken);
  }
  if (type == QEvent::DragLeave || type == QEvent::Drop)
  {
    const QStringList videos = std::exchange(m_droppedVideos, {});
    const LocalMedia::ForVideo forVideo = std::exchange(m_droppedOnVideo, {});
    m_dropRefused = false;
    if (type == QEvent::Drop && !videos.isEmpty())
    {
      raiseWindow();
      SystemComponent::Get().openLocalFiles(videos);
    }
    else if (const MpvVideoItem* video = type == QEvent::Drop ? shownVideo() : nullptr)
      video->player()->addDroppedFiles(forVideo.subtitles, forVideo.danmaku);
  }
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::eventFilter(QObject* watched, QEvent* event)
{
  if (watched == m_window)
  {
#if defined(Q_OS_WIN)
    if (event->type() == QEvent::WinIdChange ||
        (event->type() == QEvent::PlatformSurface &&
         static_cast<QPlatformSurfaceEvent*>(event)->surfaceEventType() == QPlatformSurfaceEvent::SurfaceCreated))
    {
      QTimer::singleShot(0, this, [this]() {
        configureNativeWindowFrame();
        applyWindowsTitleBar(m_window);
      });
    }
#endif
    if (takesDrop(event))
      return true;
    if (event->type() == QEvent::Enter)
    {
      m_cursorInsideWindow = true;
#ifdef Q_OS_MAC
      // Re-hide cursor if it should be hidden
      if (!m_cursorVisible && !nativePlaybackOwnsCursor())
        OSXUtils::SetCursorVisible(false);
#endif
    }
    else if (event->type() == QEvent::Leave)
    {
      m_cursorInsideWindow = false;
#ifdef Q_OS_MAC
      // Always show cursor when leaving window
      OSXUtils::SetCursorVisible(true);
#endif
    }
  }
  return ComponentBase::eventFilter(watched, event);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::minimize()
{
  if (!m_window)
    return;
#if defined(Q_OS_MAC)
  if (isFullScreen())
    return;
#endif
  // Not showMinimized(): it forgets that the window was maximized or full screen.
  m_window->setWindowStates(m_window->windowStates() | Qt::WindowMinimized);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::letTaskbarMinimize()
{
#if defined(Q_OS_WIN)
  // Qt's full screen has no box to minimize it, and a click on its button in the taskbar did nothing.
  if (!m_window || !m_window->handle() || QGuiApplication::platformName() != QStringLiteral("windows"))
    return;
  const HWND handle = reinterpret_cast<HWND>(m_window->winId());
  const LONG_PTR style = GetWindowLongPtr(handle, GWL_STYLE);
  if (!(style & WS_MINIMIZEBOX))
    SetWindowLongPtr(handle, GWL_STYLE, style | WS_SYSMENU | WS_MINIMIZEBOX);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::raiseWindow()
{
  if (!m_window)
    return;
#if defined(Q_OS_MAC)
  // A film plays in mpv's own window: a second one goes there too, and the library stays hidden.
  if (m_mainWindowHiddenForNativePlayback && !m_macProMode)
  {
    if (!m_nativeLibraryReturn.isActive())
      MpvVideoItem::macRaisePlaybackWindow();
    return;
  }
#endif

  // Restore from minimized state if needed
  if (m_window->windowStates() & Qt::WindowMinimized)
    m_window->setWindowStates(m_window->windowStates() & ~Qt::WindowMinimized);

  // Raise and request activation
  // Note: Wayland blocks requestActivate() for security (prevents focus stealing)
  // On Wayland, window will be raised but user must click to activate
  // show() is showNormal() on Windows: it would end full screen, or a maximized window for good.
  m_window->setVisible(true);
  m_window->raise();
  m_window->requestActivate();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onVisibilityChanged(QWindow::Visibility visibility)
{
  qDebug() << "onVisibilityChanged: visibility=" << visibility
           << "m_previousVisibility=" << m_previousVisibility;

  if (visibility != QWindow::Hidden)
    m_wasShown = true;
  // Minimized or in the tray, a window in full screen comes back to full screen: nothing has ended.
  const bool isFS = isFullScreen();
  if (visibility == QWindow::FullScreen)
  {
    prepareFullscreenComposition();
    letTaskbarMinimize();
  }
  bool wasFS = m_isFullScreen;
  m_isFullScreen = isFS;
  if (!isAway())
  {
    // Until then isFullScreen() goes on to tell what it will be: mpv would hear of a window in between, and ask for it.
    if (m_fullScreenWhenBack)
      QTimer::singleShot(0, this, [this] {
        if (m_fullScreenWhenBack && !isAway())
          setFullScreen(*m_fullScreenWhenBack);
      });
    // Fullscreen ended some other way than setFullScreen(false): nothing to return.
    if (visibility != QWindow::FullScreen)
      m_fullScreenReturnScreen = nullptr;
  }

  if (m_playbackSessionActive && isFS && !m_playbackSessionStartedFullScreen)
    m_playbackSessionEnteredFullScreen = true;

  // Kiosk mode: force back to fullscreen if user tried to exit
  if (!isFS)
  {
    bool forceAlwaysFS = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "forceAlwaysFS").toBool();
    if (forceAlwaysFS)
    {
      setFullScreen(true);
      return;
    }
  }

  // Track previous visibility (only when NOT fullscreen, minimized or hidden)
  // Preserve pre-fullscreen state for restore
  if (visibility != QWindow::FullScreen && visibility != QWindow::Hidden && visibility != QWindow::Minimized)
  {
    qDebug() << "onVisibilityChanged: updating m_previousVisibility from" << m_previousVisibility << "to" << visibility;
    m_previousVisibility = visibility;
  }
  else
  {
    qDebug() << "onVisibilityChanged: NOT updating m_previousVisibility (visibility is FS, minimized or Hidden)";
  }

  // Update fullscreen setting (in-memory only) when state changes
  if (isFS != wasFS)
  {
    SettingsSection* section = SettingsComponent::Get().getSection(SETTINGS_SECTION_MAIN);
    if (section)
      section->setValueNoSave("fullscreen", isFS);

    emit fullScreenSwitched();
  }

  updateWindowState(false);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onScreenAdded(QScreen* screen)
{
  if (!screen)
    return;

  qDebug() << "Screen added:" << screen->name();

  // Connect to new screen's signals
  connect(screen, &QScreen::geometryChanged,
          this, &WindowManager::onScreenGeometryChanged);
  connect(screen, &QScreen::logicalDotsPerInchChanged,
          this, &WindowManager::onScreenDpiChanged);

  updateScreens();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onScreenRemoved(QScreen* screen)
{
  qDebug() << "Screen removed:" << (screen ? screen->name() : "unknown");

  updateScreens();

  // Check if window was on removed screen
  if (m_window && screen && m_currentScreenName == screen->name())
  {
    qDebug() << "Window was on removed screen, moving to primary";
    QScreen* primary = QGuiApplication::primaryScreen();
    if (primary)
      m_window->setScreen(primary);
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onScreenGeometryChanged(const QRect& geometry)
{
  Q_UNUSED(geometry);
  qDebug() << "Screen geometry changed";
  updateScreens();
  updateWindowState();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onScreenDpiChanged(qreal dpi)
{
  Q_UNUSED(dpi);
  qDebug() << "Screen DPI changed";
  updateScreens();
  updateWindowState();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateMainSectionSettings(const QVariantMap& values)
{
  // Fullscreen
  if (values.contains("fullscreen"))
  {
    bool fs = values["fullscreen"].toBool();
    if (fs != isFullScreen())
      setFullScreen(fs);
  }

  // Always on top
  if (values.contains("alwaysOnTop"))
  {
    bool onTop = values["alwaysOnTop"].toBool();
    if (onTop != isAlwaysOnTop())
      setAlwaysOnTop(onTop);
  }

  // Web mode
  if (values.contains("webMode"))
  {
    QString mode = values["webMode"].toString();
    bool desktopMode = (mode == "desktop");
    m_window->setProperty("webDesktopMode", desktopMode);
  }

  // Forced screen
  if (values.contains("forceFSScreen"))
  {
    if (isFullScreen())
      updateForcedScreen();
  }

  // Always fullscreen
  if (values.contains("forceAlwaysFS"))
  {
    bool alwaysFS = values["forceAlwaysFS"].toBool();
    if (alwaysFS && !isFullScreen())
      setFullScreen(true);
  }

  // Startup URL
  if (values.contains("startupurl"))
  {
    QString url = values["startupurl"].toString();
    if (!url.isEmpty())
      m_window->setProperty("webUrl", url);
  }

  // Browser zoom
  if (values.contains("allowBrowserZoom"))
    enforceZoom();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateWindowState(bool saveGeo)
{
  updateCurrentScreen();

  if (saveGeo)
    saveGeometry();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::saveGeometrySlot()
{
  qDebug() << "saveGeometrySlot: called (app shutdown)";

  // Called on app shutdown - stop pending timer and sync immediately
  if (m_geometrySaveTimer && m_geometrySaveTimer->isActive())
  {
    qDebug() << "saveGeometrySlot: stopping pending timer";
    m_geometrySaveTimer->stop();
  }

  saveGeometry();

  qDebug() << "saveGeometrySlot: calling saveStorage()";
  // STATE section is storage, so use saveStorage()
  SettingsComponent::Get().saveStorage();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::loadGeometry()
{
  qDebug() << "loadGeometry: loading...";
  qDebug() << "loadGeometry: sizeWidthKey=" << sizeWidthKey()
           << "sizeHeightKey=" << sizeHeightKey()
           << "maximizedKey=" << maximizedKey();

  QRect rect = loadGeometryRect();
  qDebug() << "loadGeometry: loadGeometryRect returned" << rect;

  // Validate geometry fits in available screens
  if (!fitsInScreens(rect))
  {
    QScreen* primary = QGuiApplication::primaryScreen();
    if (primary)
    {
      QRect screenRect = primary->geometry();
      rect = QRect(
        screenRect.x() + (screenRect.width() - WEBUI_SIZE.width()) / 2,
        screenRect.y() + (screenRect.height() - WEBUI_SIZE.height()) / 2,
        WEBUI_SIZE.width(),
        WEBUI_SIZE.height()
      );
    }
    else
    {
      rect = QRect(0, 0, WEBUI_SIZE.width(), WEBUI_SIZE.height());
    }
  }

  // Apply minimum size
  if (rect.width() < WINDOWW_MIN_SIZE.width())
    rect.setWidth(WINDOWW_MIN_SIZE.width());
  if (rect.height() < WINDOWW_MIN_SIZE.height())
    rect.setHeight(WINDOWW_MIN_SIZE.height());

  // On Wayland, center window (position not restored)
  if (isWayland())
  {
    QScreen* primary = QGuiApplication::primaryScreen();
    if (primary)
    {
      QRect screenRect = primary->geometry();
      rect.moveTo(
        screenRect.x() + (screenRect.width() - rect.width()) / 2,
        screenRect.y() + (screenRect.height() - rect.height()) / 2
      );
    }
  }

  // Restore size first
  m_window->resize(rect.size());
  m_windowedGeometry = rect;

  // Store initial size for tracking if user changed it
  m_initialSize = rect.size();
  QScreen* primary = QGuiApplication::primaryScreen();
  if (primary)
    m_initialScreenSize = primary->geometry().size();

  // Restore to last screen (before position/maximize)
  QScreen* lastScreen = loadLastScreen();
  if (lastScreen)
    m_window->setScreen(lastScreen);

  // Restore position (only on non-Wayland)
  if (!isWayland())
    m_window->setPosition(rect.topLeft());

  // Restore maximized state after size
  bool wasMaximized = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, maximizedKey()).toBool();
  // Fallback to legacy key
  if (!wasMaximized)
    wasMaximized = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, "maximized").toBool();

  if (wasMaximized)
  {
    m_previousVisibility = QWindow::Maximized;
    m_window->setWindowState(Qt::WindowMaximized);
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
// Config key helpers (per-screen-configuration)
QString WindowManager::configKeyPrefix() const
{
  auto screenCount = QGuiApplication::screens().size();
  if (screenCount == 1)
  {
    QScreen* primary = QGuiApplication::primaryScreen();
    if (primary)
    {
      QRect geo = primary->geometry();
      return QString("%1x%2 screen: ").arg(geo.width()).arg(geo.height());
    }
  }
  return QString("%1 screens: ").arg(screenCount);
}

QString WindowManager::sizeWidthKey() const { return configKeyPrefix() + "Width"; }
QString WindowManager::sizeHeightKey() const { return configKeyPrefix() + "Height"; }
QString WindowManager::maximizedKey() const { return configKeyPrefix() + "Window-Maximized"; }
QString WindowManager::positionXKey() const { return configKeyPrefix() + "XPosition"; }
QString WindowManager::positionYKey() const { return configKeyPrefix() + "YPosition"; }
QString WindowManager::screenNameKey() const { return "ScreenName"; }

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::saveWindowSize()
{
  if (!m_window)
    return;

  SettingsSection* section = SettingsComponent::Get().getSection(SETTINGS_SECTION_STATE);
  if (!section)
    return;

  // All of its states: windowState() is only "minimized" for a window that comes back to full screen or maximized.
  bool isMaximized = m_window->windowStates() & Qt::WindowMaximized;
  bool isFullScreen = m_window->windowStates() & Qt::WindowFullScreen;

  qDebug() << "saveWindowSize: windowStates=" << m_window->windowStates()
           << "isMaximized=" << isMaximized << "isFullScreen=" << isFullScreen
           << "currentSize=" << m_window->size()
           << "m_windowedGeometry=" << m_windowedGeometry;

  // Only save size if NOT maximized or fullscreen
  if (!isMaximized && !isFullScreen)
  {
    QSize size = m_window->size();
    m_windowedGeometry.setSize(size);

    // Check if size changed from initial (revert if unchanged)
    QScreen* primary = QGuiApplication::primaryScreen();
    QSize currentScreenSize = primary ? primary->geometry().size() : QSize();
    bool sizeUnchanged = (size == m_initialSize && currentScreenSize == m_initialScreenSize);

    qDebug() << "saveWindowSize: NOT maximized, saving size=" << size
             << "sizeUnchanged=" << sizeUnchanged
             << "m_initialSize=" << m_initialSize;

    if (sizeUnchanged)
    {
      // Revert to default (remove keys)
      qDebug() << "saveWindowSize: reverting to default (size unchanged)";
      section->resetValue(sizeWidthKey());
      section->resetValue(sizeHeightKey());
    }
    else
    {
      // Write to memory (disk sync happens on timer)
      qDebug() << "saveWindowSize: writing" << sizeWidthKey() << "=" << size.width()
               << sizeHeightKey() << "=" << size.height();
      section->setValue(sizeWidthKey(), size.width());
      section->setValue(sizeHeightKey(), size.height());
    }
  }
  else
  {
    qDebug() << "saveWindowSize: IS maximized/fullscreen, NOT saving size, preserving m_windowedGeometry=" << m_windowedGeometry;
  }

  // Revert maximized key when not maximized (if no default exists)
  // Don't change maximized state when in fullscreen (preserve pre-fullscreen state)
  if (!isFullScreen)
  {
    if (!isMaximized)
    {
      qDebug() << "saveWindowSize: resetting maximized key";
      section->resetValue(maximizedKey());
    }
    else
    {
      qDebug() << "saveWindowSize: setting maximized=true, key=" << maximizedKey();
      section->setValue(maximizedKey(), true);
    }
  }
  else
  {
    qDebug() << "saveWindowSize: in fullscreen, not changing maximized key";
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::saveWindowPosition()
{
  if (!m_window)
    return;

  // no-op on Wayland
  if (isWayland())
    return;

  // Skip if maximized. In fullscreen it says on which screen the window starts the next time, but not while that is
  // only for a playback: the client may be closed from the taskbar or the tray before the window has its place again.
  const Qt::WindowStates states = m_window->windowStates();
  if (states & Qt::WindowMaximized)
    return;
  if ((states & Qt::WindowFullScreen) && (!isFullScreen() || (m_playbackSessionActive && !m_playbackSessionStartedFullScreen)))
    return;

  SettingsSection* section = SettingsComponent::Get().getSection(SETTINGS_SECTION_STATE);
  if (!section)
    return;

  m_windowedGeometry.moveTo(m_window->position());

  // Write to memory (disk sync happens on timer)
  section->setValue(positionXKey(), m_window->x());
  section->setValue(positionYKey(), m_window->y());
  section->setValue(screenNameKey(), m_currentScreenName);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::saveGeometry()
{
#if defined(Q_OS_MAC)
  // Professional mode lends the library window to the playback; its size
  // and place then are not the library's.
  if (m_macProMode)
    return;
#endif
  saveWindowSize();
  saveWindowPosition();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QRect WindowManager::loadGeometryRect()
{
  // Read per-screen-configuration keys
  int width = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, sizeWidthKey()).toInt();
  int height = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, sizeHeightKey()).toInt();

  qDebug() << "loadGeometryRect: read width=" << width << "height=" << height
           << "from keys" << sizeWidthKey() << sizeHeightKey();

  // Fallback to legacy geometry string if new keys don't exist
  if (width <= 0 || height <= 0)
  {
    QString geoStr = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, "geometry").toString();
    qDebug() << "loadGeometryRect: falling back to legacy geometry=" << geoStr;
    if (!geoStr.isEmpty())
    {
      QStringList parts = geoStr.split(',');
      if (parts.size() == 4)
      {
        return QRect(parts[0].toInt(), parts[1].toInt(), parts[2].toInt(), parts[3].toInt());
      }
    }
    // No saved geometry - return invalid rect to trigger centering
    qDebug() << "loadGeometryRect: no saved geometry, returning invalid rect";
    return QRect();
  }

  int x = 0, y = 0;
  if (!isWayland())
  {
    x = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, positionXKey()).toInt();
    y = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, positionYKey()).toInt();
  }

  qDebug() << "loadGeometryRect: returning" << QRect(x, y, width, height);
  return QRect(x, y, width, height);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool WindowManager::fitsInScreens(const QRect& rc)
{
  for (QScreen* screen : QGuiApplication::screens())
  {
    if (screen->geometry().intersects(rc))
      return true;
  }
  return false;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateScreens()
{
  // Connect to all screen signals
  for (QScreen* screen : QGuiApplication::screens())
  {
    connect(screen, &QScreen::geometryChanged,
            this, &WindowManager::onScreenGeometryChanged, Qt::UniqueConnection);
    connect(screen, &QScreen::logicalDotsPerInchChanged,
            this, &WindowManager::onScreenDpiChanged, Qt::UniqueConnection);
  }

  // Connect to app screen add/remove
  connect(qApp, &QGuiApplication::screenAdded,
          this, &WindowManager::onScreenAdded, Qt::UniqueConnection);
  connect(qApp, &QGuiApplication::screenRemoved,
          this, &WindowManager::onScreenRemoved, Qt::UniqueConnection);

  updateCurrentScreen();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateCurrentScreen()
{
  QScreen* screen = findCurrentScreen();
  if (screen)
  {
    QString newName = screen->name();
    if (newName != m_currentScreenName)
    {
      qDebug() << "Current screen changed:" << m_currentScreenName << "->" << newName;
      m_currentScreenName = newName;
    }
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QScreen* WindowManager::findCurrentScreen()
{
  if (!m_window)
    return QGuiApplication::primaryScreen();

  QRect windowRect = m_window->geometry();
  QScreen* bestScreen = nullptr;
  int maxIntersect = 0;

  for (QScreen* screen : QGuiApplication::screens())
  {
    QRect intersect = screen->geometry().intersected(windowRect);
    int area = intersect.width() * intersect.height();
    if (area > maxIntersect)
    {
      maxIntersect = area;
      bestScreen = screen;
    }
  }

  return bestScreen ? bestScreen : QGuiApplication::primaryScreen();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QScreen* WindowManager::loadLastScreen()
{
  QString screenName = SettingsComponent::Get().value(SETTINGS_SECTION_STATE, "lastusedscreen").toString();

  if (screenName.isEmpty())
    return QGuiApplication::primaryScreen();

  for (QScreen* screen : QGuiApplication::screens())
  {
    if (screen->name() == screenName)
    {
      qDebug() << "Restored to last screen:" << screenName;
      return screen;
    }
  }

  qDebug() << "Last screen not found:" << screenName << "using primary";
  return QGuiApplication::primaryScreen();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QScreen* WindowManager::forcedFullScreenScreen() const
{
  const QString forcedScreen = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "forceFSScreen").toString();
  if (forcedScreen.isEmpty())
    return nullptr;

  for (QScreen* screen : QGuiApplication::screens())
  {
    if (screen->name() == forcedScreen)
      return screen;
  }

  qDebug() << "Forced screen not found:" << forcedScreen;
  return nullptr;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateForcedScreen()
{
  if (!m_window || m_window->visibility() != QWindow::FullScreen)
    return;

  QScreen* screen = forcedFullScreenScreen();
  if (!screen)
    return;

#if defined(Q_OS_WIN)
  // Windows fullscreen covers the monitor the window is on (Qt asks
  // MonitorFromWindow). setScreen() would only change the screen Qt records,
  // so fullscreen stayed where it was, and leaving it put the window on the
  // forced screen instead; the refresh rate meanwhile followed the recorded
  // screen while the video was still on the old one. Move the fullscreen
  // window itself, and keep where it came from for the way back.
  QScreen* current = findCurrentScreen();
  if (current == screen)
    return;
  qDebug() << "Forcing fullscreen to screen:" << screen->name() << "from" << (current ? current->name() : QString());
  if (!m_fullScreenReturnScreen)
    m_fullScreenReturnScreen = current;
  moveFullScreenWindow(screen);
#else
  qDebug() << "Forcing fullscreen to screen:" << screen->name();
  m_window->setScreen(screen);
  m_window->setVisibility(QWindow::FullScreen);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::moveFullScreenWindow(QScreen* screen)
{
#if defined(Q_OS_WIN)
  if (!m_window || !screen)
    return;
  // QWindow::setGeometry moves the window and its recorded screen together,
  // sizes it for the new screen's DPI and keeps the fullscreen state while it
  // does. The screen change refreshes the playback refresh rate (queued, so
  // it reads the window where it has arrived).
  m_window->setGeometry(screen->geometry());
  // Then exactly the rectangle Qt gives a fullscreen window: the monitor's,
  // which also holds the one-pixel border of composed OpenGL fullscreen.
  const HWND handle = reinterpret_cast<HWND>(m_window->winId());
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (GetMonitorInfoW(MonitorFromWindow(handle, MONITOR_DEFAULTTONEAREST), &monitor))
  {
    const RECT& r = monitor.rcMonitor;
    SetWindowPos(handle, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top,
                 SWP_NOZORDER | SWP_NOACTIVATE);
  }
#else
  Q_UNUSED(screen);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::returnFromForcedScreen()
{
  QPointer<QScreen> screen = m_fullScreenReturnScreen;
  m_fullScreenReturnScreen = nullptr;
#if defined(Q_OS_WIN)
  // Qt restores the window's pre-fullscreen geometry on the screen it has
  // recorded, and moves it to that screen's corner when they do not meet.
  // Bring the fullscreen window back first, so the restore happens where the
  // window came from, within one monitor (no DPI change on the way).
  if (!screen || !m_window || !isFullScreen() || !QGuiApplication::screens().contains(screen.data()))
    return;
  if (findCurrentScreen() == screen)
    return;
  qDebug() << "Returning fullscreen window to screen:" << screen->name();
  moveFullScreenWindow(screen);
#else
  Q_UNUSED(screen);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::connectSettings()
{
  connect(SettingsComponent::Get().getSection(SETTINGS_SECTION_MAIN),
          &SettingsSection::valuesUpdated,
          this, &WindowManager::updateMainSectionSettings);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::applySettings()
{
  // Read and apply all settings
  QVariantMap values;
  // Startup is a preference, whereas main.fullscreen tracks the current
  // session. Reusing the latter would make the last manual toggle change the
  // next launch. The command-line parser has already applied explicit window
  // mode overrides to main.fullscreen, so preserve those when supplied.
  bool commandLineWindowMode = false;
  for (const QString& argument : QCoreApplication::arguments().mid(1)) {
    if (argument == QStringLiteral("--"))
      break;
    if (argument == QStringLiteral("--fullscreen") || argument == QStringLiteral("--windowed") ||
        argument == QStringLiteral("-fullscreen") || argument == QStringLiteral("-windowed"))
      commandLineWindowMode = true;
  }
  values["fullscreen"] = commandLineWindowMode
      ? SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "fullscreen")
      : SettingsComponent::Get().value("home", "startupFullscreen");
  values["alwaysOnTop"] = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "alwaysOnTop");
  values["webMode"] = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "webMode");
  values["forceFSScreen"] = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "forceFSScreen");
  values["forceAlwaysFS"] = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "forceAlwaysFS");
  values["startupurl"] = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "startupurl");

  updateMainSectionSettings(values);
  if (auto* section = SettingsComponent::Get().getSection(SETTINGS_SECTION_MAIN))
    section->setValueNoSave("fullscreen", isFullScreen());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onZoomFactorChanged()
{
  enforceZoom();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateDebugInfo()
{
  QString debugInfo = m_systemDebugInfo;
  debugInfo += DisplayComponent::Get().debugInformation();
  debugInfo += m_openglInfo;

  QString infoString;
  QDebug info(&infoString);
  info << "Qt windowing info:\n";
  info << "  FS: " << m_window->visibility() << "\n";
  info << "  Geo: " << m_window->geometry() << "\n";
  for (QScreen* scr : QGuiApplication::screens())
  {
    info << "  Screen" << scr->name() << scr->geometry() << "\n";
  }
  info << "\n";
  debugInfo += infoString;

  m_window->setProperty("debugInfo", debugInfo);
  m_window->setProperty("videoInfo", PlayerComponent::Get().videoInformation());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::onShowDebugLayerChanged() {
  if(m_window->property("showDebugLayer").toBool()) {
    m_infoTimer->start();
    updateDebugInfo();
  } else {
    m_infoTimer->stop();
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::updateOpenGLInfo() {
  m_openglInfo = "";
  QOpenGLContext* glctx = QOpenGLContext::currentContext();
  if (glctx && glctx->isValid())
  {
    m_openglInfo += "\nOpenGL:\n";
    GLenum syms[4] = {GL_VENDOR, GL_RENDERER, GL_VERSION, GL_SHADING_LANGUAGE_VERSION};
    for (auto sym : syms)
    {
      auto s = glctx->functions()->glGetString(sym);
      if (s)
        m_openglInfo += QString("  ") + QString::fromUtf8(s) + "\n";
    }
    m_openglInfo += "\n";
  }
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void WindowManager::enforceZoom()
{
  if (!m_webView || m_enforcingZoom)
    return;

  bool allowZoom = SettingsComponent::Get().value(SETTINGS_SECTION_MAIN, "allowBrowserZoom").toBool();
  if (!allowZoom)
  {
    qreal currentZoom = m_webView->property("zoomFactor").toReal();
    if (currentZoom != 1.0)
    {
      m_enforcingZoom = true;
      m_webView->setProperty("zoomFactor", 1.0);
      m_enforcingZoom = false;
    }
  }
}

#ifndef WINDOWMANAGER_H
#define WINDOWMANAGER_H

#include <QObject>
#include <functional>
#include <optional>
#include <QAbstractNativeEventFilter>
#include <QElapsedTimer>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRect>
#include <QScreen>
#include <QStringList>
#include <QTimer>
#include <QWindow>
#include "core/ComponentManager.h"
#include "system/LocalMedia.h"

#define WEBUI_MAX_HEIGHT 1440.0
#define WEBUI_SIZE QSize(1280, 720)
#define WINDOWW_MIN_SIZE QSize(213, 120)

class MpvVideoItem;

class WindowManager : public ComponentBase, public QAbstractNativeEventFilter
{
  Q_OBJECT

public:
  static WindowManager& Get();

  explicit WindowManager(QObject* parent = nullptr);
  ~WindowManager() override;

  const char* componentName() override { return "window"; }
  bool componentExport() override { return true; }
  bool componentInitialize() override { return true; }
  void componentPostInitialize() override;

  // Called from main.cpp after window created
  void initializeWindow(QQuickWindow* window);

  // Always on top
  Q_INVOKABLE void setAlwaysOnTop(bool enable);
  Q_INVOKABLE bool isAlwaysOnTop() const;
  Q_INVOKABLE void toggleAlwaysOnTop();

  // Platform detection
  Q_INVOKABLE bool isWayland() const;

  // Fullscreen. Minimized or in the tray, the window stays where it is: what is asked for then shows when it comes
  // back, and until then isFullScreen() tells how it will come back.
  Q_INVOKABLE void setFullScreen(bool enable);
  Q_INVOKABLE bool isFullScreen() const;
  // The same for any window: only the client's own can be on its way to or from full screen.
  static bool isFullScreen(const QWindow* window);
  // Minimized or in the tray, and to be in full screen only when it is back: no reason yet to change the display.
  bool awaitsFullScreen() const;
  // Full screen or not: from the taskbar the window comes back as it was. A Mac's full screen cannot be minimized.
  Q_INVOKABLE void minimize();
  Q_INVOKABLE void requestPlaybackFullScreen();
  Q_INVOKABLE void beginPlaybackSession();
  Q_INVOKABLE void endPlaybackSession();
  // The same, where the next episode may follow at once: a window in full screen stays there and waits a little for
  // beginPlaybackSession(), instead of becoming small and large again between the two. One that is away stays away for
  // the next episode if this one ended by itself, not for a film that somebody has chosen in its place.
  Q_INVOKABLE void endPlaybackSessionSoon(bool ended);
  bool awaitsNextPlayback() const { return m_playbackSessionEnding.isActive(); }
#if defined(Q_OS_MAC)
  // Once for each beginPlaybackSession(): the film loaded next opens in full screen.
  bool takePlaybackBegun() { return std::exchange(m_playbackBegun, false); }
#endif

  // Cursor visibility
  Q_INVOKABLE void setCursorVisibility(bool visible);

  // Event filter for cursor enter/leave tracking
  bool eventFilter(QObject* watched, QEvent* event) override;
  bool nativeEventFilter(const QByteArray& eventType, void* message, qintptr* result) override;

  // Window activation
  Q_INVOKABLE void raiseWindow();

  // mpv's window-scale for the client's window: the client area becomes
  // `size` (the window system's units), centred where the window was and
  // kept on its screen. A maximized window is restored first; a fullscreen
  // one takes the size when it leaves fullscreen, as mpv does.
  void resizeClientForVideo(const QSize& size);

public slots:
  void toggleFullscreen();

signals:
  void fullScreenSwitched();

private slots:
  void onVisibilityChanged(QWindow::Visibility visibility);
  void onScreenAdded(QScreen* screen);
  void onScreenRemoved(QScreen* screen);
  void onScreenGeometryChanged(const QRect& geometry);
  void onScreenDpiChanged(qreal dpi);
  void updateMainSectionSettings(const QVariantMap& values);
  void updateWindowState(bool saveGeo = true);
  void saveGeometrySlot();
  void onZoomFactorChanged();
  void updateDebugInfo();
  void onShowDebugLayerChanged();
  void updateOpenGLInfo();
  void applySettings();

private:
  void configureNativeWindowFrame();
  void prepareFullscreenComposition();
  void letTaskbarMinimize();
  bool isAway() const;                       // minimized, or in the tray
  void updateNativePlaybackWindow(bool visible);
#if defined(Q_OS_MAC)
  void showLibraryAgain();
  // Professional mode while mpv plays in its own Cocoa window: the hidden
  // library window shows the page's panels where the video window was (or
  // fullscreen when it was), and mpv's window becomes its child on the page's
  // video area. Each step waits for the fullscreen transition before it.
  void beginMacProMode();
  void endMacProMode();
  void settleLibraryAfterMacProMode();
  void waitForMacProStep(quint64 serial, int attempts, std::function<bool()> ready, std::function<void()> then);
  bool m_macProMode = false;
  quint64 m_macProSerial = 0;
  QRect m_macProSavedGeometry;
  QTimer m_nativeLibraryReturn;              // runs while mpv's full screen is being left
  QElapsedTimer m_nativeLibraryReturnSince;
  bool m_playbackBegun = false;
#endif
  bool nativePlaybackOwnsCursor() const;
  void releaseCursorOverrideForNativePlayback();
  // Geometry (separate size/position)
  void loadGeometry();
  QRect loadGeometryRect();
  void saveWindowSize();
  void saveWindowPosition();
  void saveGeometry();  // Calls both size and position
  bool fitsInScreens(const QRect& rc);

  // Config key helpers (per-screen-configuration)
  QString configKeyPrefix() const;
  QString sizeWidthKey() const;
  QString sizeHeightKey() const;
  QString maximizedKey() const;
  QString positionXKey() const;
  QString positionYKey() const;
  QString screenNameKey() const;

  // Screens
  void updateScreens();
  void updateCurrentScreen();
  QScreen* findCurrentScreen();
  QScreen* loadLastScreen();
  // 设置 → 指定全屏显示器: the screen fullscreen should cover, or nullptr
  // when none is chosen or it is not connected.
  QScreen* forcedFullScreenScreen() const;
  void updateForcedScreen();
  // Windows: puts the fullscreen window over the whole of another screen,
  // and before fullscreen ends, back on the screen it came from.
  void moveFullScreenWindow(QScreen* screen);
  void returnFromForcedScreen();

  // Settings
  void connectSettings();

  void enforceZoom();
  bool takesDrop(QEvent* event);
  MpvVideoItem* shownVideo() const;          // a film or an episode, not music behind a page

  QPointer<QQuickWindow> m_window;
  QQuickItem* m_webView;
  bool m_enforcingZoom;
  QString m_currentScreenName;
  int m_ignoreFullscreenSettingsChange;
  bool m_cursorVisible;
  bool m_cursorInsideWindow;
  QStringList m_droppedVideos;               // over the window now, still held by the pointer
  LocalMedia::ForVideo m_droppedOnVideo;     // the same, over a playing video
  bool m_dropRefused = false;                // the same: nothing a playing video could use
  bool m_cursorOverrideActive;

  // Window state
  QWindow::Visibility m_previousVisibility;  // State before fullscreen
  // The screen the window was on before fullscreen moved it to the forced one.
  QPointer<QScreen> m_fullScreenReturnScreen;
  std::optional<bool> m_fullScreenWhenBack;  // what was asked for while the window was away, until it is so
  bool m_wasShown = false;                   // hidden from now on means put into the tray
  QElapsedTimer m_nextPlaybackExpected;      // since when
  QElapsedTimer m_fullScreenGivenUp;         // while the next playback was waited for: since when
  bool m_playbackIsFirst = false;            // the session that has begun does not follow another one
  bool m_isFullScreen;
  bool m_playbackSessionActive;
  bool m_playbackSessionStartedFullScreen;
  bool m_playbackSessionEnteredFullScreen;
  bool m_mainWindowHiddenForNativePlayback;
  QWindow::Visibility m_nativePlaybackPreviousVisibility;
  QRect m_windowedGeometry;                  // Geometry when in Windowed state
  QSize m_pendingClientSize;                 // window-scale asked for in fullscreen
  QTimer* m_geometrySaveTimer;               // Debounced disk sync
  QTimer m_playbackSessionEnding;            // runs while the next playback is waited for
  bool m_sizeSaveQueued = false;             // a save of the size waits for the end of this turn of the event loop
  bool m_positionSaveQueued = false;

  // initial size tracking to detect if size changed from default
  QSize m_initialSize;
  QSize m_initialScreenSize;

  // debug info
  QString m_systemDebugInfo;
  QString m_openglInfo;
  QTimer* m_infoTimer;
};

#endif // WINDOWMANAGER_H

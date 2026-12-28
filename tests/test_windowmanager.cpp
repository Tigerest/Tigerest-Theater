#include <QtTest/QtTest>
#include <MpvAbstractItem>
#include <MpvController>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QScopeGuard>
#include <thread>
#include "Paths.h"
#include "core/ProfileManager.h"
#include "settings/SettingsComponent.h"
#if defined(Q_OS_WIN)
#include <qt_windows.h>
#include <imm.h>
#include <ole2.h>
#include <shobjidl.h>
#include <shlguid.h>
#endif
#include "../src/player/PlayerComponent.h"
#include "../src/display/DisplayComponent.h"
#include "../src/input/InputComponent.h"
#include "../src/system/SystemComponent.h"

#define private public
#include "../src/ui/WindowManager.h"
#include "../src/player/MpvVideoItem.h"
#undef private

namespace
{
void clearOverrideCursor()
{
  while (QGuiApplication::overrideCursor())
    QGuiApplication::restoreOverrideCursor();
}

#if defined(Q_OS_WIN)
// Stands for mpv's renderer window below the native host.
int g_rendererDisplayChanges = 0;
LRESULT CALLBACK rendererFixtureProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam)
{
  if (message == WM_DISPLAYCHANGE)
    ++g_rendererDisplayChanges;
  return DefWindowProcW(window, message, wParam, lParam);
}
#endif
}

class TestWindowManager : public QObject
{
  Q_OBJECT
  QTemporaryDir fixture;

private slots:
  void initTestCase();
  void cleanup();
  void testStartupFullscreenPreference_data();
  void testStartupFullscreenPreference();
  void testMovingToAnotherScreenRefreshesPlaybackPolicy();
  void testFullscreenStateIsIndependentFromRestoreVisibility();
  void testPlaybackSessionRestoresMaximizedWindow();
  void testPlaybackSessionPreservesPreexistingFullscreen();
  void testNextEpisodeKeepsFullscreen();
  void testPlaybackStaysInTheWindow();
  void testNextEpisodeKeepsRefreshRate();
  void testDroppedVideosPlayHere();
  void testPlaybackFullscreenTargetsVideoWindow_data();
  void testPlaybackFullscreenTargetsVideoWindow();
  void testLibraryWaitsForMpvsFullScreen();
  void testNativePlaybackLeavesCursorAutohideToMpv();
  void testEndingNativePlaybackRestoresWebCursorControl();
#if defined(Q_OS_WIN)
  void testCustomChromeKeepsNativeSnapAndRestore_data();
  void testCustomChromeKeepsNativeSnapAndRestore();
  void testWindowsEdgeDragSnap_data();
  void testWindowsEdgeDragSnap();
  void testForcedFullscreenScreen_data();
  void testForcedFullscreenScreen();
  void testScreenChangeTellsNativeRenderer();
  void testPlaybackInheritsHostFullscreen_data();
  void testPlaybackInheritsHostFullscreen();
  void testNativeVideoAnchorDoesNotPaintOverScene();
  void testNativeHostTracksMainWindowLifecycle();
  void testSearchBoxTakesInputMethodText();
  void testRaisingKeepsTheWindowState();
  void testMinimizingKeepsTheWindowState();
  void testPlaybackGoesOnWhileMinimized();
  void testDropOnThePlayingVideo();
  void testInputOverTheVideoReachesThePage();
  void testNativePlaybackHidesActualWindowsCursor();
  void testNativePlaybackNormalizesActualWindowsCursor_data();
  void testNativePlaybackNormalizesActualWindowsCursor();
  void testNativeFullscreenKeepsWindowsComposition_data();
  void testNativeFullscreenKeepsWindowsComposition();
#endif
};

void TestWindowManager::initTestCase()
{
  QVERIFY(fixture.isValid());
  Paths::setConfigDir(fixture.path());
  Paths::setCacheDir(fixture.filePath("cache"));
  ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Window lifecycle fixture"));
  QVERIFY(SettingsComponent::Get().componentInitialize());
}

void TestWindowManager::cleanup()
{
  PlayerComponent::Get().setWindow(nullptr);
  DisplayComponent::Get().setApplicationWindow(nullptr);
  PlayerComponent::Get().setNativeVideoOutput(false);
  clearOverrideCursor();
}

void TestWindowManager::testStartupFullscreenPreference_data()
{
  QTest::addColumn<bool>("startupFullscreen");
  QTest::addColumn<bool>("staleRuntimeFullscreen");
  QTest::newRow("windowed-ignores-last-fullscreen") << false << true;
  QTest::newRow("fullscreen-ignores-last-windowed") << true << false;
}

void TestWindowManager::testStartupFullscreenPreference()
{
  QFETCH(bool, startupFullscreen);
  QFETCH(bool, staleRuntimeFullscreen);
  auto& settings = SettingsComponent::Get();
  settings.setValue("home", "startupFullscreen", startupFullscreen);
  settings.setValue("main", "fullscreen", staleRuntimeFullscreen);
  QQuickWindow window;
  WindowManager manager;
  manager.m_window = &window;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  QVERIFY(QMetaObject::invokeMethod(&manager, "applySettings", Qt::DirectConnection));
  // A false startup preference leaves the saved windowed/maximized geometry.
  if (!window.isVisible())
    window.show();
  QTRY_COMPARE(manager.isFullScreen(), startupFullscreen);
  manager.setFullScreen(!startupFullscreen);
  QTRY_COMPARE(manager.isFullScreen(), !startupFullscreen);
  QCOMPARE(settings.value("home", "startupFullscreen").toBool(), startupFullscreen);
  settings.setValue("home", "startupFullscreen", !startupFullscreen);
  settings.setValue("home", "startupFullscreen", startupFullscreen);
  QCOMPARE(manager.isFullScreen(), !startupFullscreen);
  window.hide();
}

#if defined(Q_OS_WIN)
void TestWindowManager::testCustomChromeKeepsNativeSnapAndRestore_data()
{
  QTest::addColumn<int>("screenIndex");
  for (int index = 0; index < QGuiApplication::screens().size(); ++index)
    QTest::newRow(qPrintable(QGuiApplication::screens()[index]->name())) << index;
}

void TestWindowManager::testCustomChromeKeepsNativeSnapAndRestore()
{
  QFETCH(int, screenIndex);
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Native window styles require the Windows platform plugin");
  QQuickWindow window;
  WindowManager manager;
  window.setProperty("customTitleBarEnabled", true);
  window.setFlags(Qt::Window | Qt::FramelessWindowHint | Qt::WindowSystemMenuHint |
                  Qt::WindowMinMaxButtonsHint | Qt::WindowCloseButtonHint);
  manager.m_window = &window;
  window.installEventFilter(&manager);
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  QScreen* screen = QGuiApplication::screens()[screenIndex];
  window.setScreen(screen);
  window.setGeometry(QRect(screen->availableGeometry().center() - QPoint(320, 200), QSize(640, 400)));
  window.showNormal();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  const HWND handle = reinterpret_cast<HWND>(window.winId());
  const auto requiredStyles = WS_THICKFRAME | WS_CAPTION | WS_MAXIMIZEBOX | WS_MINIMIZEBOX;
  QTRY_VERIFY2((GetWindowLongPtr(handle, GWL_STYLE) & requiredStyles) == requiredStyles,
           "Custom chrome must retain native resize/caption styles for Windows Snap");
  RECT outer{}, client{};
  GetWindowRect(handle, &outer);
  GetClientRect(handle, &client);
  QCOMPARE(client.right, outer.right - outer.left);
  QCOMPARE(client.bottom, outer.bottom - outer.top);
  const QRect normalGeometry = window.geometry();
  for (int cycle = 0; cycle < 3; ++cycle) {
    window.showMaximized();
    QTRY_VERIFY(IsZoomed(handle));
    QTest::qWait(100); // Catch Qt's later native size-based fullscreen detection.
    QTRY_COMPARE(window.visibility(), QWindow::Maximized);
    MONITORINFO monitor{sizeof(MONITORINFO)};
    QVERIFY(GetMonitorInfo(MonitorFromWindow(handle, MONITOR_DEFAULTTONEAREST), &monitor));
    GetClientRect(handle, &client);
    POINT clientOrigin{};
    QVERIFY(ClientToScreen(handle, &clientOrigin));
    const QRect work(monitor.rcWork.left, monitor.rcWork.top,
                     monitor.rcWork.right - monitor.rcWork.left,
                     monitor.rcWork.bottom - monitor.rcWork.top);
    const QRect bounds(clientOrigin.x, clientOrigin.y, client.right, client.bottom);
    QVERIFY(work.contains(bounds));
    // An autohide taskbar may need a one-physical-pixel reveal strip.
    QVERIFY(work.width() - bounds.width() <= 1);
    QVERIFY(work.height() - bounds.height() <= 1);
    manager.setFullScreen(true);
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    manager.setFullScreen(false);
    QTRY_COMPARE(window.visibility(), QWindow::Maximized);
    QTRY_VERIFY(IsZoomed(handle));
    window.showNormal();
    QTRY_COMPARE(window.geometry(), normalGeometry);
    manager.setAlwaysOnTop(true);
    manager.setAlwaysOnTop(false);
    QTest::qWait(100); // Let queued native state/geometry notifications settle.
    QCOMPARE(window.visibility(), QWindow::Windowed);
    QVERIFY((GetWindowLongPtr(handle, GWL_STYLE) & requiredStyles) == requiredStyles);
  }
  window.hide();
}

void TestWindowManager::testWindowsEdgeDragSnap_data()
{
  QTest::addColumn<bool>("customChrome");
  QTest::newRow("standard-frame-control") << false;
  QTest::newRow("custom-chrome") << true;
}

void TestWindowManager::testWindowsEdgeDragSnap()
{
  QFETCH(bool, customChrome);
  if (!qEnvironmentVariableIsSet("TIGEREST_TEST_NATIVE_SNAP"))
    QSKIP("Opt in with TIGEREST_TEST_NATIVE_SNAP=1: this test moves the real desktop pointer");
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Windows Snap requires the Windows platform plugin");
  BOOL arranging = FALSE;
  QVERIFY(SystemParametersInfo(SPI_GETWINARRANGING, 0, &arranging, 0));
  if (!arranging)
    QSKIP("Windows Snap is disabled in the desktop settings");
  POINT originalCursor{};
  GetCursorPos(&originalCursor);
  const HWND originalForeground = GetForegroundWindow();
  const auto restoreDesktop = qScopeGuard([&]() {
    SetCursorPos(originalCursor.x, originalCursor.y);
    if (IsWindow(originalForeground))
      SetForegroundWindow(originalForeground);
  });
  QQuickWindow window;
  WindowManager manager;
  window.setTitle("Tigerest native Snap fixture");
  window.setProperty("customTitleBarEnabled", customChrome);
  window.setFlags(Qt::Window | Qt::WindowTitleHint | Qt::WindowMinMaxButtonsHint |
                  (customChrome ? Qt::FramelessWindowHint : Qt::WindowFlags{}));
  manager.m_window = &window;
  window.installEventFilter(&manager);
  window.setGeometry(QRect(window.screen()->availableGeometry().center() - QPoint(320, 200), QSize(640, 400)));
  window.show();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  const HWND handle = reinterpret_cast<HWND>(window.winId());
  QTRY_VERIFY(GetWindowLongPtr(handle, GWL_STYLE) & WS_THICKFRAME);
  // Windows can reject SetForegroundWindow from a background test runner.
  // Activate only this isolated fixture through an actual click, then remove
  // the temporary topmost flag before testing normal desktop Snap behavior.
  SetWindowPos(handle, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
  POINT activation{100, 70};
  ClientToScreen(handle, &activation);
  SetCursorPos(activation.x, activation.y);
  INPUT click[2]{};
  click[0].type = click[1].type = INPUT_MOUSE;
  click[0].mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
  click[1].mi.dwFlags = MOUSEEVENTF_LEFTUP;
  QCOMPARE(SendInput(2, click, sizeof(INPUT)), UINT(2));
  QTRY_COMPARE(GetForegroundWindow(), handle);
  SetWindowPos(handle, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
  MONITORINFO monitor{sizeof(MONITORINFO)};
  QVERIFY(GetMonitorInfo(MonitorFromWindow(handle, MONITOR_DEFAULTTONEAREST), &monitor));
  const QSize normalSize = window.size();
  const auto dragTo = [&](POINT target) {
    RECT client{};
    GetClientRect(handle, &client);
    POINT start{client.right / 3, qRound(18 * window.devicePixelRatio())};
    ClientToScreen(handle, &start);
    SetCursorPos(start.x, start.y);
    INPUT down{};
    down.type = INPUT_MOUSE;
    down.mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
    SendInput(1, &down, sizeof(INPUT));
    QTest::qWait(80);
    const bool started = window.startSystemMove();
    std::thread pointer([=]() {
      Sleep(150);
      for (int step = 1; step <= 30; ++step) {
        SetCursorPos(start.x + (target.x - start.x) * step / 30,
                     start.y + (target.y - start.y) * step / 30);
        Sleep(12);
      }
      Sleep(400);
      INPUT up{};
      up.type = INPUT_MOUSE;
      up.mi.dwFlags = MOUSEEVENTF_LEFTUP;
      SendInput(1, &up, sizeof(INPUT));
    });
    QTest::qWait(1200);
    pointer.join();
    qInfo() << "Native drag" << QPoint(start.x, start.y) << "to" << QPoint(target.x, target.y)
            << "result geometry" << window.geometry() << "state" << window.visibility();
    return started;
  };
  const LONG midX = (monitor.rcWork.left + monitor.rcWork.right) / 2;
  const LONG midY = (monitor.rcWork.top + monitor.rcWork.bottom) / 2;
  QVERIFY(dragTo({monitor.rcMonitor.left + (monitor.rcMonitor.right - monitor.rcMonitor.left) / 5,
                  monitor.rcMonitor.top}));
  QTRY_VERIFY(IsZoomed(handle));
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY(dragTo({midX, midY}));
  QTRY_VERIFY(!IsZoomed(handle));
  QTRY_COMPARE(window.size(), normalSize);
  if (!customChrome)
    return;
  // Snap targets come from Windows' own monitor work area, in physical pixels.
  const auto clientBounds = [&]() {
    RECT bounds{};
    GetClientRect(handle, &bounds);
    POINT origin{};
    ClientToScreen(handle, &origin);
    return QRect(origin.x, origin.y, bounds.right, bounds.bottom);
  };
  QVERIFY(dragTo({monitor.rcMonitor.left, midY}));
  QTRY_VERIFY(qAbs(clientBounds().left() - monitor.rcWork.left) <= 16);
  QTRY_VERIFY(qAbs(clientBounds().right() + 1 - midX) <= 16);
  QTRY_VERIFY(qAbs(clientBounds().height() - (monitor.rcWork.bottom - monitor.rcWork.top)) <= 16);
  QVERIFY(dragTo({monitor.rcMonitor.right - 1, midY}));
  QTRY_VERIFY(qAbs(clientBounds().left() - midX) <= 16);
  QTRY_VERIFY(qAbs(clientBounds().right() + 1 - monitor.rcWork.right) <= 16);
  // Pull away from the dock threshold before entering the top edge again.
  // Staying within that threshold is just repositioning a snapped window.
  QVERIFY(dragTo({midX, midY}));
  QTRY_COMPARE(window.size(), normalSize);
  // Windows 11 reserves the top-center for its Snap layout picker. Use the
  // top edge outside that picker to exercise the maximize gesture itself.
  QVERIFY(dragTo({monitor.rcMonitor.left + (monitor.rcMonitor.right - monitor.rcMonitor.left) / 5,
                  monitor.rcMonitor.top}));
  QTRY_VERIFY(IsZoomed(handle));
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY(dragTo({midX, midY}));
  QTRY_VERIFY(!IsZoomed(handle));
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  QTRY_COMPARE(window.size(), normalSize);
  window.hide();
}

void TestWindowManager::testForcedFullscreenScreen_data()
{
  QTest::addColumn<int>("home");
  QTest::addColumn<int>("forced");
  QTest::addColumn<bool>("maximized");
  QTest::addColumn<bool>("changedWhileFullscreen");
  const int count = int(QGuiApplication::screens().size());
  // With one display there is no route to try; one row lets the test say so
  // (a test with columns and no rows stops at its first QFETCH).
  if (count < 2)
    QTest::newRow("one-display") << 0 << 0 << false << false;
  for (int home = 0; home < count && home < 2; ++home) {
    const int forced = (home + 1) % count;
    if (forced == home)
      continue;
    const QString route = QStringLiteral("%1-to-%2").arg(home).arg(forced);
    QTest::newRow(qPrintable(route + "-windowed")) << home << forced << false << false;
    QTest::newRow(qPrintable(route + "-maximized")) << home << forced << true << false;
    QTest::newRow(qPrintable(route + "-chosen-while-fullscreen")) << home << forced << false << true;
  }
}

// 设置 → 指定全屏显示器: fullscreen covers the chosen display (not the one the
// window was on), the playback refresh rate is asked again once the window is
// there, and leaving fullscreen puts the window back where it was.
void TestWindowManager::testForcedFullscreenScreen()
{
  QFETCH(int, home);
  QFETCH(int, forced);
  QFETCH(bool, maximized);
  QFETCH(bool, changedWhileFullscreen);
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Fullscreen placement requires the Windows platform plugin");
  const auto screens = QGuiApplication::screens();
  if (screens.size() < 2)
    QSKIP("Needs two displays");
  QScreen* homeScreen = screens[home];
  QScreen* forcedScreen = screens[forced];
  auto& settings = SettingsComponent::Get();
  const auto clearSetting = qScopeGuard([&]() { settings.setValue("main", "forceFSScreen", QString()); });
  settings.setValue("main", "forceFSScreen", changedWhileFullscreen ? QString() : forcedScreen->name());

  QQuickWindow window;
  WindowManager manager;
  manager.m_window = &window;
  manager.m_previousVisibility = maximized ? QWindow::Maximized : QWindow::Windowed;
  manager.m_isFullScreen = false;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  auto& display = DisplayComponent::Get();
  display.setApplicationWindow(&window);
  // Where the window is each time playback asks for the refresh rate again.
  QList<QScreen*> refreshedOn;
  connect(&display, &DisplayComponent::refreshRateChanged, &window, [&]() {
    refreshedOn << QGuiApplication::screenAt(window.geometry().center());
  });

  window.setScreen(homeScreen);
  window.setGeometry(QRect(homeScreen->availableGeometry().center() - QPoint(320, 200), QSize(640, 400)));
  window.showNormal();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  const QRect normalGeometry = window.geometry();
  if (maximized) {
    window.showMaximized();
    QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  }
  const QRect startGeometry = window.geometry();
  const HWND handle = reinterpret_cast<HWND>(window.winId());
  // The window covers a whole monitor, in Windows' own physical pixels.
  const auto coversMonitor = [&]() {
    MONITORINFO monitor{sizeof(MONITORINFO)};
    RECT rect{};
    return GetMonitorInfo(MonitorFromWindow(handle, MONITOR_DEFAULTTONEAREST), &monitor) &&
           GetWindowRect(handle, &rect) && EqualRect(&rect, &monitor.rcMonitor);
  };

  manager.setFullScreen(true);
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  if (changedWhileFullscreen) {
    QTRY_VERIFY(coversMonitor());
    QCOMPARE(window.geometry(), homeScreen->geometry());
    settings.setValue("main", "forceFSScreen", forcedScreen->name());
    QVariantMap changed;
    changed.insert(QStringLiteral("forceFSScreen"), forcedScreen->name());
    QVERIFY(QMetaObject::invokeMethod(&manager, "updateMainSectionSettings", Qt::DirectConnection,
                                      Q_ARG(QVariantMap, changed)));
  }
  QTRY_COMPARE(window.geometry(), forcedScreen->geometry());
  QCOMPARE(window.screen(), forcedScreen);
  QVERIFY(coversMonitor());
  QCOMPARE(window.visibility(), QWindow::FullScreen);
  QTRY_COMPARE(refreshedOn.isEmpty() ? nullptr : refreshedOn.last(), forcedScreen);

  manager.setFullScreen(false);
  QTRY_COMPARE(window.visibility(), maximized ? QWindow::Maximized : QWindow::Windowed);
  QTRY_COMPARE(window.geometry(), startGeometry);
  QCOMPARE(window.screen(), homeScreen);
  QVERIFY(!manager.m_fullScreenReturnScreen);
  QTRY_COMPARE(refreshedOn.last(), homeScreen);
  if (maximized) {
    window.showNormal();
    QTRY_COMPARE(window.geometry(), normalGeometry);
  }
  window.hide();
}

// mpv's renderer keeps its place inside the host when the whole window moves
// between two screens of the same size, so it is told to look for its monitor
// again: after the move, not when Qt announces the new screen.
void TestWindowManager::testScreenChangeTellsNativeRenderer()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Native child windows require the Windows platform plugin");
  WNDCLASSW rendererClass{};
  rendererClass.lpfnWndProc = rendererFixtureProc;
  rendererClass.hInstance = GetModuleHandleW(nullptr);
  rendererClass.lpszClassName = L"TigerestRendererFixture";
  RegisterClassW(&rendererClass);

  QQuickWindow window;
  window.setGeometry(100, 100, 640, 360);
  QWindow* nativeHost = new QWindow(&window);
  MpvVideoItem item(window.contentItem());
  const bool nativeGpuNext = item.m_nativeGpuNext;
  const auto restoreBackend = qScopeGuard([&]() { item.m_nativeGpuNext = nativeGpuNext; });
  item.m_nativeHostWindow = nativeHost;
  item.m_nativeGpuNext = true;
  item.setSize(QSizeF(300, 170));
  window.show();
  QTRY_VERIFY(nativeHost->isVisible());
  const HWND renderer = CreateWindowExW(0, L"TigerestRendererFixture", L"", WS_CHILD | WS_VISIBLE,
                                        0, 0, 300, 170, reinterpret_cast<HWND>(nativeHost->winId()),
                                        nullptr, GetModuleHandleW(nullptr), nullptr);
  QVERIFY(renderer);
  const auto destroyRenderer = qScopeGuard([&]() { DestroyWindow(renderer); });

  g_rendererDisplayChanges = 0;
  QVERIFY(QMetaObject::invokeMethod(&window, "screenChanged", Qt::DirectConnection,
                                    Q_ARG(QScreen*, window.screen())));
  QCOMPARE(g_rendererDisplayChanges, 0);
  QTRY_COMPARE(g_rendererDisplayChanges, 1);

  // Render API playback draws in the scene: no renderer window to tell.
  item.m_nativeGpuNext = false;
  QVERIFY(QMetaObject::invokeMethod(&window, "screenChanged", Qt::DirectConnection,
                                    Q_ARG(QScreen*, window.screen())));
  QTest::qWait(100);
  QCOMPARE(g_rendererDisplayChanges, 1);
  window.hide();
}

#endif

void TestWindowManager::testMovingToAnotherScreenRefreshesPlaybackPolicy()
{
  QWindow first, second;
  auto& display = DisplayComponent::Get();
  QSignalSpy changed(&display, &DisplayComponent::refreshRateChanged);
  display.setApplicationWindow(&first);
  // Supply the same boundary notification Qt emits on a monitor transition.
  first.screenChanged(first.screen());
  QTRY_COMPARE(changed.count(), 1);
  display.setApplicationWindow(&second);
  first.screenChanged(first.screen());
  second.screenChanged(second.screen());
  QTRY_COMPARE(changed.count(), 2);
  display.setApplicationWindow(nullptr);
  second.screenChanged(second.screen());
  QCoreApplication::processEvents();
  QCOMPARE(changed.count(), 2);
}

void TestWindowManager::testFullscreenStateIsIndependentFromRestoreVisibility()
{
  WindowManager manager;
  QQuickWindow window;
  manager.m_window = &window;
  manager.m_previousVisibility = QWindow::Windowed;
  manager.m_isFullScreen = false;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));

  QSignalSpy switched(&manager, &WindowManager::fullScreenSwitched);
  window.showNormal();
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  manager.beginPlaybackSession();
  manager.setFullScreen(true);
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);

  QVERIFY(manager.m_isFullScreen);
  QCOMPARE(manager.m_previousVisibility, QWindow::Windowed);
  QVERIFY(manager.m_playbackSessionEnteredFullScreen);
  QCOMPARE(switched.count(), 1);

  manager.setFullScreen(false);
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  QVERIFY(!manager.m_isFullScreen);
  QCOMPARE(switched.count(), 2);
  window.hide();
}

void TestWindowManager::testPlaybackSessionRestoresMaximizedWindow()
{
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.showMaximized();
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);

  manager.m_window = &window;
  manager.m_previousVisibility = QWindow::Maximized;
  manager.m_isFullScreen = false;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));

  manager.beginPlaybackSession();
  manager.setFullScreen(true);
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  manager.endPlaybackSession();
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  window.hide();
}

void TestWindowManager::testNextEpisodeKeepsFullscreen()
{
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.showMaximized();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  manager.m_window = &window;
  manager.m_previousVisibility = QWindow::Maximized;
  manager.m_isFullScreen = false;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  manager.m_playbackSessionEnding.setInterval(400);

  manager.beginPlaybackSession();
  manager.setFullScreen(true);
  // Qt can report FullScreen immediately, then deliver the queued Maximized
  // and FullScreen notifications. Finish the first transition before measuring
  // the gap between episodes.
  QGuiApplication::sync();
#ifdef Q_OS_MACOS
  // Cocoa's fullscreen animation can outlast the window system sync.
  QTest::qWait(1500);
#endif
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  QSignalSpy changes(&window, &QWindow::visibilityChanged);
  manager.endPlaybackSessionSoon(true);
  QVERIFY(manager.awaitsNextPlayback());
  QTest::qWait(50);
  manager.beginPlaybackSession();
  QVERIFY(!manager.awaitsNextPlayback());
  manager.requestPlaybackFullScreen();
  QTest::qWait(600);
  QCOMPARE(window.visibility(), QWindow::FullScreen);
  QCOMPARE(changes.count(), 0);

  // Nothing follows: as it was before the first of them.
  manager.endPlaybackSessionSoon(true);
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY(!manager.awaitsNextPlayback());

  // In a window there is nothing to wait for.
  manager.beginPlaybackSession();
  manager.endPlaybackSessionSoon(true);
  QVERIFY(!manager.awaitsNextPlayback());
  QVERIFY(!manager.m_playbackSessionActive);
  window.hide();
}

// 播放时自动全屏 turned off: every episode plays in the window as it is, and full screen is only what somebody chose.
void TestWindowManager::testPlaybackStaysInTheWindow()
{
  auto& settings = SettingsComponent::Get();
  QVERIFY2(settings.value(SETTINGS_SECTION_MAIN, "playbackFullscreen").toBool(), "on unless somebody turns it off");
  settings.setValue(SETTINGS_SECTION_MAIN, "playbackFullscreen", false);
  const auto restore = qScopeGuard([&] { settings.setValue(SETTINGS_SECTION_MAIN, "playbackFullscreen", true); });
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.showNormal();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  manager.m_window = &window;
  manager.m_previousVisibility = QWindow::Windowed;
  manager.m_isFullScreen = false;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  QSignalSpy changes(&window, &QWindow::visibilityChanged);

  for (int episode = 0; episode < 2; ++episode)
  {
    manager.beginPlaybackSession();
    manager.requestPlaybackFullScreen();
    QTest::qWait(100);
    QCOMPARE(window.visibility(), QWindow::Windowed);
    manager.endPlaybackSessionSoon(true);
  }
  QCOMPARE(changes.count(), 0);

  // Chosen during the first one it holds for the next, and ends with the last.
  manager.m_playbackSessionEnding.setInterval(400);
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  manager.setFullScreen(true);
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  manager.endPlaybackSessionSoon(true);
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  QTest::qWait(600);
  QCOMPARE(window.visibility(), QWindow::FullScreen);
  // Also when the server takes so long that the window has become small meanwhile.
  manager.endPlaybackSessionSoon(true);
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  manager.endPlaybackSession();
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  // The run is over with that: the next film begins in the window.
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  QTest::qWait(100);
  QCOMPARE(window.visibility(), QWindow::Windowed);
  manager.endPlaybackSession();

  // A client in full screen stays there.
  manager.setFullScreen(true);
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  manager.endPlaybackSession();
  QTest::qWait(100);
  QCOMPARE(window.visibility(), QWindow::FullScreen);

#if !defined(Q_OS_MACOS)
  // Begun by somebody else while the window is minimized: it comes back, as a window.
  manager.setFullScreen(false);
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  window.showMinimized();
  QTRY_COMPARE(window.visibility(), QWindow::Minimized);
  manager.beginPlaybackSession();
  manager.requestPlaybackFullScreen();
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  manager.endPlaybackSession();
#endif
  window.hide();
}

// Between two episodes the display keeps its rate as the window keeps its size: switching back and forth
// would black the screen twice.
void TestWindowManager::testNextEpisodeKeepsRefreshRate()
{
  PlayerComponent player;
  WindowManager& manager = WindowManager::Get();
  const auto done = qScopeGuard([&] { manager.m_playbackSessionEnding.stop(); player.m_restoreDisplayTimer.stop(); });
  manager.m_playbackSessionEnding.start(60000);
  player.onRestoreDisplay();
  QVERIFY(player.m_restoreDisplayTimer.isActive());
  // It looks again after 300 ms; a coarse timer may come up to 5% later.
  QCOMPARE(player.m_restoreDisplayTimer.interval(), 300);
  QVERIFY(player.m_restoreDisplayTimer.remainingTime() <= 320);
}

// The page below takes every drop it is given; the videos must not reach it, and all else must.
void TestWindowManager::testDroppedVideosPlayHere()
{
  struct Page : QQuickItem
  {
    QStringList seen;
    void dragEnterEvent(QDragEnterEvent* event) override { seen << "enter"; event->accept(); }
    void dragLeaveEvent(QDragLeaveEvent*) override { seen << "leave"; }
    void dropEvent(QDropEvent* event) override { seen << "drop"; event->accept(); }
  };
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  Page page;
  page.setParentItem(window.contentItem());
  page.setSize(QSizeF(640, 360));
  page.setFlag(QQuickItem::ItemAcceptsDrops);
  window.show();
  QVERIFY(QTest::qWaitForWindowExposed(&window));
  manager.m_window = &window;
  window.installEventFilter(&manager);

  QStringList files;
  for (const char* name : {"ep 1.mkv", "ep 2.mkv", "ep 2.ass"})
  {
    QFile file(fixture.filePath(QString::fromLatin1(name)));
    QVERIFY(file.open(QIODevice::WriteOnly));
    files << file.fileName();
  }
  const auto drag = [&](const QStringList& paths, bool drop) {
    QMimeData data;
    QList<QUrl> urls;
    for (const QString& path : paths)
      urls << QUrl::fromLocalFile(path);
    data.setUrls(urls);
    QDragEnterEvent enter({300, 200}, Qt::CopyAction | Qt::MoveAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(&window, &enter);
    QDragMoveEvent move({310, 200}, Qt::CopyAction | Qt::MoveAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(&window, &move);
    if (!drop)
    {
      QDragLeaveEvent leave;
      QCoreApplication::sendEvent(&window, &leave);
      return enter.isAccepted() && move.isAccepted();
    }
    QDropEvent dropped(QPointF(310, 200), Qt::CopyAction | Qt::MoveAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(&window, &dropped);
    return dropped.isAccepted() && dropped.dropAction() == Qt::CopyAction;
  };
  auto& system = SystemComponent::Get();
  QSignalSpy requested(&system, &SystemComponent::localFilesRequested);
  QVERIFY(drag(files, false));
  QTest::qWait(600);
  QCOMPARE(requested.count(), 0);
  QVERIFY(drag(files, true));
  QVERIFY(requested.wait(2000));
  QCOMPARE(page.seen, QStringList());
  const QVariantList items = system.takeLocalFiles().value("items").toList();
  QCOMPARE(items.size(), 2);
  QCOMPARE(items.last().toMap().value("fileName").toString(), QStringLiteral("ep 2.mkv"));

  drag({files.last()}, false);
  drag({files.last()}, true);
  QCOMPARE(page.seen, QStringList({"enter", "leave", "enter", "drop"}));
  QTest::qWait(600);
  QCOMPARE(requested.count(), 1);
  window.hide();
}

void TestWindowManager::testPlaybackSessionPreservesPreexistingFullscreen()
{
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.showFullScreen();
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);

  manager.m_window = &window;
  manager.m_previousVisibility = QWindow::Windowed;
  manager.m_isFullScreen = true;
  manager.beginPlaybackSession();
  QVERIFY(manager.m_playbackSessionStartedFullScreen);

  manager.endPlaybackSession();
  QCOMPARE(window.visibility(), QWindow::FullScreen);
  window.hide();
}

void TestWindowManager::testPlaybackFullscreenTargetsVideoWindow_data()
{
  QTest::addColumn<bool>("nativeVideo");
  QTest::addColumn<int>("initialVisibility");
  QTest::newRow("render-api-windowed") << false << int(QWindow::Windowed);
  QTest::newRow("render-api-maximized") << false << int(QWindow::Maximized);
  QTest::newRow("native-windowed") << true << int(QWindow::Windowed);
  QTest::newRow("native-maximized") << true << int(QWindow::Maximized);
}

void TestWindowManager::testPlaybackFullscreenTargetsVideoWindow()
{
  QFETCH(bool, nativeVideo);
  QFETCH(int, initialVisibility);
  const auto initial = QWindow::Visibility(initialVisibility);
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.setVisibility(initial);
  QTRY_COMPARE(window.visibility(), initial);
  manager.m_window = &window;
  manager.m_previousVisibility = initial;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  PlayerComponent::Get().setNativeVideoOutput(nativeVideo);

  manager.beginPlaybackSession();
  QVERIFY(QMetaObject::invokeMethod(&manager, "requestPlaybackFullScreen", Qt::DirectConnection));
#if defined(Q_OS_MAC)
  // A separate mpv window owns fullscreen. The browser must retain its state
  // before it is hidden, including when cancellation restores it asynchronously.
  QTRY_COMPARE(window.visibility(), nativeVideo ? initial : QWindow::FullScreen);
  if (nativeVideo) {
    manager.updateNativePlaybackWindow(true);
    QCOMPARE(window.visibility(), QWindow::Hidden);
  }
#else
  QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
#endif
  manager.endPlaybackSession();
  QTRY_COMPARE(window.visibility(), initial);
  window.hide();
}

void TestWindowManager::testLibraryWaitsForMpvsFullScreen()
{
#if !defined(Q_OS_MAC)
  QSKIP("mpv has a window of its own on the Mac only");
#else
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.setVisibility(QWindow::Maximized);
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  manager.m_window = &window;
  auto& player = PlayerComponent::Get();
  player.setNativeVideoOutput(true);
  const auto restored = qScopeGuard([&player] {
    player.m_nativeFilmComing = player.m_nativeFilmRanOut = false;
    player.setNativeVideoOutput(false);
  });
  player.m_nativeFilmRanOut = false;

  // Full screen is asked for once for every film the page begins, also one that follows at once.
  QVERIFY(!manager.takePlaybackBegun());
  manager.beginPlaybackSession();
  QVERIFY(manager.takePlaybackBegun());
  QVERIFY2(!manager.takePlaybackBegun(), "another quality of the same film took mpv to full screen");
  manager.beginPlaybackSession();
  QVERIFY(manager.takePlaybackBegun());

  // Stopped for another film: the library stays hidden, and nothing is forgotten when that one ends.
  manager.updateNativePlaybackWindow(true);
  QCOMPARE(window.visibility(), QWindow::Hidden);
  player.m_nativeFilmComing = true;
  manager.updateNativePlaybackWindow(false);
  QTest::qWait(150);
  QCOMPARE(window.visibility(), QWindow::Hidden);
  manager.updateNativePlaybackWindow(true);
  QTest::qWait(2100);
  QCOMPARE(window.visibility(), QWindow::Hidden);

  // The one after that never comes: the library does.
  manager.updateNativePlaybackWindow(false);
  QTest::qWait(150);
  QCOMPARE(window.visibility(), QWindow::Hidden);
  player.m_nativeFilmComing = false;
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY(!manager.m_mainWindowHiddenForNativePlayback);

  // One that neither comes nor fails holds it back for two seconds only.
  manager.updateNativePlaybackWindow(true);
  player.m_nativeFilmComing = true;
  QElapsedTimer waited;
  waited.start();
  manager.updateNativePlaybackWindow(false);
  QTRY_COMPARE_WITH_TIMEOUT(window.visibility(), QWindow::Maximized, 4000);
  QVERIFY2(waited.elapsed() >= 1900 && waited.elapsed() < 3500, qPrintable(QString::number(waited.elapsed())));

  // The theme song of the work's page has no window to wait for, playing or still in the queue.
  manager.updateNativePlaybackWindow(true);
  player.m_nativeFilmComing = false;
  player.m_deferredMediaLoads.append({QString(), {}, {{"type", "music"}}, {}, {}, {}});
  QVERIFY2(!player.nativeFilmComing(), "a theme song was taken for the next film");
  waited.restart();
  manager.updateNativePlaybackWindow(false);
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY2(waited.elapsed() < 1000, qPrintable(QString::number(waited.elapsed())));
  player.m_deferredMediaLoads.append({QString(), {}, {}, {}, {}, {}});
  QVERIFY(player.nativeFilmComing());
  player.m_deferredMediaLoads.clear();

  // Stopped in professional mode: the page's window is on the screen, and never leaves it.
  manager.updateNativePlaybackWindow(true);
  window.setVisibility(QWindow::Maximized);
  QSignalSpy seen(&window, &QWindow::visibleChanged);
  manager.updateNativePlaybackWindow(false);
  manager.settleLibraryAfterMacProMode();
  QTRY_VERIFY(!manager.m_mainWindowHiddenForNativePlayback);
  QTest::qWait(100);
  QCOMPARE(seen.count(), 0);
  QCOMPARE(window.visibility(), QWindow::Maximized);
  // The mode ends and the film goes on: the page's window goes away.
  manager.updateNativePlaybackWindow(true);
  window.setVisibility(QWindow::Maximized);
  manager.settleLibraryAfterMacProMode();
  QTRY_COMPARE(window.visibility(), QWindow::Hidden);

  // After a film that ran to its end it comes at once, the next one or not.
  manager.updateNativePlaybackWindow(true);
  player.m_nativeFilmRanOut = true;
  waited.restart();
  manager.updateNativePlaybackWindow(false);
  QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  QVERIFY2(waited.elapsed() < 1000, qPrintable(QString::number(waited.elapsed())));
  manager.endPlaybackSession();
  window.hide();
#endif
}

void TestWindowManager::testNativePlaybackLeavesCursorAutohideToMpv()
{
  WindowManager manager;
  QQuickWindow window;
  manager.m_window = &window;
  PlayerComponent::Get().setNativeVideoOutput(true);

  manager.beginPlaybackSession();
  manager.setCursorVisibility(false);

  QVERIFY2(!QGuiApplication::overrideCursor(),
           "web mouse-idle installed a global blank cursor during native playback");
}

void TestWindowManager::testEndingNativePlaybackRestoresWebCursorControl()
{
  WindowManager manager;
  QQuickWindow window;
  manager.m_window = &window;
  PlayerComponent::Get().setNativeVideoOutput(true);

  manager.setCursorVisibility(false);
  const QCursor* hiddenCursor = QGuiApplication::overrideCursor();
  QVERIFY(hiddenCursor);
  QCOMPARE(hiddenCursor->shape(), Qt::BlankCursor);

  manager.beginPlaybackSession();
  QVERIFY2(!QGuiApplication::overrideCursor(),
           "native playback did not release the web page's global blank cursor");

  manager.setCursorVisibility(false);
  QVERIFY(!QGuiApplication::overrideCursor());
  manager.endPlaybackSession();
  QVERIFY(!QGuiApplication::overrideCursor());
  QVERIFY(manager.m_cursorVisible);

  manager.setCursorVisibility(false);
  hiddenCursor = QGuiApplication::overrideCursor();
  QVERIFY2(hiddenCursor, "web cursor control was not restored after native playback");
  QCOMPARE(hiddenCursor->shape(), Qt::BlankCursor);
  manager.setCursorVisibility(true);
  QVERIFY(!QGuiApplication::overrideCursor());
}

#if defined(Q_OS_WIN)
void TestWindowManager::testNativePlaybackNormalizesActualWindowsCursor_data()
{
  QTest::addColumn<int>("pageCursor");
  QTest::newRow("page-resize-cursor") << int(Qt::SizeHorCursor);
  QTest::newRow("page-link-cursor") << int(Qt::PointingHandCursor);
}

void TestWindowManager::testNativePlaybackNormalizesActualWindowsCursor()
{
  if (!qEnvironmentVariableIsSet("TIGEREST_TEST_NATIVE_CURSOR"))
    QSKIP("Opt-in pointer integration requires exclusive use of the desktop");
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires an actual Windows pointer and native GPU-Next window");
  QFETCH(int, pageCursor);
  const QPoint originalPointer = QCursor::pos();
  const auto restorePointer = qScopeGuard([&] { QCursor::setPos(originalPointer); });
  QQuickWindow window;
  window.setFlag(Qt::WindowStaysOnTopHint, true);
  window.setGeometry(150, 150, 640, 420);
  window.setCursor(QCursor(Qt::CursorShape(pageCursor)));
  PlayerComponent player;
  MpvVideoItem item(window.contentItem());
  item.setPosition(QPointF(40, 40));
  item.setSize(QSizeF(560, 340));
  item.setPlayerComponent(&player);
  QWindow* host = item.m_nativeHostWindow;
  QVERIFY(host);
  window.show();
  QTRY_VERIFY(host->isVisible());
  player.setVolume(0);
  const QVariant loaded = item.commandBlocking(QStringList{"loadfile", "av://lavfi:testsrc2=size=320x180:rate=30"});
  QVERIFY(loaded.metaType() != QMetaType::fromType<ErrorReturn>());
  const auto stop = qScopeGuard([&] { player.stop(); item.setVisible(false); window.hide(); });
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("vo-configured").toBool(), 10000);
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("playback-time").toDouble() > 0.1, 10000);

  const auto currentCursor = [] {
    CURSORINFO cursor{sizeof(CURSORINFO)};
    return GetCursorInfo(&cursor) ? cursor.hCursor : HCURSOR(nullptr);
  };
  const HCURSOR pageHandle = LoadCursor(nullptr, pageCursor == int(Qt::SizeHorCursor) ? IDC_SIZEWE : IDC_HAND);
  const HCURSOR arrow = LoadCursor(nullptr, IDC_ARROW);
  QPoint controlledPosition;
  QTimer pointerKeeper;
  connect(&pointerKeeper, &QTimer::timeout, [&] { QCursor::setPos(controlledPosition); });
  const auto movePointer = [&](const QPoint& position) {
    controlledPosition = position;
    QCursor::setPos(position);
  };
  movePointer(window.mapToGlobal(QPoint(20, 20)));
  pointerKeeper.start(20);
  QTRY_VERIFY(!item.m_nativeCursorInsideHost);
  QTRY_COMPARE(currentCursor(), pageHandle);

  if (pageCursor == int(Qt::SizeHorCursor)) {
    // Exercise a real non-client resize, whose cursor is owned by Windows
    // rather than by the page or the embedded mpv renderer.
    pointerKeeper.stop();
    const HWND mainHwnd = reinterpret_cast<HWND>(window.winId());
    RECT frame{};
    QVERIFY(GetWindowRect(mainHwnd, &frame));
    const POINT border{frame.right - 2, (frame.top + frame.bottom) / 2};
    QVERIFY(SetCursorPos(border.x, border.y));
    QTest::qWait(100);
    QCOMPARE(SendMessage(mainHwnd, WM_NCHITTEST, 0, MAKELPARAM(border.x, border.y)), LRESULT(HTRIGHT));
    QTRY_COMPARE(currentCursor(), LoadCursor(nullptr, IDC_SIZEWE));
    const int widthBeforeResize = window.width();
    // A native sizing loop can block Qt's event loop; release from another
    // thread so even a failed assertion cannot leave the mouse button down.
    std::thread resizeRelease([border] {
      Sleep(100);
      SetCursorPos(border.x + 40, border.y);
      Sleep(100);
      INPUT release{};
      release.type = INPUT_MOUSE;
      release.mi.dwFlags = MOUSEEVENTF_LEFTUP;
      SendInput(1, &release, sizeof(INPUT));
    });
    const auto joinResize = qScopeGuard([&] { if (resizeRelease.joinable()) resizeRelease.join(); });
    INPUT press{};
    press.type = INPUT_MOUSE;
    press.mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
    QCOMPARE(SendInput(1, &press, sizeof(INPUT)), UINT(1));
    QTest::qWait(350);
    QTRY_VERIFY(window.width() > widthBeforeResize);
    QTRY_COMPARE(currentCursor(), LoadCursor(nullptr, IDC_SIZEWE));
    pointerKeeper.start(20);
  }

  movePointer(host->mapToGlobal(QPoint(100, 100)));
  QTRY_VERIFY(item.m_nativeCursorInsideHost);
  QTRY_COMPARE_WITH_TIMEOUT(currentCursor(), arrow, 1500);
  QTRY_COMPARE_WITH_TIMEOUT(host->cursor().shape(), Qt::BlankCursor, 5000);
  QTRY_VERIFY(currentCursor() != arrow && currentCursor() != pageHandle);
  movePointer(host->mapToGlobal(QPoint(120, 100)));
  QTRY_COMPARE_WITH_TIMEOUT(currentCursor(), arrow, 1500);

  // Returning to an underlying page control must restore that control's own
  // cursor, including the horizontal-resize cursor that preceded playback.
  movePointer(window.mapToGlobal(QPoint(20, 20)));
  QTRY_VERIFY(!item.m_nativeCursorInsideHost);
  QTRY_COMPARE(currentCursor(), pageHandle);
  QTest::qWait(1500);
  QCOMPARE(currentCursor(), pageHandle);
  movePointer(host->mapToGlobal(QPoint(100, 100)));
  QTRY_COMPARE_WITH_TIMEOUT(currentCursor(), arrow, 1500);
  item.setVisible(false);
  QTRY_COMPARE(currentCursor(), pageHandle);
  QVERIFY(!QGuiApplication::overrideCursor());
}

// Emby stops after hours without input: what the viewer does over the video has to reach its page.
void TestWindowManager::testInputOverTheVideoReachesThePage()
{
  PlayerComponent player;
  QQuickWindow window;
  MpvVideoItem item(window.contentItem());
  item.setSize(QSizeF(320, 180));
  item.m_player = &player;
  const auto stop = qScopeGuard([&] { player.m_inPlayback = false; item.m_player = nullptr; });
  QSignalSpy told(&InputComponent::Get(), &InputComponent::hostInput);
  const auto key = [&] { QKeyEvent press(QEvent::KeyPress, Qt::Key_F13, Qt::NoModifier); QCoreApplication::sendEvent(&item, &press); };
  const auto click = [&](QPointF at) { QMouseEvent press(QEvent::MouseButtonPress, at, at, Qt::MiddleButton, Qt::MiddleButton, Qt::NoModifier); QCoreApplication::sendEvent(&item, &press); };
  const auto wheel = [&](QPointF at) { QWheelEvent turn(at, at, QPoint(), QPoint(0, 120), Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false); QCoreApplication::sendEvent(&item, &turn); };
  const auto move = [&](QPointF at) { QHoverEvent over(QEvent::HoverMove, at, at, at); QCoreApplication::sendEvent(&item, &over); };

  key();
  QCOMPARE(told.size(), 0);                           // nothing plays
  player.m_inPlayback = true;
  key();
  QCOMPARE(told.size(), 1);
  QCOMPARE(told.at(0).at(0).toStringList(), QStringList{QStringLiteral("unknown")});
  key(); click({10, 10}); wheel({10, 10}); move({40, 10});
  QCOMPARE(told.size(), 1);                           // once a minute is enough
  int expected = 1;
  const QList<std::function<void()>> ways{key, [&] { click({40, 10}); }, [&] { wheel({40, 10}); }, [&] { move({50, 10}); }};
  for (const auto& way : ways) {
    player.m_viewerTold.invalidate();
    way();
    QCOMPARE(told.size(), ++expected);
  }
  // The scene says the same place again when something moves under a mouse at rest: nobody did that.
  player.m_viewerTold.invalidate();
  move({50, 10});
  QCOMPARE(told.size(), expected);
}

// Pinyin or kana for one of uosc's search boxes: the embedded mpv never asks the
// system for an input method, the window with the keyboard has to.
void TestWindowManager::testSearchBoxTakesInputMethodText()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires the native GPU-Next window");
  QQuickWindow window;
  window.setGeometry(150, 150, 960, 540);
  PlayerComponent player;
  MpvVideoItem item(window.contentItem());
  item.setSize(QSizeF(960, 540));
  item.setPlayerComponent(&player);
  QWindow* host = item.m_nativeHostWindow;
  QVERIFY(host);
  window.show();
  QTRY_VERIFY(host->isVisible());
  player.setVolume(0);
  const QString root = QStringLiteral(SOURCE_ROOT);
  item.commandBlocking(QStringList{"load-script", root + "/tests/fixtures/tigerest_text_input_probe.lua"});
  item.commandBlocking(QStringList{"load-script", root + "/resources/mpv/plugins/uosc.lua"});
  const auto stop = qScopeGuard([&] { player.stop(); item.setVisible(false); window.hide(); });
  // Each step says for itself what is missing: a machine without a usable graphics card fails at the second.
  QVERIFY2(item.commandBlocking(QStringList{"loadfile", "av://lavfi:testsrc2=size=320x180:rate=30"}).metaType() != QMetaType::fromType<ErrorReturn>(), "loadfile was refused");
  QVERIFY2(QTest::qWaitFor([&] { return item.getProperty("vo-configured").toBool(); }, 15000), "the video output did not open");
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("playback-time").toDouble() > 0.1, 10000);

  const auto query = [&](Qt::InputMethodQuery what) {
    QInputMethodQueryEvent event(what);
    QCoreApplication::sendEvent(host, &event);
    return event.value(what);
  };
  const auto key = [&](QEvent::Type type, int code, const QString& text, Qt::KeyboardModifiers modifiers = {}) {
    QKeyEvent event(type, code, modifiers, text);
    QCoreApplication::sendEvent(host, &event);
  };
  const auto press = [&](int code, const QString& text) {
    key(QEvent::KeyPress, code, text);
    key(QEvent::KeyRelease, code, text);
  };
  const auto typed = [&] { return item.getProperty("user-data/test/query").toString(); };
  const auto paused = [&] { return item.getProperty("pause").toBool(); };

  // Whether Windows itself lets an input method into the window with the keyboard.
  item.focusNativeHost();
  const bool focused = QTest::qWaitFor([&] { return QGuiApplication::focusWindow() == host; }, 2000);
  const auto systemTakesInputMethod = [&] {
    const HWND handle = reinterpret_cast<HWND>(host->winId());
    const HIMC context = ImmGetContext(handle);
    if (context)
      ImmReleaseContext(handle, context);
    return context != nullptr;
  };

  // No box: the keys are shortcuts and no input method may swallow them.
  QCOMPARE(query(Qt::ImEnabled), QVariant(false));
  if (focused)
    QVERIFY(!systemTakesInputMethod());
  else
    qWarning() << "The window did not get the keyboard: the system's side was not checked";

  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("user-data/test/ready").toBool(), 10000);
  item.commandBlocking(QStringList{"script-message", "tigerest-test-search"});
  QTRY_VERIFY(query(Qt::ImEnabled).toBool());
  if (focused)
    QVERIFY(systemTakesInputMethod());
  // The list of candidates opens at the text cursor, in the box's own line.
  const QRectF cursor = query(Qt::ImCursorRectangle).toRectF();
  QVERIFY2(cursor.isValid() && QRectF(0, 0, 960, 540).contains(cursor), "the text cursor lies outside the picture");
  QVERIFY(cursor.left() > 1 && cursor.top() > 1);

  // Composing shows in the box and searches nothing yet.
  QInputMethodEvent composing(QStringLiteral("mo'fa"), {{QInputMethodEvent::Cursor, 5, 1}});
  QCoreApplication::sendEvent(host, &composing);
  QTRY_COMPARE(item.getProperty("user-data/tigerest/text-preedit/text").toString(), QStringLiteral("mo'fa"));
  QCOMPARE(item.getProperty("user-data/tigerest/text-preedit/cursor").toInt(), 5);
  QCOMPARE(typed(), QString());
  QInputMethodEvent committed;
  committed.setCommitString(QStringLiteral("魔法少女"));
  QCoreApplication::sendEvent(host, &committed);
  QTRY_COMPARE(typed(), QStringLiteral("魔法少女"));
  QTRY_COMPARE(item.getProperty("user-data/tigerest/text-preedit/text").toString(), QString());

  // The keys that pause and stop playback are letters here; so is a held one.
  press(Qt::Key_Space, " ");
  press(Qt::Key_P, "p");
  press(Qt::Key_Q, "Q");
  press(Qt::Key_Comma, QStringLiteral("，"));
  QTRY_COMPARE(typed(), QStringLiteral("魔法少女 pQ，"));
  press(Qt::Key_Backspace, "\b");
  QTRY_COMPARE(typed(), QStringLiteral("魔法少女 pQ"));
  QInputMethodEvent kana;
  kana.setCommitString(QStringLiteral("まほう𠮷"));
  QCoreApplication::sendEvent(host, &kana);
  QTRY_COMPARE(typed(), QStringLiteral("魔法少女 pQまほう𠮷"));
  QVERIFY(!paused());
  QVERIFY(item.getProperty("playback-time").toDouble() > 0.1);

  // Something half composed is dropped with the box: its letters are no shortcuts.
  QInputMethodEvent left(QStringLiteral("p"), {});
  QCoreApplication::sendEvent(host, &left);
  press(Qt::Key_Escape, QString(QChar(27)));
  QTRY_VERIFY(!query(Qt::ImEnabled).toBool());
  if (focused)
    QVERIFY(!systemTakesInputMethod());
  QTRY_COMPARE(item.getProperty("user-data/tigerest/text-preedit/text").toString(), QString());
  QInputMethodEvent late;
  late.setCommitString(QStringLiteral("p"));
  QCoreApplication::sendEvent(host, &late);
  QTest::qWait(150);
  QVERIFY(!paused());
  press(Qt::Key_Space, " ");
  QTRY_VERIFY(paused());
}

// mpv registers its own window for drops and opens what it is given, while the page goes on counting
// the episode before it. Files dropped on the picture have to come to the client's window.
// A file opened while the client runs, or dropped on it, brings the window forward and changes nothing else about it.
void TestWindowManager::testMinimizingKeepsTheWindowState()
{
  WindowManager manager;
  QQuickWindow window;
  window.setGeometry(150, 150, 640, 360);
  manager.m_window = &window;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  QSignalSpy switched(&manager, &WindowManager::fullScreenSwitched);
  const bool real = QGuiApplication::platformName() == QStringLiteral("windows");
  // Back from the taskbar: by the client itself where there is no real window.
  const auto back = [&] {
    if (real)
      ShowWindow(reinterpret_cast<HWND>(window.winId()), SW_RESTORE);
    else
      manager.raiseWindow();
  };

  for (const QWindow::Visibility before : {QWindow::Windowed, QWindow::Maximized})
  {
    window.setVisibility(before);
    QTRY_COMPARE(window.visibility(), before);
    manager.minimize();
    QTRY_COMPARE(window.visibility(), QWindow::Minimized);
    back();
    QTRY_COMPARE(window.visibility(), before);

    // Full screen in between has not ended: nobody is told so, and it still leads back to the state before it.
    manager.setFullScreen(true);
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    switched.clear();
    for (const bool taskbar : {false, true})
    {
      if (taskbar && !real)
        continue;
      if (taskbar)
      {
        const HWND handle = reinterpret_cast<HWND>(window.winId());
        QVERIFY(GetWindowLongPtr(handle, GWL_STYLE) & WS_MINIMIZEBOX);
        SendMessage(handle, WM_SYSCOMMAND, SC_MINIMIZE, 0);
      }
      else
        manager.minimize();
      QTRY_COMPARE(window.visibility(), QWindow::Minimized);
      QVERIFY(manager.m_isFullScreen);
      back();
      QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
      QTRY_COMPARE(window.geometry().size(), window.screen()->size());
    }
    QCOMPARE(switched.count(), 0);
    manager.setFullScreen(false);
    QTRY_COMPARE(window.visibility(), before);
    QCOMPARE(switched.count(), 1);
  }
  window.hide();
}

void TestWindowManager::testPlaybackGoesOnWhileMinimized()
{
  WindowManager manager;
  QQuickWindow window;
  window.setGeometry(150, 150, 640, 360);
  manager.m_window = &window;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  manager.m_playbackSessionEnding.setInterval(200);
  // The size, the place and "maximized", as they are written down now.
  const auto saved = [&manager] {
    QMetaObject::invokeMethod(&manager, "updateWindowState", Qt::DirectConnection, Q_ARG(bool, true));
    return SettingsComponent::Get().allValues("state").toMap();
  };

  // Minimized, or in the tray.
  for (const QWindow::Visibility away : {QWindow::Minimized, QWindow::Hidden})
  for (const QWindow::Visibility before : {QWindow::Windowed, QWindow::Maximized})
  {
    const auto putAway = [&] {
      if (away == QWindow::Minimized)
        manager.minimize();
      else
        window.hide();
    };
    const auto stays = [&] { QTest::qWait(300); return window.visibility() == away; };
    window.setVisibility(before);
    QTRY_COMPARE(window.visibility(), before);
    const QVariantMap own = saved();
    QVERIFY(!own.isEmpty());

    manager.beginPlaybackSession();
    manager.requestPlaybackFullScreen();
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    putAway();
    QTRY_COMPARE(window.visibility(), away);
    QVERIFY(manager.isFullScreen());
    // What it is meanwhile is not the size and place of the window.
    QCOMPARE(saved(), own);

    // The next episode does not bring it up.
    manager.endPlaybackSessionSoon(true);
    QVERIFY(manager.awaitsNextPlayback());
    manager.beginPlaybackSession();
    manager.requestPlaybackFullScreen();
    QVERIFY(stays());
    QVERIFY(manager.isFullScreen());

    // The last one is over, then another is begun after all.
    manager.endPlaybackSession();
    QVERIFY(stays());
    QVERIFY(!manager.isFullScreen());
    QVERIFY(!manager.m_isFullScreen);
    QCOMPARE(saved(), own);
    manager.m_nextPlaybackExpected.start();
    manager.beginPlaybackSession();
    QVERIFY(!manager.m_playbackSessionStartedFullScreen);
    manager.requestPlaybackFullScreen();
    QVERIFY(manager.isFullScreen());
    QVERIFY(stays());

    // Over for good: it comes back as it was before the playback.
    manager.endPlaybackSession();
    QVERIFY(stays());
    manager.raiseWindow();
    QTRY_COMPARE(window.visibility(), before);
    QTest::qWait(50);
    QCOMPARE(window.visibility(), before);
    QVERIFY(!manager.isFullScreen());

    // Watched in the window and put away from there: the next episode is in full screen when the window comes back.
    manager.beginPlaybackSession();
    putAway();
    QTRY_COMPARE(window.visibility(), away);
    QVERIFY(!manager.isFullScreen());
    manager.endPlaybackSessionSoon(true);
    manager.beginPlaybackSession();
    manager.requestPlaybackFullScreen();
    QVERIFY(stays());
    QVERIFY(manager.isFullScreen());
    QVERIFY(manager.awaitsFullScreen());
    QCOMPARE(saved(), own);
    // On the way back it is a window for a moment: nobody is told so.
    QSignalSpy switched(&manager, &WindowManager::fullScreenSwitched);
    manager.raiseWindow();
    QVERIFY(manager.isFullScreen());
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    QTest::qWait(50);
    QVERIFY(manager.isFullScreen() && !manager.awaitsFullScreen() && !manager.m_fullScreenWhenBack);
    QCOMPARE(switched.count(), 0);
    manager.endPlaybackSession();
    QTRY_COMPARE(window.visibility(), before);

    // Another film is chosen in the place of the one that runs, with a remote control: it is there to be seen.
    for (const bool inFullScreen : {true, false})
    {
      manager.beginPlaybackSession();
      if (inFullScreen)
      {
        manager.requestPlaybackFullScreen();
        QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
      }
      putAway();
      QTRY_COMPARE(window.visibility(), away);
      manager.endPlaybackSessionSoon(false);
      manager.beginPlaybackSession();
      manager.requestPlaybackFullScreen();
      QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
      manager.endPlaybackSession();
      QTRY_COMPARE(window.visibility(), before);
    }

    // Put away after a film was stopped: somebody else begins one, and it is there to be seen.
    putAway();
    QTRY_COMPARE(window.visibility(), away);
    manager.beginPlaybackSession();
    manager.requestPlaybackFullScreen();
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    manager.endPlaybackSession();
    QTRY_COMPARE(window.visibility(), before);
    QVERIFY(!manager.m_fullScreenWhenBack);
  }
  window.hide();
}

void TestWindowManager::testRaisingKeepsTheWindowState()
{
  WindowManager manager;
  QQuickWindow window;
  window.setGeometry(150, 150, 640, 360);
  manager.m_window = &window;
  window.showNormal();
  QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  manager.raiseWindow();
  QCOMPARE(window.visibility(), QWindow::Windowed);

  for (const QWindow::Visibility state : {QWindow::Maximized, QWindow::FullScreen})
  {
    window.setVisibility(state);
    QTRY_COMPARE(window.visibility(), state);
    manager.raiseWindow();
    QTest::qWait(100);
    QCOMPARE(window.visibility(), state);
    window.showNormal();
    QTRY_COMPARE(window.visibility(), QWindow::Windowed);
  }

  if (QGuiApplication::platformName() == QStringLiteral("windows"))
  {
    window.showMaximized();
    QTRY_COMPARE(window.visibility(), QWindow::Maximized);
    ShowWindow(reinterpret_cast<HWND>(window.winId()), SW_MINIMIZE);
    QTRY_VERIFY(window.windowStates() & Qt::WindowMinimized);
    manager.raiseWindow();
    QTRY_COMPARE(window.visibility(), QWindow::Maximized);
  }
  window.hide();
}

void TestWindowManager::testDropOnThePlayingVideo()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires the native GPU-Next window");
  struct Page : QQuickItem
  {
    int seen = 0;
    void dragEnterEvent(QDragEnterEvent* event) override { ++seen; event->accept(); }
    void dropEvent(QDropEvent* event) override { ++seen; event->accept(); }
  };
  WindowManager manager;
  QQuickWindow window;
  window.setGeometry(150, 150, 640, 360);
  Page page;
  page.setParentItem(window.contentItem());
  page.setSize(QSizeF(640, 360));
  page.setFlag(QQuickItem::ItemAcceptsDrops);
  PlayerComponent player;
  MpvVideoItem item(window.contentItem());
  item.setObjectName("video");
  item.setParent(&window);
  const auto orphan = qScopeGuard([&] { item.setParent(nullptr); });
  item.setSize(QSizeF(640, 360));
  item.setPlayerComponent(&player);
  QWindow* host = item.m_nativeHostWindow;
  QVERIFY(host);
  window.show();
  QTRY_VERIFY(host->isVisible());
  manager.m_window = &window;
  window.installEventFilter(&manager);
  player.setVolume(0);
  const auto stop = qScopeGuard([&] { player.stop(); item.setVisible(false); window.hide(); });
  const QString source = QStringLiteral("av://lavfi:testsrc2=size=320x180:rate=30");
  QVERIFY2(item.commandBlocking(QStringList{"loadfile", source}).metaType() != QMetaType::fromType<ErrorReturn>(), "loadfile was refused");
  QVERIFY2(QTest::qWaitFor([&] { return item.getProperty("vo-configured").toBool(); }, 15000), "the video output did not open");
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("playback-time").toDouble() > 0.1, 10000);

  // As OLE looks for who takes a drop: the window under the pointer, else the nearest one around it.
  const auto taker = [&]() -> HWND {
    HWND at = GetWindow(reinterpret_cast<HWND>(host->winId()), GW_CHILD);
    if (!at)
      return nullptr;
    while (at && !GetPropW(at, L"OleDropTargetInterface"))
      at = GetAncestor(at, GA_PARENT);
    return at;
  };
  const auto drop = [&](const QString& path) -> DWORD {
    IShellItem* file = nullptr;
    IDataObject* data = nullptr;
    const QString native = QDir::toNativeSeparators(path);
    if (FAILED(SHCreateItemFromParsingName(reinterpret_cast<const wchar_t*>(native.utf16()), nullptr, IID_PPV_ARGS(&file))))
      return DWORD(-1);
    file->BindToHandler(nullptr, BHID_DataObject, IID_PPV_ARGS(&data));
    file->Release();
    if (!data)
      return DWORD(-1);
    auto* target = static_cast<IDropTarget*>(GetPropW(taker(), L"OleDropTargetInterface"));
    POINT middle{320, 180};
    ClientToScreen(reinterpret_cast<HWND>(window.winId()), &middle);
    DWORD effect = DROPEFFECT_COPY | DROPEFFECT_MOVE | DROPEFFECT_LINK;
    target->DragEnter(data, MK_LBUTTON, {middle.x, middle.y}, &effect);
    if (effect == DROPEFFECT_NONE)
      target->DragLeave();
    else
    {
      effect = DROPEFFECT_COPY | DROPEFFECT_MOVE | DROPEFFECT_LINK;
      target->Drop(data, 0, {middle.x, middle.y}, &effect);
    }
    data->Release();
    return effect;
  };
  QTemporaryDir folder;                        // a video brings those beside it along
  const auto write = [&](const char* name, const char* text) {
    QFile file(folder.filePath(QString::fromLatin1(name)));
    [&] { QVERIFY(file.open(QIODevice::WriteOnly)); }();
    file.write(text);
    return file.fileName();
  };
  const QString video = write("next 1.mkv", ""), subtitle = write("next 1.srt", "1\n00:00:00,000 --> 00:10:00,000\ntext\n"),
                picture = write("cover.png", ""), comments = write("next 1.XML", "<i></i>");
  // Stands for the plugin, which is told of danmaku by its name.
  const QString plugin = write("uosc_danmaku.lua", "mp.register_script_message('add-source-event', function(file)\n"
                                                   "  mp.set_property('user-data/test/danmaku', file)\nend)\n");
  item.commandBlocking(QStringList{"load-script", plugin});
  QVERIFY(player.danmakuLoaded());
  auto& system = SystemComponent::Get();
  QSignalSpy requested(&system, &SystemComponent::localFilesRequested);
  const HWND main = reinterpret_cast<HWND>(window.winId());

  // Again for a second window of mpv's: each registers itself.
  for (int round = 1; round <= 2; ++round)
  {
    QTRY_VERIFY2(taker() == main, "mpv's window takes what is dropped on the video");
    requested.clear();
    QCOMPARE(drop(video), DWORD(DROPEFFECT_COPY));
    QTest::qWait(600);
    QCOMPARE(item.getProperty("path").toString(), source);
    QCOMPARE(requested.count(), 1);
    QCOMPARE(system.takeLocalFiles().value("items").toList().size(), 1);

    const int tracks = item.getProperty("track-list/count").toInt();
    QCOMPARE(drop(subtitle), DWORD(DROPEFFECT_COPY));
    QTRY_COMPARE(item.getProperty("track-list/count").toInt(), tracks + 1);
    QTRY_COMPARE(QFileInfo(item.getProperty("current-tracks/sub/external-filename").toString()), QFileInfo(subtitle));

    item.commandBlocking(QStringList{"set", "user-data/test/danmaku", ""});
    QTRY_COMPARE_WITH_TIMEOUT([&] { return drop(comments) == DROPEFFECT_COPY ? item.getProperty("user-data/test/danmaku").toString() : QString(); }(),
                              QDir::toNativeSeparators(comments), 5000);
    QCOMPARE(item.getProperty("track-list/count").toInt(), tracks + 1);

    // Neither the player nor the page below may have it: the page would leave for the picture.
    QCOMPARE(drop(picture), DWORD(DROPEFFECT_NONE));
    QTest::qWait(600);
    QCOMPARE(requested.count(), 1);
    QCOMPARE(item.getProperty("path").toString(), source);
    QCOMPARE(page.seen, 0);

    const HWND before = GetWindow(reinterpret_cast<HWND>(host->winId()), GW_CHILD);
    item.commandBlocking(QStringList{"set", "vid", "no"});
    QTRY_VERIFY_WITH_TIMEOUT(!GetWindow(reinterpret_cast<HWND>(host->winId()), GW_CHILD), 5000);
    item.commandBlocking(QStringList{"set", "vid", "1"});
    QTRY_VERIFY_WITH_TIMEOUT(GetWindow(reinterpret_cast<HWND>(host->winId()), GW_CHILD), 10000);
    QVERIFY(GetWindow(reinterpret_cast<HWND>(host->winId()), GW_CHILD) != before);
    QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("vo-configured").toBool(), 10000);
  }

  // The library again: its dialogs take pictures.
  item.setVisible(false);
  QTRY_VERIFY(!host->isVisible());
  QMimeData data;
  data.setUrls({QUrl::fromLocalFile(picture)});
  QDragEnterEvent enter({300, 200}, Qt::CopyAction, &data, Qt::LeftButton, Qt::NoModifier);
  QCoreApplication::sendEvent(&window, &enter);
  QCOMPARE(page.seen, 1);
}

void TestWindowManager::testNativePlaybackHidesActualWindowsCursor()
{
  if (!qEnvironmentVariableIsSet("TIGEREST_TEST_NATIVE_CURSOR"))
    QSKIP("Opt-in pointer integration requires exclusive use of the desktop");
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires an actual Windows pointer and native GPU-Next window");
  const QPoint originalPointer = QCursor::pos();
  const auto restorePointer = qScopeGuard([&] { QCursor::setPos(originalPointer); });
  QQuickWindow window;
  window.setFlag(Qt::WindowStaysOnTopHint, true);
  window.setGeometry(150, 150, 640, 360);
  PlayerComponent player;
  MpvVideoItem item(window.contentItem());
  item.setSize(QSizeF(640, 360));
  item.setPlayerComponent(&player);
  QWindow* host = item.m_nativeHostWindow;
  QVERIFY(host);
  window.show();
  QTRY_VERIFY(host->isVisible());
  player.setVolume(0);
  const QVariant loaded = item.commandBlocking(QStringList{"loadfile", "av://lavfi:testsrc2=size=320x180:rate=30"});
  QVERIFY(loaded.metaType() != QMetaType::fromType<ErrorReturn>());
  const auto stop = qScopeGuard([&] { player.stop(); item.setVisible(false); window.hide(); });
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("vo-configured").toBool(), 10000);
  QTRY_VERIFY_WITH_TIMEOUT(item.getProperty("playback-time").toDouble() > 0.1, 10000);

  // Own the test pointer for each short idle interval so other desktop input
  // cannot accidentally turn this into the correctly-visible outside case.
  QPoint controlledPosition;
  QTimer pointerKeeper;
  connect(&pointerKeeper, &QTimer::timeout, [&] { QCursor::setPos(controlledPosition); });
  const auto movePointer = [&](const QPoint& position) {
    controlledPosition = position;
    QCursor::setPos(position);
  };
  movePointer(host->mapToGlobal(QPoint(100, 100)));
  pointerKeeper.start(20);
  QTRY_VERIFY(item.m_nativeCursorInsideHost);
  QTRY_COMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QTRY_COMPARE_WITH_TIMEOUT(host->cursor().shape(), Qt::BlankCursor, 15000);
  const auto currentCursor = [] {
    CURSORINFO cursor{sizeof(CURSORINFO)};
    return GetCursorInfo(&cursor) ? cursor.hCursor : HCURSOR(nullptr);
  };
  QTRY_VERIFY_WITH_TIMEOUT(currentCursor() != LoadCursor(nullptr, IDC_ARROW), 1500);
  movePointer(host->mapToGlobal(QPoint(120, 100)));
  QTRY_COMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QTRY_COMPARE(currentCursor(), LoadCursor(nullptr, IDC_ARROW));
  QTRY_COMPARE_WITH_TIMEOUT(host->cursor().shape(), Qt::BlankCursor, 15000);

  // The time is mpv.conf's, also when it is edited while a video plays; mpv's own hiding stays off.
  QCOMPARE(item.getProperty("cursor-autohide").toString(), QStringLiteral("false"));
  const auto hiddenAfter = [&] {
    movePointer(controlledPosition + QPoint(5, 0));
    QElapsedTimer clock;
    clock.start();
    while (host->cursor().shape() != Qt::ArrowCursor && clock.elapsed() < 1000)
      QTest::qWait(5);
    clock.restart();
    while (host->cursor().shape() != Qt::BlankCursor && clock.elapsed() < 4000)
      QTest::qWait(5);
    return clock.elapsed();
  };
  player.resetMpvConfOption(QStringLiteral("cursor-autohide"), MpvConf::parse(QStringLiteral("cursor-autohide=300")));
  QTRY_COMPARE(item.m_cursorAutohide, 300);
  const qint64 quick = hiddenAfter();
  QVERIFY2(quick >= 200 && quick < 700, qPrintable(QString::number(quick)));
  player.resetMpvConfOption(QStringLiteral("cursor-autohide"), MpvConf::parse(QStringLiteral("cursor-autohide=no")));
  QTRY_COMPARE(item.m_cursorAutohide, -1);
  movePointer(controlledPosition + QPoint(5, 0));
  QTRY_COMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QTest::qWait(1500);
  QCOMPARE(host->cursor().shape(), Qt::ArrowCursor);
  player.resetMpvConfOption(QStringLiteral("cursor-autohide"), {});
  QTRY_COMPARE(item.m_cursorAutohide, 1000);   // mpv's own default without the line
  // On a control it stays; off it, the time runs.
  item.setPropertyBlocking("user-data/tigerest/pointer-on-control", true);
  QTRY_VERIFY(item.m_pointerOnControl);
  movePointer(controlledPosition + QPoint(5, 0));
  QTRY_COMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QTest::qWait(1600);
  QCOMPARE(host->cursor().shape(), Qt::ArrowCursor);
  item.setPropertyBlocking("user-data/tigerest/pointer-on-control", false);
  QTRY_COMPARE_WITH_TIMEOUT(host->cursor().shape(), Qt::BlankCursor, 3000);
  movePointer(window.mapToGlobal(QPoint(-20, -20)));
  QTRY_COMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QTest::qWait(1500);
  QCOMPARE(host->cursor().shape(), Qt::ArrowCursor);
  movePointer(host->mapToGlobal(QPoint(100, 100)));
  QTRY_COMPARE_WITH_TIMEOUT(host->cursor().shape(), Qt::BlankCursor, 15000);
  item.setVisible(false);
  QCOMPARE(host->cursor().shape(), Qt::ArrowCursor);
  QVERIFY(!QGuiApplication::overrideCursor());
}

void TestWindowManager::testNativeVideoAnchorDoesNotPaintOverScene()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires a real graphics surface");
  QQuickWindow window;
  window.resize(320, 180);
  const QColor background(37, 59, 83);
  window.setColor(background);
  class ObservedNativeItem : public MpvVideoItem {
  public:
    using MpvVideoItem::MpvVideoItem;
    mutable int renderersCreated = 0;
    QQuickFramebufferObject::Renderer* createRenderer() const override {
      ++renderersCreated;
      return MpvVideoItem::createRenderer();
    }
  };
  ObservedNativeItem item(window.contentItem());
  QVERIFY(item.usingNativeGpuNext());
  item.setSize(QSizeF(320, 180));
  window.show();
  QTRY_VERIFY(window.isExposed());
  const QImage rendered = window.grabWindow();
  QVERIFY(!rendered.isNull());
  QCOMPARE(item.renderersCreated, 0);
  QCOMPARE(rendered.pixelColor(rendered.width() / 2, rendered.height() / 2), background);
  item.setVisible(false);
  window.hide();
}

void TestWindowManager::testPlaybackInheritsHostFullscreen_data()
{
  QTest::addColumn<bool>("fullscreen");
  QTest::newRow("library-already-fullscreen") << true;
  QTest::newRow("library-windowed-after-previous-fullscreen-playback") << false;
}

void TestWindowManager::testPlaybackInheritsHostFullscreen()
{
  QFETCH(bool, fullscreen);
  QQuickWindow window;
  window.resize(640, 360);
  MpvVideoItem item(window.contentItem());
  item.setVisible(false);
  item.setPropertyBlocking("fullscreen", !fullscreen);
  window.setVisibility(fullscreen ? QWindow::FullScreen : QWindow::Windowed);
  QTRY_COMPARE(window.visibility(), fullscreen ? QWindow::FullScreen : QWindow::Windowed);

  // Starting playback must publish the existing host state, without needing
  // another window visibility transition to update uosc's fullscreen button.
  item.setVisible(true);
  QTRY_COMPARE(item.getProperty("fullscreen").toBool(), fullscreen);

  // uosc's first click cycles the actual mpv property, so it must immediately
  // request the opposite of the host's state.
  item.commandBlocking(QStringList{"cycle", "fullscreen"});
  QCOMPARE(item.getProperty("fullscreen").toBool(), !fullscreen);

  window.setVisibility(fullscreen ? QWindow::Windowed : QWindow::FullScreen);
  QTRY_COMPARE(item.getProperty("fullscreen").toBool(), !fullscreen);
  if (!fullscreen) {
    window.showMinimized();
    QTRY_COMPARE(window.visibility(), QWindow::Minimized);
    QVERIFY2(item.getProperty("fullscreen").toBool(), "minimizing must not cancel mpv fullscreen");
    window.showFullScreen();
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
  }
  item.setVisible(false);
  window.hide();
}

void TestWindowManager::testNativeFullscreenKeepsWindowsComposition_data()
{
  testPlaybackFullscreenTargetsVideoWindow_data();
}

void TestWindowManager::testNativeFullscreenKeepsWindowsComposition()
{
  if (QGuiApplication::platformName() != QStringLiteral("windows"))
    QSKIP("Requires a real Windows HWND to verify DWM fullscreen styles");
  QFETCH(bool, nativeVideo);
  QFETCH(int, initialVisibility);
  const auto initial = QWindow::Visibility(initialVisibility);
  WindowManager manager;
  QQuickWindow window;
  window.resize(640, 360);
  window.setVisibility(initial);
  QTRY_COMPARE(window.visibility(), initial);
  manager.m_window = &window;
  manager.m_previousVisibility = initial;
  connect(&window, SIGNAL(visibilityChanged(QWindow::Visibility)),
          &manager, SLOT(onVisibilityChanged(QWindow::Visibility)));
  PlayerComponent::Get().setNativeVideoOutput(nativeVideo);
  const HWND hwnd = reinterpret_cast<HWND>(window.winId());
  const LONG_PTR frameMask = WS_BORDER | WS_CAPTION | WS_THICKFRAME;
  const LONG_PTR normalFrame = GetWindowLongPtr(hwnd, GWL_STYLE) & frameMask;
  QTRY_VERIFY(window.isExposed());
  const bool openGlScene = window.rendererInterface()->graphicsApi() == QSGRendererInterface::OpenGL;
  // The one-pixel DWM workaround is for an OpenGL scene. Applying it to the
  // D3D11 scene prevents normal fullscreen presentation pacing on NVIDIA.
  const bool needsCompositionBorder = nativeVideo && openGlScene;

  for (int cycle = 0; cycle < 3; ++cycle) {
    manager.beginPlaybackSession();
    manager.setFullScreen(true);
    QTRY_COMPARE(window.visibility(), QWindow::FullScreen);
    QCOMPARE(bool(GetWindowLongPtr(hwnd, GWL_STYLE) & WS_BORDER), needsCompositionBorder);
    QCOMPARE(window.winId(), reinterpret_cast<WId>(hwnd));
    manager.endPlaybackSession();
    QTRY_COMPARE(window.visibility(), initial);
    QCOMPARE(GetWindowLongPtr(hwnd, GWL_STYLE) & frameMask, normalFrame);
  }
  window.hide();
}

void TestWindowManager::testNativeHostTracksMainWindowLifecycle()
{
  QQuickWindow firstWindow;
  QQuickWindow secondWindow;
  firstWindow.setGeometry(100, 100, 640, 360);
  secondWindow.setGeometry(200, 200, 800, 450);

  QWindow* nativeHost = new QWindow(&firstWindow);
  MpvVideoItem item(firstWindow.contentItem());
  item.m_nativeHostWindow = nativeHost;
  item.setPosition(QPointF(11, 19));
  item.setSize(QSizeF(300, 170));
  QTRY_COMPARE(nativeHost->geometry(), QRect(11, 19, 300, 170));
  QCOMPARE(nativeHost->parent(), static_cast<QWindow*>(&firstWindow));
  QVERIFY2(!nativeHost->isVisible(),
           "native video host became visible while the main window was hidden");

  firstWindow.show();
  QTRY_VERIFY(firstWindow.isVisible());
  QTRY_VERIFY(nativeHost->isVisible());
  const WId nativeHostId = nativeHost->winId();
  QVERIFY(nativeHostId != 0);

  firstWindow.showMinimized();
  QTRY_COMPARE(firstWindow.visibility(), QWindow::Minimized);
  QTRY_VERIFY(firstWindow.windowStates().testFlag(Qt::WindowMinimized));
  QTRY_VERIFY2(!nativeHost->isVisible(),
               "native video host remained visible while the main window was minimized");

  firstWindow.showNormal();
  QTRY_COMPARE(firstWindow.visibility(), QWindow::Windowed);
  QTRY_VERIFY(!firstWindow.windowStates().testFlag(Qt::WindowMinimized));
  QTRY_VERIFY(nativeHost->isVisible());

  const QRect staleGeometry(1, 2, 3, 4);
  nativeHost->setGeometry(staleGeometry);
  firstWindow.resize(700, 400);
  QCOMPARE(nativeHost->geometry(), staleGeometry);
  QTRY_COMPARE(nativeHost->geometry(), QRect(11, 19, 300, 170));

  const QRect staleAfterScreenChange(2, 3, 4, 5);
  nativeHost->setGeometry(staleAfterScreenChange);
  QVERIFY(QMetaObject::invokeMethod(&firstWindow, "screenChanged", Qt::DirectConnection,
                                    Q_ARG(QScreen*, firstWindow.screen())));
  QCOMPARE(nativeHost->geometry(), staleAfterScreenChange);
  QTRY_COMPARE(nativeHost->geometry(), QRect(11, 19, 300, 170));
  QCOMPARE(nativeHost->screen(), firstWindow.screen());

  QScreen* screen = firstWindow.screen();
  QVERIFY(screen);
  const QRect staleAfterDpiChange(6, 7, 8, 9);
  nativeHost->setGeometry(staleAfterDpiChange);
  QVERIFY(QMetaObject::invokeMethod(screen, "logicalDotsPerInchChanged", Qt::DirectConnection,
                                    Q_ARG(qreal, screen->logicalDotsPerInch())));
  QCOMPARE(nativeHost->geometry(), staleAfterDpiChange);
  QTRY_COMPARE(nativeHost->geometry(), QRect(11, 19, 300, 170));

  firstWindow.hide();
  QTRY_VERIFY(!nativeHost->isVisible());

  item.setVisible(false);
  item.setParentItem(secondWindow.contentItem());
  QTRY_COMPARE(item.window(), &secondWindow);
  QTRY_COMPARE(nativeHost->parent(), static_cast<QWindow*>(&secondWindow));
  QCOMPARE(nativeHost->screen(), secondWindow.screen());
  QCOMPARE(nativeHost->winId(), nativeHostId);

  secondWindow.show();
  QTRY_VERIFY(secondWindow.isVisible());
  QVERIFY(!nativeHost->isVisible());
  item.setVisible(true);
  QTRY_VERIFY(nativeHost->isVisible());
  secondWindow.hide();
  QTRY_VERIFY(!nativeHost->isVisible());
}
#endif

QTEST_MAIN(TestWindowManager)
#include "test_windowmanager.moc"

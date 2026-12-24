#include "MpvVideoItem.h"
#include "PlayerComponent.h"
#include "PlaybackShortcuts.h"
#include "settings/SettingsComponent.h"
#include "ui/WindowManager.h"
#include <MpvController>
#include <QDebug>
#include <QEnterEvent>
#include <QEvent>
#include <QGuiApplication>
#include <QHoverEvent>
#include <QInputMethod>
#include <QInputMethodEvent>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QScreen>
#include <QTimer>
#include <QTransform>
#include <QWindow>
#include <QWheelEvent>
#include <utility>
#if defined(Q_OS_WIN)
#include <qt_windows.h>
#include <ole2.h>
#endif

namespace
{
#if defined(Q_OS_WIN)
const UINT LeaveDrops = RegisterWindowMessageW(L"TigerestLeaveDrops");

// Runs on mpv's window thread, once: only the thread that registered a drop target may take it back.
LRESULT CALLBACK leaveDrops(int code, WPARAM removed, LPARAM data)
{
    const auto* message = reinterpret_cast<const MSG*>(data);
    if (code == HC_ACTION && removed == PM_REMOVE && message->message == LeaveDrops) {
        RevokeDragDrop(message->hwnd);
        UnhookWindowsHookEx(reinterpret_cast<HHOOK>(message->lParam));
        return 0;
    }
    return CallNextHookEx(nullptr, code, removed, data);
}
#endif
constexpr uint64_t FullscreenObserverId = 0x5447534653ULL;
constexpr uint64_t VoObserverId = 0x544753564FULL;
constexpr uint64_t GpuApiObserverId = 0x5447534741ULL;
constexpr uint64_t GpuContextObserverId = 0x5447534743ULL;
}

MpvVideoItem::MpvVideoItem(QQuickItem *parent)
    : MpvAbstractItem(parent)
{
    qDebug() << "MpvVideoItem constructed";
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setActiveFocusOnTab(true);
    setFocus(true);

    // The native mpv window must not be parented directly to the Qt/Chromium
    // toplevel.  A dedicated child host makes QML visibility authoritative:
    // hiding this item hides the whole mpv native subtree synchronously before
    // WebEngine is allowed to composite again.
    connect(this, &QQuickItem::visibleChanged, this, &MpvVideoItem::updateNativeHostWindow);
    connect(this, &QQuickItem::visibleChanged, this, &MpvVideoItem::syncFullscreenToMpv);
    connect(this, &QQuickItem::xChanged, this, &MpvVideoItem::updateNativeHostWindow);
    connect(this, &QQuickItem::yChanged, this, &MpvVideoItem::updateNativeHostWindow);
    connect(this, &QQuickItem::widthChanged, this, &MpvVideoItem::updateNativeHostWindow);
    connect(this, &QQuickItem::heightChanged, this, &MpvVideoItem::updateNativeHostWindow);
    connect(this, &QQuickItem::windowChanged, this, &MpvVideoItem::trackWindow);
    trackWindow(window());

    const QString backend = SettingsComponent::Get().value(SETTINGS_SECTION_MPV, "renderBackend").toString();
    m_nativeGpuNext = shouldUseNativeGpuNext(backend);
    // A native video anchor owns input/geometry only. Allocating an unused
    // OpenGL framebuffer would unnecessarily tie the browser scene to OpenGL.
    setFlag(QQuickItem::ItemHasContents, !m_nativeGpuNext);
#if defined(Q_OS_MAC)
    if (m_nativeGpuNext) {
        qInfo() << "Using a separate macOS GPU-Next playback window";
        installMacInputMonitor();
    }
#endif
    setNativeVideoOutput(m_nativeGpuNext);
#if defined(Q_OS_WIN)
    m_nativeCursorIdleTimer.setSingleShot(true);
    m_nativeCursorIdleTimer.setInterval(800);
    connect(&m_nativeCursorIdleTimer, &QTimer::timeout, this, [this]() {
        // On a button or the timeline it stays, however long it rests there.
        if (m_nativeGpuNext && m_nativeHostWindow && m_nativeHostWindow->isVisible() &&
            m_nativeCursorInsideHost && !m_pointerOnControl)
            m_nativeHostWindow->setCursor(QCursor(Qt::BlankCursor));
    });
    // Once GPU-Next creates its own child HWND, its thread receives pointer
    // events directly. Track actual pointer positions over that host subtree.
    m_nativeCursorTrackingTimer.setInterval(100);
    connect(&m_nativeCursorTrackingTimer, &QTimer::timeout,
            this, &MpvVideoItem::trackNativeHostCursor);
#endif

    if (!m_nativeGpuNext) {
        // Critical: Render-API integration requires vo=libmpv.
        Q_EMIT setProperty("vo", "libmpv");

#ifdef Q_OS_WIN32
        Q_EMIT setProperty("gpu-api", "opengl");
        Q_EMIT setProperty("opengl-es", "no");
#endif
    }
}

MpvVideoItem::~MpvVideoItem()
{
    restoreNativeHostCursor();
    // QQuickItem emits window/visibility changes while its base destructor
    // detaches the item. Our members and MpvAbstractItem's controller have
    // already been destroyed by then, so stop callbacks into this subclass.
    disconnect(this, nullptr, this, nullptr);
#if defined(Q_OS_MAC)
    setMacProAttached(false);
    removeMacInputMonitor();
#endif
}

bool MpvVideoItem::shouldUseNativeGpuNext(const QString& requestedBackend)
{
#if defined(Q_OS_WIN)
    // Windows supports the low-level child HWND path used by GPU-Next. Auto
    // therefore keeps the higher-performance native renderer there.
    return requestedBackend != QStringLiteral("libmpv");
#elif defined(Q_OS_MAC)
    // Cocoa does not support mpv's wid embedding. Use the native GPU-Next
    // window unless the user explicitly selects the Render API fallback.
    return requestedBackend != QStringLiteral("libmpv");
#else
    // Other platforms retain the explicit opt-in used before this policy.
    return requestedBackend == QStringLiteral("gpu-next");
#endif
}

void MpvVideoItem::setPlayerComponent(PlayerComponent* player)
{
    qDebug() << "MpvVideoItem::setPlayerComponent called, mpvController():" << mpvController();
    m_player = player;
#if defined(Q_OS_WIN)
    connect(m_player, &PlayerComponent::cursorAutohideChanged, this, &MpvVideoItem::setCursorAutohide);
    connect(m_player, &PlayerComponent::pointerOnControlChanged, this, [this](bool on) {
        m_pointerOnControl = on;
        if (!on && m_nativeCursorInsideHost && m_cursorAutohide >= 0)
            m_nativeCursorIdleTimer.start();
    });
#elif defined(Q_OS_MACOS)
    connect(m_player, &PlayerComponent::pointerOnControlChanged, this, [this](bool on) { m_pointerOnControl = on; });
#endif

    connect(m_player, &PlayerComponent::textInputChanged, this, [this](const QVariantMap& cursor) {
        m_searchCursor = cursor;
        updateTextInput();
    });
    connect(m_player, &PlayerComponent::consoleOpenChanged, this, [this](bool open) {
        m_consoleOpen = open;
        updateTextInput();
    });

    // When mpv is ready, give controller to PlayerComponent
    connect(this, &MpvAbstractItem::ready, this, [this]() {
        qDebug() << "MpvVideoItem ready() signal fired!";
        initializeController();
    });

    // Check if already ready
    if (mpvController()) {
        qDebug() << "MpvVideoItem already ready, initializing now";
        initializeController();
    } else {
        qDebug() << "MpvVideoItem not ready yet, waiting for ready() signal";
    }
}

QWindow* MpvVideoItem::ensureNativeHostWindow()
{
    if (m_nativeHostWindow)
        return m_nativeHostWindow;

    QQuickWindow* parentWindow = window();
    if (!parentWindow)
        return nullptr;

    // QWindow(QWindow*) creates a real platform child. mpv then creates its
    // renderer window below this host instead of below the WebEngine toplevel.
    m_nativeHostWindow = new QWindow(parentWindow);
    m_nativeHostWindow->setObjectName(QStringLiteral("tigerestNativeVideoHost"));
    m_nativeHostWindow->setTitle(QStringLiteral("Tigerest native video host"));
    m_nativeHostWindow->setFlag(Qt::FramelessWindowHint, true);
    // The embedded gpu-next child owns UOSC's mouse and keyboard handling.
    // Marking its Qt host as non-activating prevents Windows from delivering
    // hover/click input to mpv even though the video continues to render.
    m_nativeHostWindow->setFlag(Qt::WindowDoesNotAcceptFocus, false);
    // With --wid mpv renders into this native QWindow instead of the QML
    // scene. The host therefore owns Windows input hit-testing and the
    // QQuickItem handlers below do not receive mouse events. Forward the
    // host's events explicitly so UOSC sees pointer motion, clicks, wheel and
    // keyboard input while retaining the embedded gpu-next renderer.
    m_nativeHostWindow->installEventFilter(this);
    connect(m_nativeHostWindow, &QObject::destroyed, this, [this]() {
        m_nativeHostWindow = nullptr;
    });
    updateNativeHostWindow();
    return m_nativeHostWindow;
}

void MpvVideoItem::trackWindow(QQuickWindow* newWindow)
{
    if (m_trackedWindow != newWindow) {
        if (m_trackedWindow)
            disconnect(m_trackedWindow.data(), nullptr, this, nullptr);

        m_trackedWindow = newWindow;
        if (newWindow) {
            connect(newWindow, &QWindow::xChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::yChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::widthChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::heightChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::visibilityChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::visibilityChanged,
                    this, &MpvVideoItem::syncFullscreenToMpv, Qt::QueuedConnection);
            connect(newWindow, &QWindow::windowStateChanged,
                    this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
            connect(newWindow, &QWindow::screenChanged, this, [this](QScreen* screen) {
                trackScreen(screen);
                scheduleNativeHostWindowUpdate();
#if defined(Q_OS_WIN)
                // Qt can announce the screen before the window has arrived
                // there (QWindow::setGeometry does); tell mpv afterwards.
                QTimer::singleShot(0, this, &MpvVideoItem::notifyNativeDisplayChange);
#endif
            });
        }
    }

    trackScreen(newWindow ? newWindow->screen() : nullptr);
    scheduleNativeHostWindowUpdate();
}

void MpvVideoItem::trackScreen(QScreen* newScreen)
{
    if (m_trackedScreen == newScreen)
        return;

    if (m_trackedScreen)
        disconnect(m_trackedScreen.data(), nullptr, this, nullptr);

    m_trackedScreen = newScreen;
    if (!newScreen)
        return;

    connect(newScreen, &QScreen::geometryChanged,
            this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
    connect(newScreen, &QScreen::availableGeometryChanged,
            this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
    connect(newScreen, &QScreen::logicalDotsPerInchChanged,
            this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
    connect(newScreen, &QScreen::physicalDotsPerInchChanged,
            this, &MpvVideoItem::scheduleNativeHostWindowUpdate);
}

void MpvVideoItem::scheduleNativeHostWindowUpdate()
{
    if (m_nativeHostUpdatePending)
        return;

    m_nativeHostUpdatePending = true;
    QTimer::singleShot(0, this, [this]() {
        m_nativeHostUpdatePending = false;
        updateNativeHostWindow();
    });
}

bool MpvVideoItem::eventFilter(QObject* watched, QEvent* event)
{
    if (watched != m_nativeHostWindow)
        return MpvAbstractItem::eventFilter(watched, event);

    switch (event->type()) {
    case QEvent::Enter: {
        auto* enter = static_cast<QEnterEvent*>(event);
        sendMousePosition(enter->position());
        commandAsync({QStringLiteral("keypress"), QStringLiteral("MOUSE_ENTER")});
        event->accept();
        return true;
    }
    case QEvent::Leave:
        commandAsync({QStringLiteral("keypress"), QStringLiteral("MOUSE_LEAVE")});
        event->accept();
        return true;
    case QEvent::MouseMove:
        mouseMoveEvent(static_cast<QMouseEvent*>(event));
        return true;
    case QEvent::MouseButtonPress:
        mousePressEvent(static_cast<QMouseEvent*>(event));
        return true;
    case QEvent::MouseButtonRelease:
        mouseReleaseEvent(static_cast<QMouseEvent*>(event));
        return true;
    case QEvent::MouseButtonDblClick:
        mouseDoubleClickEvent(static_cast<QMouseEvent*>(event));
        return true;
    case QEvent::Wheel:
        wheelEvent(static_cast<QWheelEvent*>(event));
        return true;
    case QEvent::KeyPress:
        keyPressEvent(static_cast<QKeyEvent*>(event));
        return true;
    case QEvent::KeyRelease:
        keyReleaseEvent(static_cast<QKeyEvent*>(event));
        return true;
    case QEvent::FocusIn:
        // The page's own text fields leave their place in the window behind.
        if (m_textInput)
            QGuiApplication::inputMethod()->setInputItemTransform(QTransform());
        break;
    case QEvent::InputMethodQuery: {
        auto* query = static_cast<QInputMethodQueryEvent*>(event);
        const auto queries = query->queries();
        for (uint bit = 1; bit; bit <<= 1) {
            const auto one = static_cast<Qt::InputMethodQuery>(bit);
            if (queries.testFlag(one))
                query->setValue(one, inputMethodQuery(one));
        }
        event->accept();
        return true;
    }
    case QEvent::InputMethod:
        inputMethodEvent(static_cast<QInputMethodEvent*>(event));
        return true;
    case QEvent::Hide:
        restoreNativeHostCursor();
        break;
    default:
        break;
    }

    return MpvAbstractItem::eventFilter(watched, event);
}

void MpvVideoItem::updateNativeHostWindow()
{
#if defined(Q_OS_MAC)
    // Professional mode keeps mpv's own window on this item's rectangle.
    if (m_macProAttached)
        updateMacProFrame();
#endif
    if (!m_nativeHostWindow)
        return;

    QQuickWindow* parentWindow = window();
    if (!parentWindow) {
        restoreNativeHostCursor();
        m_nativeHostWindow->hide();
        return;
    }

    // A child QWindow inherits its screen from its parent. Reparenting keeps
    // that inheritance intact without calling setScreen(), which only applies
    // to top-level windows and can recreate their native platform handle.
    if (m_nativeHostWindow->parent() != parentWindow)
        m_nativeHostWindow->setParent(parentWindow);

    const QPointF scenePosition = mapToScene(QPointF(0.0, 0.0));
    const QRect geometry(qRound(scenePosition.x()), qRound(scenePosition.y()),
                         qMax(1, qRound(width())), qMax(1, qRound(height())));
    if (m_nativeHostWindow->geometry() != geometry)
        m_nativeHostWindow->setGeometry(geometry);

    const QWindow::Visibility parentVisibility = parentWindow->visibility();
    const bool parentCanShowNativeHost = parentVisibility != QWindow::Hidden &&
                                         parentVisibility != QWindow::Minimized;
    const bool shouldShow = parentCanShowNativeHost && parentWindow->isVisible() && isVisible() &&
                            width() > 0.0 && height() > 0.0;
    if (shouldShow) {
        m_nativeHostWindow->show();
        m_nativeHostWindow->raise();
        // In professional mode the page beside the video may hold the
        // keyboard; resizing the video must not take it away.
        if (!(m_player && m_player->proModeActive()))
            m_nativeHostWindow->requestActivate();
#if defined(Q_OS_WIN)
        if (!m_nativeCursorTrackingTimer.isActive())
            m_nativeCursorTrackingTimer.start();
#endif
    } else {
        // This is intentionally synchronous with QML's visible binding.  mpv
        // can finish tearing down its own child later without touching the
        // WebEngine surface that is about to become visible again.
        restoreNativeHostCursor();
#if defined(Q_OS_WIN)
        m_nativeCursorTrackingTimer.stop();
#endif
        m_nativeHostWindow->hide();
    }
}

#if defined(Q_OS_WIN)
void MpvVideoItem::notifyNativeDisplayChange()
{
    // mpv looks for its monitor again when its own window moves or resizes.
    // When the whole window moves between two screens of the same size (a
    // drag, or fullscreen on the chosen display), the renderer keeps its
    // place and size inside the host, so mpv kept the old monitor: its display
    // names, DPI, display-fps and ICC profile. WM_DISPLAYCHANGE makes it read
    // them anew. Every window below the host is mpv's.
    if (!m_nativeGpuNext || !m_nativeHostWindow || !m_nativeHostWindow->handle())
        return;
    const HWND host = reinterpret_cast<HWND>(m_nativeHostWindow->winId());
    EnumChildWindows(host, [](HWND child, LPARAM) -> BOOL {
        MONITORINFO monitor{};
        monitor.cbSize = sizeof(monitor);
        LPARAM size = 0;
        if (GetMonitorInfoW(MonitorFromWindow(child, MONITOR_DEFAULTTONEAREST), &monitor))
            size = MAKELPARAM(monitor.rcMonitor.right - monitor.rcMonitor.left,
                              monitor.rcMonitor.bottom - monitor.rcMonitor.top);
        PostMessageW(child, WM_DISPLAYCHANGE, 32, size);
        return TRUE;
    }, 0);
}

// mpv registers its own window for drops and opens what it is given: the page
// would go on as if its episode still played, and tell the server how far the
// other file is. Without that registration Windows gives the drop to the next
// window around it that has one, the client's. The message reaches mpv's
// thread after the registration, which comes before its first message.
void MpvVideoItem::leaveDropsToTheWindow()
{
    const HWND child = GetWindow(reinterpret_cast<HWND>(m_nativeHostWindow->winId()), GW_CHILD);
    if (child == m_dropsLeftBy)
        return;
    m_dropsLeftBy = child;
    if (!child)
        return;
    const HHOOK hook = SetWindowsHookExW(WH_GETMESSAGE, leaveDrops, nullptr, GetWindowThreadProcessId(child, nullptr));
    if (!hook || !PostMessageW(child, LeaveDrops, 0, reinterpret_cast<LPARAM>(hook))) {
        qWarning() << "mpv keeps what is dropped on the video:" << GetLastError();
        if (hook)
            UnhookWindowsHookEx(hook);
    }
}

void MpvVideoItem::trackNativeHostCursor()
{
    if (!m_nativeGpuNext || !m_nativeHostWindow || !m_nativeHostWindow->isVisible()) {
        restoreNativeHostCursor();
        m_nativeCursorTrackingTimer.stop();
        return;
    }
    leaveDropsToTheWindow();
    // mpv's window takes clicks and the wheel on its own thread. Windows says when there was any input.
    LASTINPUTINFO input{sizeof(LASTINPUTINFO), 0};
    if (m_player && GetLastInputInfo(&input) && input.dwTime != m_lastInputTick) {
        m_lastInputTick = input.dwTime;
        m_player->viewerThere();
    }
    const QPoint globalPosition = QCursor::pos();
    const HWND host = reinterpret_cast<HWND>(m_nativeHostWindow->winId());
    POINT nativePosition{};
    if (!GetCursorPos(&nativePosition)) {
        restoreNativeHostCursor();
        return;
    }
    const HWND pointerWindow = WindowFromPoint(nativePosition);
    if (pointerWindow != host && !IsChild(host, pointerWindow)) {
        restoreNativeHostCursor();
        return;
    }
    noteNativeHostPointerActivity(m_nativeHostWindow->mapFromGlobal(globalPosition));
    // Professional mode: a click on the page beside the video gives the page
    // the keyboard. mpv's window takes clicks on its own thread, so Qt never
    // sees one on the video; the pointer resting over the video hands the
    // keyboard back instead. Not during a drag that began on the page.
    if (m_player && m_player->proModeActive() && window() &&
        QGuiApplication::focusWindow() == window() &&
        !(GetAsyncKeyState(VK_LBUTTON) & 0x8000))
        focusNativeHost();
}
#endif

void MpvVideoItem::addSubtitleFiles(const QStringList& files)
{
    for (const QString& file : files)
        commandAsync(QStringList{QStringLiteral("sub-add"), file});
}

void MpvVideoItem::focusNativeHost()
{
    forceActiveFocus();
    if (m_nativeHostWindow && m_nativeHostWindow->isVisible())
        m_nativeHostWindow->requestActivate();
}

void MpvVideoItem::restoreNativeHostCursor()
{
#if defined(Q_OS_WIN)
    m_nativeCursorIdleTimer.stop();
    m_nativeCursorInsideHost = false;
    if (m_nativeHostWindow)
        m_nativeHostWindow->unsetCursor();
#endif
}

#if defined(Q_OS_WIN)
// As mpv reads its cursor-autohide: milliseconds, "no" (never hidden) or
// "always". Anything else leaves the time as it was.
void MpvVideoItem::setCursorAutohide(const QVariant& value)
{
    const QString text = value.toString();
    bool number = false;
    int wait = text.toInt(&number);
    if (text == QStringLiteral("no") || text == QStringLiteral("false"))
        wait = -1;
    else if (text == QStringLiteral("always"))
        wait = 0;
    else if (!number || wait < 0)
        return;
    m_cursorAutohide = wait;
    m_nativeCursorIdleTimer.stop();
    if (wait < 0) {
        if (m_nativeCursorInsideHost && m_nativeHostWindow)
            m_nativeHostWindow->setCursor(QCursor(Qt::ArrowCursor));
        return;
    }
    m_nativeCursorIdleTimer.setInterval(wait);
    if (m_nativeCursorInsideHost)
        m_nativeCursorIdleTimer.start();
}
#endif

void MpvVideoItem::noteNativeHostPointerActivity(const QPointF& position)
{
#if defined(Q_OS_WIN)
    if (!m_nativeGpuNext || !m_nativeHostWindow || !m_nativeHostWindow->isVisible())
        return;
    if (m_nativeCursorInsideHost && position == m_nativeCursorPosition)
        return;
    m_nativeCursorPosition = position;
    m_nativeCursorInsideHost = true;
    // Unsetting a child window's cursor inherits its parent (or leaves an
    // already-unset native cursor untouched). A resize/link cursor from the
    // page must never carry into the video surface.
    m_nativeHostWindow->setCursor(QCursor(Qt::ArrowCursor));
    if (m_cursorAutohide >= 0)
        m_nativeCursorIdleTimer.start();
#else
    Q_UNUSED(position);
#endif
}

void MpvVideoItem::initializeController()
{
#ifdef Q_OS_WIN
    if (m_player && m_player->isShuttingDown())
        return;
#endif
    MpvController* controller = mpvController();
    if (!m_player || !controller) {
        qWarning() << "Cannot initialize MPV controller; player:" << m_player
                   << "controller:" << controller;
        return;
    }
    if (m_initializedController == controller)
        return;

    m_initializedController = controller;

    qDebug() << "Setting mpv controller and initializing";
    m_player->setNativeVideoOutput(m_nativeGpuNext);
    // The macOS GPU-Next window owns its own fullscreen state. Forwarding that
    // property to QML would fullscreen the hidden Emby window instead.
#if defined(Q_OS_MAC)
    if (!m_nativeGpuNext)
#endif
        connect(m_player, &PlayerComponent::fullscreenRequested, this,
                &MpvVideoItem::fullscreenRequested, Qt::UniqueConnection);

    if (m_nativeGpuNext) {
#if defined(Q_OS_MAC)
        // macOS has no supported wid embedding path. Explicitly detach from
        // any stale host and let gpu-next create its native Cocoa/macvk window.
        const int widResult = setPropertyBlocking(QStringLiteral("wid"), qlonglong{-1});
        const int voResult = setPropertyBlocking(QStringLiteral("vo"), QStringLiteral("gpu-next"));
        const int apiResult = setPropertyBlocking(QStringLiteral("gpu-api"), QStringLiteral("vulkan"));
        const int contextResult = setPropertyBlocking(QStringLiteral("gpu-context"), QStringLiteral("macvk"));
        setPropertyBlocking(QStringLiteral("input-vo-keyboard"), true);
        setPropertyBlocking(QStringLiteral("input-cursor"), true);
        if (widResult < 0 || voResult < 0 || apiResult < 0 || contextResult < 0) {
            qCritical() << "Unable to initialize macOS native gpu-next window; wid="
                        << widResult << "vo=" << voResult << "api=" << apiResult
                        << "context=" << contextResult;
        } else {
            qInfo() << "macOS native gpu-next window configured with macvk";
        }
#else
        QWindow* nativeHost = ensureNativeHostWindow();
        if (!nativeHost) {
            qCritical() << "Native gpu-next requested before its host window exists";
            return;
        }
        // mpv creates its renderer child below the dedicated native host. This
        // preserves the real vo=gpu-next path while isolating Chromium's scene.
        const quintptr rawId = static_cast<quintptr>(nativeHost->winId());
        const qlonglong windowId = static_cast<qlonglong>(rawId);
        const int widResult = setPropertyBlocking(QStringLiteral("wid"), windowId);
        const int voResult = setPropertyBlocking(QStringLiteral("vo"), QStringLiteral("gpu-next"));
        setPropertyBlocking(QStringLiteral("input-vo-keyboard"), true);
        setPropertyBlocking(QStringLiteral("input-cursor"), true);
#if defined(Q_OS_WIN)
        // Input can arrive at either the Qt host or mpv's child HWND. Keep a
        // single local cursor owner for both; UOSC still receives pointer input.
        // It hides after the time mpv.conf asks for (setCursorAutohide).
        const QVariant autohide = getProperty(QStringLiteral("cursor-autohide"));
        setPropertyBlocking(QStringLiteral("user-data/tigerest/cursor-autohide"), autohide.toString());
        setPropertyBlocking(QStringLiteral("cursor-autohide"), QStringLiteral("no"));
#endif
        if (widResult < 0 || voResult < 0) {
            qCritical() << "Unable to initialize native gpu-next embedding; wid="
                        << widResult << "vo=" << voResult;
        } else {
            qInfo() << "Native gpu-next embedded into dedicated host window" << windowId;
        }
#endif
    } else {
        setPropertyBlocking(QStringLiteral("vo"), QStringLiteral("libmpv"));
    }

    m_player->setMpvController(controller);
    m_player->initializeMpv();
    Q_EMIT observeProperty(QStringLiteral("fullscreen"), MPV_FORMAT_FLAG, FullscreenObserverId);
    Q_EMIT observeProperty(QStringLiteral("vo"), MPV_FORMAT_STRING, VoObserverId);
    Q_EMIT observeProperty(QStringLiteral("gpu-api"), MPV_FORMAT_STRING, GpuApiObserverId);
    Q_EMIT observeProperty(QStringLiteral("gpu-context"), MPV_FORMAT_STRING, GpuContextObserverId);
}

void MpvVideoItem::syncFullscreenToMpv()
{
#ifdef Q_OS_WIN
    // A queued fullscreen/visibility event can arrive after exit was requested.
    // The VO may be waiting on this GUI thread to release its native window.
    if (m_player && m_player->isShuttingDown())
        return;
#endif
#if defined(Q_OS_MAC)
    // Native Cocoa playback has its own window, independent of the library.
    if (m_nativeGpuNext)
        return;
#endif
    if (!isVisible() || !window() || !mpvController())
        return;

    const auto visibility = window()->visibility();
    if (visibility == QWindow::Hidden || visibility == QWindow::Minimized)
        return;

    // uosc cycles mpv's fullscreen property. Publish the host's existing state
    // when playback becomes visible, even if the host was already fullscreen.
    const int result = setPropertyBlocking(QStringLiteral("fullscreen"),
                                           WindowManager::isFullScreen(window()));
    if (result < 0)
        qWarning() << "Unable to synchronize playback fullscreen state:" << result;
}

// The page is told that somebody is there: it hears nothing of the input over the video by itself.
void MpvVideoItem::viewerThere()
{
    if (m_player)
        m_player->viewerThere();
}

void MpvVideoItem::sendMousePosition(const QPointF& position)
{
    if (m_player && position != m_pointerAt)
        m_player->viewerThere();
    m_pointerAt = position;
    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    const int x = qRound(qBound(0.0, position.x(), width()) * dpr);
    const int y = qRound(qBound(0.0, position.y(), height()) * dpr);
    commandAsync({QStringLiteral("mouse"), QString::number(x), QString::number(y)});
}

QString MpvVideoItem::mouseButtonName(Qt::MouseButton button) const
{
    switch (button) {
    case Qt::LeftButton: return QStringLiteral("MOUSE_BTN0");
    case Qt::MiddleButton: return QStringLiteral("MOUSE_BTN1");
    case Qt::RightButton: return QStringLiteral("MOUSE_BTN2");
    case Qt::BackButton: return QStringLiteral("MOUSE_BTN3");
    case Qt::ForwardButton: return QStringLiteral("MOUSE_BTN4");
    default: return QString();
    }
}

QString MpvVideoItem::keyName(QKeyEvent* event)
{
    QString base;
    switch (event->key()) {
    case Qt::Key_Space: base = QStringLiteral("SPACE"); break;
    case Qt::Key_Left: base = QStringLiteral("LEFT"); break;
    case Qt::Key_Right: base = QStringLiteral("RIGHT"); break;
    case Qt::Key_Up: base = QStringLiteral("UP"); break;
    case Qt::Key_Down: base = QStringLiteral("DOWN"); break;
    case Qt::Key_Return: base = QStringLiteral("ENTER"); break;
    case Qt::Key_Enter: base = QStringLiteral("KP_ENTER"); break;
    case Qt::Key_Escape: base = QStringLiteral("ESC"); break;
    case Qt::Key_Backspace: base = QStringLiteral("BS"); break;
    case Qt::Key_Tab: base = QStringLiteral("TAB"); break;
    case Qt::Key_Home: base = QStringLiteral("HOME"); break;
    case Qt::Key_End: base = QStringLiteral("END"); break;
    case Qt::Key_PageUp: base = QStringLiteral("PGUP"); break;
    case Qt::Key_PageDown: base = QStringLiteral("PGDWN"); break;
    case Qt::Key_Delete: base = QStringLiteral("DEL"); break;
    case Qt::Key_Insert: base = QStringLiteral("INS"); break;
    case Qt::Key_MediaPlay: base = QStringLiteral("PLAY"); break;
    case Qt::Key_MediaPause: base = QStringLiteral("PAUSE"); break;
    case Qt::Key_MediaTogglePlayPause: base = QStringLiteral("PLAYPAUSE"); break;
    case Qt::Key_MediaStop: base = QStringLiteral("STOP"); break;
    case Qt::Key_MediaNext: base = QStringLiteral("NEXT"); break;
    case Qt::Key_MediaPrevious: base = QStringLiteral("PREV"); break;
    case Qt::Key_VolumeUp: base = QStringLiteral("VOLUME_UP"); break;
    case Qt::Key_VolumeDown: base = QStringLiteral("VOLUME_DOWN"); break;
    case Qt::Key_VolumeMute: base = QStringLiteral("MUTE"); break;
    default:
        if (event->key() >= Qt::Key_F1 && event->key() <= Qt::Key_F35) {
            base = QStringLiteral("F%1").arg(event->key() - Qt::Key_F1 + 1);
        } else if (event->key() >= Qt::Key_A && event->key() <= Qt::Key_Z) {
            const QChar letter('a' + event->key() - Qt::Key_A);
            base = (event->modifiers() & Qt::ShiftModifier) ? letter.toUpper() : letter;
        } else if ((event->modifiers() & Qt::KeypadModifier) &&
                   event->key() >= Qt::Key_0 && event->key() <= Qt::Key_9) {
            base = QStringLiteral("KP%1").arg(event->key() - Qt::Key_0);
        } else if ((event->modifiers() & Qt::KeypadModifier) &&
                   (event->key() == Qt::Key_Period || event->key() == Qt::Key_Comma)) {
            base = QStringLiteral("KP_DEC");
#if defined(Q_OS_MAC)
        } else if (const QString named = macKeyName(event); !named.isEmpty()) {
            base = named;
#endif
        } else if (!event->text().isEmpty() && event->text().front().isPrint()) {
            base = event->text().front();
        } else if (event->key() > Qt::Key_Space && event->key() <= Qt::Key_AsciiTilde) {
            // With Ctrl held the text is a control character or empty; the
            // key code of a digit or punctuation key is its character.
            base = QChar(event->key());
        }
        break;
    }

    if (base.isEmpty())
        return base;

    Qt::KeyboardModifier control = Qt::ControlModifier, meta = Qt::MetaModifier;
#if defined(Q_OS_MAC)
    // Qt calls the Command key Control and the Control key Meta on the Mac.
    // mpv's names, the playback window's key bridge and the shortcut settings
    // mean the keys themselves.
    if (!QCoreApplication::testAttribute(Qt::AA_MacDontSwapCtrlAndMeta))
        std::swap(control, meta);
#endif
    QStringList modifiers;
    if (event->modifiers() & control) modifiers << QStringLiteral("Ctrl");
    if (event->modifiers() & Qt::AltModifier) modifiers << QStringLiteral("Alt");
    if (event->modifiers() & meta) modifiers << QStringLiteral("Meta");
    const bool shiftAlreadyEncoded = base.size() == 1 && base.front().isPrint();
    if ((event->modifiers() & Qt::ShiftModifier) && !shiftAlreadyEncoded)
        modifiers << QStringLiteral("Shift");
    modifiers << base;
    return modifiers.join('+');
}

void MpvVideoItem::hoverEnterEvent(QHoverEvent* event)
{
    sendMousePosition(event->position());
    commandAsync({QStringLiteral("keypress"), QStringLiteral("MOUSE_ENTER")});
    event->accept();
}

void MpvVideoItem::hoverMoveEvent(QHoverEvent* event)
{
    sendMousePosition(event->position());
    event->accept();
}

void MpvVideoItem::hoverLeaveEvent(QHoverEvent* event)
{
    commandAsync({QStringLiteral("keypress"), QStringLiteral("MOUSE_LEAVE")});
    event->accept();
}

void MpvVideoItem::mouseMoveEvent(QMouseEvent* event)
{
    sendMousePosition(event->position());
    event->accept();
}

void MpvVideoItem::mousePressEvent(QMouseEvent* event)
{
    sendMousePosition(event->position());
    viewerThere();
    const QString button = mouseButtonName(event->button());
    if (!button.isEmpty())
        commandAsync({QStringLiteral("keydown"), button});
    if (event->button() == Qt::LeftButton)
        m_leftDownSent = true;
    forceActiveFocus();
    event->accept();
}

void MpvVideoItem::mouseReleaseEvent(QMouseEvent* event)
{
    sendMousePosition(event->position());
    if (event->button() == Qt::LeftButton) {
        // The double-click is handled directly below. Where Qt delivered the
        // second press as well, mpv has the button down and must hear of the
        // release: it would take no notice of the next press otherwise. A
        // release without a press can make mpv/UOSC interpret one gesture twice.
        const bool unmatched = m_leftDoubleClickHandledLocally && !m_leftDownSent;
        m_leftDoubleClickHandledLocally = false;
        m_leftDownSent = false;
        if (unmatched) {
            event->accept();
            return;
        }
    }
    const QString button = mouseButtonName(event->button());
    if (!button.isEmpty())
        commandAsync({QStringLiteral("keyup"), button});
    event->accept();
}

void MpvVideoItem::mouseDoubleClickEvent(QMouseEvent* event)
{
    sendMousePosition(event->position());
    // Two quick clicks on a control (forward 10 seconds, twice) are two clicks.
    if (event->button() == Qt::LeftButton &&
        getProperty(QStringLiteral("user-data/tigerest/pointer-on-control")).toBool()) {
        if (!m_leftDownSent)
            commandAsync({QStringLiteral("keydown"), mouseButtonName(event->button())});
        m_leftDownSent = true;
        event->accept();
        return;
    }
    if (event->button() == Qt::LeftButton) {
        // Do not combine mpv's own click timing with an explicitly injected
        // double-click.  That can toggle pause twice and appear to do nothing.
        togglePause();
        m_leftDoubleClickHandledLocally = true;
        event->accept();
        return;
    }

    const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
    const int x = qRound(qBound(0.0, event->position().x(), width()) * dpr);
    const int y = qRound(qBound(0.0, event->position().y(), height()) * dpr);
    QString button = mouseButtonName(event->button());
    const int buttonNumber = button.isEmpty() ? -1 : button.mid(QStringLiteral("MOUSE_BTN").size()).toInt();
    if (buttonNumber >= 0) {
        commandAsync({QStringLiteral("mouse"), QString::number(x), QString::number(y),
                      QString::number(buttonNumber), QStringLiteral("double")});
    }
    event->accept();
}

void MpvVideoItem::wheelEvent(QWheelEvent* event)
{
    sendMousePosition(event->position());
    viewerThere();
    const QPoint delta = event->angleDelta();
    const bool isVerticalWheel = qAbs(delta.y()) >= qAbs(delta.x());
    QString wheel;
    int amount = 0;
    if (isVerticalWheel) {
        wheel = delta.y() >= 0 ? QStringLiteral("WHEEL_UP") : QStringLiteral("WHEEL_DOWN");
        amount = qAbs(delta.y());
    } else {
        wheel = delta.x() >= 0 ? QStringLiteral("WHEEL_RIGHT") : QStringLiteral("WHEEL_LEFT");
        amount = qAbs(delta.x());
    }
    const double scale = qMax(1.0, amount / 120.0);
    commandAsync({QStringLiteral("keypress"), wheel, QString::number(scale, 'f', 3)});
    if (isVerticalWheel) {
        commandAsync({QStringLiteral("script-binding"),
                      QStringLiteral("uosc/flash-volume")});
    }
    event->accept();
}

void MpvVideoItem::keyPressEvent(QKeyEvent* event)
{
#ifdef Q_OS_WIN
    if (m_player && m_player->isShuttingDown()) {
        if (event->key() == Qt::Key_F4 && event->modifiers() == Qt::AltModifier)
            m_player->requestApplicationQuit();
        event->accept();
        return;
    }
#endif
    viewerThere();
    if (m_textInput) {
        // Letters, digits and the space bar belong to the open search box,
        // also those that pause or stop playback otherwise. mpv is told the
        // character, not the key: Caps Lock and the keyboard's layout count.
        const QString text = typedText(event);
        if (!text.isEmpty()) {
            // The key that opened the box went to mpv, which repeats it itself.
            const bool repeatedByMpv = event->isAutoRepeat() && !m_localKeys.contains(event->key());
            if (!repeatedByMpv) {
                m_localKeys.insert(event->key());
                typeText(text);
            }
            event->accept();
            return;
        }
    }
    if (event->isAutoRepeat()) {
        event->accept();
        return;
    }
    // The release of a key that stopped playback never came: this window had gone. Kept, it would
    // swallow the release of this press, and mpv would take the key for held.
    m_localKeys.remove(event->key());

    // Shortcuts the host runs itself (pause with RIFE preparation intent,
    // fullscreen, stop, the stats pages, quality profiles) are looked up in
    // the user's bindings; every other key goes to mpv, where the section
    // tigerest-shortcuts binds the rest. libmpv disables its built-in key
    // table in some embedding modes, so these do not rely on it.
    const QString raw = keyName(event);
    const QString key = PlaybackShortcuts::normalizeKey(raw);
    // In professional mode Esc leaves the mode, whatever it does otherwise:
    // tigerest_pro.lua has the key in mpv, below an open menu or stats page.
    const bool leavesProMode = key == QStringLiteral("ESC") && m_player && m_player->proModeActive();
    if (!key.isEmpty() && !leavesProMode && runLocalShortcut(shortcutAction(key))) {
        m_localKeys.insert(event->key());
        event->accept();
        return;
    }

    const QString name = key.isEmpty() ? raw : key;
    if (!name.isEmpty())
        commandAsync({QStringLiteral("keydown"), name});
    event->accept();
}

QString MpvVideoItem::shortcutAction(const QString& key) const
{
    if (m_player)
        return m_player->shortcutAction(key);
    static const QHash<QString, QString> defaults = PlaybackShortcuts::keyMap(QString());
    return defaults.value(key);
}

bool MpvVideoItem::runLocalShortcut(const QString& actionId)
{
    const PlaybackShortcuts::Action* action = PlaybackShortcuts::action(actionId);
    if (!action || action->local.isEmpty())
        return false;
    const QString& local = action->local;
    if (local == QStringLiteral("pause")) {
        togglePause();
        return true;
    }
    if (local == QStringLiteral("stop")) {
        // An open uosc menu takes the key: Esc closes the menu first.
        const QString menuType = getProperty(QStringLiteral("user-data/uosc/menu/type")).toString();
        if (m_consoleOpen || (!menuType.isEmpty() && menuType != QStringLiteral("undefined")))
            return false;
        commandAsync({QStringLiteral("stop")});
        return true;
    }
    if (local == QStringLiteral("fullscreen")) {
        const bool fullscreen = window() && window()->visibility() == QWindow::FullScreen;
        Q_EMIT fullscreenRequested(!fullscreen);
        return true;
    }
    if (local == QStringLiteral("stats") || local == QStringLiteral("stats-frames")) {
        commandAsync({QStringLiteral("script-binding"),
                      local == QStringLiteral("stats") ? QStringLiteral("stats/display-stats-toggle")
                                                       : QStringLiteral("stats/display-page-2")});
        return true;
    }
    if (local == QStringLiteral("quality")) {
        // The player applies the profile from the current mpv.conf, as the
        // uosc menu and the settings page do.
        const QString profile = action->command.section(QLatin1Char(' '), -1);
        if (m_player)
            m_player->applyQualityProfile(profile, true);
        else
            commandAsync(action->command.split(QLatin1Char(' ')));
        return true;
    }
    return false;
}

QString MpvVideoItem::typedText(const QKeyEvent* event)
{
    const QString text = event->text();
    if (text.isEmpty())
        return QString();
    // Ctrl+V and the like are commands. AltGr arrives as Ctrl and Alt together
    // and types a character.
    const auto modifiers = event->modifiers() & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier);
    if (modifiers && modifiers != (Qt::ControlModifier | Qt::AltModifier))
        return QString();
    for (const uint character : text.toUcs4())
        if (!QChar::isPrint(character))
            return QString();
    return text;
}

void MpvVideoItem::typeText(const QString& text)
{
    // mpv takes any single character for a key's name.
    for (const uint character : text.toUcs4())
        if (QChar::isPrint(character))
            commandAsync({QStringLiteral("keypress"), QString::fromUcs4(reinterpret_cast<const char32_t*>(&character), 1)});
}

void MpvVideoItem::updateTextInput()
{
    const bool wanted = m_consoleOpen || !m_searchCursor.isEmpty();
    QInputMethod* method = QGuiApplication::inputMethod();
    if (wanted == m_textInput) {
        if (wanted)
            method->update(Qt::ImCursorRectangle);
#if defined(Q_OS_MAC)
        updateMacTextInput();
#endif
        return;
    }
    m_textInput = wanted;
    // Dropping what was being composed can commit it (Windows does): the box
    // is gone by now, and the letters would run shortcuts.
    if (!wanted && !m_preedit.isEmpty()) {
        method->reset();
        setPreedit(QString(), 0);
    }
    setFlag(QQuickItem::ItemAcceptsInputMethod, wanted);
    if (wanted && m_nativeHostWindow && QGuiApplication::focusWindow() == m_nativeHostWindow)
        method->setInputItemTransform(QTransform());
    method->update(Qt::ImQueryAll);
#if defined(Q_OS_MAC)
    updateMacTextInput();
#endif
}

QVariant MpvVideoItem::inputMethodQuery(Qt::InputMethodQuery query) const
{
    switch (query) {
    case Qt::ImEnabled:
        return m_textInput;
    case Qt::ImHints:
        return static_cast<int>(Qt::ImhNone);
    case Qt::ImCursorRectangle: {
        // Below the text cursor of the search box. The console draws its line
        // at the bottom left.
        const qreal dpr = window() ? window()->devicePixelRatio() : 1.0;
        if (m_searchCursor.isEmpty())
            return QRectF(0, qMax(0.0, height() - 40), 1, 20);
        return QRectF(m_searchCursor.value(QStringLiteral("x")).toDouble() / dpr,
                      m_searchCursor.value(QStringLiteral("y")).toDouble() / dpr,
                      1, qMax(1.0, m_searchCursor.value(QStringLiteral("h")).toDouble() / dpr));
    }
    case Qt::ImCursorPosition:
    case Qt::ImAnchorPosition:
        return 0;
    case Qt::ImSurroundingText:
    case Qt::ImCurrentSelection:
        return QString();
    default:
        return MpvAbstractItem::inputMethodQuery(query);
    }
}

void MpvVideoItem::inputMethodEvent(QInputMethodEvent* event)
{
    event->accept();
    if (!m_textInput) {
        setPreedit(QString(), 0);
        return;
    }
    const QString preedit = event->preeditString();
    qsizetype cursor = preedit.size();
    for (const QInputMethodEvent::Attribute& attribute : event->attributes())
        if (attribute.type == QInputMethodEvent::Cursor)
            cursor = qBound(0, attribute.start, int(preedit.size()));
    setPreedit(preedit, cursor);
    typeText(event->commitString());
}

void MpvVideoItem::setPreedit(const QString& text, qsizetype cursor)
{
    if (text.isEmpty() && m_preedit.isEmpty())
        return;
    m_preedit = text;
    // uosc counts bytes.
    setPropertyAsync(QStringLiteral("user-data/tigerest/text-preedit"),
                     QVariantMap{{QStringLiteral("text"), text},
                                 {QStringLiteral("cursor"), int(text.left(cursor).toUtf8().size())}});
}

void MpvVideoItem::togglePause()
{
    // Qt-hosted input must change preparation intent before touching mpv's
    // physical pause. Standalone items retain their normal native toggle.
    if(m_player)m_player->togglePause();
    else commandAsync({QStringLiteral("cycle"), QStringLiteral("pause")});
}

void MpvVideoItem::keyReleaseEvent(QKeyEvent* event)
{
    if (event->isAutoRepeat()) {
        event->accept();
        return;
    }
    if (m_localKeys.remove(event->key())) {
        event->accept();
        return;
    }
    const QString raw = keyName(event);
    const QString key = PlaybackShortcuts::normalizeKey(raw);
    const QString name = key.isEmpty() ? raw : key;
    if (!name.isEmpty())
        commandAsync({QStringLiteral("keyup"), name});
    event->accept();
}

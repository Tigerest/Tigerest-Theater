#ifndef MPVVIDEOITEM_H
#define MPVVIDEOITEM_H

#include <MpvAbstractItem>
#include <QHash>
#include <QPointF>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QVariantMap>
#include <QTimer>
#include <Qt>

class PlayerComponent;
class QHoverEvent;
class QKeyEvent;
class QMouseEvent;
class QEvent;
class QQuickWindow;
class QScreen;
class QWindow;
class QWheelEvent;

class MpvVideoItem : public MpvAbstractItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool nativeGpuNext READ usingNativeGpuNext CONSTANT)

public:
    explicit MpvVideoItem(QQuickItem *parent = nullptr);
    ~MpvVideoItem() override;
    void setPlayerComponent(PlayerComponent* player);
    bool usingNativeGpuNext() const { return m_nativeGpuNext; }
    static bool shouldUseNativeGpuNext(const QString& requestedBackend);

    MpvController* controller() { return mpvController(); }
    // Keyboard input for mpv and uosc: this item in the scene and, with the
    // embedded gpu-next window, its native host.
    Q_INVOKABLE void focusNativeHost();
#if defined(Q_OS_MAC)
    // Professional mode on the Mac. mpv's playback window is a window of its
    // own (Cocoa has no wid embedding), so while the mode is on it becomes a
    // borderless child of the page's window, kept on this item's rectangle.
    // Attaching remembers its frame, style and Spaces behaviour; detaching
    // restores them.
    void setMacProAttached(bool attached);
    bool macProAttached() const { return m_macProAttached; }
    // mpv's playback window: whether it is in macOS fullscreen, and its
    // content rectangle in Qt's global coordinates (empty when none).
    bool macPlaybackWindowFullScreen() const;
    QRect macPlaybackWindowGeometry() const;
    // Whether a Cocoa window is in macOS fullscreen (its style, not Qt's
    // requested state), and whether any fullscreen transition still runs.
    static bool macWindowFullScreen(QWindow* window);
    static bool macFullScreenTransitionActive();
    // Whether mpv's playback window is still a child of another window. It
    // stays attached after professional mode ends until the page has left
    // fullscreen.
    static bool macPlaybackWindowAttached();
    // The names the playback window's key bridge gives the letter, digit and
    // punctuation keys, for the page's shortcut editor: KeyboardEvent.code ->
    // [the key alone, with Shift]. The page cannot tell them itself: Option
    // turns a key into another character there, and a Chinese input source
    // types full-width punctuation.
    static QVariantMap macKeyNames();
    // The same name for a key press that reaches this item instead (the
    // libmpv render mode, where the video is part of the page's window): Qt's
    // text is Option's character there. Empty for a key that is not a letter,
    // digit or punctuation key, and for an event without a native key code.
    static QString macKeyName(const QKeyEvent* event);
#endif

Q_SIGNALS:
    void fullscreenRequested(bool fullscreen);

protected:
    bool eventFilter(QObject* watched, QEvent* event) override;
    void hoverEnterEvent(QHoverEvent* event) override;
    void hoverMoveEvent(QHoverEvent* event) override;
    void hoverLeaveEvent(QHoverEvent* event) override;
    void mouseMoveEvent(QMouseEvent* event) override;
    void mousePressEvent(QMouseEvent* event) override;
    void mouseReleaseEvent(QMouseEvent* event) override;
    void mouseDoubleClickEvent(QMouseEvent* event) override;
    void wheelEvent(QWheelEvent* event) override;
    void keyPressEvent(QKeyEvent* event) override;
    void keyReleaseEvent(QKeyEvent* event) override;

private:
    friend class RifePlayerPlayback;
    friend class TestMacosPause;
#if defined(Q_OS_MAC)
    void installMacInputMonitor();
    void removeMacInputMonitor();
    void releaseMacKeys();
    void* m_macInputMonitor = nullptr;
    void* m_macInputFocusObserver = nullptr;
    QHash<unsigned short, QString> m_macPressedKeys;
    void updateMacProFrame();
    bool m_macProAttached = false;
    void* m_macProWindow = nullptr;      // mpv's NSWindow while attached (retained)
    void* m_macProParent = nullptr;      // the page's NSWindow while attached (retained)
    QRectF m_macProSavedFrame;           // Cocoa frame before attaching
    unsigned long long m_macProSavedStyle = 0;
    unsigned long long m_macProSavedBehavior = 0;
#endif
    void initializeController();
    QWindow* ensureNativeHostWindow();
    void trackWindow(QQuickWindow* window);
    void trackScreen(QScreen* screen);
    void scheduleNativeHostWindowUpdate();
    void updateNativeHostWindow();
    void syncFullscreenToMpv();
    void restoreNativeHostCursor();
    void noteNativeHostPointerActivity(const QPointF& position);
#if defined(Q_OS_WIN)
    void trackNativeHostCursor();
    // Tells mpv's renderer window to look for its monitor again.
    void notifyNativeDisplayChange();
#endif
    void sendMousePosition(const QPointF& position);
    void togglePause();
    QString mouseButtonName(Qt::MouseButton button) const;
    static QString keyName(QKeyEvent* event);
    QString shortcutAction(const QString& key) const;
    bool runLocalShortcut(const QString& actionId);

    PlayerComponent* m_player = nullptr;
    bool m_leftDoubleClickHandledLocally = false;
    bool m_leftDownSent = false;
    // Qt key codes whose press ran a shortcut here; their release is not
    // forwarded to mpv either.
    QSet<int> m_localKeys;
    bool m_nativeGpuNext = false;
    bool m_nativeHostUpdatePending = false;
    QWindow* m_nativeHostWindow = nullptr;
#if defined(Q_OS_WIN)
    QTimer m_nativeCursorIdleTimer;
    QTimer m_nativeCursorTrackingTimer;
    QPointF m_nativeCursorPosition;
    bool m_nativeCursorInsideHost = false;
    int m_cursorAutohide = 800;    // milliseconds; below 0 it is never hidden
    void setCursorAutohide(const QVariant& value);
#endif
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    bool m_pointerOnControl = false;
#endif
    QPointer<QQuickWindow> m_trackedWindow;
    QPointer<QScreen> m_trackedScreen;
    MpvController* m_initializedController = nullptr;
};

#endif // MPVVIDEOITEM_H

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
#include <QVariant>
#include <Qt>

class PlayerComponent;
class QHoverEvent;
class QInputMethodEvent;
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
    // Subtitle files of this computer for what is playing; the last one is shown.
    void addSubtitleFiles(const QStringList& files);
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
    static bool macPlaybackWindowFullScreen();
    static void macRaisePlaybackWindow();
    QRect macPlaybackWindowGeometry() const;
    // Whether a Cocoa window is in macOS fullscreen (its style, not Qt's
    // requested state), and whether any fullscreen transition still runs.
    static bool macWindowFullScreen(QWindow* window);
    static bool macFullScreenTransitionActive();
    static bool macLeavingFullScreenSpace();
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
    void inputMethodEvent(QInputMethodEvent* event) override;
    QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;

private:
    friend class RifePlayerPlayback;
    friend class TestMacosPause;
#if defined(Q_OS_MAC)
    void installMacInputMonitor();
    void removeMacInputMonitor();
    void releaseMacKeys();
    // Typing in mpv's own Cocoa window: see TigerestTextInput in the .mm.
    void updateMacTextInput();
    void closeMacTextInput();
    bool macTextInputTakes(void* keyDown);
    void* m_macTextInput = nullptr;      // retained while a box is open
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
    // What is dropped on the video goes to the client's window (WindowManager::takesDrop), not to mpv.
    void leaveDropsToTheWindow();
#endif
    void sendMousePosition(const QPointF& position);
    void togglePause();
    void viewerThere();
    QString mouseButtonName(Qt::MouseButton button) const;
    static QString keyName(QKeyEvent* event);
    QString shortcutAction(const QString& key) const;
    bool runLocalShortcut(const QString& actionId);

    // Typing in one of uosc's search boxes or in mpv's console. mpv asks the
    // system for an input method (--input-ime) only for a window of its own,
    // never for one embedded with --wid, and on a Mac for none at all. So the
    // window with the keyboard, the host or the page's, asks for it here: what is being composed goes to
    // uosc, which draws it in the box, and what is committed goes to mpv one
    // character at a time, like typed keys.
    void updateTextInput();
    void typeText(const QString& text);
    void setPreedit(const QString& text, qsizetype cursor);
    static QString typedText(const QKeyEvent* event);
    QVariantMap m_searchCursor;     // uosc's text cursor in physical pixels; empty: no box
    bool m_consoleOpen = false;
    bool m_textInput = false;
    QString m_preedit;

    PlayerComponent* m_player = nullptr;
    bool m_leftDoubleClickHandledLocally = false;
    bool m_leftDownSent = false;
    QPointF m_pointerAt;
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
    quint32 m_lastInputTick = 0;
    void* m_dropsLeftBy = nullptr;       // the last window of mpv's that was asked to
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

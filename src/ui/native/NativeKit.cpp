#include "NativeKit.h"
#include "WallData.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickItem>
#include <QRawFont>
#include <QStyleHints>
#include <QWheelEvent>
#include <QtQml/qqmlextensionplugin.h>
#include <algorithm>
#include <cmath>

// The module is a static library: without a name from it the linker leaves both out.
extern void qml_register_types_Tigerest_Native();
static void prepareResources()
{
    Q_INIT_RESOURCE(qmlcache_tigerest_native);
    Q_INIT_RESOURCE(tigerest_native_raw_qml_0);
}

NativeKit *NativeKit::instance()
{
    static QPointer<NativeKit> kit;
    if (!kit) kit = new NativeKit(QCoreApplication::instance());
    return kit;
}

NativeKit *NativeKit::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

namespace {
QString sansName, serifName, wideName;
QStringList sansFamilies;

// QML knows one family to a text: the first one there is; the others follow it for what it lacks.
// Only what is installed may be asked for: one that is missing makes Qt go through every font of the
// computer, up to 0.8 s on the GUI thread.
QString firstOf(QStringList families, QStringList *there = nullptr)
{
    families.removeIf([](const QString &family) { return !QFontDatabase::hasFamily(family); });
    if (families.isEmpty()) families << QFontDatabase::systemFont(QFontDatabase::GeneralFont).family();
    if (there) *there = families;
    const QString first = families.takeFirst();
    QFont::insertSubstitutions(first, families);
    return first;
}

void chooseFonts()
{
    const QString harmony = QStringLiteral("HarmonyOS Sans SC"), apple = QStringLiteral("PingFang SC"), windows = QStringLiteral("Microsoft YaHei UI"), noto = QStringLiteral("Noto Sans CJK SC"), google = QStringLiteral("Noto Sans SC");
    sansName = firstOf({QStringLiteral("Segoe UI Variable Text"), QStringLiteral("Segoe UI"), harmony, apple, windows, noto, google}, &sansFamilies);
    serifName = firstOf({QStringLiteral("Noto Serif SC"), QStringLiteral("Source Han Serif SC"), QStringLiteral("Source Han Serif CN"), QStringLiteral("Noto Serif CJK SC"), QStringLiteral("Songti SC"), QStringLiteral("STSong"), QStringLiteral("SimSun")});
    wideName = firstOf({QStringLiteral("Songti SC"), QStringLiteral("Cambria"), QStringLiteral("Times New Roman"), QStringLiteral("Noto Serif"), QStringLiteral("DejaVu Serif"), serifName});
}
}

QString NativeKit::serifFor(const QString &text)
{
    static const QRawFont font = QRawFont::fromFont(QFont(serifName));
    for (const char32_t one : text.toUcs4()) {
        if (one < 0x100 || !QChar::isLetter(one)) continue;
        const QChar::Script script = QChar::script(one);
        if ((script == QChar::Script_Latin || script == QChar::Script_Greek || script == QChar::Script_Cyrillic) && !font.supportsCharacter(one)) return wideName;
    }
    return serifName;
}

QString NativeKit::sans() const { return sansName; }
QString NativeKit::serif() const { return serifName; }
QStringList NativeKit::families() const { return sansFamilies; }

void NativeKit::watchWheel(QQuickWindow *window) { if (window) window->installEventFilter(this); }

// False: nobody is to hear of it.
bool NativeKit::press(quint64 at, QPointF where, Qt::MouseButton button, int far)
{
    const QPointF off = where - m_pressWhere;
    const bool second = button == m_pressButton && at - m_pressAt < quint64(QGuiApplication::styleHints()->mouseDoubleClickInterval()) && std::max(std::abs(off.x()), std::abs(off.y())) <= far;
    if (!second) { ++m_click; m_pressedOn = nullptr; }
    m_pressButton = second ? Qt::NoButton : button;
    m_pressAt = at; m_pressWhere = where;
    if (!second || m_click != m_turnedAt || button != Qt::LeftButton) return true;      // a mouse's own Back is one page more each time
    const QQuickItem *on = m_pressedOn, *pages = m_page ? m_page->parentItem() : nullptr;
    return on && on->isVisible() && on->isEnabled() && on->contains(on->mapFromScene(where)) && (!pages || !pages->isAncestorOf(on) || m_page->isAncestorOf(on));
}

void NativeKit::release(const QPointerEvent *event)
{
    QObject *by = event->exclusiveGrabber(event->points().first());
    auto *item = qobject_cast<QQuickItem *>(by);
    m_pressedOn = item || !by ? item : qobject_cast<QQuickItem *>(by->parent());      // or one of its handlers
}

bool NativeKit::eventFilter(QObject *watched, QEvent *event)
{
    // By the time the events were made at. Some have none: those of a test.
    const auto madeAt = [](const QInputEvent *one) {
        static const QElapsedTimer clock = [] { QElapsedTimer all; all.start(); return all; }();
        return one->timestamp() ? one->timestamp() : quint64(clock.elapsed()) + 1000;
    };
    if (event->type() == QEvent::Expose) {
        const bool seen = static_cast<QWindow *>(watched)->isExposed();
        if (seen != m_seen) { m_seen = seen; emit seenChanged(); }
    }
    // A tablet can also have a real mouse. Track the device before focus,
    // hover or press handlers run; never infer it from platform or view size.
    bool screenInput = m_touchInput;
    if (event->type() == QEvent::TouchBegin)
        screenInput = static_cast<QTouchEvent *>(event)->device()->type() == QInputDevice::DeviceType::TouchScreen;
    else if (event->type() == QEvent::KeyPress || event->type() == QEvent::Wheel)
        screenInput = false;
    else if (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::MouseButtonDblClick || event->type() == QEvent::MouseMove) {
        const auto *mouse = static_cast<QMouseEvent *>(event);
        if (mouse->device()->type() == QInputDevice::DeviceType::TouchScreen) screenInput = true;
        else if (mouse->source() == Qt::MouseEventNotSynthesized && !m_fingers) screenInput = false;
    }
    if (screenInput != m_touchInput) { m_touchInput = screenInput; emit touchInputChanged(); }
    // Before the event goes to any item. A wheel that turns while a button is held leaves the pull alone.
    if (mac() && (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::Wheel)) {
        setPulls(event->type() == QEvent::MouseButtonPress || static_cast<QWheelEvent *>(event)->buttons() != Qt::NoButton);
    }
    switch (event->type()) {
    case QEvent::MouseButtonPress: case QEvent::MouseButtonDblClick: case QEvent::MouseMove: case QEvent::MouseButtonRelease: {
        // Windows makes a mouse of each finger as well.
        const auto *mouse = static_cast<QMouseEvent *>(event);
        if (mouse->device()->type() == QInputDevice::DeviceType::TouchScreen) break;
        if (event->type() == QEvent::MouseButtonPress) m_dropped = !press(madeAt(mouse), mouse->position(), mouse->button(), QGuiApplication::styleHints()->mouseDoubleClickDistance());
        if (event->type() == QEvent::MouseMove && mouse->buttons() == Qt::NoButton) break;
        const bool dropped = m_dropped;
        if (event->type() == QEvent::MouseButtonRelease) { m_dropped = false; if (!dropped) release(mouse); }
        if (dropped) return true;
        break;
    }
    case QEvent::TouchBegin: case QEvent::TouchUpdate: case QEvent::TouchEnd: case QEvent::TouchCancel: {
        const auto *touch = static_cast<QTouchEvent *>(event);
        if (touch->device()->type() != QInputDevice::DeviceType::TouchScreen) break;
        if (event->type() == QEvent::TouchBegin) m_dropped = !press(madeAt(touch), touch->points().first().position(), Qt::LeftButton, QGuiApplication::styleHints()->touchDoubleTapDistance());
        else if (event->type() == QEvent::TouchEnd) release(touch);
        if (event->type() == QEvent::TouchBegin || event->type() == QEvent::TouchUpdate) {
            m_fingers = touch->pointCount();
            if (m_fingers > 1) setPulls(false);
            else if (event->type() == QEvent::TouchBegin) setPulls(!mac());
        } else {
            // Not before the items have heard of it: a Flickable would be thrown by the last finger.
            m_fingers = 0;
            QMetaObject::invokeMethod(this, [this, window = QPointer(qobject_cast<QWindow *>(watched))] {
                if (m_fingers) return;
                setPulls(!mac());
#ifdef TIGEREST_MOBILE
                // Qt looks for what is hovered with each frame, under a finger too, and goes on calling hovered what the last one was
                // lifted from. On the desktop the window holds the web page as well, which has a mouse of its own.
                if (window) { QEvent gone(QEvent::Leave); QCoreApplication::sendEvent(window, &gone); }
#endif
            }, Qt::QueuedConnection);
        }
        if (!m_dropped) break;
        m_dropped = m_fingers > 0;
        event->accept();                                     // or Qt makes a mouse of it
        return true;
    }
    default: break;
    }
    // Somebody does something. Not what runs on after the fingers have left the touchpad, and not fingers that only lie there: a click
    // with two of them asks for a menu, and a Mac tells when they come and when they go, with nothing or a point or two in it.
    bool wish = event->type() == QEvent::MouseButtonPress || event->type() == QEvent::KeyPress;
    if (wish || event->type() == QEvent::MouseButtonRelease || event->type() == QEvent::KeyRelease) m_slip = {};      // any of them may ask for the menu
    if (event->type() == QEvent::Wheel) {
        const auto *wheel = static_cast<QWheelEvent *>(event);
        if (wheel->phase() == Qt::ScrollBegin) m_slip = {};
        if (wheel->phase() == Qt::NoScrollPhase) wish = !wheel->angleDelta().isNull() || !wheel->pixelDelta().isNull();
        else if (wheel->phase() != Qt::ScrollMomentum && !wheel->pixelDelta().isNull()) {
            m_slip += wheel->pixelDelta();
            wish = std::max(std::abs(m_slip.x()), std::abs(m_slip.y())) >= 4;
        }
    }
    if (wish) emit touched();
    if (event->type() == QEvent::Wheel) {
        const auto *wheel = static_cast<QWheelEvent *>(event);
        const quint64 now = madeAt(wheel);
        const Qt::ScrollPhase phase = wheel->phase();
        // What runs on after the fingers have left comes until they are back: no rest lies between it and the next stroke.
        const bool back = m_wheelRunsOut && (phase == Qt::ScrollBegin || phase == Qt::ScrollUpdate), another = back || (now - m_wheelAt > 120 && phase != Qt::ScrollMomentum);
        // Points in both ways come as two events of the same time, the second with nothing in it.
        const bool echo = !another && wheel->timestamp() && now == m_wheelAt && wheel->pixelDelta().isNull() && wheel->angleDelta().isNull();
        if (another) { ++m_wheelGesture; m_wheelParts = false; }
        m_wheelParts |= wheel->angleDelta().x() % 120 || wheel->angleDelta().y() % 120;
        m_wheelAt = now;
        m_wheelFine = wheel->source() != Qt::MouseEventNotSynthesized;
        if (phase != Qt::ScrollEnd) m_wheelRunsOut = phase == Qt::ScrollMomentum;
        if (phase != Qt::NoScrollPhase) {
            // The first event after the fingers have left may say that it begins, too; it already goes somewhere. Fingers that
            // rest on the pad and go on have not begun again.
            if (back || (phase == Qt::ScrollBegin && (another || (wheel->pixelDelta().isNull() && !echo)))) { m_strokeBy = {}; m_strokeKnown = m_strokeTaken = false; m_strokeOwner = nullptr; }
            if (!m_strokeKnown) {
                m_strokeBy += wheel->pixelDelta();
                m_strokeKnown = std::max(std::abs(m_strokeBy.x()), std::abs(m_strokeBy.y())) >= 4;
            }
        }
    }
    return QObject::eventFilter(watched, event);
}

bool NativeKit::takesStroke(QQuickItem *who, bool sideways, bool wants)
{
    if (!m_strokeKnown) return false;
    if (m_strokeTaken) {
        if (m_strokeOwner == who) return true;
        // Whose it was may have gone with its page while the fingers stayed; what merely runs on is nobody's then.
        if ((m_strokeOwner && m_strokeOwner->isVisible()) || m_wheelRunsOut) return false;
    }
    // Between the two ways lies a part where either will do: a page has to move where no row lies under the pointer.
    const double x = std::abs(m_strokeBy.x()), y = std::abs(m_strokeBy.y());
    if (!wants || !(sideways ? x > y : y * 2 >= x)) return false;
    m_strokeTaken = true; m_strokeOwner = who;
    return true;
}

void NativeKit::install(QQmlEngine *engine, Options options)
{
#ifdef Q_OS_MACOS
    // Unless "Keyboard navigation" is switched on in the system's settings, Tab stops at text fields only, and so does
    // nextItemInFocusChain(). In the web pages it goes to everything.
    QGuiApplication::styleHints()->setTabFocusBehavior(Qt::TabFocusAllControls);
#endif
    prepareResources();
    chooseFonts();
    qml_register_types_Tigerest_Native();
    auto *store = new PictureStore(std::move(options), engine);
    PosterLoader::share(store);
}

void NativeKit::consume(const QString &topic, const QByteArray &json) { WallHub::instance()->consume(topic, json); }

void NativeKit::forget()
{
    WallHub::instance()->forget();
    if (PictureStore *store = PictureStore::instance()) store->forget();
}

QRectF NativeKit::rectIn(QQuickItem *item, QQuickItem *of)
{
    return item && of ? of->mapRectFromItem(item, QRectF(0, 0, item->width(), item->height())) : QRectF();
}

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

bool NativeKit::eventFilter(QObject *watched, QEvent *event)
{
    // Before the event goes to any item. A wheel that turns while a button is held leaves the pull alone.
    if (mac() && (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::Wheel)) {
        const bool pulls = event->type() == QEvent::MouseButtonPress || static_cast<QWheelEvent *>(event)->buttons() != Qt::NoButton;
        if (pulls != m_pulls) { m_pulls = pulls; emit pullsChanged(); }
    }
    // What runs on after the fingers have left the touchpad is nobody's wish.
    if (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::KeyPress || (event->type() == QEvent::Wheel && static_cast<QWheelEvent *>(event)->phase() != Qt::ScrollMomentum)) emit touched();
    if (event->type() == QEvent::Wheel) {
        static const QElapsedTimer clock = [] { QElapsedTimer one; one.start(); return one; }();
        const auto *wheel = static_cast<QWheelEvent *>(event);
        const quint64 now = wheel->timestamp() ? wheel->timestamp() : quint64(clock.elapsed()) + 1000;
        const Qt::ScrollPhase phase = wheel->phase();
        // What runs on after the fingers have left comes until they are back: no rest lies between it and the next stroke.
        const bool back = m_wheelRunsOut && (phase == Qt::ScrollBegin || phase == Qt::ScrollUpdate), another = back || (now - m_wheelAt > 120 && phase != Qt::ScrollMomentum);
        // Points in both ways come as two events of the same time, the second with nothing in it.
        const bool echo = !another && wheel->timestamp() && now == m_wheelAt && wheel->pixelDelta().isNull() && wheel->angleDelta().isNull();
        if (another) ++m_wheelGesture;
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

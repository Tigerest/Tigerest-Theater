#include "NativeKit.h"
#include "WallData.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFont>
#include <QFontDatabase>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickItem>
#include <QRawFont>
#include <QWheelEvent>
#include <QtQml/qqmlextensionplugin.h>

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
    if (event->type() == QEvent::Wheel) {
        static const QElapsedTimer clock = [] { QElapsedTimer one; one.start(); return one; }();
        const auto *wheel = static_cast<QWheelEvent *>(event);
        const quint64 now = wheel->timestamp() ? wheel->timestamp() : quint64(clock.elapsed()) + 1000;
        if (now - m_wheelAt > 120 && wheel->phase() != Qt::ScrollMomentum) ++m_wheelGesture;
        m_wheelAt = now;
    }
    return QObject::eventFilter(watched, event);
}

void NativeKit::install(QQmlEngine *engine, Options options)
{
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

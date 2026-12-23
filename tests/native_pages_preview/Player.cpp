#include "Player.h"
#include "FakeHost.h"
#include <QDateTime>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QDir>
#include <QHoverEvent>
#include <QJsonObject>
#include <QKeySequence>
#include <QMouseEvent>
#include <QPointingDevice>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSet>
#include <QStyleHints>
#include <QWheelEvent>
#include <private/qeventpoint_p.h>
#include <private/qhighdpiscaling_p.h>
#include <qpa/qwindowsysteminterface.h>
#include <algorithm>
#include <cmath>

QString Meter::report()
{
    QMutexLocker lock(&m_mutex);
    const auto at = [](QVector<float> all, double share) { std::sort(all.begin(), all.end()); return all.isEmpty() ? 0.f : all[std::min(all.size() - 1, qsizetype(share * double(all.size())))]; };
    QString text = QStringLiteral("%1 %2   %3   %4   %5\n").arg("part", -18).arg("frames", 6).arg("interface p50 p95 max", 24).arg("render p50 p95 max", 24).arg("gpu p50 max", 14);
    for (const QString &name : std::as_const(m_order)) {
        QVector<float> gui, render, gpu;
        for (const Frame &one : m_runs.value(name)) { gui << one.gui; render << one.render; gpu << one.gpu; }
        const auto three = [&](const QVector<float> &all) { return QStringLiteral("%1 %2 %3").arg(at(all, .5), 6, 'f', 2).arg(at(all, .95), 6, 'f', 2).arg(at(all, 1), 6, 'f', 2); };
        text += QStringLiteral("%1 %2   %3   %4   %5\n").arg(name, -18).arg(gui.size(), 6).arg(three(gui), 24).arg(three(render), 24).arg(QStringLiteral("%1 %2").arg(at(gpu, .5), 6, 'f', 2).arg(at(gpu, 1), 6, 'f', 2), 14);
    }
    return text;
}

Player::Player(QQuickWindow *window, QQmlEngine *engine, FakeHost *host, Meter *meter, std::function<QImage()> grab, QString shots)
    : m_window(window), m_engine(engine), m_host(host), m_meter(meter), m_grab(std::move(grab)), m_shots(std::move(shots)) {}

void Player::play(const QJsonArray &steps, std::function<void(int)> done)
{
    m_steps = steps; m_done = std::move(done); m_step = 0;
    next();
}

void Player::save(const QString &name)
{
    const Own own(m_meter);
    save(name, m_grab());
}

void Player::save(const QString &name, const QImage &image)
{
    const QString path = QDir(m_shots).absoluteFilePath(name.endsWith(".png") ? name : name + ".png");
    QDir().mkpath(QFileInfo(path).path());
    if (image.convertToFormat(QImage::Format_RGB32).save(path)) qInfo("shot %s (%dx%d)", qPrintable(path), image.width(), image.height());
    else { qWarning("no shot: %s", qPrintable(path)); ++m_failed; }
}

QQuickItem *Player::named(const QString &name, QQuickItem *from) const
{
    if (!from) from = m_window->contentItem();
    if (!from->isVisible()) return nullptr;
    if (from->objectName() == name) return from;
    for (QQuickItem *child : from->childItems()) if (QQuickItem *found = named(name, child)) return found;
    return nullptr;
}

// [x, y] of the window, or the objectName of an item: its middle, or [objectName, x, y] so far from it.
bool Player::place(const QJsonValue &where, QPointF &to)
{
    if (where.isArray() && !where[0].isString()) { to = {where[0].toDouble(), where[1].toDouble()}; return true; }
    const QString name = where.isArray() ? where[0].toString() : where.toString();
    QQuickItem *item = named(name);
    if (!item) { qWarning("nothing in sight is called %s", qPrintable(name)); ++m_failed; return false; }
    to = item->mapToScene({item->width() / 2, item->height() / 2}) + QPointF(where[1].toDouble(), where[2].toDouble());
    return true;
}

#ifdef Q_OS_MACOS
static quint64 madeAt()
{
    static const QElapsedTimer clock = [] { QElapsedTimer one; one.start(); return one; }();
    return quint64(clock.elapsed()) + 5000;
}
#endif

// On the Mac mouse and touchpad are one device to Qt, and from the first stroke with two fingers on it is a touchpad:
// also for a wheel with notches, a click and a drag (qnsview_mouse.mm).
const QPointingDevice *Player::device() const
{
#ifdef Q_OS_MACOS
    static const QPointingDevice pad(QStringLiteral("trackpad or magic mouse"), 338, QInputDevice::DeviceType::TouchPad, QPointingDevice::PointerType::Generic,
        QInputDevice::Capability::Position | QInputDevice::Capability::Scroll | QInputDevice::Capability::PixelScroll, 1, 3);
    if (m_pad) return &pad;
#endif
    return QPointingDevice::primaryPointingDevice();
}

void Player::mouse(int type, QPointF at, Qt::MouseButton button, Qt::MouseButtons held, Qt::KeyboardModifiers modifiers)
{
    m_at = at;
    QMouseEvent event(QEvent::Type(type), at, at, m_window->mapToGlobal(at), button, held, modifiers, device());
    // As Qt does it: the press of a double click is followed by another event that says so.
    const auto *hints = QGuiApplication::styleHints();
    const bool press = type == QEvent::MouseButtonPress, twice = press && button == m_pressedWith && m_pressed.elapsed() < hints->mouseDoubleClickInterval()
        && std::max(std::abs(at.x() - m_down.x()), std::abs(at.y() - m_down.y())) <= hints->mouseDoubleClickDistance();
    if (press) { m_pressedWith = twice ? Qt::NoButton : button; m_pressed.start(); }
    // Qt notes where a button went down when the event comes from the system. A DragHandler measures from there.
    if (press) m_down = at;
    QMutableEventPoint::setGlobalPressPosition(event.point(0), m_window->mapToGlobal(m_down));
#ifdef Q_OS_MACOS
    event.setTimestamp(madeAt());      // a Flickable is thrown as fast as these say
#endif
    QCoreApplication::sendEvent(m_window, &event);
    if (!twice) return;
    QMouseEvent second(QEvent::MouseButtonDblClick, at, at, m_window->mapToGlobal(at), button, held, modifiers, device());
    second.setTimestamp(event.timestamp());
    QCoreApplication::sendEvent(m_window, &second);
}

// The fingers on a touch screen are there now: one more goes down, one that is missing goes up.
void Player::touch(const QList<QPointF> &at)
{
    static const QPointingDevice *screen = [] {
        auto *one = new QPointingDevice(QStringLiteral("a touch screen"), 339, QInputDevice::DeviceType::TouchScreen, QPointingDevice::PointerType::Finger, QInputDevice::Capability::Position | QInputDevice::Capability::Area, 5, 0, {}, {}, qApp);
        QWindowSystemInterface::registerInputDevice(one);
        return one;
    }();
    QList<QWindowSystemInterface::TouchPoint> points;
    for (qsizetype id = 0; id < std::max(at.size(), m_fingers.size()); ++id) {
        QWindowSystemInterface::TouchPoint one;
        const bool here = id < at.size(), was = id < m_fingers.size();
        one.id = int(id);
        one.pressure = here ? 1 : 0;
        one.area = QRectF(0, 0, 8, 8);
        one.area.moveCenter(QHighDpi::toNativeGlobalPosition(m_window->mapToGlobal(here ? at[id] : m_fingers[id]), m_window));
        one.state = !here ? QEventPoint::Released : !was ? QEventPoint::Pressed : at[id] == m_fingers[id] ? QEventPoint::Stationary : QEventPoint::Updated;
        points << one;
    }
    if (points.isEmpty()) return;
    m_fingers = at;
    QWindowSystemInterface::handleTouchEvent<QWindowSystemInterface::SynchronousDelivery>(m_window, screen, points);
}

void Player::glide(const QList<QPointF> &to, int ms, std::function<void()> then)
{
    const QList<QPointF> from = m_fingers;
    if (ms <= 0 || to.isEmpty() || from.isEmpty()) { touch(to); return then(); }
    auto *timer = new QTimer(this);
    auto clock = std::make_shared<QElapsedTimer>();
    clock->start();
    timer->setTimerType(Qt::PreciseTimer);
    // In ten steps at least, also where the machine has no time: a pinch begins after the first, and one step would be none.
    connect(timer, &QTimer::timeout, this, [=, this, t = 0.0]() mutable {
        t = std::min({1.0, double(clock->elapsed()) / ms, t + .1});
        QList<QPointF> at = to;
        for (qsizetype id = 0; id < std::min(to.size(), from.size()); ++id) at[id] = from[id] + (to[id] - from[id]) * t;
        touch(at);
        if (t >= 1) { timer->stop(); timer->deleteLater(); then(); }
    });
    timer->start(8);
}

void Player::glide(QPointF to, int ms, std::function<void()> then)
{
    const QPointF from = m_at.x() < 0 ? to : m_at;
    auto *timer = new QTimer(this);
    auto clock = std::make_shared<QElapsedTimer>();
    clock->start();
    timer->setTimerType(Qt::PreciseTimer);
    connect(timer, &QTimer::timeout, this, [=, this] {
        const double t = ms > 0 ? std::min(1.0, double(clock->elapsed()) / ms) : 1, s = t * t * (3 - 2 * t);
        mouse(QEvent::MouseMove, from + (to - from) * s, Qt::NoButton, m_held);
        if (t >= 1) { timer->stop(); timer->deleteLater(); then(); }      // stopped at once: on a busy machine the next tick is already waiting
    });
    timer->start(8);
}

void Player::key(const QString &keys)
{
    const QKeySequence sequence(keys, QKeySequence::PortableText);
    // A name Qt does not know is a key all the same, Key_unknown, and nobody answers it.
    const QKeyCombination one = sequence.isEmpty() ? QKeyCombination() : sequence[0];
    if (one.key() == Qt::Key_unknown || one.key() == Qt::Key(0)) { qWarning("no such key: %s", qPrintable(keys)); ++m_failed; return; }
    const QString text = keys.size() == 1 ? keys : one.key() == Qt::Key_Space ? QStringLiteral(" ") : QString();
    QObject *to = m_window;
    QKeyEvent down(QEvent::KeyPress, one.key(), one.keyboardModifiers(), text), up(QEvent::KeyRelease, one.key(), one.keyboardModifiers(), text);
    QCoreApplication::sendEvent(to, &down);
    QCoreApplication::sendEvent(to, &up);
}

void Player::next()
{
    if (m_step >= m_steps.size()) { m_meter->begin({}); for (const auto &[name, image] : std::exchange(m_film, {})) save(name, image); return m_done(m_failed); }
    const QJsonObject step = m_steps[m_step++].toObject();
    const auto after = [this](int ms) { QTimer::singleShot(ms, Qt::PreciseTimer, this, &Player::next); };
    const auto has = [&](const char *name) { return step.contains(QLatin1String(name)); };
    // A word that is misspelt would be passed over, and the step would check less than it says.
    static const QSet<QString> words{"wait", "click", "button", "move", "press", "release", "doubled", "fingers", "wheel", "part", "at", "sideways", "shift", "phase", "points", "slant", "fine", "key", "times", "type", "send", "until", "since", "is", "in", "eval", "shot", "film", "count", "size", "still", "cursor", "mark", "ms"};
    for (auto one = step.begin(); one != step.end(); ++one) if (!words.contains(one.key())) { qWarning("a step has no \"%s\"", qPrintable(one.key())); ++m_failed; }
    const int ms = step["ms"].toInt(-1);
    QPointF to;
    if (has("mark")) { m_meter->begin(step["mark"].toString()); return after(0); }
    if (has("wait")) return after(step["wait"].toInt());
    if (has("shot")) { save(step["shot"].toString()); return after(0); }
    // Pictures of what the next steps do: `count` of them over `ms`.
    if (has("film")) {
        const int count = std::max(2, step["count"].toInt(12)), all = ms < 0 ? 600 : ms;
        for (int at = 0; at < count; ++at) QTimer::singleShot(at * all / (count - 1), Qt::PreciseTimer, this, [=, this] {
            const Own own(m_meter);
            m_film.emplaceBack(QStringLiteral("%1-%2").arg(step["film"].toString()).arg(at, 2, 10, QLatin1Char('0')), m_grab());
        });
        return after(0);
    }
    if (has("move")) { if (!place(step["move"], to)) return after(0); return glide(to, ms < 0 ? 0 : ms, [after] { after(0); }); }
    if (has("click")) {
        if (!place(step["click"], to)) return after(0);
        const Qt::MouseButton button = step["button"] == "right" ? Qt::RightButton : step["button"] == "back" ? Qt::BackButton : Qt::LeftButton;
        return glide(to, 0, [=, this] {
            m_held = button; mouse(QEvent::MouseButtonPress, to, button, button);
            QTimer::singleShot(ms < 0 ? 60 : ms, this, [=, this] { m_held = {}; mouse(QEvent::MouseButtonRelease, to, button, {}); after(0); });
        });
    }
    if (has("press")) { if (!place(step["press"], to)) return after(0); mouse(QEvent::MouseMove, to, Qt::NoButton, m_held); m_held = Qt::LeftButton; mouse(QEvent::MouseButtonPress, to, Qt::LeftButton, m_held); return after(0); }
    if (has("release")) { m_held = {}; mouse(QEvent::MouseButtonRelease, m_at, Qt::LeftButton, {}); return after(0); }
    if (has("doubled")) { QGuiApplication::styleHints()->setMouseDoubleClickInterval(step["doubled"].toInt()); return after(0); }
    if (has("fingers")) {
        QList<QPointF> all;
        for (const QJsonValue &one : step["fingers"].toArray()) { if (!place(one, to)) return after(0); all << to; }
        return glide(all, ms < 0 ? 0 : ms, [after] { after(0); });
    }
    if (has("wheel")) {
        // notches (down is positive), `every` ms; without a place where the pointer is
        const int many = step["wheel"].toInt(), every = ms < 0 ? 60 : ms;
        if (has("at") && !place(step["at"], to)) return after(0);
        if (!has("at")) to = m_at.x() < 0 ? QPointF(m_window->width() / 2.0, m_window->height() / 2.0) : m_at;
        mouse(QEvent::MouseMove, to, Qt::NoButton, m_held);
        const bool sideways = step["sideways"].toBool();
        const int part = step["part"].toInt(120) * (many > 0 ? -1 : 1);      // of a notch, which is 120: fine wheels, and on Windows a touchpad
        const Qt::KeyboardModifiers with = step["shift"].toBool() ? Qt::ShiftModifier : Qt::NoModifier;
        // A touchpad tells its phase and points; so does a wheel on the Mac, without a phase.
        const QHash<QString, Qt::ScrollPhase> phases{{"begin", Qt::ScrollBegin}, {"update", Qt::ScrollUpdate}, {"end", Qt::ScrollEnd}, {"momentum", Qt::ScrollMomentum}};
        const Qt::ScrollPhase phase = phases.value(step["phase"].toString(), Qt::NoScrollPhase);
        const int points = step["points"].toInt() * (many > 0 ? -1 : 1), slant = step["slant"].toInt();      // slant: points the other way, for each
        for (int at = 0; at < std::abs(many); ++at) QTimer::singleShot(at * every, Qt::PreciseTimer, this, [=, this] {
            QPoint angle = sideways ? QPoint(part, 0) : QPoint(0, part), pixels = sideways ? QPoint(points, slant) : QPoint(slant, points);
            Qt::MouseEventSource source = Qt::MouseEventNotSynthesized;
#ifdef Q_OS_MACOS
            // As they come from Cocoa: a stroke is made by the system and tells twice its points as its angle.
            if (phase != Qt::NoScrollPhase || step["fine"].toBool()) { source = Qt::MouseEventSynthesizedBySystem; angle = pixels * 2; m_pad = true; }
#endif
            QWheelEvent event(to, m_window->mapToGlobal(to), pixels, angle, m_held, with, phase, false, source, device());
#ifdef Q_OS_MACOS
            event.setTimestamp(madeAt());
#endif
            QCoreApplication::sendEvent(m_window, &event);
        });
        return after(std::abs(many) * every);
    }
    if (has("key")) { key(step["key"].toString()); const int times = step["times"].toInt(1); if (times > 1) { QJsonObject rest = step; rest["times"] = times - 1; m_steps.insert(m_step, rest); } return after(ms < 0 ? 0 : ms); }
    if (has("type")) { for (const QChar one : step["type"].toString()) { QKeyEvent down(QEvent::KeyPress, one.isLetter() && one.unicode() < 128 ? one.toUpper().unicode() : 0, {}, QString(one)); QCoreApplication::sendEvent(m_window, &down); } return after(0); }
    if (has("send")) { m_host->publish(step["send"][0].toString(), step["send"][1].toVariant()); return after(0); }
    if (has("size")) { if (resize) resize({step["size"][0].toInt(), step["size"][1].toInt()}); return after(0); }
    if (has("eval")) {
        QQuickItem *item = has("in") ? named(step["in"].toString()) : m_window->contentItem()->childItems().value(0);
        if (!item) { qWarning("nothing in sight is called %s", qPrintable(step["in"].toString())); ++m_failed; return after(0); }
        QQmlExpression expression(qmlContext(item), item, step["eval"].toString());
        const QVariant value = expression.evaluate();
        if (expression.hasError()) { qWarning("%s: %s", qPrintable(step["eval"].toString()), qPrintable(expression.error().toString())); ++m_failed; }
        else if (has("is") && value.toString() != step["is"].toVariant().toString()) { qWarning("%s is %s, not %s", qPrintable(step["eval"].toString()), qPrintable(value.toString()), qPrintable(step["is"].toVariant().toString())); ++m_failed; }
        else if (value.isValid() && !has("is")) qInfo().noquote() << step["eval"].toString() << "=" << value;
        return after(0);
    }
    // Waits until an expression has a value, `ms` at most (5 s): surer than a wait and an eval.
    if (has("until")) {
        QQuickItem *item = has("in") ? named(step["in"].toString()) : m_window->contentItem()->childItems().value(0);
        const QString wanted = has("is") ? step["is"].toVariant().toString() : QStringLiteral("true");
        QString value = QStringLiteral("not there");
        if (item) { QQmlExpression expression(qmlContext(item), item, step["until"].toString()); value = expression.evaluate().toString(); if (expression.hasError()) value = expression.error().toString(); }
        if (value == wanted) return after(0);
        if (!step.contains("since")) { QJsonObject again = step; again["since"] = double(QDateTime::currentMSecsSinceEpoch()); m_steps[m_step - 1] = again; }
        else if (double(QDateTime::currentMSecsSinceEpoch()) - step["since"].toDouble() > (ms < 0 ? 5000 : ms)) { qWarning("%s is %s, not %s", qPrintable(step["until"].toString()), qPrintable(value), qPrintable(wanted)); ++m_failed; return after(0); }
        --m_step;
        return after(20);
    }
    // At rest nothing may be drawn: frames counted over `ms`.
    if (has("still")) {
        const int before = m_meter->frames(), most = step["still"].toInt();
        QTimer::singleShot(ms < 0 ? 1000 : ms, this, [=, this] { const int drawn = m_meter->frames() - before; qInfo("frames at rest: %d", drawn); if (drawn > most) { qWarning("more than %d frames at rest", most); ++m_failed; } next(); });
        return;
    }
    if (has("cursor")) {
        static const QHash<QString, Qt::CursorShape> shapes{{"arrow", Qt::ArrowCursor}, {"hand", Qt::PointingHandCursor}, {"text", Qt::IBeamCursor}};
        const QString wanted = step["cursor"].toString();
        if (!shapes.contains(wanted) || m_window->cursor().shape() != shapes[wanted]) { qWarning("the pointer is %d, not %s", int(m_window->cursor().shape()), qPrintable(wanted)); ++m_failed; }
        return after(0);
    }
    qWarning().noquote() << "unknown step" << step;
    ++m_failed;
    after(0);
}

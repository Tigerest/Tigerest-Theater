#include "FramePacer.h"
#include <QCoreApplication>
#include <QEvent>
#include <QJniEnvironment>
#include <QJniObject>
#include <QQuickWindow>

namespace {
constexpr auto clockClass = "top/tigerest/theater/FramePacer";
std::atomic<FramePacer *> pacer = nullptr;

jboolean onRefresh(JNIEnv *, jclass)
{
    auto *one = pacer.load();
    return one && one->step();
}
}

bool FramePacer::install(QObject *application)
{
    QJniEnvironment env;
    const JNINativeMethod methods[] = {{"step", "()Z", reinterpret_cast<void *>(onRefresh)}};
    if (!env.registerNativeMethods(clockClass, methods, 1)) return false;
    // It has no parent: Qt may have gone when Android's main thread asks for the last time.
    auto *one = new FramePacer;
    // The screen may be off or the main thread busy: a picture that was asked for comes in any case.
    one->m_late.setSingleShot(true);
    one->m_late.setInterval(100);
    connect(&one->m_late, &QTimer::timeout, one, &FramePacer::draw);
    pacer = one;
    application->installEventFilter(one);
    return true;
}

bool FramePacer::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::UpdateRequest || m_drawing) return false;
    auto *window = qobject_cast<QQuickWindow *>(watched);
    if (!window) return false;
    if (m_waiting != window) {
        m_waiting = window;
        m_late.start();
        m_wanted = true;
        if (!m_running.exchange(true)) QJniObject::callStaticMethod<void>(clockClass, "wake");
    }
    return true;
}

bool FramePacer::step()
{
    if (m_wanted.exchange(false)) {
        m_idle = 0;
        QMetaObject::invokeMethod(this, &FramePacer::draw, Qt::QueuedConnection);
        return true;
    }
    if (++m_idle < 12) return true;
    m_idle = 0;
    m_running = false;
    // Asked for between the two lines above, when it still seemed to be running.
    return m_wanted && !m_running.exchange(true);
}

void FramePacer::draw()
{
    m_late.stop();
    QQuickWindow *window = m_waiting;
    m_waiting = nullptr;
    if (!window) return;
    m_drawing = true;
    QEvent request(QEvent::UpdateRequest);
    QCoreApplication::sendEvent(window, &request);
    m_drawing = false;
}

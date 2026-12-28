#pragma once
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <atomic>

class QQuickWindow;

// One picture of the pages for each refresh of the screen. Qt draws into a texture here, and nothing holds it back
// at that: it draws as soon as there is a buffer, sometimes twice in one refresh and then not at all in the next, and
// what moves then jumps. So a request for a new picture waits for the screen (FramePacer.kt), and Qt draws right
// after the window has taken the picture before.
class FramePacer : public QObject
{
    Q_OBJECT
public:
    // False if the application has no part of its own for it. Then Qt draws as it likes.
    static bool install(QObject *application);
    // Android's main thread, once a refresh. False: nothing has been asked for in a while.
    bool step();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    using QObject::QObject;
    void draw();

    QPointer<QQuickWindow> m_waiting;
    QTimer m_late;
    bool m_drawing = false;
    std::atomic<bool> m_wanted = false, m_running = false;
    int m_idle = 0;                 // main thread only
};

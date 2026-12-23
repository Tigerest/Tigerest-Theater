#pragma once
#include "Meter.h"
#include <QElapsedTimer>
#include <QImage>
#include <QJsonArray>
#include <QObject>
#include <QPointF>
#include <QTimer>
#include <functional>

class FakeHost;
class QQuickItem;
class QQuickWindow;
class QQmlEngine;

// Plays a list of steps on a window: see README.md. The events go to the window alone; neither the real
// pointer nor the keyboard is touched.
class Player : public QObject
{
    Q_OBJECT
public:
    Player(QQuickWindow *window, QQmlEngine *engine, FakeHost *host, Meter *meter, std::function<QImage()> grab, QString shots);
    void play(const QJsonArray &steps, std::function<void(int)> done);
    void save(const QString &name);
    void save(const QString &name, const QImage &image);
    std::function<void(QSize)> resize;
private:
    void next();
    void glide(QPointF to, int ms, std::function<void()> then);
    void touch(const QList<QPointF> &at);
    void glide(const QList<QPointF> &to, int ms, std::function<void()> then);
    void mouse(int type, QPointF at, Qt::MouseButton button, Qt::MouseButtons held, Qt::KeyboardModifiers modifiers = {});
    void key(const QString &keys);
    bool place(const QJsonValue &where, QPointF &to);
    const class QPointingDevice *device() const;
    QQuickItem *named(const QString &name, QQuickItem *from = nullptr) const;
    QQuickWindow *m_window;
    QQmlEngine *m_engine;
    FakeHost *m_host;
    Meter *m_meter;
    std::function<QImage()> m_grab;
    QString m_shots;
    QJsonArray m_steps;
    std::function<void(int)> m_done;
    QPointF m_at{-1, -1};
    QPointF m_down;
    Qt::MouseButtons m_held;
    QElapsedTimer m_pressed;                               // since a button went down, unless that was the second half of a double click
    Qt::MouseButton m_pressedWith = Qt::NoButton;
    QList<QPointF> m_fingers;                              // where they are on the touch screen
    bool m_pad = false;                                    // the touchpad has scrolled: see device()
    QList<std::pair<QString, QImage>> m_film;              // saved at the end: that takes longer than a frame
    int m_step = 0, m_failed = 0;
};

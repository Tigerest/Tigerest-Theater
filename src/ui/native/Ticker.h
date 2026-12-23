#pragma once
#include <QAbstractAnimation>
#include <QElapsedTimer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScreen>
#include <cmath>
#include <functional>

// Runs with Qt's animation driver, so once a frame, until `frame` says that nothing moves any more.
class Ticker : public QAbstractAnimation
{
public:
    Ticker(QObject *parent, std::function<bool()> frame) : QAbstractAnimation(parent), m_frame(std::move(frame)) {}
    int duration() const override { return -1; }
protected:
    void updateCurrentTime(int) override { if (!m_frame()) stop(); }
private:
    std::function<bool()> m_frame;
};

// The same for an item, told how much time has passed in seconds. A frame is as long as the screen
// shows it, whatever moment of it the thread woke in.
class FrameClock
{
public:
    FrameClock(QQuickItem *item, std::function<bool(float)> frame)
        : m_item(item), m_ticker(new Ticker(item, [this, frame = std::move(frame)] { return frame(passed()); })) {}
    ~FrameClock() { delete m_ticker; }
    void wake() { if (m_ticker->state() != QAbstractAnimation::Running) { m_clock.restart(); m_ticker->start(); } }
    bool running() const { return m_ticker->state() == QAbstractAnimation::Running; }
private:
    float passed()
    {
        const float raw = std::min(float(m_clock.nsecsElapsed()) / 1e9f, 0.05f);
        m_clock.restart();
        const QQuickWindow *window = m_item->window();
        const float hz = window && window->screen() ? float(window->screen()->refreshRate()) : 60.f, frames = raw * hz;
        const float whole = std::max(1.f, std::round(frames));
        return std::abs(frames - whole) < 0.4f ? whole / hz : raw;
    }
    QQuickItem *m_item;
    Ticker *m_ticker;
    QElapsedTimer m_clock;
};

inline float outCubic(float t) { t = 1 - t; return 1 - t * t * t; }
inline float outQuint(float t) { t = 1 - t; return 1 - t * t * t * t * t; }

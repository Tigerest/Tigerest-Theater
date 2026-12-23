#pragma once
#include <QHash>
#include <QMutex>
#include <QString>
#include <QVector>
#include <algorithm>
#include <utility>
#ifdef Q_OS_WIN
#include <windows.h>
#include <intrin.h>
#else
#include <ctime>
#endif
#ifdef Q_OS_MACOS
#include <mach/mach.h>
#include <pthread.h>
#endif

// What a thread really worked since `last`, in ms: waiting for the screen or for a lock counts nothing.
// thread: null for the calling one; else a handle of Windows, a port of the Mac. Elsewhere it is always the calling one.
inline float workedMs(void *thread, quint64 &last)
{
    quint64 now = 0;
    double perMs = 1e6;
#ifdef Q_OS_WIN
    static const double cycles = [] {
        LARGE_INTEGER rate, a, b;
        QueryPerformanceFrequency(&rate); QueryPerformanceCounter(&a);
        const quint64 from = __rdtsc();
        do QueryPerformanceCounter(&b); while (b.QuadPart - a.QuadPart < rate.QuadPart / 50);
        return double(__rdtsc() - from) / (double(b.QuadPart - a.QuadPart) * 1000 / double(rate.QuadPart));
    }();
    ULONG64 spent = 0;
    QueryThreadCycleTime(thread ? thread : GetCurrentThread(), &spent);
    now = spent; perMs = cycles;
#else
#ifdef Q_OS_MACOS
    if (thread) {
        thread_basic_info_data_t info;
        mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
        if (thread_info(thread_act_t(quintptr(thread)), THREAD_BASIC_INFO, reinterpret_cast<thread_info_t>(&info), &count) != KERN_SUCCESS) return 0;
        now = quint64(info.user_time.seconds + info.system_time.seconds) * 1000000000ull + quint64(info.user_time.microseconds + info.system_time.microseconds) * 1000ull;
        const float ms = last ? float(double(now - last) / perMs) : 0;
        last = now;
        return ms;
    }
#else
    Q_UNUSED(thread)
#endif
    timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t);
    now = quint64(t.tv_sec) * 1000000000ull + quint64(t.tv_nsec);
#endif
    const float ms = last ? float(double(now - last) / perMs) : 0;
    last = now;
    return ms;
}

class Meter;
// While it lives, the thread works for this program and not for the pages: the answers of the samples, a picture being saved.
struct Own
{
    explicit Own(Meter *meter) : m_meter(meter) { workedMs(nullptr, m_at); }
    ~Own();
private:
    Meter *m_meter;
    quint64 m_at = 0;
};

// Frames by the part of the script they belong to.
class Meter
{
public:
    void begin(const QString &name) { QMutexLocker lock(&m_mutex); m_name = name; if (!name.isEmpty() && !m_order.contains(name)) m_order << name; }
    void add(float gui, float render, float gpu) { QMutexLocker lock(&m_mutex); ++m_frames; gui = std::max(0.f, gui - std::exchange(m_own, 0.f)); if (!m_name.isEmpty()) m_runs[m_name] << Frame{gui, render, gpu}; }
    void leaveOut(float ms) { QMutexLocker lock(&m_mutex); m_own += ms; }      // what this program did itself on the interface's thread
    int frames() { QMutexLocker lock(&m_mutex); return m_frames; }
    int framesOf(const QString &name) { QMutexLocker lock(&m_mutex); return int(m_runs.value(name).size()); }
    QString report();
private:
    struct Frame { float gui, render, gpu; };
    QMutex m_mutex;
    QString m_name;
    QStringList m_order;
    QHash<QString, QVector<Frame>> m_runs;
    int m_frames = 0;
    float m_own = 0;
};
inline Own::~Own() { if (m_meter) m_meter->leaveOut(workedMs(nullptr, m_at)); }

// Throughput guard of the Apple-native interpolation filter
// (apple/NativeInterpolation/TigerestVTPace.h). Plain arithmetic, so it runs
// on every desktop build; the filter itself needs VideoToolbox.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "TigerestVTPace.h"
#include <cassert>
#include <cmath>
#include <functional>

namespace {
const double fps = 24000.0 / 1001.0, frame = 1000.0 / fps;
const int window = static_cast<int>(std::ceil(fps * 3));

// Plays seconds of 23.976 fps pairs; cost(i) is the filter's time on pair i,
// negative for a held drawing (no work). Returns the pair at which the guard
// gave up, or -1.
int play(double seconds, const std::function<double(int)>& cost, tgvt_pace* pace = nullptr)
{
    tgvt_pace own{};
    tgvt_pace& p = pace ? *pace : own;
    const int pairs = static_cast<int>(seconds * fps);
    for (int i = 0; i < pairs; ++i) {
        const double ms = cost(i);
        if (tgvt_pace_record(&p, ms < 0 ? 0.2 : ms, frame, frame, ms >= 0, window))
            return i;
    }
    return -1;
}

// The rule before 3.3.5: a window was slow when more than a fifth of the
// interpolated pairs took longer than a frame each.
int playOld(double seconds, const std::function<double(int)>& cost)
{
    int pairs = 0, real = 0, over = 0, slowWindows = 0;
    for (int i = 0; i < static_cast<int>(seconds * fps); ++i) {
        const double ms = cost(i);
        if (ms >= 0) { ++real; over += ms > frame; }
        if (++pairs < window) continue;
        slowWindows = real >= 12 && over * 5 > real ? slowWindows + 1 : 0;
        pairs = real = over = 0;
        if (slowWindows >= 2) return i;
    }
    return -1;
}
}

int main()
{
    // Anime on threes, 45 ms per new drawing (an M4 Pro at 1080p, idle in
    // between): 125 ms of source time per drawing, so it keeps up. The old
    // rule gave up after two windows; the new one never does.
    const auto threes = [](int i) { return i % 3 == 0 ? 45.0 : -1.0; };
    assert(playOld(60, threes) == 2 * window - 1);
    assert(play(60, threes) == -1);
    // On twos at 80 ms a drawing: 83.4 ms of source time each, still in time.
    assert(play(60, [](int i) { return i % 2 == 0 ? 80.0 : -1.0; }) == -1);
    // Every frame moving, 38 ms with every fourth pair at 45 ms: on average in
    // time, the output queue takes up the slow ones. The old rule gave up.
    const auto spikes = [](int i) { return i % 4 == 0 ? 45.0 : 38.0; };
    assert(playOld(60, spikes) >= 0 && play(60, spikes) == -1);
    // Every frame moving at 45 ms cannot keep up: given up after two windows.
    assert(play(60, [](int) { return 45.0; }) == 2 * window - 1);
    // On threes at 130 ms a drawing needs more than the 125 ms it has.
    const int slowThrees = play(60, [](int i) { return i % 3 == 0 ? 130.0 : -1.0; });
    assert(slowThrees > 0 && slowThrees < 6 * window);
    // One second of motion at 60 ms, then calm: one slow window, no more.
    assert(play(60, [](int i) { return i < 24 ? 60.0 : i % 3 == 0 ? 30.0 : -1.0; }) == -1);
    // Fewer than 12 interpolated pairs a window prove nothing, however slow.
    assert(play(60, [](int i) { return i % 8 == 0 ? 200.0 : -1.0; }) == -1);
    // A restart (seek, discontinuity) forgets what was owed, not the slow
    // window before it.
    tgvt_pace pace{};
    assert(play(1, [](int) { return 300.0; }, &pace) == -1 && pace.lag > frame);
    tgvt_pace_restart(&pace);
    assert(pace.lag == 0 && pace.pairs == 0 && pace.real == 0 && pace.late == 0);
    // A clock that failed (NaN, negative) costs nothing.
    tgvt_pace odd{};
    assert(!tgvt_pace_record(&odd, NAN, frame, frame, true, window) && odd.lag == 0);
    assert(!tgvt_pace_record(&odd, -5, frame, frame, true, window) && odd.lag == 0);
    // A pair two frames apart (a dropped source frame) brings both frames' time.
    tgvt_pace gap{};
    tgvt_pace_record(&gap, 70, 2 * frame, frame, true, window);
    assert(gap.lag == 0 && gap.late == 0);
    return 0;
}

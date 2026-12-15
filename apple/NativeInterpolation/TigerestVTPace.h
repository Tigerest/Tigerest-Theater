// Throughput guard of the Apple-native interpolation filter
// (vf_tigerest_vtfi.c), kept apart so it can be tested without VideoToolbox.
//
// Each source pair brings the time its two frames are apart and costs what
// the filter spent on it. Held drawings and cuts cost next to nothing, so the
// time they leave pays for the next pair that is interpolated: anime drawn on
// twos or threes has two or three frames of time for each new drawing. Until
// 3.3.5 every interpolated pair had to fit in one frame on its own, and on an
// M4 Pro the hardware, idle between drawings, took about 45 ms for a 1080p
// pair on threes (41.7 ms budget at 23.976 fps): playback that kept up fell
// back to the efficient mode, or with HDR to the original frames.
//
// lag is how far the filter has fallen behind that pace, in ms. It never goes
// below zero: a filter ahead of time fills its output queue (twelve frames,
// at least one source frame at any rate this filter makes) and then waits for
// the display. A pair is late when lag exceeds one source frame. In windows of
// about three seconds of source frames, a window is slow when more than a
// fifth of its pairs were late, with at least 12 interpolated pairs in it;
// two slow windows in a row give up the mode.
#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

struct tgvt_pace {
    double lag;                   // ms behind the source frames' own pace
    int pairs, real, late;        // in the current window
    int slow_windows;             // slow windows in a row
};

// A new sequence (seek, discontinuity, mode change): nothing is owed.
static inline void tgvt_pace_restart(struct tgvt_pace *p)
{
    p->lag = 0;
    p->pairs = p->real = p->late = 0;
}

// One source pair: spent_ms is the filter's time on it, pair_ms the time
// between its two source frames, frame_ms one source frame, real whether it
// was interpolated (not a held drawing, a cut or a pair with nothing to make),
// window the pairs in a window. Returns true when the mode should be given up.
static inline bool tgvt_pace_record(struct tgvt_pace *p, double spent_ms, double pair_ms,
                                    double frame_ms, bool real, int window)
{
    const double lag = p->lag + (spent_ms >= 0 ? spent_ms : 0) - pair_ms;
    p->lag = lag > 0 ? lag : 0;
    p->real += real;
    p->late += p->lag > frame_ms;
    if (++p->pairs < window)
        return false;
    const bool slow = p->real >= 12 && p->late * 5 > p->pairs;
    p->slow_windows = slow ? p->slow_windows + 1 : 0;
    p->pairs = p->real = p->late = 0;
    if (p->slow_windows < 2)
        return false;
    p->slow_windows = 0;
    return true;
}

#ifdef __cplusplus
}
#endif

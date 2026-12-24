#pragma once
#include <cstdint>
#include <map>
#include <utility>
#include <stdexcept>
#include <algorithm>

namespace rife {
struct Rational {
    int64_t num, den;
    bool operator==(const Rational& other) const { return num == other.num && den == other.den; }
};
std::pair<Rational,Rational> splitDuration(int64_t num, int64_t den);
std::pair<int,int> sourceFramesForOutput(int output, int sourceCount);
bool isExpectedDuration(int64_t num, int64_t den, Rational fps);

enum class SourceTiming { Constant, Gap, Untimed, Variable };

// Accepts source durations that stay on a constant frame rate: the rule of
// CfrTiming in resources/mpv/rife/trt_pipeline.py and mpv/vfg/interpolate_vfg.vpy.
//
// A stall is not a variable frame rate. While playback stalls mpv discards
// source frames: the frame before the hole then carries the hole's length, and
// the one after it may come without a duration at all. accept() answers Gap
// for the long frame and Untimed for one without a duration (zero or less),
// and counts on from the next. Frames next to each other are one stall; a
// fifth within 240 source frames, or a duration off the rate by less than a
// frame, ends it for good: Variable from then on.
class CfrTimingTracker {
public:
    explicit CfrTimingTracker(Rational fps) : m_fps(fps) {}
    SourceTiming accept(int64_t frame, Rational duration);
    void reset();
private:
    static constexpr int64_t kSpan = 240;
    static constexpr int kStalls = 4;
    void startWindow(int64_t next);
    Rational m_fps;
    int64_t m_next = 0;
    std::map<int64_t,long double> m_pending; // off the rate by, frames that came before their turn
    std::map<int64_t,SourceTiming> m_holes;
    long double m_error = 0;
    int m_count = 0;
    bool m_variable = false;
};
} // namespace rife

#pragma once
// The scene-cut test of the interpolation filters judges the picture an SDR
// grade of the same frames would show. PQ and HLG code values squeeze
// differences: on an anime episode's HDR10 twin all 19 cuts of 2.5 minutes read
// below the 0.25 threshold. For PQ (transfer 16) and HLG (18) each RGB value
// becomes display light over 203 nits (BT.2408 HDR reference white), clipped
// to 1, then the 1/2.4 power; the cuts then read as in SDR. Other transfers are
// left as they are. resources/mpv/rife/trt_pipeline.py (cut_signal) applies the
// same mapping through a 16-bit table.
#include <algorithm>
#include <cmath>

namespace interpolation {

inline bool cutSignalMaps(int transfer) { return transfer == 16 || transfer == 18; }

inline double cutSignal(double value, int transfer) {
    if (!cutSignalMaps(transfer)) return value;
    const double v = std::clamp(value, 0.0, 1.0);
    double nits;
    if (transfer == 16) {
        const double p = std::pow(v, 1.0 / 78.84375);
        nits = std::pow(std::max(p - 0.8359375, 0.0) / (18.8515625 - 18.6875 * p), 1.0 / 0.1593017578125) * 10000.0;
    } else {
        const double scene = v <= 0.5 ? v * v / 3.0 : (std::exp((v - 0.55991073) / 0.17883277) + 0.28466892) / 12.0;
        nits = std::pow(scene, 1.2) * 1000.0;
    }
    return std::pow(std::min(nits / 203.0, 1.0), 1.0 / 2.4);
}

}  // namespace interpolation

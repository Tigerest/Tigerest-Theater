#include "FrameTiming.h"
#include <cmath>
#include <iterator>
#include <limits>
#include <numeric>

namespace rife {
std::pair<Rational,Rational> splitDuration(int64_t num, int64_t den) {
    if (num <= 0 || den <= 0) throw std::invalid_argument("Invalid frame duration");
    const auto common = std::gcd(num,den);
    num /= common; den /= common;
    if (num % 2 == 0) num /= 2;
    else {
        if (den > std::numeric_limits<int64_t>::max()/2) throw std::overflow_error("Frame duration overflow");
        den *= 2;
    }
    return {{num,den},{num,den}};
}
std::pair<int,int> sourceFramesForOutput(int output, int sourceCount) {
    if (output < 0 || sourceCount <= 0 || int64_t(output) >= int64_t(sourceCount)*2)
        throw std::invalid_argument("Output frame outside clip");
    const int first = output/2;
    return {first, output%2 ? std::min(first+1,sourceCount-1) : first};
}
bool isExpectedDuration(int64_t num, int64_t den, Rational fps) {
    if (num <= 0 || den <= 0 || fps.num <= 0 || fps.den <= 0) return false;
    const double duration = double(num)/den, expected = double(fps.den)/fps.num;
    // Container PTS can be quantized to milliseconds; mpv exports the resulting
    // duration in microseconds. A separate window catches sustained drift.
    return std::abs(duration-expected) <= 1.1e-3;
}

void CfrTimingTracker::reset() {*this=CfrTimingTracker(m_fps);}
void CfrTimingTracker::startWindow(int64_t next) {
    m_next=next;m_error=0;m_count=0;
    m_pending.erase(m_pending.begin(),m_pending.lower_bound(next));
}
SourceTiming CfrTimingTracker::accept(int64_t frame,Rational duration) {
    if(m_variable || frame<0)return SourceTiming::Variable;
    // Every output frame of a source frame asks, and so does the one before it.
    if(const auto hole=m_holes.find(frame);hole!=m_holes.end())return hole->second;
    const bool timed=duration.num>0 && duration.den>0;
    if(!timed || !isExpectedDuration(duration.num,duration.den,m_fps)) {
        if(timed && double(duration.num)/duration.den<1.9*m_fps.den/m_fps.num) {
            m_variable=true;
            return SourceTiming::Variable;
        }
        for(auto it=m_holes.begin();it!=m_holes.end();)
            it=std::abs(frame-it->first)<kSpan?std::next(it):m_holes.erase(it);
        const auto verdict=m_holes[frame]=timed?SourceTiming::Gap:SourceTiming::Untimed;
        int stalls=1;
        for(auto it=std::next(m_holes.begin());it!=m_holes.end();++it)
            if(it->first-std::prev(it)->first>3)++stalls;
        if(stalls>kStalls) {
            m_variable=true;
            return SourceTiming::Variable;
        }
        startWindow(std::max(m_next,frame+1));
        return verdict;
    }
    if(frame<m_next)return SourceTiming::Constant;
    if(frame-m_next>120) {
        m_pending.clear();
        startWindow(frame);
    }
    m_pending[frame]=static_cast<long double>(duration.num)/duration.den-
                     static_cast<long double>(m_fps.den)/m_fps.num;
    // Frames may be asked for again or out of order: each counts once, in order.
    for(auto it=m_pending.begin();it!=m_pending.end() && it->first==m_next;it=m_pending.erase(it)) {
        m_error+=it->second;
        ++m_next;++m_count;
        // Bound both container timestamp rounding and exported microsecond rounding.
        // Use short windows so rounding tolerance cannot grow without limit.
        if(std::abs(m_error)>1.1e-3L+m_count*1e-6L) {
            m_variable=true;
            return SourceTiming::Variable;
        }
        if(m_count==120) {m_count=0;m_error=0;}
    }
    return SourceTiming::Constant;
}
} // namespace rife

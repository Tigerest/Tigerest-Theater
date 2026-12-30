#pragma once
#include "FrameTiming.h"
#include <string>
#include <algorithm>
#include <limits>
#include <cmath>
namespace rife {
struct SourceInfo {
    int width=0,height=0;
    int64_t fpsNum=0,fpsDen=1;
    // hdr: PQ or HLG, interpolated since 3.3.5. dolbyVision: never, the
    // filter would lose the per-frame metadata the picture needs.
    bool progressive=false,cfr=false,hdr=false,colorKnown=false,dolbyVision=false;
};
struct Eligibility {bool enabled;std::string reason;};
struct SourceLimits {int width=1920,height=1080;double fps=30.001;};
Eligibility qualify(const SourceInfo& source,SourceLimits limits={});
// A 4K picture: interpolation costs so much there that hardly any graphics
// card keeps up, so neither RIFE nor frame generation starts by itself.
// By its sides, not width and height: a phone's upright 1080x1920 is no 4K.
inline bool largePicture(int width,int height){return (std::max)(width,height)>=3200||(std::min)(width,height)>=1800;}
Rational rationalFrameRate(double fps);
double interpolationMultiplier(Rational source,int targetFps);
inline bool validInterpolationMultiplier(double factor){
    return std::isfinite(factor)&&factor>=1.5&&factor<=15.&&std::floor(factor*2)==factor*2;
}
// Holds the initial audio/video clock while models load. User pause intent is
// independent of the temporary pause used for preparation.
class StartupGate {
public:
    void begin(bool enabled,bool paused,int64_t now) {++serial;pending=enabled;resume=!paused;since=started=now;compiling=false;}
    uint64_t generation()const{return serial;}
    bool waiting()const{return pending;}
    bool waitingToPlay()const{return pending&&resume;}
    bool expired(int64_t now)const{return pending&&!compiling&&now-since>=15000;}
    void setEnginePreparing(bool preparing,int64_t now){
        if(pending&&compiling!=preparing){compiling=preparing;since=now;}
    }
    int64_t elapsed(int64_t now)const{return pending&&now>started?now-started:0;}
    void togglePause(){if(pending)resume=!resume;}
    bool requestPause(bool paused){resume=!paused;return pending||paused;}
    bool finish(){const bool play=pending&&resume;pending=false;compiling=false;return play;}
    void cancel(){++serial;pending=false;resume=false;compiling=false;}
private:
    bool pending=false,resume=false,compiling=false;
    int64_t since=0,started=0;
    uint64_t serial=0;
};
// A TensorRT graph left paused for a few seconds stalls its first frames after
// a resume: video falls 70-150 ms behind and 10-25 frames drop. Holding the
// clock and re-decoding the current position refills the graph first.
class ResumePrime {
public:
    static constexpr int64_t idleMs=5000,timeoutMs=3000;
    // Edges of mpv's pause property. A resume returns true when the caller
    // must pause again, seek to the current position and wait for ready().
    void paused(int64_t now){if(step!=Step::Priming){step=Step::Idle;since=now;}}
    bool resumed(int64_t now,bool eligible){
        const bool prime=step==Step::Idle&&eligible&&since>=0&&now-since>=idleMs;
        step=prime?Step::Priming:Step::Idle;since=-1;started=now;
        return prime;
    }
    // The seek finished or timed out: release the clock once.
    bool ready(int64_t now){if(step!=Step::Priming)return false;step=Step::Releasing;started=now;return true;}
    bool expired(int64_t now)const{return step!=Step::Idle&&now-started>=timeoutMs;}
    bool pending()const{return step!=Step::Idle;}
    bool priming()const{return step==Step::Priming;}
    void cancel(int64_t pausedSince=-1){step=Step::Idle;since=pausedSince;}
private:
    enum class Step {Idle,Priming,Releasing};
    Step step=Step::Idle;
    int64_t since=-1,started=0;
};
// Fullscreen display-resample relies on DWM flipping the video directly. When
// DWM composes it instead, mpv misjudges the refresh interval and mistimes
// frames for as long as composition lasts. A stall mistimes one burst, which
// spans at most two windows; composition mistimes frames in every window.
class DisplaySyncWatch {
public:
    static constexpr int64_t warmupMs=3000,windowMs=2000;
    static constexpr unsigned windows=4;
    void reset(){start=-1;streak=0;warming=true;}
    // True once frames were mistimed in each of the last four windows.
    bool update(int64_t now,uint64_t mistimed){
        if(start<0||now<start||mistimed<first){reset();start=now;first=mistimed;return false;}
        if(now-start<(warming?warmupMs:windowMs))return false;
        if(warming)warming=false;
        else streak=mistimed>first?streak+1:0;
        start=now;first=mistimed;
        return streak>=windows;
    }
private:
    int64_t start=-1;
    uint64_t first=0;
    unsigned streak=0;
    bool warming=true;
};
// The display modes of video-sync show each frame for a whole number of
// refreshes and rely on every buffer swap waiting for one. Where swaps return
// early (a driver that forces vertical sync off, some hybrid-graphics
// laptops), mpv counts refreshes that never happened: the video runs ahead of
// the audio and repeating frames does not hold it back. Report: 144 Hz panel,
// video 0.5 s ahead a second after the start and 1.6 s ahead ten seconds in,
// frames mistimed all the way. A start or a seek settles within the warm-up.
class DisplaySyncDrift {
public:
    static constexpr int64_t warmupMs=2000,windowMs=1000;
    static constexpr unsigned windows=3;
    static constexpr double maxAvSyncSeconds=.2;
    void reset(){start=-1;streak=0;warming=true;}
    // True once audio and video were apart at the end of each of the last
    // three windows and frames were mistimed in every one of them.
    bool update(int64_t now,double avsync,uint64_t mistimed){
        if(start<0||now<start||mistimed<first){reset();start=now;first=mistimed;return false;}
        if(now-start<(warming?warmupMs:windowMs))return false;
        if(warming)warming=false;
        else streak=mistimed>first&&std::isfinite(avsync)&&std::abs(avsync)>maxAvSyncSeconds?streak+1:0;
        start=now;first=mistimed;
        return streak>=windows;
    }
private:
    int64_t start=-1;
    uint64_t first=0;
    unsigned streak=0;
    bool warming=true;
};
// Whether the picture stays behind the sound: a filter that makes its frames
// slower than they are due holds every one of them up, and mpv shows them all.
// At 4K the film ran at a quarter of its speed under a sound that went on (log
// of 2026-12-30). mpv's own avsync is no measure for that: it falls back to
// zero at every frame that comes. A film without sound is measured by the clock:
// it counts as behind while it runs at less than two thirds of its speed.
class LagGuard {
public:
    // A graph that starts is late by its start and catches up.
    static constexpr int64_t warmupMs=6000,behindMs=4000,farMs=1000,clockWindowMs=1500;
    static constexpr double behindSeconds=.5,farSeconds=2.;
    void reset(){start=windowStart=behindSince=farSince=-1;windowBehind=behind=0;}
    // Positions in seconds; audio is NaN where there is none.
    // True once the picture was clearly behind for some time and did not catch up.
    bool update(int64_t now,double position,double audio,double speed=1.){
        if(!std::isfinite(position)||!(speed>0)||(start>=0&&(now<start||std::isfinite(audio)!=heard||speed!=rate)))reset();
        if(!std::isfinite(position)||!(speed>0))return false;
        if(start<0){
            start=windowStart=now;windowPosition=position;heard=std::isfinite(audio);rate=speed;
            // Files exist whose two streams are apart.
            least=heard?audio-position:0;
        }
        if(heard){
            least=(std::min)(least,audio-position);
            behind=audio-position-least;
        } else {
            // One stall is in two windows at most, which is less than behindMs.
            const double current=speed*double(now-windowStart)/1000.-(position-windowPosition);
            behind=(std::max)(current,windowBehind);
            if(now-windowStart>=clockWindowMs){windowStart=now;windowPosition=position;windowBehind=current;}
        }
        if(now-start<warmupMs){behindSince=farSince=-1;return false;}
        const bool slow=lasts(behindSeconds,behindMs,now,behindSince,behindFirst);
        return lasts(farSeconds,farMs,now,farSince,farFirst)||slow;
    }
    double seconds()const{return behind;}
private:
    // One that catches up gets another round.
    bool lasts(double limit,int64_t time,int64_t now,int64_t& since,double& first){
        if(behind<=limit){since=-1;return false;}
        if(since<0){since=now;first=behind;return false;}
        if(now-since<time)return false;
        if(behind>=first-.1)return true;
        since=now;first=behind;
        return false;
    }
    int64_t start=-1,windowStart=-1,behindSince=-1,farSince=-1;
    double least=0,behind=0,windowPosition=0,windowBehind=0,behindFirst=0,farFirst=0,rate=1;
    bool heard=false;
};
struct GuardParameters {
    bool windowsBackend=false;
    int64_t warmupMs=5000,windowMs=10000;
    double maxDropRatio=.05,maxAvSyncMs=100.;
    static GuardParameters windows(){GuardParameters p;p.windowsBackend=true;return p;}
};
class PerformanceGuard {
public:
    explicit PerformanceGuard(GuardParameters parameters={}):parameters(parameters){}
    void reset();
    bool update(int64_t nowMs,uint64_t predictions,uint64_t pairs,double p95Ms,
                uint64_t drops,double fps,bool suspended,double factor=2,bool timingAvailable=true,
                double avsync=std::numeric_limits<double>::quiet_NaN(),uint64_t decoderDrops=0,
                double displayFps=std::numeric_limits<double>::quiet_NaN());
private:
    GuardParameters parameters;
    int64_t start=-1;
    int64_t avSince=-1,previousPoll=-1;
    uint64_t firstPairs=0,firstDrops=0,firstDecoderDrops=0;
    double windowDisplayFps=0;
    bool warming=true;
    unsigned slowWindows=0;
};
}

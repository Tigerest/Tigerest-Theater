#ifdef NDEBUG
#undef NDEBUG
#endif
#include "InterpolationPolicy.h"
#include "InterpolationCutSignal.h"
#include <cassert>
#include <cmath>
int main() {
    rife::StartupGate startup;
    startup.begin(true,false,100); // autoplay waits for the first generated frame
    assert(startup.waiting()&&startup.waitingToPlay()&&!startup.expired(15099));
    assert(startup.expired(15100));
    assert(startup.finish());assert(!startup.finish()); // resume only once
    startup.begin(true,true,200);assert(!startup.waitingToPlay()&&!startup.finish()); // explicit paused load
    startup.begin(true,false,300);startup.requestPause(true);assert(!startup.finish());
    startup.begin(true,true,400);assert(startup.requestPause(false));assert(startup.finish());
    startup.begin(true,false,500);startup.cancel();assert(!startup.finish()); // stop/replace
    startup.begin(false,false,600);assert(!startup.waiting()&&!startup.requestPause(false));
    startup.begin(true,false,700);
    startup.togglePause();assert(startup.waiting()&&!startup.waitingToPlay());
    startup.togglePause();assert(startup.waitingToPlay());
    startup.togglePause();assert(!startup.finish());
    startup.begin(true,true,800);startup.togglePause();assert(startup.finish());
    startup.begin(true,false,1000);startup.setEnginePreparing(true,1200);
    assert(!startup.expired(901000)); // Engine compilation has its own bounded worker timeout.
    startup.requestPause(true);
    startup.setEnginePreparing(false,901000);
    assert(!startup.expired(915999)&&startup.expired(916000)); // Fresh first-frame deadline.
    assert(!startup.finish()); // User pause is independent of either preparation stage.
    startup.begin(true,false,920000);assert(startup.expired(935000));
    rife::SourceInfo s{1920,1080,30000,1001,true,true,false,true};
    assert(rife::qualify(s).enabled);
    auto hdr=s;hdr.hdr=true;assert(rife::qualify(hdr).enabled); // HDR10 and HLG since 3.3.5
    for (int kind=0;kind<7;++kind) {
        auto bad=s;
        switch(kind) {
        case 0:bad.width=3840;break;case 1:bad.fpsNum=60000;break;
        case 2:bad.progressive=false;break;case 3:bad.cfr=false;break;
        case 4:bad.dolbyVision=true;break;case 5:bad.colorKnown=false;break;
        case 6:bad.fpsDen=0;break;
        }
        assert(!rife::qualify(bad).enabled);
    }
    assert(rife::rationalFrameRate(23.976023976).num==24000);
    assert(rife::rationalFrameRate(29.97002997).den==1001);
    assert(!rife::rationalFrameRate(NAN).num);
    assert(rife::largePicture(3840,2160)&&rife::largePicture(3840,1600)&&rife::largePicture(3200,1340)&&rife::largePicture(2880,2160));
    assert(!rife::largePicture(1920,1080)&&!rife::largePicture(2560,1440)&&!rife::largePicture(0,0));
    assert(!rife::largePicture(1080,1920)&&!rife::largePicture(1440,2560)&&rife::largePicture(2160,3840)&&rife::largePicture(1340,3200));
    // The picture against the sound: positions every 250 ms, as the player reads them.
    // Returns when the guard takes the filter out, in milliseconds, or -1.
    const auto lag=[](auto picture,auto sound,int seconds,double speed=1.){
        rife::LagGuard guard;
        for(int64_t now=0;now<=seconds*1000;now+=250)if(guard.update(now,picture(now/1000.),sound(now/1000.),speed))return int(now);
        return -1;
    };
    const auto clock=[](double t){return t;};
    const auto silent=[](double){return double(NAN);};
    assert(lag(clock,clock,600)==-1);
    // As measured at 4K: a quarter of the speed, and two thirds after the repair.
    {const int at=lag([](double t){return t*.25;},clock,60);assert(at>6000&&at<=8000);}
    {const int at=lag([](double t){return t*.66;},clock,60);assert(at>6000&&at<=11000);}
    // Slightly too slow is seen later; a picture 0.3 s behind for good is not.
    {const int at=lag([](double t){return t*.95;},clock,60);assert(at>10000&&at<=16000);}
    assert(lag([](double t){return t<1?t*.7:t-.3;},clock,600)==-1);
    // The graph takes 1.5 s to start and catches up within three more.
    assert(lag([](double t){return t<1.5?0.:std::min(t,(t-1.5)*1.6);},clock,600)==-1);
    // A long catch-up at the end of the warm-up is let finish.
    assert(lag([](double t){return t<3?0.:std::min(t,(t-3)*1.25);},clock,600)==-1);
    // One stall in the middle.
    assert(lag([](double t){return t<20?t:t<21.8?20.:std::min(t,20+(t-21.8)*3);},clock,600)==-1);
    // The viewer moved the sound: that is no lag, nor is it when the picture then falls behind.
    assert(lag(clock,[](double t){return t+3;},600)==-1&&lag(clock,[](double t){return t-3;},600)==-1);
    assert(lag([](double t){return t*.5;},[](double t){return t-3;},60)>0);
    // The sound starved and stopped as well: the picture is still far behind.
    assert(lag([](double t){return t*.25;},[](double t){return std::min(t,8.);},60)>0);
    // Without sound, by the clock; at double speed twice as much is due.
    assert(lag(clock,silent,600)==-1&&lag([](double t){return t*2;},silent,600,2.)==-1);
    assert(lag([](double t){return t*.5;},silent,60)>0&&lag(clock,silent,60,2.)>0);
    assert(lag([](double t){return t<20?t:t-1;},silent,600)==-1);
    // The speed is changed, with and without sound: what was due before that is not measured with the new one.
    for(const bool sound:{false,true})for(int64_t at=20000;at<21500;at+=250){
        rife::LagGuard guard;double position=0;
        for(int64_t now=0;now<60000;now+=250){
            const double speed=now>at?4.:1.;
            position+=now?.25*speed:0;
            assert(!guard.update(now,position,sound?position:double(NAN),speed));
        }
    }
    // A pause or a seek begins anew.
    {rife::LagGuard guard;int fired=0;for(int64_t now=0;now<60000;now+=250){if(now%5000==0)guard.reset();fired+=guard.update(now,now/4000.,now/1000.);}assert(!fired);}
    rife::PerformanceGuard guard;
    // Thirty calls warm up; two uninterrupted slow windows are required.
    assert(!guard.update(0,30,30,50,0,30,false));
    assert(!guard.update(3000,70,70,50,1,30,false));
    assert(guard.update(6000,110,110,50,2,30,false));
    guard.reset();
    assert(!guard.update(0,30,30,50,0,30,false));
    assert(!guard.update(3000,70,70,50,1,30,false));
    assert(!guard.update(6000,70,70,50,1,30,true)); // pause/buffer/seek clears the streak
    assert(!guard.update(9000,110,110,50,2,30,false));
    assert(!guard.update(12000,150,150,50,3,30,false));
    assert(guard.update(15000,190,190,50,4,30,false));
    guard.reset();
    assert(!guard.update(0,30,30,10,0,30,false));
    assert(!guard.update(3000,70,70,10,0,30,false));
    assert(!guard.update(6000,110,110,10,0,30,false)); // low delivery alone is not inference blame
    guard.reset();
    assert(!guard.update(0,30,30,50,0,30,false));
    assert(!guard.update(3000,120,120,50,0,30,false));
    assert(!guard.update(6000,210,210,50,0,30,false)); // maintained throughput, no fallback
    guard.reset();
    assert(!guard.update(0,30,30,10,0,30,false));
    assert(!guard.update(3000,120,120,10,30,30,false));
    assert(guard.update(6000,210,210,10,60,30,false)); // renderer loses output despite fast model

    rife::ResumePrime prime;
    prime.paused(1000);assert(!prime.resumed(5999,true)); // short pauses resume at once
    assert(!prime.pending());
    prime.paused(10000);assert(!prime.resumed(15000,false)); // no active graph
    prime.paused(20000);assert(prime.resumed(25000,true)&&prime.priming());
    prime.paused(25010); // the hold before the seek
    assert(!prime.expired(27999)&&prime.ready(26000)&&!prime.ready(26001));
    assert(prime.pending()&&!prime.priming());
    assert(!prime.resumed(26020,true)&&!prime.pending()); // our own release edge
    assert(!prime.resumed(90000,true)); // a resume needs an observed pause first
    prime.paused(100000);assert(prime.resumed(110000,true));
    assert(!prime.resumed(110100,true)&&!prime.pending()); // a second toggle plays at once
    prime.paused(120000);assert(prime.resumed(130000,true));
    assert(prime.expired(133000)&&prime.ready(133000)); // a seek that never restarts
    prime.paused(133050);assert(!prime.pending()); // a late hold edge after the release
    assert(!prime.resumed(133100,true)); // ...is only 50 ms of pause
    prime.paused(140000);assert(prime.resumed(150000,true));
    prime.cancel(150100);assert(!prime.pending()&&!prime.ready(150200)); // user pause during the prime
    assert(!prime.resumed(154000,true)&&!prime.pending());
    prime.cancel(160000);assert(prime.resumed(165000,true)); // the pause counts from the cancel
    prime.cancel();prime.paused(170000);prime.cancel();
    assert(!prime.resumed(190000,true)); // startup resume discards the hold

    rife::DisplaySyncWatch watch;
    assert(!watch.update(0,0)&&!watch.update(2999,9)); // warmup ignores startup timing
    assert(!watch.update(3000,9)&&!watch.update(5000,10)&&!watch.update(7000,11)&&!watch.update(9000,12));
    assert(watch.update(11000,13)); // mistimed frames in four windows in a row
    watch.reset();watch.update(0,0);watch.update(3000,0);
    assert(!watch.update(5000,4)&&!watch.update(7000,7)&&!watch.update(9000,7)); // one burst over two windows
    assert(!watch.update(11000,8)&&!watch.update(13000,9)&&!watch.update(15000,10));
    assert(!watch.update(16000,0)&&!watch.update(17000,1)); // mpv restarted its count: warm up again
    assert(!watch.update(19000,2)&&!watch.update(21000,3)&&!watch.update(23000,4)&&!watch.update(25000,5));
    assert(watch.update(27000,6));

    // Report: avsync -0.50, -0.83, -1.58 with mistimed 48, 128, 295 on a
    // display whose buffer swaps did not wait for the refresh.
    rife::DisplaySyncDrift drift;
    assert(!drift.update(0,0,0)&&!drift.update(1200,-.5,48)&&!drift.update(2000,-.6,70)); // warmup
    assert(!drift.update(3000,-.7,100)&&!drift.update(4000,-.83,128));
    assert(drift.update(5000,-.9,160)); // apart and mistimed in three windows in a row
    drift.reset();drift.update(0,0,0);drift.update(2000,.01,3);
    assert(!drift.update(3000,.6,9)&&!drift.update(4000,.4,15)); // a stall the player recovers from
    assert(!drift.update(5000,.02,16)&&!drift.update(6000,.01,16)&&!drift.update(7000,.01,16));
    assert(!drift.update(8000,-.5,16)&&!drift.update(9000,-.5,16)&&!drift.update(10000,-.5,16)); // a file's own offset: frames on time
    assert(!drift.update(11000,.05,30)&&!drift.update(12000,.05,60)&&!drift.update(13000,.05,90)); // mistimed but in sync
    assert(!drift.update(13500,-.9,0)); // mpv restarted its count: warm up again
    assert(!drift.update(15500,-.9,20)&&!drift.update(16500,-.9,40)&&!drift.update(17500,-.9,60));
    assert(drift.update(18500,-.9,80));
    // Scene cuts on PQ/HLG are judged on the SDR picture: 203 nits is white,
    // 20 nits PQ and 60 nits HLG sit where SDR would put them (trt_pipeline.py's
    // cut_signal is the same mapping; test_rife_trt_pipeline checks it there).
    using interpolation::cutSignal;
    const auto near=[](double a,double b){return std::abs(a-b)<2e-3;};
    assert(near(cutSignal(.5807,16),1)&&near(cutSignal(.357,16),std::pow(20/203.,1/2.4)));
    assert(near(cutSignal(.7499,18),1)&&near(cutSignal(.5342,18),std::pow(60/203.,1/2.4)));
    assert(cutSignal(.9,16)==1&&cutSignal(0,16)==0&&cutSignal(-.1,18)==0&&cutSignal(1.2,18)==1);
    assert(cutSignal(.357,1)==.357&&cutSignal(.357,14)==.357&&!interpolation::cutSignalMaps(1));
    assert(cutSignal(.5807,16)-cutSignal(.357,16)>=.25&&.5807-.357<.25);
}

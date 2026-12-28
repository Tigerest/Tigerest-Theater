#!/usr/bin/env python3
"""The Mac's sound devices change while films are opened and closed (AirPods, headphones, a screen).

CoreAudio calls whoever listens for that. A sound output that could not be opened left its listener behind,
with the output already released, and the next change ended the client. And AVFoundation, which plays most of
the sound, drops what it was given in advance when the sound goes elsewhere: the picture jumped over it. After a
wait for the network, too, it jumped: new sound was given for a time that had some already. This plays silent
files on the built-in speakers and tells everybody who listens that there was a change; no device is touched:

    TIGEREST_LIBMPV=<build>/libmpv.2.dylib TIGEREST_MPV_INCLUDE=<mpv>/include python3 apple/Tests/test_mac_sound_devices.py
"""
import os
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

# Stands between libmpv and CoreAudio, and keeps every listener there was: CoreAudio, too, may still send
# a change to one that was removed a moment ago.
LISTENERS = r'''
#include <CoreAudio/CoreAudio.h>
#include <Block.h>
#include <pthread.h>
#include <string.h>
typedef struct { AudioObjectPropertyAddress a; dispatch_queue_t q; AudioObjectPropertyListenerBlock b; int there; } listener;
static listener list[4096];
static int count;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static OSStatus add(AudioObjectID id, const AudioObjectPropertyAddress *a, dispatch_queue_t q, AudioObjectPropertyListenerBlock b) {
    OSStatus error = AudioObjectAddPropertyListenerBlock(id, a, q, b);
    if (!error && q && !strcmp(dispatch_queue_get_label(q), "io.mpv.coreaudio.hotplug")) {
        pthread_mutex_lock(&lock);
        dispatch_retain(q);
        if (count < 4096) list[count++] = (listener){*a, q, Block_copy(b), 1};
        pthread_mutex_unlock(&lock);
    }
    return error;
}
static OSStatus drop(AudioObjectID id, const AudioObjectPropertyAddress *a, dispatch_queue_t q, AudioObjectPropertyListenerBlock b) {
    pthread_mutex_lock(&lock);
    for (int i = 0; i < count; i++)
        if (list[i].q == q && !memcmp(&list[i].a, a, sizeof(*a))) list[i].there = 0;
    pthread_mutex_unlock(&lock);
    return AudioObjectRemovePropertyListenerBlock(id, a, q, b);
}
// Tells them; with `gone` also those that were removed. Returns how many there are.
int devices_changed(int gone) {
    int there = 0;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < count; i++) {
        there += list[i].there;
        if (!list[i].there && !gone) continue;
        AudioObjectPropertyAddress a = list[i].a;
        AudioObjectPropertyListenerBlock b = Block_copy(list[i].b);
        dispatch_async(list[i].q, ^{ b(1, &a); Block_release(b); });
    }
    pthread_mutex_unlock(&lock);
    return there;
}
__attribute__((used, section("__DATA,__interpose"))) static struct { const void *mine, *theirs; } pairs[] = {
    {add, AudioObjectAddPropertyListenerBlock}, {drop, AudioObjectRemovePropertyListenerBlock}};
'''
PLAYER = r'''
#include <mpv/client.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
int devices_changed(int gone);
static mpv_handle *m;
static volatile int storm;
static double wall(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static void wait_for(double s) { double end = wall() + s; while (wall() < end) mpv_wait_event(m, .02); }
static double place(void) { double v = -1; mpv_get_property(m, "time-pos", MPV_FORMAT_DOUBLE, &v); return v; }
static void *changes(void *unused) { while (storm) { devices_changed(1); usleep(500); } return NULL; }
static int failed;
static void check(int right, const char *what) { printf("%s: %s\n", right ? "ok" : "FAILED", what); failed |= !right; }
int main(int count, char **film) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    m = mpv_create();
    const char *options[][2] = {{"config", "no"}, {"vo", "null"}, {"mute", "yes"}, {"load-scripts", "no"}, {"audio-format", "floatp"},
                                {"ao", "coreaudio,avfoundation,null"}, {"audio-device", "coreaudio/BuiltInSpeakerDevice"},
                                {"audio-channels", "auto"}};  // as in the client, where coreaudio refuses much of it
    for (int i = 0; i < 8; i++) mpv_set_option_string(m, options[i][0], options[i][1]);
    if (mpv_initialize(m) < 0) return 2;
    for (int i = 1; i < count; i++) {
        mpv_command(m, (const char *[]){"loadfile", film[i], NULL});
        wait_for(1.5);
        char *output = mpv_get_property_string(m, "current-ao");
        int there = devices_changed(1);
        printf("%s: %s, %d listeners\n", strrchr(film[i], '/') + 1, output ? output : "no output", there);
        check(output && there == (strcmp(output, "coreaudio") ? 0 : 2), "only an output that is open listens");
        mpv_free(output);
        double before = place();
        wait_for(1);
        check(place() - before > .5, "the film goes on");
        pthread_t thread;
        storm = 1;
        pthread_create(&thread, NULL, changes, NULL);
        for (int n = 0; n < 20; n++) { mpv_command(m, (const char *[]){"ao-reload", NULL}); wait_for(.05); }
        storm = 0;
        pthread_join(thread, NULL);
        wait_for(.5);
        before = place();
        wait_for(1);
        check(place() - before > .5, "and after twenty new outputs while the devices change");
        mpv_command(m, (const char *[]){"stop", NULL});
        wait_for(.4);
        check(devices_changed(1) == 0, "nobody listens once it is closed");
        wait_for(.3);
    }
    mpv_terminate_destroy(m);
    devices_changed(1);
    usleep(300000);
    puts(failed ? "FAILED" : "all checks passed");
    return failed;
}
'''

# AVFoundation's output: what it was given and nobody heard yet has to be given again, from where the film is and
# without a hole, while it plays and in a pause. And after a wait for the network new sound follows what it still
# has; it once came at the same time, and the picture jumped ahead by as much.
GIVEN = r'''
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#include <mpv/client.h>
#include <math.h>
static AVSampleBufferRenderSynchronizer *clock_;
static AVSampleBufferAudioRenderer *renderer;
static void (*enqueue)(id, SEL, CMSampleBufferRef), (*flush)(id, SEL), (*join)(id, SEL, id);
static double from = -1, end = -1, late, hole;
static int outputs, failed;
static double now(void) { return CMTimeGetSeconds(clock_.currentTime); }
static void enqueued(id self, SEL name, CMSampleBufferRef sound) {
    double start = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sound));
    @synchronized([AVSampleBufferAudioRenderer class]) {
        if (end < 0) { from = start; late = start - now(); }
        else hole = fmax(hole, fabs(start - end));
        end = start + CMTimeGetSeconds(CMSampleBufferGetDuration(sound));
    }
    enqueue(self, name, sound);
}
static void flushed(id self, SEL name) {
    @synchronized([AVSampleBufferAudioRenderer class]) { end = -1; }
    flush(self, name);
}
static void joined(id self, SEL name, id one) {
    clock_ = [self retain]; renderer = [one retain]; outputs++; end = -1;
    [renderer setMuted:YES];
    if (![renderer.audioOutputDeviceUniqueID isEqualToString:@"BuiltInSpeakerDevice"]) { puts("FAILED: not the built-in speakers"); _exit(3); }
    join(self, name, one);
}
static void replace(Class class, SEL name, void *with, void *was) {
    Method method = class_getInstanceMethod(class, name);
    *(IMP *)was = method_getImplementation(method);
    class_replaceMethod(class, name, with, method_getTypeEncoding(method));
}
static mpv_handle *m;
static void wait_for(double seconds) {
    double until = CFAbsoluteTimeGetCurrent() + seconds;
    while (CFAbsoluteTimeGetCurrent() < until) mpv_wait_event(m, .01);
}
static double number(const char *name) { double value = NAN; mpv_get_property(m, name, MPV_FORMAT_DOUBLE, &value); return value; }
static void check(int good, const char *what) { printf("%s: %s\n", good ? "ok" : "FAILED", what); failed |= !good; }
static void another_device(void) {
    AVSampleBufferAudioRenderer *one = renderer;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:AVSampleBufferAudioRendererOutputConfigurationDidChangeNotification object:one];
    });
}
// The film arrives up to its third second, then nothing for a while, then all of it.
static void wait_for_the_network(const char *film) {
    NSData *all = [NSData dataWithContentsOfFile:@(film)];
    NSUInteger second = 48000 * 12, there = 44 + 3 * second;
    NSString *part = [@(film) stringByAppendingString:@".part"];
    [[all subdataWithRange:NSMakeRange(0, there)] writeToFile:part atomically:NO];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:part];
    [file seekToEndOfFile];
    mpv_set_property_string(m, "cache", "yes");
    mpv_set_property_string(m, "demuxer-lavf-probe-info", "no");    // it would wait for more of the file first
    int before = outputs, waits = 0;
    mpv_command(m, (const char *[]){"loadfile", [@"appending://" stringByAppendingString:part].UTF8String, NULL});
    for (int n = 0; n < 60 && waits < 4; n++) {     // a file that does not grow at all is taken for a whole one
        wait_for(.25);
        [file writeData:[all subdataWithRange:NSMakeRange(there, 12)]];
        there += 12;
        int flag = 0;
        mpv_get_property(m, "paused-for-cache", MPV_FORMAT_FLAG, &flag);
        if (flag && !waits) hole = 0;
        waits += flag;
    }
    double had = end - now();
    [file writeData:[all subdataWithRange:NSMakeRange(there, all.length - there)]];
    double place = now();
    wait_for(2.5);
    printf("   waited for the network with %.2f s in hand, new sound %.3f s beside its end, moved %.2f s\n", had, hole, now() - place);
    check(outputs == before + 1 && waits == 4, "it plays and waits for the network");
    check(now() - place > 1, "and goes on in the same output");
    check(hole < .001, "new sound follows what was given before");
}
int main(int count, char **films) { @autoreleasepool {
    replace(AVSampleBufferAudioRenderer.class, @selector(enqueueSampleBuffer:), enqueued, &enqueue);
    replace(AVSampleBufferAudioRenderer.class, @selector(flush), flushed, &flush);
    replace(AVSampleBufferRenderSynchronizer.class, @selector(addRenderer:), joined, &join);
    m = mpv_create();
    const char *options[][2] = {{"config", "no"}, {"vo", "null"}, {"ao", "avfoundation"}, {"mute", "yes"}, {"volume", "0"},
        {"audio-device", "avfoundation/BuiltInSpeakerDevice"}, {"audio-channels", "auto"}, {"audio-format", "floatp"}};
    for (int i = 0; i < 8; i++) mpv_set_option_string(m, options[i][0], options[i][1]);
    mpv_initialize(m);
    for (int i = 1; i < count; i++) {
        printf("%s\n", strrchr(films[i], '/') + 1);
        mpv_command(m, (const char *[]){"loadfile", films[i], NULL});
        for (int n = 0; n < 200 && !(number("audio-pts") > 1); n++) wait_for(.05);
        check(number("audio-pts") > 1, "it plays");
        int before = outputs;
        double began = CFAbsoluteTimeGetCurrent(), first = now(), last = first, back = 0;
        for (int n = 0; n < 2400; n++) {
            if (n % 400 == 0 || n % 400 == 20) another_device();
            usleep(2000);
            double time = now();
            back = fmax(back, last - time);
            last = time;
        }
        double lost = CFAbsoluteTimeGetCurrent() - began - (now() - first);
        printf("   six times two changes, 40 ms apart: %.3f s lost, at most %.3f s back\n", lost, back);
        check(lost < .1 && back < .02, "changes that come together cost the film no time");
        for (int paused = 0; paused < 2; paused++) {
            if (paused) { mpv_set_property_string(m, "pause", "yes"); wait_for(.3); }
            for (int n = 0; n < 3; n++) {
                hole = 0; from = -1; late = 9;
                double place = paused ? now() : number("audio-pts"), had = end;     // in a pause mpv's own number runs on for a moment
                another_device();
                wait_for(paused ? .4 : 1);
                double moved = (paused ? now() : number("audio-pts")) - place;
                printf("   %s: %.2f s were given, again from %.3f s beside the clock, most holes %.4f s, moved %.2f s\n", paused ? "paused" : "playing", had - (from - late), late, hole, moved);
                check(from >= 0 && late <= .001, "what nobody heard is given again");
                check(end >= had - .001 && hole < .001, "all of it, without a hole");
                check(paused ? fabs(moved) < .001 : fabs(moved - 1) < .25, paused ? "the film stands" : "the film goes on");
            }
        }
        mpv_set_property_string(m, "pause", "no");
        double place = now();
        wait_for(1);
        check(fabs(now() - place - 1) < .3 && hole < .001, "and goes on after the pause");
        check(outputs == before, "in the same output");
        mpv_command(m, (const char *[]){"stop", NULL});
        wait_for(.4);
    }
    wait_for_the_network(films[1]);
    mpv_terminate_destroy(m);
    puts(failed ? "FAILED" : "all checks passed");
    return failed;
} }
'''


def main():
    library, include = os.environ.get('TIGEREST_LIBMPV'), os.environ.get('TIGEREST_MPV_INCLUDE')
    if sys.platform != 'darwin' or not library or not include:
        print('skipped: name the Mac libmpv in TIGEREST_LIBMPV and its headers in TIGEREST_MPV_INCLUDE')
        return 0
    if 'BuiltInSpeakerDevice' not in subprocess.run(['swift', '-e', '''
import CoreAudio
var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
var uid = "BuiltInSpeakerDevice" as CFString, device = AudioDeviceID(0), size = UInt32(4)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<CFString>.size), &uid, &size, &device)
print(device == 0 ? "none" : "BuiltInSpeakerDevice")'''], capture_output=True, text=True, check=True).stdout:
        print('skipped: this Mac has no speakers of its own')
        return 0
    with tempfile.TemporaryDirectory(prefix='sound-devices-') as folder:
        work = Path(folder)
        films = []
        for channels, rate in ((6, 48000), (2, 48000), (2, 44100)):
            films.append(work / f'silence-{channels}-{rate}.wav')
            with wave.open(str(films[-1]), 'wb') as file:
                file.setnchannels(channels), file.setsampwidth(2), file.setframerate(rate)
                file.writeframes(bytes(2 * channels * rate * 60))
        (work / 'listeners.c').write_text(LISTENERS)
        (work / 'player.c').write_text(PLAYER)
        subprocess.run(['clang', '-dynamiclib', '-o', work / 'listeners.dylib', work / 'listeners.c', '-framework', 'CoreAudio',
                        '-install_name', work / 'listeners.dylib'], check=True)
        subprocess.run(['clang', '-o', work / 'player', work / 'player.c', work / 'listeners.dylib', library, '-I', include,
                        '-Wl,-rpath,' + str(Path(library).parent)], check=True)
        # Released memory is overwritten, so that using it shows every time.
        crash = subprocess.run([work / 'player', *films], env=os.environ | {'MallocScribble': '1'}, timeout=120)
        (work / 'given.m').write_text(GIVEN)
        subprocess.run(['clang', '-o', work / 'given', work / 'given.m', library, '-I', include, '-Wl,-rpath,' + str(Path(library).parent),
                        '-framework', 'AVFoundation', '-framework', 'CoreMedia', '-framework', 'Foundation'], check=True)
        sys.stdout.flush()
        given = subprocess.run([work / 'given', *films[:2]], timeout=120)
    for result in (crash, given):
        if result.returncode < 0:
            print(f'FAILED: ended by signal {-result.returncode}')
    return 1 if crash.returncode or given.returncode else 0


if __name__ == '__main__':
    sys.exit(main())

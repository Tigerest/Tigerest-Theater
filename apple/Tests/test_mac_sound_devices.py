#!/usr/bin/env python3
"""The Mac's sound devices change while films are opened and closed (AirPods, headphones, a screen).

CoreAudio calls whoever listens for that. A sound output that could not be opened left its listener behind,
with the output already released, and the next change ended the client. This plays a silent file on the
built-in speakers and tells every listener that there was a change; no device is touched:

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
        result = subprocess.run([work / 'player', *films], env=os.environ | {'MallocScribble': '1'}, timeout=120)
    if result.returncode < 0:
        print(f'FAILED: ended by signal {-result.returncode}')
    return 1 if result.returncode else 0


if __name__ == '__main__':
    sys.exit(main())

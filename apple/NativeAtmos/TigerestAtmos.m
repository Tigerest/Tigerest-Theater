#import "TigerestAtmos.h"
#import "TigerestAtmosSilence.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#if TARGET_OS_OSX
#import <CoreAudio/CoreAudio.h>
#import <IOKit/audio/IOAudioTypes.h>
#endif

// Compiled with ARC by the iPhone and iPad app, without it by mpv's build for the Mac.
#if __has_feature(objc_arc)
#define TG_RELEASE(object) ((object) = nil)
#else
#define TG_RELEASE(object) ([(object) release], (object) = nil)
#endif

// The name Apple gives this sound in streams ("ec+3"): Dolby Digital Plus together with its Atmos objects.
static const AudioFormatID kAtmos = 'ec+3';
static const UInt32 kAtmosChannels = 16;
// The converter leaves out the first frames, which belong to no sound: its first frame is this one of the
// packet, counted as FFmpeg's decoder does. Measured on five films; apple/Tests/atmos_decoder_test.m checks it.
static const int kFirstFrame = 224;
// After a start its sound rises from nothing over the length of a packet; that part is not given.
static const int kRise = TIGEREST_ATMOS_FRAMES + 32;
static const OSStatus kNoPacket = 'wait';

struct tigerest_atmos_wait {
    void (*ready)(void *context);
    void *context;
    struct tigerest_atmos_wait *next;
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static enum { ASLEEP, WAKING, AWAKE } state = ASLEEP;
static tigerest_atmos_wait *waits;

static bool decoder_listed(void)
{
    UInt32 format = kAtmos, size = 0;
    return AudioFormatGetPropertyInfo(kAudioFormatProperty_Decoders, sizeof(format), &format, &size) == noErr && size > 0;
}

static bool is(int wanted)
{
    pthread_mutex_lock(&lock);
    bool same = (int)state == wanted;
    pthread_mutex_unlock(&lock);
    return same;
}

bool tigerest_atmos_waking(void) { return is(WAKING); }
bool tigerest_atmos_available(void) { return is(AWAKE); }

// `after`: AWAKE, or ASLEEP to let the next film ask again.
static void known(int after)
{
    pthread_mutex_lock(&lock);
    state = after;
    // Called with the lock held, so that a wait that was given up is never called.
    for (tigerest_atmos_wait *wait = waits; wait; wait = wait->next)
        wait->ready(wait->context);
    while (waits) {
        tigerest_atmos_wait *wait = waits;
        waits = wait->next;
        // The owner frees it (tigerest_atmos_forget).
        wait->ready = NULL;
        wait->next = NULL;
    }
    pthread_mutex_unlock(&lock);
}

#if TARGET_OS_OSX
static UInt32 ask(AudioObjectID object, AudioObjectPropertySelector what, AudioObjectPropertyScope scope, void *answer, UInt32 size)
{
    AudioObjectPropertyAddress address = {what, scope, kAudioObjectPropertyElementMain};
    return AudioObjectGetPropertyData(object, &address, 0, NULL, &size, answer) == noErr ? size : 0;
}

// The Mac's own speaker, or nil. macOS 27.3 brings the decoder in only for a player whose output is this one: not for
// headphones, a screen or AirPods. Only questions are asked here; no device is opened.
static NSString *own_speaker(void)
{
    AudioObjectID devices[256], stream;
    UInt32 count = ask(kAudioObjectSystemObject, kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal,
                       devices, sizeof(devices)) / sizeof(*devices);
    for (UInt32 n = 0; n < count; n++) {
        UInt32 transport = 0, terminal = 0;
        CFStringRef name = NULL;
        if (ask(devices[n], kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, &transport, sizeof(transport)) &&
            transport == kAudioDeviceTransportTypeBuiltIn &&
            ask(devices[n], kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput, &stream, sizeof(stream)) &&
            ask(stream, kAudioStreamPropertyTerminalType, kAudioObjectPropertyScopeGlobal, &terminal, sizeof(terminal)) &&
            (terminal == OUTPUT_SPEAKER || terminal == kAudioStreamTerminalTypeSpeaker) &&
            ask(devices[n], kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal, &name, sizeof(name)) && name)
            return CFBridgingRelease(name);
    }
    return nil;
}
#endif

// Nothing happens while the main thread is busy, so the time counts from its first answer. 0.07 to 0.15 s is usual on
// an M4. Once the file is ready to play, or cannot be played, the decoder does not come any more; a film waits a second
// and a half for that, three at the most.
static void watch(AVPlayer *player, NSURL *file, int turns, int answered)
{
    static atomic_bool main_answers;
    if (!turns) {
        main_answers = false;
        dispatch_async(dispatch_get_main_queue(), ^{ main_answers = true; });
    }
    // First this, then the list: the decoder comes before the file is ready.
    bool over = player.currentItem.status != AVPlayerItemStatusUnknown;
    bool there = decoder_listed();
    if (!there && !over && answered < 150 && turns < 300) {
        int seen = answered + main_answers;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ watch(player, file, turns + 1, seen); });
        return;
    }
    known(there ? AWAKE : ASLEEP); // the next film asks again
    dispatch_async(dispatch_get_main_queue(), ^{ [player replaceCurrentItemWithPlayerItem:nil]; });
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
}

static void wake_up(void)
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            if (decoder_listed()) {
                known(AWAKE);
                return;
            }
            NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.mp4", NSUUID.UUID.UUIDString]];
            NSData *silence = [NSData dataWithBytesNoCopy:(void *)tigerest_atmos_silence
                                                   length:sizeof(tigerest_atmos_silence) freeWhenDone:NO];
            if (![silence writeToURL:file atomically:NO]) {
                known(ASLEEP);
                return;
            }
            AVPlayer *player = [[AVPlayer alloc] init];
            player.muted = YES;
            player.allowsExternalPlayback = NO;
#if TARGET_OS_OSX
            // Nothing sounds there: the player is muted and never started. Without such a speaker, the default output.
            player.audioOutputDeviceUniqueID = own_speaker();
#endif
            [player replaceCurrentItemWithPlayerItem:[AVPlayerItem playerItemWithURL:file]];
            watch(player, file, 0, 0);
            TG_RELEASE(player);
        }
    });
}

tigerest_atmos_wait *tigerest_atmos_wake(void (*ready)(void *context), void *context)
{
    pthread_mutex_lock(&lock);
    bool start = state == ASLEEP;
    if (start)
        state = WAKING;
    tigerest_atmos_wait *wait = NULL;
    if (state == WAKING && ready && (wait = calloc(1, sizeof(*wait)))) {
        wait->ready = ready;
        wait->context = context;
        wait->next = waits;
        waits = wait;
    }
    pthread_mutex_unlock(&lock);
    if (start)
        wake_up();
    return wait;
}

void tigerest_atmos_forget(tigerest_atmos_wait *wait)
{
    if (!wait)
        return;
    pthread_mutex_lock(&lock);
    for (tigerest_atmos_wait **link = &waits; *link; link = &(*link)->next) {
        if (*link == wait) {
            *link = wait->next;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    free(wait);
}

// ETSI TS 102 366, E.1.2.2: the fields before addbsi, which TS 103 420 uses for the mark.
typedef struct {
    const uint8_t *data;
    int size, at;
} bits;

static unsigned take(bits *in, int count)
{
    unsigned value = 0;
    for (; count > 0; count--, in->at++)
        value = value << 1 | (in->at < in->size * 8 ? in->data[in->at >> 3] >> (7 - (in->at & 7)) & 1 : 0);
    return value;
}

// A bit that says whether so many more follow.
static void skip_if(bits *in, int count)
{
    if (take(in, 1))
        in->at += count;
}

static bool part_marked(const uint8_t *part, int size)
{
    bits in = {part, size, 16};
    if (take(&in, 2) != 0) // not a part that stands by itself
        return false;
    in.at += 3 + 11;
    // Six blocks, as the sound of a film has them: the converter reads past the end of a shorter part. With the
    // lowest rates the second number is the rate, and the blocks are always six.
    int rate = take(&in, 2), blocks = take(&in, 2);
    if (rate < 3 && blocks < 3)
        return false;
    int mode = take(&in, 3);
    bool lfe = take(&in, 1);
    in.at += 5; // bsid: the caller has looked
    for (int n = 0; n < (mode ? 1 : 2); n++) {
        in.at += 5;
        skip_if(&in, 8);
    }
    if (take(&in, 1)) { // mixing
        if (mode > 2)
            in.at += 2;
        if (mode > 2 && mode & 1)
            in.at += 6;
        if (mode & 4)
            in.at += 6;
        if (lfe)
            skip_if(&in, 5);
        for (int n = 0; n < (mode ? 1 : 2); n++)
            skip_if(&in, 6);
        skip_if(&in, 6);
        switch (take(&in, 2)) {
        case 1: in.at += 5; break;
        case 2: in.at += 12; break;
        case 3: in.at += 8 * (take(&in, 5) + 2); break;
        }
        for (int n = 0; mode < 2 && n < (mode ? 1 : 2); n++)
            skip_if(&in, 14);
        if (take(&in, 1)) {
            for (int n = 0; n < 6; n++)
                skip_if(&in, 5);
        }
    }
    if (take(&in, 1)) { // about the programme
        in.at += 5;
        if (mode == 2)
            in.at += 4;
        if (mode >= 6)
            in.at += 2;
        for (int n = 0; n < (mode ? 1 : 2); n++)
            skip_if(&in, 8);
        if (rate < 3)
            in.at += 1;
    }
    if (!take(&in, 1))
        return false;
    in.at += 6 + 7;
    return take(&in, 1) && in.at <= size * 8;
}

static bool part_whole(const uint8_t *part, int size)
{
    static uint16_t table[256];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (int n = 0; n < 256; n++) {
            uint16_t value = n << 8;
            for (int k = 0; k < 8; k++)
                value = value << 1 ^ (value & 0x8000 ? 0x8005 : 0);
            table[n] = value;
        }
    });
    uint16_t sum = 0;
    for (int n = 2; n < size; n++)
        sum = sum << 8 ^ table[sum >> 8 ^ part[n]];
    return sum == 0;
}

bool tigerest_atmos_marked(const uint8_t *packet, int size)
{
    for (int at = 0; at < size;) {
        const uint8_t *part = packet + at;
        if (size - at < 8 || part[0] != 0x0b || part[1] != 0x77 || part[5] >> 3 <= 10 || part[5] >> 3 > 16)
            return false;
        int length = 2 * (((part[2] & 7) << 8 | part[3]) + 1);
        if (length > size - at || !part_whole(part, length) || (!at && !part_marked(part, length)))
            return false;
        at += length;
    }
    return size > 0;
}

struct tigerest_atmos {
    AudioConverterRef converter;
    const uint8_t *packet;
    UInt32 size;
    bool given;
    AudioStreamPacketDescription description;
    int64_t packets, frames; // since the last reset
};

tigerest_atmos *tigerest_atmos_create(void)
{
    AudioStreamBasicDescription from = {
        .mSampleRate = TIGEREST_ATMOS_RATE, .mFormatID = kAtmos,
        .mFramesPerPacket = TIGEREST_ATMOS_FRAMES, .mChannelsPerFrame = kAtmosChannels,
    }, to = {
        .mSampleRate = TIGEREST_ATMOS_RATE, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, .mFramesPerPacket = 1,
        .mBytesPerPacket = TIGEREST_ATMOS_CHANNELS * sizeof(float), .mBytesPerFrame = TIGEREST_ATMOS_CHANNELS * sizeof(float),
        .mChannelsPerFrame = TIGEREST_ATMOS_CHANNELS, .mBitsPerChannel = 32,
    };
    AudioChannelLayout layout = {.mChannelLayoutTag = kAudioChannelLayoutTag_Atmos_7_1_4};
    tigerest_atmos *atmos = calloc(1, sizeof(*atmos));
    if (!atmos)
        return NULL;
    if (AudioConverterNew(&from, &to, &atmos->converter) != noErr ||
        AudioConverterSetProperty(atmos->converter, kAudioConverterOutputChannelLayout, sizeof(layout), &layout) != noErr) {
        tigerest_atmos_destroy(atmos);
        return NULL;
    }
    return atmos;
}

void tigerest_atmos_destroy(tigerest_atmos *atmos)
{
    if (!atmos)
        return;
    if (atmos->converter)
        AudioConverterDispose(atmos->converter);
    free(atmos);
}

void tigerest_atmos_reset(tigerest_atmos *atmos)
{
    AudioConverterReset(atmos->converter);
    atmos->packets = atmos->frames = 0;
}

static OSStatus give(AudioConverterRef converter, UInt32 *count, AudioBufferList *data,
                     AudioStreamPacketDescription **description, void *user)
{
    tigerest_atmos *atmos = user;
    if (atmos->given) {
        *count = 0;
        return kNoPacket;
    }
    atmos->given = true;
    *count = 1;
    data->mNumberBuffers = 1;
    data->mBuffers[0] = (AudioBuffer){kAtmosChannels, atmos->size, (void *)atmos->packet};
    atmos->description = (AudioStreamPacketDescription){0, 0, atmos->size};
    if (description)
        *description = &atmos->description;
    return noErr;
}

int tigerest_atmos_decode(tigerest_atmos *atmos, const uint8_t *packet, int size, float *samples, int *offset)
{
    atmos->packet = packet;
    atmos->size = size;
    atmos->given = false;
    if (offset)
        *offset = (int)(atmos->frames + kFirstFrame - atmos->packets * TIGEREST_ATMOS_FRAMES);
    UInt32 frames = TIGEREST_ATMOS_CAPACITY;
    AudioBufferList list = {1, {{TIGEREST_ATMOS_CHANNELS, frames * TIGEREST_ATMOS_CHANNELS * sizeof(float), samples}}};
    OSStatus status = AudioConverterFillComplexBuffer(atmos->converter, give, atmos, &frames, &list, NULL);
    atmos->packet = NULL;
    if (status != noErr && status != kNoPacket) {
        tigerest_atmos_reset(atmos);
        return -1;
    }
    int rising = kRise - (int)MIN(atmos->frames, kRise);
    rising = MIN(rising, (int)frames);
    if (rising) {
        memmove(samples, samples + rising * TIGEREST_ATMOS_CHANNELS, (frames - rising) * TIGEREST_ATMOS_CHANNELS * sizeof(float));
        if (offset)
            *offset += rising;
    }
    atmos->packets++;
    atmos->frames += frames;
    return (int)frames - rising;
}

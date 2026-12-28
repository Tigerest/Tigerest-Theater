// atmos_decoder_test <film.eac3>: the system's Atmos decoder beside FFmpeg's 5.1 (raw float files made by
// apple/Tests/test_native_atmos.py). Checks the wake-up, the place of every frame, a jump and a broken packet.
#import "TigerestAtmos.h"
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdatomic.h>

static atomic_int called;
static void ready(void *context) { atomic_fetch_add((atomic_int *)context, 1); }
static int failures;
#define CHECK(ok, ...) do { bool good = (ok); printf("%s ", good ? "ok  " : "FAIL"); printf(__VA_ARGS__); printf("\n"); failures += !good; } while (0)

// The checksum at the end of a packet.
static void sign(uint8_t *packet, int size)
{
    unsigned sum = 0;
    for (int bit = 16; bit < (size - 2) * 8; bit++) {
        sum ^= (packet[bit >> 3] >> (7 - (bit & 7)) & 1) << 15;
        sum = (sum << 1 ^ (sum & 0x8000 ? 0x8005 : 0)) & 0xffff;
    }
    packet[size - 2] = sum >> 8;
    packet[size - 1] = sum & 255;
}

// A packet with the mark and nothing else: `blocks` as the format writes it, 3 for the six of a film's sound.
static bool small_marked(unsigned blocks)
{
    uint8_t packet[64] = {0};
    int at = 0, *bit = &at;
    uint8_t *out = packet;
    void (^put)(int, unsigned) = ^(int bits, unsigned value) {
        for (; bits > 0; bits--, ++*bit)
            out[*bit >> 3] |= (value >> (bits - 1) & 1) << (7 - (*bit & 7));
    };
    put(16, 0x0b77);
    put(2 + 3, 0);
    put(11, sizeof(packet) / 2 - 1);
    put(2, 0);
    put(2, blocks);
    put(3 + 1, 2 << 1); // two channels
    put(5, 16);
    put(5 + 1, 31 << 1);
    put(1 + 1, 0); // nothing on mixing or the programme
    if (blocks != 3)
        put(1, 0);
    put(1, 1);
    put(6, 1);
    put(7, 0);
    put(1, 1);
    put(8, 16);
    sign(packet, sizeof(packet));
    return tigerest_atmos_marked(packet, sizeof(packet));
}

int main(int count, char **arguments)
{
    @autoreleasepool {
        CHECK(!tigerest_atmos_available(), "the decoder sleeps at first");
        atomic_int given_up = 0;
        NSDate *began = NSDate.date;
        tigerest_atmos_wait *first = tigerest_atmos_wake(ready, &called), *second = tigerest_atmos_wake(ready, &given_up);
        CHECK(first && second, "two films may wait for it");
        tigerest_atmos_forget(second);
        while (!called && -began.timeIntervalSinceNow < 4)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, .005, false);
        printf("     awake after %.3f s\n", -began.timeIntervalSinceNow);
        CHECK(called == 1 && !given_up, "the one that waits is told once, the other is not");
        tigerest_atmos_forget(first);
        CHECK(tigerest_atmos_available(), "the decoder is there");
        CHECK(!tigerest_atmos_wake(ready, &called), "nobody waits for a decoder that is awake");
        if (count < 3 || failures)
            return failures > 0;

        NSData *film = [NSData dataWithContentsOfFile:@(arguments[1])], *plain = [NSData dataWithContentsOfFile:@(arguments[2])];
        const uint8_t *bytes = film.bytes;
        NSMutableArray<NSValue *> *packets = [NSMutableArray array];
        for (NSUInteger at = 0; at + 6 < film.length;) {
            NSUInteger size = (((bytes[at + 2] & 7) << 8 | bytes[at + 3]) + 1) * 2;
            if (bytes[at] != 0x0B || bytes[at + 1] != 0x77 || at + size > film.length)
                break;
            [packets addObject:[NSValue valueWithRange:NSMakeRange(at, size)]];
            at += size;
        }
        // Only a whole packet with the mark in its first part is for this decoder.
        int marked = 0, damaged = 0, whole_again = 0, behind = 0;
        for (NSValue *value in packets) {
            NSRange range = value.rangeValue;
            NSMutableData *packet = [NSMutableData dataWithBytes:bytes + range.location length:range.length];
            marked += tigerest_atmos_marked(packet.bytes, (int)packet.length);
            uint8_t *data = packet.mutableBytes;
            data[packet.length / 2] ^= 1;
            damaged += tigerest_atmos_marked(data, (int)packet.length);
            sign(data, (int)packet.length);
            whole_again += tigerest_atmos_marked(data, (int)packet.length);
            // As the part that a 7.1 track adds.
            data[2] |= 0x40;
            sign(data, (int)packet.length);
            behind += tigerest_atmos_marked(data, (int)packet.length);
        }
        CHECK(marked == (int)packets.count && packets.count, "all %d packets carry the mark", (int)packets.count);
        CHECK(!damaged && whole_again == marked, "none does with one wrong bit, until its checksum is right again");
        CHECK(!behind, "nor as an added part");
        CHECK(small_marked(3) && !small_marked(0) && !small_marked(1) && !small_marked(2), "nor one shorter than six blocks");
        CHECK(!tigerest_atmos_marked(bytes, 5) && !tigerest_atmos_marked(bytes, 0) && !tigerest_atmos_marked(bytes, 100), "nor does a piece of one");

        // FFmpeg's front left, front right and centre, one after another for each frame.
        const float *reference = plain.bytes;
        int64_t length = plain.length / sizeof(float) / 3;
        tigerest_atmos *atmos = tigerest_atmos_create();
        CHECK(atmos != NULL, "a converter to 7.1.4");
        float *out = calloc(TIGEREST_ATMOS_CAPACITY * TIGEREST_ATMOS_CHANNELS, sizeof(float));
        double height = 0;
        for (int part = 0; part < 3; part++) {
            // From the start, from the middle after a jump, and from the start again.
            int from = part == 1 ? (int)packets.count / 2 : 0, to = from + 300;
            tigerest_atmos_reset(atmos);
            double same[41] = {0}, own = 0, theirs = 0;
            int64_t next = -1, total = 0;
            bool whole = true;
            for (int k = from; k < to; k++) {
                NSRange range = packets[k].rangeValue;
                int offset = 0, frames = tigerest_atmos_decode(atmos, bytes + range.location, (int)range.length, out, &offset);
                if (frames < 0) { whole = false; break; }
                int64_t place = (int64_t)k * TIGEREST_ATMOS_FRAMES + offset;
                if (k == from)
                    whole = frames == 0; // it still rises
                if (next >= 0 && frames)
                    whole = whole && place == next;
                if (frames)
                    next = place + frames;
                total += frames;
                for (int f = 0; f < frames; f++) {
                    const float *sample = out + f * TIGEREST_ATMOS_CHANNELS;
                    height += sample[8] * sample[8] + sample[9] * sample[9] + sample[10] * sample[10] + sample[11] * sample[11];
                    for (int shift = -20; shift <= 20; shift++) {
                        int64_t at = place + f + shift;
                        if (at >= 0 && at < length)
                            same[shift + 20] += sample[2] * reference[at * 3 + 2];
                    }
                    int64_t at = place + f;
                    if (at < length) { own += sample[2] * sample[2]; theirs += reference[at * 3 + 2] * reference[at * 3 + 2]; }
                }
            }
            int best = 0;
            for (int i = 0; i < 41; i++)
                best = same[i] > same[best] ? i : best;
            CHECK(whole, "%s: frames without a gap or an overlap (%lld)", part == 1 ? "after a jump" : "from the start", total);
            double likeness = same[best] / sqrt(own * theirs), level = sqrt(own / theirs);
            // Loud scenes of some films are held down in the 5.1 only.
            CHECK(best == 20 && likeness > .9, "   the centre lies where FFmpeg's does (off by %d frames, likeness %.4f, level %.3f)", best - 20, likeness, level);
        }
        CHECK(height > 0, "there is sound overhead");
        uint8_t noise[1000];
        for (int i = 0; i < 1000; i++)
            noise[i] = i * 37;
        int offset = 0, frames = 0;
        CHECK(tigerest_atmos_decode(atmos, noise, sizeof(noise), out, &offset) < 0, "a broken packet is refused");
        for (int k = 100; k < 103; k++) {
            NSRange range = packets[k].rangeValue;
            frames = tigerest_atmos_decode(atmos, bytes + range.location, (int)range.length, out, &offset);
        }
        CHECK(frames == TIGEREST_ATMOS_FRAMES, "and the ones after it play again");
        tigerest_atmos_destroy(atmos);
        free(out);
    }
    return failures > 0;
}

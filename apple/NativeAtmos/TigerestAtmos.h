// Dolby Digital Plus with Atmos, decoded to 7.1.4 by the system. mpv's ad_lavc.c (patched by
// dev/macos/rife/mpv-tigerest-atmos.patch) asks here first and keeps its own 5.1 decoder for the rest.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { TIGEREST_ATMOS_CHANNELS = 12, TIGEREST_ATMOS_FRAMES = 1536, TIGEREST_ATMOS_RATE = 48000,
       // What one call can give: the frames of a packet and those the decoder still held.
       TIGEREST_ATMOS_CAPACITY = 2 * TIGEREST_ATMOS_FRAMES };

typedef struct tigerest_atmos_wait tigerest_atmos_wait;
typedef struct tigerest_atmos tigerest_atmos;

// The system offers this decoder only once it has been asked to play such a sound. The first call does that,
// with a silent file of our own. `ready` is called once, on another thread, when it is known whether the
// decoder is there; NULL means that it is known already and `ready` is not called.
tigerest_atmos_wait *tigerest_atmos_wake(void (*ready)(void *context), void *context);
// Ends a wait. After it returns `ready` is not called any more.
void tigerest_atmos_forget(tigerest_atmos_wait *wait);
bool tigerest_atmos_waking(void);
bool tigerest_atmos_available(void);

// Whether the decoder can make 7.1.4 of this packet. It reads the first part only, so the mark for Atmos has to be
// in that one, not in the part a 7.1 track adds to it; and of a part whose checksum is wrong it makes silence.
bool tigerest_atmos_marked(const uint8_t *packet, int size);

tigerest_atmos *tigerest_atmos_create(void);
void tigerest_atmos_destroy(tigerest_atmos *atmos);
// Before packets that do not follow the last one.
void tigerest_atmos_reset(tigerest_atmos *atmos);
// Decodes one packet to interleaved float samples: L R C LFE Ls Rs Lrs Rrs Ltf Rtf Ltr Rtr. Returns the number of
// frames, or -1 for a packet it cannot read; the next one may be good again. `*offset`: how far the first of these
// frames lies behind the start of the packet, in frames (mostly before it: the decoder holds some back). The first
// packet after a start or a reset gives none and the second only a part: until then the sound still rises.
// A packet without Atmos is no error; it gives silence, so whoever calls has to look for that.
int tigerest_atmos_decode(tigerest_atmos *atmos, const uint8_t *packet, int size, float *samples, int *offset);

#ifdef __cplusplus
}
#endif

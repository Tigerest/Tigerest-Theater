// Draws mpv's subtitle overlay (BGRA, premultiplied, sRGB) into a biplanar
// 4:2:0 picture on the CPU: the floating window is fed while the app may not
// use the GPU. In HDR pictures white text has the brightness of SDR white
// (203 cd/m2, ITU-R BT.2408), not the brightest code value.
#ifndef TIGEREST_SUBTITLE_BLEND_H
#define TIGEREST_SUBTITLE_BLEND_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum tgsub_transfer { TGSUB_SDR, TGSUB_PQ, TGSUB_HLG };
enum tgsub_matrix { TGSUB_BT601, TGSUB_BT709, TGSUB_BT2020 };

typedef struct tgsub_format {
    int transfer;      // enum tgsub_transfer
    int matrix;        // enum tgsub_matrix
    bool wide;         // BT.2020 primaries
    bool full;         // full range code values
    bool ten;          // 16-bit samples with 10 significant bits (P010), else 8-bit
} tgsub_format;

typedef struct tgsub_rect { int x0, y0, x1, y1; } tgsub_rect;

typedef struct tgsub_blend tgsub_blend;

tgsub_blend *tgsub_create(void);
void tgsub_destroy(tgsub_blend *blend);
// Takes over the overlay's visible rectangles; call again when they change.
// Rectangles are widened to even coordinates and kept inside width x height.
bool tgsub_set_overlay(tgsub_blend *blend, const tgsub_format *format,
                       const uint8_t *bgra, ptrdiff_t stride, int width, int height,
                       const tgsub_rect *rects, int count);
// Blends the rectangles into the picture (same width x height as the overlay).
void tgsub_draw(const tgsub_blend *blend, uint8_t *luma, ptrdiff_t luma_stride,
                uint8_t *chroma, ptrdiff_t chroma_stride);

#endif

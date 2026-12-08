#include "TigerestSubtitleBlend.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define SDR_WHITE 203.0f
#define LUT_SIZE 4096

// One visible rectangle, converted to the picture's colours: values and
// coverage on the 16-bit scale, values premultiplied. Chroma has half the size.
struct piece {
    int x, y, w, h;
    uint16_t *luma;    // value, coverage per pixel
    uint16_t *chroma;  // Cb, Cr, coverage per 2x2 pixels
};

struct tgsub_blend {
    struct piece *pieces;
    int count;
    bool ten;
    // Colour conversion tables for the current transfer function.
    int transfer;
    bool ready;
    float linear[256];
    float encoded[LUT_SIZE];  // over the square root of linear light
};

tgsub_blend *tgsub_create(void)
{
    return calloc(1, sizeof(tgsub_blend));
}

static void clear(tgsub_blend *b)
{
    for (int n = 0; n < b->count; n++) {
        free(b->pieces[n].luma);
        free(b->pieces[n].chroma);
    }
    free(b->pieces);
    b->pieces = NULL;
    b->count = 0;
}

void tgsub_destroy(tgsub_blend *blend)
{
    if (!blend)
        return;
    clear(blend);
    free(blend);
}

static float pq_encode(float nits)
{
    float y = powf(nits / 10000.0f, 0.1593017578125f);
    return powf((0.8359375f + 18.8515625f * y) / (1.0f + 18.6875f * y), 78.84375f);
}

static float hlg_encode(float scene)
{
    return scene <= 1.0f / 12 ? sqrtf(3 * scene)
                              : 0.17883277f * logf(12 * scene - 0.28466892f) + 0.55991073f;
}

static void prepare_tables(tgsub_blend *b, int transfer)
{
    if (b->ready && b->transfer == transfer)
        return;
    for (int n = 0; n < 256; n++) {
        float v = n / 255.0f;
        b->linear[n] = v <= 0.04045f ? v / 12.92f : powf((v + 0.055f) / 1.055f, 2.4f);
    }
    for (int n = 0; n < LUT_SIZE; n++) {
        float root = n / (float)(LUT_SIZE - 1), light = root * root;
        // HLG: SDR white is 75 % of the signal, the 1.2 system gamma undone.
        b->encoded[n] = transfer == TGSUB_PQ ? pq_encode(light * SDR_WHITE)
                                             : hlg_encode(0.26496256f * powf(light, 1 / 1.2f));
    }
    b->transfer = transfer;
    b->ready = true;
}

static float encode(const tgsub_blend *b, float light)
{
    float at = sqrtf(light < 0 ? 0 : light > 1 ? 1 : light) * (LUT_SIZE - 1);
    return b->encoded[(int)(at + 0.5f)];
}

// The picture's R'G'B' for one sRGB colour.
static void to_picture(const tgsub_blend *b, const tgsub_format *f, const uint8_t rgb[3], float out[3])
{
    if (f->transfer == TGSUB_SDR) {
        for (int n = 0; n < 3; n++)
            out[n] = rgb[n] / 255.0f;
        return;
    }
    float r = b->linear[rgb[0]], g = b->linear[rgb[1]], bl = b->linear[rgb[2]];
    if (f->wide) {
        float r2 = 0.6274f * r + 0.3293f * g + 0.0433f * bl;
        float g2 = 0.0691f * r + 0.9195f * g + 0.0114f * bl;
        float b2 = 0.0164f * r + 0.0880f * g + 0.8956f * bl;
        r = r2, g = g2, bl = b2;
    }
    out[0] = encode(b, r);
    out[1] = encode(b, g);
    out[2] = encode(b, bl);
}

static uint16_t scaled(float value)
{
    return value <= 0 ? 0 : value >= 1 ? 65535 : (uint16_t)(value * 65535.0f + 0.5f);
}

bool tgsub_set_overlay(tgsub_blend *b, const tgsub_format *f, const uint8_t *bgra, ptrdiff_t stride,
                       int width, int height, const tgsub_rect *rects, int count)
{
    clear(b);
    b->ten = f->ten;
    if (count <= 0)
        return true;
    if (f->transfer != TGSUB_SDR)
        prepare_tables(b, f->transfer);
    b->pieces = calloc(count, sizeof(*b->pieces));
    if (!b->pieces)
        return false;

    const float kr = f->matrix == TGSUB_BT601 ? 0.299f : f->matrix == TGSUB_BT709 ? 0.2126f : 0.2627f;
    const float kb = f->matrix == TGSUB_BT601 ? 0.114f : f->matrix == TGSUB_BT709 ? 0.0722f : 0.0593f;
    const float kg = 1 - kr - kb;
    // Code values as parts of the sample: 8-bit n/255, 10-bit n*64/65535.
    const float unit = f->ten ? 64.0f / 65535 : 1.0f / 255, steps = f->ten ? 4 : 1, top = f->ten ? 1023 : 255;
    const float y0 = f->full ? 0 : 16 * steps * unit, ys = (f->full ? top : 219 * steps) * unit;
    const float c0 = 128 * steps * unit, cs = (f->full ? top : 224 * steps) * unit;
    // Chroma positions are for even sizes; an odd last row or column is left out.
    width &= ~1, height &= ~1;

    for (int n = 0; n < count; n++) {
        int x0 = rects[n].x0 < 0 ? 0 : rects[n].x0 & ~1, y0r = rects[n].y0 < 0 ? 0 : rects[n].y0 & ~1;
        int x1 = (rects[n].x1 + 1) & ~1, y1 = (rects[n].y1 + 1) & ~1;
        x1 = x1 > width ? width : x1, y1 = y1 > height ? height : y1;
        if (x1 <= x0 || y1 <= y0r)
            continue;
        struct piece *p = &b->pieces[b->count];
        *p = (struct piece){x0, y0r, x1 - x0, y1 - y0r, NULL, NULL};
        p->luma = calloc((size_t)p->w * p->h * 2, sizeof(uint16_t));
        p->chroma = calloc((size_t)(p->w / 2) * (p->h / 2) * 3, sizeof(uint16_t));
        float *sums = calloc((size_t)(p->w / 2) * 3, sizeof(float));
        b->count++;
        if (!p->luma || !p->chroma || !sums) {
            free(sums);
            clear(b);
            return false;
        }
        // Text is mostly one colour; convert each run of it once.
        uint8_t last[3] = {0, 0, 0};
        float ycc[3] = {0, 0, 0};
        bool known = false;
        for (int y = 0; y < p->h; y++) {
            const uint8_t *in = bgra + (p->y + y) * stride + p->x * 4;
            uint16_t *luma = p->luma + (size_t)y * p->w * 2;
            if (!(y & 1))
                memset(sums, 0, (size_t)(p->w / 2) * 3 * sizeof(float));
            for (int x = 0; x < p->w; x++, in += 4, luma += 2) {
                int a = in[3];
                if (!a)
                    continue;
                uint8_t rgb[3];
                for (int c = 0; c < 3; c++) {
                    int v = (in[2 - c] * 255 + a / 2) / a;
                    rgb[c] = v > 255 ? 255 : v;
                }
                if (!known || memcmp(rgb, last, 3)) {
                    float v[3];
                    to_picture(b, f, rgb, v);
                    float l = kr * v[0] + kg * v[1] + kb * v[2];
                    ycc[0] = y0 + ys * l;
                    ycc[1] = c0 + cs * (v[2] - l) / (2 * (1 - kb));
                    ycc[2] = c0 + cs * (v[0] - l) / (2 * (1 - kr));
                    memcpy(last, rgb, 3);
                    known = true;
                }
                float coverage = a / 255.0f;
                luma[0] = scaled(ycc[0] * coverage);
                luma[1] = scaled(coverage);
                float *sum = sums + (x / 2) * 3;
                sum[0] += ycc[1] * coverage;
                sum[1] += ycc[2] * coverage;
                sum[2] += coverage;
            }
            if (y & 1) {
                uint16_t *chroma = p->chroma + (size_t)(y / 2) * (p->w / 2) * 3;
                for (int x = 0; x < (p->w / 2) * 3; x++)
                    chroma[x] = scaled(sums[x] / 4);
            }
        }
        free(sums);
    }
    return true;
}

// picture * (1 - coverage) + value, both on the 16-bit scale.
static inline uint32_t over(uint32_t picture, uint32_t value, uint32_t coverage)
{
    uint32_t v = (picture * (65535 - coverage) + 32767) / 65535 + value;
    return v > 65535 ? 65535 : v;
}

static inline uint8_t to8(uint32_t v) { return (uint8_t)((v + 128) / 257); }

static inline uint16_t to10(uint32_t v)
{
    v = (v + 32) & ~63u;
    return (uint16_t)(v > 65472 ? 65472 : v);
}

void tgsub_draw(const tgsub_blend *b, uint8_t *luma, ptrdiff_t luma_stride, uint8_t *chroma, ptrdiff_t chroma_stride)
{
    for (int n = 0; n < b->count; n++) {
        const struct piece *p = &b->pieces[n];
        for (int y = 0; y < p->h; y++) {
            const uint16_t *s = p->luma + (size_t)y * p->w * 2;
            uint8_t *row = luma + (p->y + y) * luma_stride;
            if (b->ten) {
                uint16_t *d = (uint16_t *)row + p->x;
                for (int x = 0; x < p->w; x++)
                    if (s[x * 2 + 1])
                        d[x] = to10(over(d[x], s[x * 2], s[x * 2 + 1]));
            } else {
                uint8_t *d = row + p->x;
                for (int x = 0; x < p->w; x++)
                    if (s[x * 2 + 1])
                        d[x] = to8(over(d[x] * 257u, s[x * 2], s[x * 2 + 1]));
            }
        }
        for (int y = 0; y < p->h / 2; y++) {
            const uint16_t *s = p->chroma + (size_t)y * (p->w / 2) * 3;
            uint8_t *row = chroma + (p->y / 2 + y) * chroma_stride;
            if (b->ten) {
                uint16_t *d = (uint16_t *)row + p->x;
                for (int x = 0; x < p->w / 2; x++)
                    if (s[x * 3 + 2])
                        for (int c = 0; c < 2; c++)
                            d[x * 2 + c] = to10(over(d[x * 2 + c], s[x * 3 + c], s[x * 3 + 2]));
            } else {
                uint8_t *d = row + p->x;
                for (int x = 0; x < p->w / 2; x++)
                    if (s[x * 3 + 2])
                        for (int c = 0; c < 2; c++)
                            d[x * 2 + c] = to8(over(d[x * 2 + c] * 257u, s[x * 3 + c], s[x * 3 + 2]));
            }
        }
    }
}

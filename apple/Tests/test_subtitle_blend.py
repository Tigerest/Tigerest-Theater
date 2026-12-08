#!/usr/bin/env python3
"""Compile the picture in picture subtitle code for the host and check the code
values it writes: SDR and HDR white, colours, edges, partial coverage."""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = r'''
#include "TigerestSubtitleBlend.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

enum { W = 64, H = 32 };
static uint8_t overlay[W * H * 4];
static uint8_t luma[W * H * 2], chroma[W * H];
static int failures;

static void fill_overlay(int x0, int y0, int x1, int y1, int r, int g, int b, int a) {
    memset(overlay, 0, sizeof(overlay));
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) {
            uint8_t *p = overlay + (y * W + x) * 4;  // premultiplied BGRA
            p[0] = (b * a + 127) / 255, p[1] = (g * a + 127) / 255, p[2] = (r * a + 127) / 255, p[3] = a;
        }
}
static void fill_picture(bool ten, int y, int cb, int cr) {
    for (int n = 0; n < W * H; n++) { if (ten) ((uint16_t *)luma)[n] = y << 6; else luma[n] = y; }
    for (int n = 0; n < W * H / 4; n++) {
        if (ten) { ((uint16_t *)chroma)[n * 2] = cb << 6; ((uint16_t *)chroma)[n * 2 + 1] = cr << 6; }
        else { chroma[n * 2] = cb; chroma[n * 2 + 1] = cr; }
    }
}
static int get_luma(bool ten, int x, int y) { return ten ? ((uint16_t *)luma)[y * W + x] >> 6 : luma[y * W + x]; }
static int get_chroma(bool ten, int x, int y, int c) {
    return ten ? ((uint16_t *)chroma)[(y / 2) * W + (x / 2) * 2 + c] >> 6 : chroma[(y / 2) * W + (x / 2) * 2 + c];
}
static void expect(const char *what, int got, double want, double tolerance) {
    if (fabs(got - want) > tolerance) { failures++; printf("FAIL %s: %d, expected %.1f\n", what, got, want); }
}
static tgsub_blend *blend;
static void draw(tgsub_format f, int x0, int y0, int x1, int y1) {
    tgsub_rect rect = {x0, y0, x1, y1};
    if (!tgsub_set_overlay(blend, &f, overlay, W * 4, W, H, &rect, 1)) { failures++; puts("FAIL set_overlay"); return; }
    int bytes = f.ten ? 2 : 1;
    tgsub_draw(blend, luma, W * bytes, chroma, W * bytes);
}
static double pq(double nits) {
    double y = pow(nits / 10000, 0.1593017578125);
    return pow((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y), 78.84375);
}

int main(void) {
    blend = tgsub_create();
    tgsub_format sdr = {.transfer = TGSUB_SDR, .matrix = TGSUB_BT709};
    tgsub_format hdr = {.transfer = TGSUB_PQ, .matrix = TGSUB_BT2020, .wide = true, .ten = true};
    tgsub_format hlg = {.transfer = TGSUB_HLG, .matrix = TGSUB_BT2020, .wide = true, .ten = true};

    // White text on a dark picture: 8-bit limited range.
    fill_overlay(8, 8, 24, 16, 255, 255, 255, 255); fill_picture(false, 50, 100, 150); draw(sdr, 8, 8, 24, 16);
    expect("sdr white", get_luma(false, 10, 10), 235, 0); expect("sdr white cb", get_chroma(false, 10, 10, 0), 128, 0);
    expect("outside", get_luma(false, 7, 10), 50, 0); expect("outside right", get_luma(false, 24, 10), 50, 0);
    expect("outside below", get_luma(false, 10, 16), 50, 0); expect("outside cb", get_chroma(false, 6, 10, 0), 100, 0);
    // Full range, black.
    sdr.full = true; fill_overlay(8, 8, 24, 16, 0, 0, 0, 255); fill_picture(false, 200, 100, 150); draw(sdr, 8, 8, 24, 16);
    expect("full black", get_luma(false, 10, 10), 0, 0); expect("full black cr", get_chroma(false, 10, 10, 1), 128, 0); sdr.full = false;
    // Red in BT.709 limited range: Y 63, Cb 102, Cr 240.
    fill_overlay(8, 8, 24, 16, 255, 0, 0, 255); fill_picture(false, 16, 128, 128); draw(sdr, 8, 8, 24, 16);
    expect("red y", get_luma(false, 10, 10), 63, 1); expect("red cb", get_chroma(false, 10, 10, 0), 102, 1); expect("red cr", get_chroma(false, 10, 10, 1), 240, 1);
    // Half coverage of white: half way to the picture.
    fill_overlay(8, 8, 24, 16, 255, 255, 255, 128); fill_picture(false, 35, 128, 128); draw(sdr, 8, 8, 24, 16);
    expect("half", get_luma(false, 10, 10), 35 + (235 - 35) * 128 / 255.0, 1);
    // PQ: white has 203 nits, not 10000.
    fill_overlay(8, 8, 24, 16, 255, 255, 255, 255); fill_picture(true, 64, 512, 512); draw(hdr, 8, 8, 24, 16);
    expect("pq white", get_luma(true, 10, 10), 64 + 876 * pq(203), 1.5); expect("pq white cb", get_chroma(true, 10, 10, 0), 512, 1);
    expect("pq outside", get_luma(true, 40, 10), 64, 0);
    // HLG: white is 75 % of the signal.
    fill_picture(true, 64, 512, 512); draw(hlg, 8, 8, 24, 16); expect("hlg white", get_luma(true, 10, 10), 64 + 876 * 0.75, 1.5);
    // Black text stays black in HDR.
    fill_overlay(8, 8, 24, 16, 0, 0, 0, 255); fill_picture(true, 700, 400, 600); draw(hdr, 8, 8, 24, 16); expect("pq black", get_luma(true, 10, 10), 64, 1);
    // Rectangles with odd edges or beyond the picture only touch their own pixels.
    fill_overlay(0, 0, W, H, 255, 255, 255, 255); fill_picture(false, 50, 100, 150); draw(sdr, -5, -5, W + 9, H + 9);
    expect("all first", get_luma(false, 0, 0), 235, 0); expect("all last", get_luma(false, W - 1, H - 1), 235, 0);
    fill_overlay(9, 9, 12, 12, 255, 255, 255, 255); fill_picture(false, 50, 100, 150); draw(sdr, 9, 9, 12, 12);
    expect("odd inside", get_luma(false, 9, 9), 235, 0); expect("odd before", get_luma(false, 8, 9), 50, 0); expect("odd after", get_luma(false, 12, 9), 50, 0);
    // No rectangles: nothing is drawn.
    tgsub_set_overlay(blend, &sdr, overlay, W * 4, W, H, NULL, 0); fill_picture(false, 50, 100, 150); tgsub_draw(blend, luma, W, chroma, W);
    expect("nothing", get_luma(false, 9, 9), 50, 0);
    tgsub_destroy(blend); tgsub_destroy(NULL);
    printf(failures ? "%d failed\n" : "subtitle blend: all checks passed\n", failures);
    return failures != 0;
}
'''
with tempfile.TemporaryDirectory() as folder:
    test = Path(folder) / 'test.c'
    test.write_text(SOURCE)
    program = Path(folder) / 'test'
    native = ROOT / 'apple/NativePictureInPicture'
    subprocess.run(['cc', '-std=gnu11', '-O1', '-g', '-Wall', '-Wextra', '-Wno-format-extra-args', '-fsanitize=address,undefined', '-I', str(native), str(test),
                    str(native / 'TigerestSubtitleBlend.c'), '-lm', '-o', str(program)], check=True)
    sys.exit(subprocess.run([str(program)]).returncode)

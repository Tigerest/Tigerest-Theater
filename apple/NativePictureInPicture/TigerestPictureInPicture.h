// Picture in picture for the iPhone/iPad player. The system's floating window
// only takes an AVSampleBufferDisplayLayer, and an app in the background may
// not draw with the GPU, so mpv's own output (gpu-next, MoltenVK) cannot feed
// it. Our copy of mpv's video/out/vo.c (tools/prepare_native_filters.py) asks
// here where each frame goes: to the GPU output, to the layer, or to both. The
// video output, the decoder and the sound go on across the change; with the
// mode off every frame takes mpv's own path.
#ifndef TIGEREST_PICTURE_IN_PICTURE_H
#define TIGEREST_PICTURE_IN_PICTURE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// --- The app, any thread.

enum tigerest_pip_mode {
    TIGEREST_PIP_OFF = 0,   // the GPU output only
    TIGEREST_PIP_BOTH = 1,  // the player's picture and the layer (no subtitles there)
    TIGEREST_PIP_ONLY = 2,  // the layer only, with subtitles; nothing is drawn with the GPU
};

typedef struct tigerest_pip_stats {
    int64_t shown;            // frames given to the layer
    int64_t subtitled;        // of those, with subtitles drawn into a copy
    int64_t failed;           // frames that could not be turned into a sample
    int64_t flushed;          // times the layer had to be flushed after a failure
    int64_t notReady;         // frames given while the layer wanted no more data
    int64_t gpu;              // frames drawn by the GPU output
    double prepareMs, prepareMaxMs;  // making one sample: average and slowest
    double lastPts;           // media time of the last frame given to the layer
    double longestGapMs;      // longest time between two frames given to the layer
    int32_t layerStatus;      // AVQueuedSampleBufferRenderingStatus
    int32_t layerError;       // code of the layer's last error, 0 when none
    uint32_t pixelFormat;     // CVPixelBuffer format of the last sample
    int32_t width, height;    // of the last sample
    bool hardware;            // the frame came from VideoToolbox
} tigerest_pip_stats;

// The layer (an AVSampleBufferDisplayLayer, kept until replaced) and where the
// frames go from the next one on. A paused picture is given again at once.
void tigerest_pip_set_output(void *layer, int mode);
tigerest_pip_stats tigerest_pip_get_stats(bool reset);

// --- video/out/vo.c, the VO thread only.

struct vo;
struct vo_frame;
struct tigerest_pip;

enum { TIGEREST_PIP_DRAW_GPU = 1, TIGEREST_PIP_DRAW_LAYER = 2 };

struct tigerest_pip *tigerest_pip_create(struct vo *vo);
void tigerest_pip_destroy(struct tigerest_pip *pip);
// Where this frame goes (TIGEREST_PIP_DRAW_*); makes the layer's sample.
int tigerest_pip_begin(struct tigerest_pip *pip, struct vo_frame *frame);
// Shows the sample tigerest_pip_begin made, at the frame's time.
void tigerest_pip_show(struct tigerest_pip *pip);

#ifdef __cplusplus
}
#endif
#endif

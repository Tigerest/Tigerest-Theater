#import "TigerestPictureInPicture.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <VideoToolbox/VideoToolbox.h>
#include <os/lock.h>

#include "common/common.h"
#include "common/msg.h"
#include "mpv_talloc.h"
#include "osdep/timer.h"
#include "sub/draw_bmp.h"
#include "sub/osd.h"
#include "video/mp_image.h"
#include "video/out/vo.h"
#include "video/sws_utils.h"
#include "TigerestSubtitleBlend.h"

// Subtitles are drawn into a copy no wider than this: the floating window is
// far smaller, and copying 4K frames costs time and battery for nothing.
#define COPY_WIDTH 1920
#define MAX_OUTPUTS 4
#define MAX_RECTS 64

struct tigerest_pip {
    struct vo *vo;
    int mode;                             // of the previous frame
    CMSampleBufferRef sample;             // made by begin, shown by show
    CMVideoFormatDescriptionRef format;
    CVPixelBufferPoolRef pool;            // copies: subtitles, software decoding
    size_t pool_w, pool_h;
    OSType pool_format;
    VTPixelTransferSessionRef transfer;
    bool transfer_failed;
    struct mp_sws_context *sws;
    struct mp_draw_sub_cache *subs;
    tgsub_blend *blend;
    tgsub_format blend_format;
    int64_t blend_change;
    int blend_w, blend_h;
    int64_t shown_at;
    bool warned;
};

// What the app asked for and the outputs to tell about it. Never taken with
// vo->in->lock held, so telling an output (which takes that) is safe.
static os_unfair_lock state_lock = OS_UNFAIR_LOCK_INIT;
static AVSampleBufferVideoRenderer *state_renderer;
static int state_mode;
static struct tigerest_pip *state_outputs[MAX_OUTPUTS];
static tigerest_pip_stats state_stats;
static int64_t state_prepared;

void tigerest_pip_set_output(void *layer, int mode)
{
    AVSampleBufferVideoRenderer *renderer = ((__bridge AVSampleBufferDisplayLayer *)layer).sampleBufferRenderer;
    os_unfair_lock_lock(&state_lock);
    bool changed = renderer != state_renderer || mode != state_mode;
    state_renderer = renderer;
    state_mode = mode;
    // A paused output only draws when asked to.
    for (int n = 0; changed && n < MAX_OUTPUTS; n++) {
        if (state_outputs[n])
            vo_redraw(state_outputs[n]->vo);
    }
    os_unfair_lock_unlock(&state_lock);
}

tigerest_pip_stats tigerest_pip_get_stats(bool reset)
{
    os_unfair_lock_lock(&state_lock);
    tigerest_pip_stats stats = state_stats;
    AVSampleBufferVideoRenderer *renderer = state_renderer;
    stats.prepareMs = state_prepared ? stats.prepareMs / state_prepared : 0;
    if (reset) {
        state_stats = (tigerest_pip_stats){0};
        state_prepared = 0;
    }
    os_unfair_lock_unlock(&state_lock);
    stats.layerStatus = (int32_t)renderer.status;
    stats.layerError = (int32_t)renderer.error.code;
    return stats;
}

struct tigerest_pip *tigerest_pip_create(struct vo *vo)
{
    struct tigerest_pip *p = talloc_zero(NULL, struct tigerest_pip);
    p->vo = vo;
    os_unfair_lock_lock(&state_lock);
    for (int n = 0; n < MAX_OUTPUTS; n++) {
        if (!state_outputs[n]) {
            state_outputs[n] = p;
            break;
        }
    }
    os_unfair_lock_unlock(&state_lock);
    return p;
}

void tigerest_pip_destroy(struct tigerest_pip *p)
{
    if (!p)
        return;
    os_unfair_lock_lock(&state_lock);
    for (int n = 0; n < MAX_OUTPUTS; n++) {
        if (state_outputs[n] == p)
            state_outputs[n] = NULL;
    }
    os_unfair_lock_unlock(&state_lock);
    if (p->sample)
        CFRelease(p->sample);
    if (p->format)
        CFRelease(p->format);
    if (p->pool)
        CVPixelBufferPoolRelease(p->pool);
    if (p->transfer) {
        VTPixelTransferSessionInvalidate(p->transfer);
        CFRelease(p->transfer);
    }
    tgsub_destroy(p->blend);
    talloc_free(p->subs);
    talloc_free(p->sws);
    talloc_free(p);
}

// --- Pictures

static CVPixelBufferRef new_copy(struct tigerest_pip *p, size_t w, size_t h, OSType format)
{
    if (!p->pool || p->pool_w != w || p->pool_h != h || p->pool_format != format) {
        if (p->pool)
            CVPixelBufferPoolRelease(p->pool);
        p->pool = NULL;
        NSDictionary *attributes = @{
            (id)kCVPixelBufferWidthKey: @(w),
            (id)kCVPixelBufferHeightKey: @(h),
            (id)kCVPixelBufferPixelFormatTypeKey: @(format),
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
        };
        if (CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)attributes, &p->pool))
            return NULL;
        p->pool_w = w, p->pool_h = h, p->pool_format = format;
    }
    CVPixelBufferRef buffer = NULL;
    CVPixelBufferPoolCreatePixelBuffer(NULL, p->pool, &buffer);
    return buffer;
}

static bool ten_bit(OSType format)
{
    return format == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange ||
           format == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
}

static bool full_range(OSType format)
{
    return format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
           format == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
}

static bool biplanar_420(OSType format)
{
    return ten_bit(format) || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
           format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
}

// The size of the copy: even, and not wider than COPY_WIDTH.
static void copy_size(size_t *w, size_t *h)
{
    if (*w > COPY_WIDTH) {
        *h = *h * COPY_WIDTH / *w;
        *w = COPY_WIDTH;
    }
    *w = MPMAX(2, *w & ~(size_t)1);
    *h = MPMAX(2, *h & ~(size_t)1);
}

static CVPixelBufferRef copy_hardware(struct tigerest_pip *p, CVPixelBufferRef source)
{
    OSType format = CVPixelBufferGetPixelFormatType(source);
    size_t w = CVPixelBufferGetWidth(source), h = CVPixelBufferGetHeight(source);
    // A format the subtitle code does not write (4:2:2, 4:4:4, compressed).
    OSType target = biplanar_420(format) ? format : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange;
    size_t cw = w, ch = h;
    copy_size(&cw, &ch);
    if (cw != w || ch != h || target != format) {
        if (!p->transfer && !p->transfer_failed) {
            p->transfer_failed = VTPixelTransferSessionCreate(NULL, &p->transfer) != 0;
            if (p->transfer)
                VTSessionSetProperty(p->transfer, kVTPixelTransferPropertyKey_RealTime, kCFBooleanTrue);
        }
        CVPixelBufferRef out = p->transfer ? new_copy(p, cw, ch, target) : NULL;
        OSStatus status = out ? VTPixelTransferSessionTransferImage(p->transfer, source, out) : -1;
        if (!status)
            return out;
        if (out)
            CVPixelBufferRelease(out);
        MP_WARN(p->vo, "picture in picture: scaling a frame failed (%d)\n", (int)status);
        if (target != format)
            return NULL;
    }
    CVPixelBufferRef out = new_copy(p, w, h, format);
    if (!out)
        return NULL;
    CVPixelBufferLockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferLockBaseAddress(out, 0);
    for (size_t plane = 0; plane < 2; plane++) {
        const uint8_t *from = CVPixelBufferGetBaseAddressOfPlane(source, plane);
        uint8_t *to = CVPixelBufferGetBaseAddressOfPlane(out, plane);
        size_t fs = CVPixelBufferGetBytesPerRowOfPlane(source, plane), ts = CVPixelBufferGetBytesPerRowOfPlane(out, plane);
        size_t rows = CVPixelBufferGetHeightOfPlane(source, plane);
        if (fs == ts) {
            memcpy(to, from, fs * rows);
        } else {
            for (size_t y = 0; y < rows; y++)
                memcpy(to + y * ts, from + y * fs, MPMIN(fs, ts));
        }
    }
    CVPixelBufferUnlockBaseAddress(out, 0);
    CVPixelBufferUnlockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
    return out;
}

static CVPixelBufferRef copy_software(struct tigerest_pip *p, struct mp_image *image, const struct mp_image_params *params)
{
    size_t w = image->w, h = image->h;
    copy_size(&w, &h);
    bool ten = image->fmt.comps[0].size > 8 || pl_color_transfer_is_hdr(params->color.transfer);
    CVPixelBufferRef out = new_copy(p, w, h, ten ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                                                 : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
    if (!out)
        return NULL;
    if (!p->sws) {
        p->sws = mp_sws_alloc(NULL);
        p->sws->log = p->vo->log;
        mp_sws_enable_cmdline_opts(p->sws, p->vo->global);
    }
    CVPixelBufferLockBaseAddress(out, 0);
    struct mp_image src = *image, dst = {0};
    src.params = *params;
    mp_image_setfmt(&dst, ten ? IMGFMT_P010 : IMGFMT_NV12);
    mp_image_set_size(&dst, (int)w, (int)h);
    dst.params.color = params->color;
    dst.params.repr = params->repr;
    if (dst.params.repr.sys == PL_COLOR_SYSTEM_RGB || dst.params.repr.sys == PL_COLOR_SYSTEM_UNKNOWN)
        dst.params.repr.sys = PL_COLOR_SYSTEM_BT_709;
    dst.params.repr.levels = PL_COLOR_LEVELS_LIMITED;
    dst.params.chroma_location = params->chroma_location;
    for (int plane = 0; plane < 2; plane++) {
        dst.planes[plane] = CVPixelBufferGetBaseAddressOfPlane(out, plane);
        dst.stride[plane] = (int)CVPixelBufferGetBytesPerRowOfPlane(out, plane);
    }
    bool done = mp_sws_scale(p->sws, &dst, &src) >= 0;
    CVPixelBufferUnlockBaseAddress(out, 0);
    if (!done) {
        CVPixelBufferRelease(out);
        return NULL;
    }
    return out;
}

// --- Description of the picture: colours, pixel shape and crop, for the layer.

static void describe(CVPixelBufferRef buffer, const struct mp_image_params *params, size_t coded_w, size_t coded_h)
{
    void (^set)(CFStringRef, CFTypeRef) = ^(CFStringRef key, CFTypeRef value) {
        if (value)
            CVBufferSetAttachment(buffer, key, value, kCVAttachmentMode_ShouldPropagate);
    };
    CFStringRef primaries = NULL, transfer = NULL, matrix = NULL;
    switch (params->color.primaries) {
    case PL_COLOR_PRIM_BT_709: primaries = kCVImageBufferColorPrimaries_ITU_R_709_2; break;
    case PL_COLOR_PRIM_BT_2020: primaries = kCVImageBufferColorPrimaries_ITU_R_2020; break;
    case PL_COLOR_PRIM_BT_601_525: primaries = kCVImageBufferColorPrimaries_SMPTE_C; break;
    case PL_COLOR_PRIM_BT_601_625: primaries = kCVImageBufferColorPrimaries_EBU_3213; break;
    case PL_COLOR_PRIM_DISPLAY_P3: primaries = kCVImageBufferColorPrimaries_P3_D65; break;
    default: break;
    }
    switch (params->color.transfer) {
    case PL_COLOR_TRC_PQ: transfer = kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ; break;
    case PL_COLOR_TRC_HLG: transfer = kCVImageBufferTransferFunction_ITU_R_2100_HLG; break;
    case PL_COLOR_TRC_SRGB: transfer = kCVImageBufferTransferFunction_sRGB; break;
    case PL_COLOR_TRC_BT_1886: transfer = kCVImageBufferTransferFunction_ITU_R_709_2; break;
    default: break;
    }
    switch (params->repr.sys) {
    case PL_COLOR_SYSTEM_BT_601: matrix = kCVImageBufferYCbCrMatrix_ITU_R_601_4; break;
    case PL_COLOR_SYSTEM_BT_709: matrix = kCVImageBufferYCbCrMatrix_ITU_R_709_2; break;
    case PL_COLOR_SYSTEM_SMPTE_240M: matrix = kCVImageBufferYCbCrMatrix_SMPTE_240M_1995; break;
    case PL_COLOR_SYSTEM_BT_2020_NC: matrix = kCVImageBufferYCbCrMatrix_ITU_R_2020; break;
    default: break;
    }
    set(kCVImageBufferColorPrimariesKey, primaries);
    set(kCVImageBufferTransferFunctionKey, transfer);
    set(kCVImageBufferYCbCrMatrixKey, matrix);
    if (params->p_w > 0 && params->p_h > 0) {
        NSDictionary *aspect = @{
            (id)kCVImageBufferPixelAspectRatioHorizontalSpacingKey: @(params->p_w),
            (id)kCVImageBufferPixelAspectRatioVerticalSpacingKey: @(params->p_h),
        };
        set(kCVImageBufferPixelAspectRatioKey, (__bridge CFDictionaryRef)aspect);
    }
    struct mp_rect crop = params->crop;
    int cw = mp_rect_w(crop), ch = mp_rect_h(crop);
    size_t w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer);
    if (coded_w && coded_h && cw > 0 && ch > 0 && ((size_t)cw != coded_w || (size_t)ch != coded_h)) {
        double sx = w / (double)coded_w, sy = h / (double)coded_h;
        NSDictionary *aperture = @{
            (id)kCVImageBufferCleanApertureWidthKey: @(cw * sx),
            (id)kCVImageBufferCleanApertureHeightKey: @(ch * sy),
            (id)kCVImageBufferCleanApertureHorizontalOffsetKey: @((crop.x0 + cw / 2.0 - coded_w / 2.0) * sx),
            (id)kCVImageBufferCleanApertureVerticalOffsetKey: @((crop.y0 + ch / 2.0 - coded_h / 2.0) * sy),
        };
        set(kCVImageBufferCleanApertureKey, (__bridge CFDictionaryRef)aperture);
    }
}

static bool draw_subtitles(struct tigerest_pip *p, CVPixelBufferRef buffer, const struct mp_image_params *params,
                           struct sub_bitmap_list *list)
{
    OSType pixel_format = CVPixelBufferGetPixelFormatType(buffer);
    int w = (int)CVPixelBufferGetWidth(buffer), h = (int)CVPixelBufferGetHeight(buffer);
    tgsub_format format = {
        .transfer = params->color.transfer == PL_COLOR_TRC_PQ ? TGSUB_PQ
                  : params->color.transfer == PL_COLOR_TRC_HLG ? TGSUB_HLG : TGSUB_SDR,
        .matrix = params->repr.sys == PL_COLOR_SYSTEM_BT_2020_NC ? TGSUB_BT2020
                : params->repr.sys == PL_COLOR_SYSTEM_BT_601 ? TGSUB_BT601 : TGSUB_BT709,
        .wide = params->color.primaries == PL_COLOR_PRIM_BT_2020,
        .full = full_range(pixel_format),
        .ten = ten_bit(pixel_format),
    };
    if (!p->blend)
        p->blend = tgsub_create();
    if (!p->subs)
        p->subs = mp_draw_sub_alloc(NULL, p->vo->global);
    if (!p->blend || !p->subs)
        return false;
    if (p->blend_change != list->change_id || p->blend_w != w || p->blend_h != h ||
        memcmp(&p->blend_format, &format, sizeof(format)))
    {
        struct mp_rect active[MAX_RECTS], modified[MAX_RECTS];
        int num_active = 0, num_modified = 0;
        struct mp_image *overlay = mp_draw_sub_overlay(p->subs, list, active, MAX_RECTS, &num_active,
                                                       modified, MAX_RECTS, &num_modified);
        tgsub_rect rects[MAX_RECTS];
        for (int n = 0; n < num_active; n++)
            rects[n] = (tgsub_rect){active[n].x0, active[n].y0, active[n].x1, active[n].y1};
        p->blend_change = 0;
        if (!overlay || !tgsub_set_overlay(p->blend, &format, overlay->planes[0], overlay->stride[0], w, h, rects, num_active))
            return false;
        p->blend_change = list->change_id;
        p->blend_w = w, p->blend_h = h;
        p->blend_format = format;
    }
    CVPixelBufferLockBaseAddress(buffer, 0);
    tgsub_draw(p->blend, CVPixelBufferGetBaseAddressOfPlane(buffer, 0), CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
               CVPixelBufferGetBaseAddressOfPlane(buffer, 1), CVPixelBufferGetBytesPerRowOfPlane(buffer, 1));
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    return true;
}

static CMSampleBufferRef make_sample(struct tigerest_pip *p, struct mp_image *image, bool with_subtitles,
                                     bool *subtitled, bool *hardware)
{
    CVPixelBufferRef buffer = NULL, source = NULL;
    // mpv names the colours Dolby Vision ends up with after its mapping, which
    // only gpu-next does. The frame itself is the HDR10, HLG or SDR picture
    // underneath. (Profile 5 has none; the app does not open the window for it.)
    struct mp_image_params params = image->params;
    mp_image_params_restore_dovi_mapping(&params);
    *hardware = image->imgfmt == IMGFMT_VIDEOTOOLBOX;
    if (*hardware)
        source = (CVPixelBufferRef)image->planes[3];
    size_t coded_w = source ? CVPixelBufferGetWidth(source) : image->w;
    size_t coded_h = source ? CVPixelBufferGetHeight(source) : image->h;

    struct sub_bitmap_list *list = NULL;
    if (with_subtitles) {
        size_t w = coded_w, h = coded_h;
        copy_size(&w, &h);
        struct mp_osd_res res = {
            .w = (int)w, .h = (int)h,
            .display_par = image->params.p_w > 0 ? image->params.p_h / (double)image->params.p_w : 1,
        };
        list = osd_render(p->vo->osd, res, image->pts, OSD_DRAW_SUB_ONLY, mp_draw_sub_formats);
        if (!list->num_items)
            TA_FREEP(&list);
    }
    if (!source)
        buffer = copy_software(p, image, &params);
    else if (list)
        buffer = copy_hardware(p, source);
    if (buffer && source)
        CVBufferPropagateAttachments(source, buffer);
    // Without a copy the frame itself is shown, only without its subtitles.
    if (!buffer && source)
        buffer = CVPixelBufferRetain(source);
    if (buffer && buffer != source && list)
        *subtitled = draw_subtitles(p, buffer, &params, list);
    talloc_free(list);
    if (!buffer)
        return NULL;
    describe(buffer, &params, coded_w, coded_h);

    CMSampleBufferRef sample = NULL;
    if (!p->format || !CMVideoFormatDescriptionMatchesImageBuffer(p->format, buffer)) {
        if (p->format)
            CFRelease(p->format);
        p->format = NULL;
        CMVideoFormatDescriptionCreateForImageBuffer(NULL, buffer, &p->format);
    }
    if (p->format) {
        // mpv decides when a frame is due; the layer shows it as it comes.
        CMSampleTimingInfo timing = {
            .duration = kCMTimeInvalid,
            .presentationTimeStamp = CMTimeMakeWithSeconds(image->pts == MP_NOPTS_VALUE ? 0 : image->pts, 90000),
            .decodeTimeStamp = kCMTimeInvalid,
        };
        CMSampleBufferCreateReadyWithImageBuffer(NULL, buffer, p->format, &timing, &sample);
    }
    if (sample) {
        NSArray *attachments = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(sample, true);
        ((NSMutableDictionary *)attachments.firstObject)[(__bridge id)kCMSampleAttachmentKey_DisplayImmediately] = @YES;
    }
    CVPixelBufferRelease(buffer);
    return sample;
}

// --- The VO thread

int tigerest_pip_begin(struct tigerest_pip *p, struct vo_frame *frame)
{
    if (!p)
        return TIGEREST_PIP_DRAW_GPU;
    os_unfair_lock_lock(&state_lock);
    int mode = state_mode;
    bool output = state_renderer != nil;
    if (mode != TIGEREST_PIP_ONLY)
        state_stats.gpu++;
    os_unfair_lock_unlock(&state_lock);
    // The GPU output saw none of the frames since it stopped: start its queue again.
    if (p->mode == TIGEREST_PIP_ONLY && mode != TIGEREST_PIP_ONLY)
        p->vo->driver->control(p->vo, VOCTRL_RESET, NULL);
    p->mode = mode;
    if (mode == TIGEREST_PIP_OFF)
        return TIGEREST_PIP_DRAW_GPU;
    int to = mode == TIGEREST_PIP_ONLY ? TIGEREST_PIP_DRAW_LAYER : TIGEREST_PIP_DRAW_LAYER | TIGEREST_PIP_DRAW_GPU;
    // A display-synced repeat of a frame the layer already has.
    if (!output || !frame->current || (frame->repeat && !frame->redraw))
        return to;

    @autoreleasepool {
        int64_t start = mp_time_ns();
        bool subtitled = false, hardware = false;
        if (p->sample)
            CFRelease(p->sample);
        p->sample = make_sample(p, frame->current, mode == TIGEREST_PIP_ONLY, &subtitled, &hardware);
        double elapsed = MP_TIME_NS_TO_MS(mp_time_ns() - start);
        CVImageBufferRef buffer = p->sample ? CMSampleBufferGetImageBuffer(p->sample) : NULL;
        os_unfair_lock_lock(&state_lock);
        if (buffer) {
            state_stats.pixelFormat = CVPixelBufferGetPixelFormatType(buffer);
            state_stats.width = (int32_t)CVPixelBufferGetWidth(buffer);
            state_stats.height = (int32_t)CVPixelBufferGetHeight(buffer);
            state_stats.hardware = hardware;
            state_stats.subtitled += subtitled;
            state_stats.lastPts = frame->current->pts;
        } else {
            state_stats.failed++;
        }
        state_stats.prepareMs += elapsed;
        state_stats.prepareMaxMs = MPMAX(state_stats.prepareMaxMs, elapsed);
        state_prepared++;
        os_unfair_lock_unlock(&state_lock);
        if (!buffer && !p->warned) {
            p->warned = true;
            MP_ERR(p->vo, "picture in picture: no sample for %s\n", mp_image_params_to_str(&frame->current->params));
        }
    }
    return to;
}

void tigerest_pip_show(struct tigerest_pip *p)
{
    if (!p || !p->sample)
        return;
    @autoreleasepool {
        os_unfair_lock_lock(&state_lock);
        AVSampleBufferVideoRenderer *renderer = state_renderer;
        os_unfair_lock_unlock(&state_lock);
        bool flush = renderer.status == AVQueuedSampleBufferRenderingStatusFailed || renderer.requiresFlushToResumeDecoding;
        if (flush)
            [renderer flush];
        bool ready = renderer.readyForMoreMediaData;
        [renderer enqueueSampleBuffer:p->sample];
        CFRelease(p->sample);
        p->sample = NULL;
        int64_t now = mp_time_ns();
        os_unfair_lock_lock(&state_lock);
        state_stats.shown++;
        state_stats.flushed += flush;
        state_stats.notReady += !ready;
        if (p->shown_at)
            state_stats.longestGapMs = MPMAX(state_stats.longestGapMs, MP_TIME_NS_TO_MS(now - p->shown_at));
        os_unfair_lock_unlock(&state_lock);
        p->shown_at = now;
    }
}

#!/usr/bin/env python3
"""Prepare the private mpv headers, filter registries and video output for the
Apple-native interpolation filter (apple/NativeInterpolation) in the iOS and
tvOS apps and for picture in picture (apple/NativePictureInPicture) and Dolby
Atmos (apple/NativeAtmos) on iOS.

MPVKit ships mpv as a static archive. Like prepare_native_rife.py, this writes
a copy of mpv's filters/user_filters.c whose list starts with our filters; the
apps compile it, so it links before the archive and every built-in filter
stays. Three registries: the iOS app with and without the iPad RIFE filter,
and the tvOS app (interpolation only). The iOS app compiles its own copy of
mpv's video/out/vo.c the same way: each frame first asks picture in picture
where it goes. For Atmos it compiles mpv's ad_lavc.c and ao_avfoundation.m
again, with the patch the Mac's mpv is built with. Headers come from the pinned mpv source
(a checkout at REVISION, or the verified copy prepare_native_rife.py made) and
from the exact MPVKit artifacts the Swift packages resolved. Nothing installed
is modified; the output is ignored by git (apple/Generated).
"""
import argparse
import hashlib
import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REVISION = '41f6a645068483470267271e1d09966ca3b9f413'
MPVKIT = 'd9194243bdc68b87d8989376ab52aee7da6c8e0b'
CONFIG = ('#define HAVE_POSIX 1\n#define HAVE_VULKAN 1\n#define HAVE_GL 1\n#define HAVE_EGL 0\n#define HAVE_ZIMG 0\n'
          '#define HAVE_VAPOURSYNTH 0\n#define HAVE_RUBBERBAND 0\n#define HAVE_VDPAU 0\n#define HAVE_VAAPI 0\n'
          '#define HAVE_D3D_HWACCEL 0\n#define HAVE_GPL 0\n'
          # As MPVKit configures it for Darwin (its feature list is in the archive).
          '#define HAVE_DARWIN 1\n#define HAVE_MAC_THREAD_NAME 1\n'
          '#define HAVE_AVFOUNDATION 1\n#define HAVE_AUDIOUNIT 1\n#define HAVE_COREAUDIO 0\n'
          '#define HAVE_MACOS_11_3_FEATURES 1\n#define HAVE_MACOS_12_FEATURES 1\n'
          # apple/NativeAtmos; only files compiled here know it.
          '#define HAVE_TIGEREST_ATMOS 1\n')
ATMOS_PATCH = ROOT / 'dev/macos/rife/mpv-tigerest-atmos.patch'
ATMOS_SOURCES = ('audio/decode/ad_lavc.c', 'audio/out/ao_avfoundation.m')
SLICES = [('device', 'ios-arm64'), ('simulator', 'ios-arm64_x86_64-simulator'),
          ('tvos', 'tvos-arm64_arm64e'), ('tvsimulator', 'tvos-arm64_x86_64-simulator')]


def inputs():
    """Tells a prepared folder from one that is older than this script or the patch (generate_project.py asks)."""
    return hashlib.sha256(Path(__file__).read_bytes() + ATMOS_PATCH.read_bytes()).hexdigest()


def mpv_source(argument):
    if argument:
        source = argument.resolve()
        head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source, text=True).strip()
        assert head == REVISION, f'mpv source is at {head}, not {REVISION}'
        assert not subprocess.check_output(['git', 'diff', '--name-only', 'HEAD'], cwd=source, text=True).strip(), \
            'mpv source has local changes'
        return source
    record = ROOT / 'apple/Generated/NativeRIFE/source.json'
    assert record.exists(), 'Pass --mpv-source (an mpv checkout at %s), or run prepare_native_rife.py first' % REVISION
    assert json.loads(record.read_text())['revision'] == REVISION, 'apple/Generated/NativeRIFE is from another mpv revision'
    return ROOT / 'apple/Generated/NativeRIFE/mpv'


def registry(text, entries):
    anchor = 'const struct mp_user_filter_entry *vf_list[] = {'
    assert text.count(anchor) == 1, 'mpv filters/user_filters.c changed shape'
    externs = ''.join(f'extern const struct mp_user_filter_entry {name};\n' for name in entries)
    listed = ''.join(f'\n    &{name},' for name in entries)
    return text.replace(anchor, externs + anchor + listed)


def atmos(source, out):
    """Our two files of mpv's sound, from the one patch the Mac's build applies whole."""
    for name in ATMOS_SOURCES:
        shutil.copyfile(source / name, out / 'mpv' / name)
    subprocess.run(['patch', '-s', '-p1', '--no-backup-if-mismatch', '-i', '-'], cwd=out / 'mpv', check=True, text=True,
                   input=''.join('diff --git' + part for part in ATMOS_PATCH.read_text().split('diff --git')[1:]
                                 if part.split()[0].removeprefix('a/') in ATMOS_SOURCES))
    for name in ATMOS_SOURCES:
        assert 'HAVE_TIGEREST_ATMOS' in (out / 'mpv' / name).read_text(), name
    output = out / 'mpv/audio/out/ao_avfoundation.m'
    output.write_text(audio_output(output.read_text()))


def audio_output(text):
    """mpv's ao_avfoundation.m without what only a Mac has: a choice of devices, and a helper for the
    log. The archive's object has the same changes (MPVKit's 0003-enable-avfoundation-ao-tvos.patch)."""
    for old, new in [
        ('#include "ao.h"\n', '#include <MacTypes.h>\ntypedef UInt32 AudioDeviceID, AudioStreamID; // for the headers below\n\n#include "ao.h"\n'),
        ('    if (ao->device && ao->device[0]) {\n'
         '        [p->renderer setAudioOutputDeviceUniqueID:(NSString*)cfstr_from_cstr(ao->device)];\n    }\n\n', ''),
        ('    char *name = cfstr_get_cstr((CFStringRef)notification.name);\n', ''),
        ('    MP_VERBOSE(ao, "notification name: %s\\n", name);\n    talloc_free(name);\n',
         '    MP_VERBOSE(ao, "notification name: %s\\n", notification.name.UTF8String);\n'),
        ('    .list_devs      = ca_get_device_list,\n', '')]:
        assert text.count(old) == 1, 'mpv audio/out/ao_avfoundation.m changed shape: ' + old
        text = text.replace(old, new)
    return text


def video_output(text):
    """mpv's video/out/vo.c with apple/NativePictureInPicture asked about every frame."""
    def edit(old, new):
        nonlocal text
        assert text.count(old) == 1, 'mpv video/out/vo.c changed shape: ' + old
        text = text.replace(old, new)
    edit('extern const struct vo_driver video_out_mediacodec_embed;\n',
         '#include "TigerestPictureInPicture.h"\n\nextern const struct vo_driver video_out_mediacodec_embed;\n')
    edit('    struct stats_ctx *stats;\n};\n', '    struct stats_ctx *stats;\n\n    struct tigerest_pip *pip; // VO thread only\n};\n')
    edit('    read_opts(vo);\n    update_display_fps(vo);\n    vo_event(vo, VO_EVENT_WIN_STATE);\n',
         '    in->pip = tigerest_pip_create(vo);\n    read_opts(vo);\n    update_display_fps(vo);\n    vo_event(vo, VO_EVENT_WIN_STATE);\n')
    edit('    in->current_frame = NULL;\n    vo->driver->uninit(vo);\n',
         '    in->current_frame = NULL;\n    tigerest_pip_destroy(in->pip);\n    vo->driver->uninit(vo);\n')
    edit('        in->visible = vo->driver->draw_frame(vo, frame);\n',
         '        int to = tigerest_pip_begin(in->pip, frame);\n'
         '        in->visible = to & TIGEREST_PIP_DRAW_GPU ? vo->driver->draw_frame(vo, frame) : true;\n')
    edit('        stats_time_start(in->stats, "video-flip");\n\n        vo->driver->flip_page(vo);\n',
         '        stats_time_start(in->stats, "video-flip");\n\n'
         '        if (to & TIGEREST_PIP_DRAW_LAYER)\n            tigerest_pip_show(in->pip);\n'
         '        if (to & TIGEREST_PIP_DRAW_GPU)\n            vo->driver->flip_page(vo);\n')
    edit('        if (vo->driver->get_vsync)\n            vo->driver->get_vsync(vo, &vsync);\n',
         '        if (vo->driver->get_vsync && (to & TIGEREST_PIP_DRAW_GPU))\n            vo->driver->get_vsync(vo, &vsync);\n')
    edit('    vo->driver->draw_frame(vo, frame);\n    vo->driver->flip_page(vo);\n\n    if (frame != &dummy',
         '    int to = tigerest_pip_begin(in->pip, frame);\n'
         '    if (to & TIGEREST_PIP_DRAW_GPU)\n        vo->driver->draw_frame(vo, frame);\n'
         '    if (to & TIGEREST_PIP_DRAW_LAYER)\n        tigerest_pip_show(in->pip);\n'
         '    if (to & TIGEREST_PIP_DRAW_GPU)\n        vo->driver->flip_page(vo);\n\n    if (frame != &dummy')
    return text


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mpv-source', type=Path)
    args = parser.parse_args()
    source = mpv_source(args.mpv_source)
    out = ROOT / 'apple/Generated/NativeFilters'
    out.mkdir(parents=True, exist_ok=True)
    shutil.copytree(source, out / 'mpv', dirs_exist_ok=True, ignore=shutil.ignore_patterns('.git'))
    (out / 'config.h').write_text(CONFIG)
    filters = (source / 'filters/user_filters.c').read_text()
    (out / 'user_filters_ios.c').write_text(registry(filters, ['vf_tigerest_vtfi']))
    (out / 'user_filters_ios_rife.c').write_text(registry(filters, ['vf_tigerest_rife', 'vf_tigerest_vtfi']))
    (out / 'user_filters_tv.c').write_text(registry(filters, ['vf_tigerest_vtfi']))
    # In its own folder: it includes its neighbours.
    (out / 'mpv/video/out/vo_tigerest.c').write_text(video_output((source / 'video/out/vo.c').read_text()))
    atmos(source, out)
    artifacts = ROOT / 'apple/DerivedData/SourcePackages/artifacts/mpvkit'
    for variant, slice_name in SLICES:
        headers = out / variant
        headers.mkdir(exist_ok=True)
        for framework, include in [('Libavutil', 'libavutil'), ('Libavcodec', 'libavcodec'), ('Libplacebo', 'libplacebo')]:
            paths = list((artifacts / framework).glob(f'*.xcframework/{slice_name}/{framework}.framework/Headers'))
            assert len(paths) == 1, (framework, slice_name, 'resolve the MPVKit package first')
            target = headers / include
            if target.is_symlink() or target.exists():
                target.unlink()
            target.symlink_to(paths[0])
    (out / 'source.json').write_text(json.dumps({'mpv': 'https://github.com/mpv-player/mpv', 'revision': REVISION,
                                                 'mpvkit': MPVKIT, 'inputs': inputs()}, indent=2) + '\n')
    print('Native filter headers and registries prepared in', out)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Run the Dolby Atmos decoder test on this Mac (ARC and manual retain-release
builds, address and undefined-behaviour sanitizers). The decoder is shared by
the desktop libmpv and the iPhone and iPad app.

Without a film only the wake-up is checked. A film with a Dolby Digital Plus
Atmos track also has every frame compared with FFmpeg's 5.1:

    python3 apple/Tests/test_native_atmos.py --film <film> [--at 600]
"""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCES = [ROOT / 'apple/Tests/atmos_decoder_test.m', ROOT / 'apple/NativeAtmos/TigerestAtmos.m']
parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument('--film', type=Path)
parser.add_argument('--at', default='0', help='seconds into the film')
options = parser.parse_args()
with tempfile.TemporaryDirectory(prefix='atmos-decoder-test-') as tmp:
    arguments = []
    if options.film:
        track, plain = Path(tmp) / 'film.eac3', Path(tmp) / 'plain.f32'
        ffmpeg = ['ffmpeg', '-v', 'error', '-nostdin', '-y']
        subprocess.run([*ffmpeg, '-ss', options.at, '-i', str(options.film), '-t', '60', '-map', '0:a:0', '-c', 'copy',
                        '-f', 'eac3', str(track)], check=True)
        subprocess.run([*ffmpeg, '-drc_scale', '0', '-i', str(track), '-af', 'pan=3c|c0=FL|c1=FR|c2=FC', '-f', 'f32le', str(plain)], check=True)
        arguments = [str(track), str(plain)]
    for arc in ('-fobjc-arc', '-fno-objc-arc'):
        binary = Path(tmp) / ('test' + arc)
        subprocess.run(['xcrun', 'clang', '-O2', '-g', arc, '-Wall', '-Wextra', '-Werror', '-Wno-unused-parameter',
                        '-fsanitize=address,undefined', '-mmacosx-version-min=26.0', '-I' + str(ROOT / 'apple/NativeAtmos'),
                        *map(str, SOURCES), '-framework', 'Foundation', '-framework', 'AVFoundation',
                        '-framework', 'AudioToolbox', '-framework', 'CoreAudio', '-framework', 'CoreMedia', '-o', str(binary)], check=True)
        env = dict(os.environ, ASAN_OPTIONS='detect_leaks=0:halt_on_error=1', UBSAN_OPTIONS='halt_on_error=1')
        subprocess.run([str(binary), *arguments], env=env, check=True, timeout=120)

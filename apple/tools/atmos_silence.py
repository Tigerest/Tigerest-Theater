#!/usr/bin/env python3
"""Write apple/NativeAtmos/TigerestAtmosSilence.h: two packets of silent Dolby Digital Plus, marked as Atmos.

The system offers its Atmos decoder only after a player has opened such a sound. The packets come from
FFmpeg's encoder (anullsrc); the mark is the extension of the dec3 box in ETSI TS 103 420. No film is needed.
"""
import argparse
import struct
import subprocess
import tempfile
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / 'NativeAtmos/TigerestAtmosSilence.h'
COMPLEXITY = 16


def silence(ffmpeg):
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / 'silence.mp4'
        subprocess.run([ffmpeg, '-v', 'error', '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=5.1:d=0.064', '-c:a', 'eac3',
                        '-b:a', '192k', '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact',
                        '-movflags', '+faststart', str(file)], check=True)
        return bytearray(file.read_bytes())


def mark(data):
    start = data.index(b'dec3') - 4
    end = start + struct.unpack('>I', data[start:start + 4])[0]
    data[end:end] = bytes([1, COMPLEXITY])
    position, limit = 0, len(data)
    for name in (b'moov', b'trak', b'mdia', b'minf', b'stbl', b'stsd', b'ec-3', b'dec3'):
        while data[position + 4:position + 8] != name:
            position += struct.unpack('>I', data[position:position + 4])[0]
            assert position < limit, name
        size = struct.unpack('>I', data[position:position + 4])[0] + 2
        data[position:position + 4] = struct.pack('>I', size)
        limit = position + size
        position += 8 + {b'stsd': 8, b'ec-3': 28}.get(name, 0)
    # The header lies in front of the sound, which has moved by two bytes.
    table = data.index(b'stco') + 8
    for entry in range(struct.unpack('>I', data[table:table + 4])[0]):
        place = table + 4 + 4 * entry
        data[place:place + 4] = struct.pack('>I', struct.unpack('>I', data[place:place + 4])[0] + 2)
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ffmpeg', default='ffmpeg')
    data = mark(silence(parser.parse_args().ffmpeg))
    rows = [', '.join(f'0x{byte:02x}' for byte in data[i:i + 20]) for i in range(0, len(data), 20)]
    OUT.write_text("// Two packets of silence in Dolby Digital Plus, made with FFmpeg's encoder and marked as Atmos in its dec3 box\n"
                   '// (ETSI TS 103 420: flag_ec3_extension_type_a, complexity index 16). apple/tools/atmos_silence.py writes this file.\n'
                   'static const unsigned char tigerest_atmos_silence[] = {\n    ' + ',\n    '.join(rows) + '\n};\n')
    print(OUT, len(data), 'bytes')


if __name__ == '__main__':
    main()

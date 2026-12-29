"""Unpack the player's libraries for the television edition from the pinned mpv-android package.

python prepare_tv_runtime.py <output folder> [--lock]: --lock writes tv/native-runtime.lock.json from the
package (whose own checksum is pinned in bootstrap.py); without it every library must match that file.
"""
import hashlib, json, pathlib, struct, sys, zipfile
from bootstrap import CACHE, ROOT, RUNTIME, TAG, download

ABIS = ('armeabi-v7a', 'arm64-v8a', 'x86')
LOCK = ROOT / 'tv/native-runtime.lock.json'

def alignment(data):
    """The load segments' alignment. 64-bit libraries need 16 KB pages; 32-bit systems all have 4 KB."""
    assert data[:4] == b'\x7fELF' and data[5] == 1, 'Expected a little-endian ELF file'
    wide = data[4] == 2
    offset = struct.unpack_from('<Q' if wide else '<I', data, 32 if wide else 28)[0]
    size, count = struct.unpack_from('<HH', data, 54 if wide else 42)
    values = [struct.unpack_from('<Q' if wide else '<I', data, offset + i * size + (48 if wide else 28))[0]
              for i in range(count) if struct.unpack_from('<I', data, offset + i * size)[0] == 1]
    least = 16384 if wide else 4096
    assert values and min(values) >= least, f'Load segments are not aligned to {least}: {values}'
    return values

def write(path, data):
    if path.exists() and path.read_bytes() == data: return
    path.parent.mkdir(parents=True, exist_ok=True); path.write_bytes(data)

def main(output, lock):
    known = {} if lock else {item['path']: item['sha256'] for item in json.loads(LOCK.read_text(encoding='utf-8'))['libraries']}
    records = []
    with zipfile.ZipFile(download('mpv.apk', RUNTIME)) as archive:
        for name in archive.namelist():
            parts = pathlib.PurePosixPath(name).parts
            if parts[0] == 'lib' and parts[1] in ABIS and name.endswith('.so'):
                data = archive.read(name); digest = hashlib.sha256(data).hexdigest()
                assert lock or known.get(name) == digest, f'{name}: not the pinned library'
                records.append({'path': name, 'sha256': digest, 'loadSegmentAlignment': alignment(data)})
                write(output / 'libs' / parts[1] / parts[-1], data)
            elif parts[0] == 'assets' and 'cacert' in name:
                write(output / name, archive.read(name))
    assert len({len([r for r in records if f'/{abi}/' in r['path']]) for abi in ABIS}) == 1 and records, 'A processor lacks libraries'
    assert (output / 'assets/cacert.pem').is_file(), 'No certificates in the package'
    if lock:
        LOCK.write_text(json.dumps({'upstream': 'https://github.com/mpv-android/mpv-android', 'tag': TAG, 'artifact': RUNTIME, 'libraries': records}, indent=2) + '\n', encoding='utf-8')
    else: assert len(records) == len(known), 'Missing library'
    print(f'Television runtime: {len(records)} libraries for {", ".join(ABIS)}')

if __name__ == '__main__': main(pathlib.Path(sys.argv[1]), '--lock' in sys.argv[2:])

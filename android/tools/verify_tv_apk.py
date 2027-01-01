"""Check the packed Android TV edition: what a television without a web page, on Android 9, will really get.

    python android/tools/verify_tv_apk.py <file.apk>
Needs TIGEREST_ANDROID_DEPS (aapt2 of the pinned SDK). Writes <file>.verification.json beside the package.
"""
import hashlib, json, os, pathlib, re, struct, subprocess, sys, zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
ABIS = {'armeabi-v7a', 'arm64-v8a'}
NOT_HERE = ('Qt', 'OpenSSL')  # The phone's pages; this edition has neither.

def segment_alignment(data):
    """The smallest alignment of the parts the system maps; 64-bit systems may ask for 16 KB pages."""
    wide = data[4] == 2; assert data[:4] == b'\x7fELF' and data[5] == 1
    at, size, count = (struct.unpack_from('<Q', data, 32)[0], *struct.unpack_from('<HH', data, 54)) if wide else (struct.unpack_from('<I', data, 28)[0], *struct.unpack_from('<HH', data, 42))
    return min(struct.unpack_from('<Q', data, at + i * size + 48)[0] if wide else struct.unpack_from('<I', data, at + i * size + 28)[0] for i in range(count) if struct.unpack_from('<I', data, at + i * size)[0] == 1)

def verify(path):
    path = pathlib.Path(path)
    locked = {r['path']: r['sha256'] for r in json.loads((ROOT / 'tv/native-runtime.lock.json').read_text())['libraries']}
    wanted = {name: value for name, value in locked.items() if name.split('/')[1] in ABIS}
    entries = []
    with zipfile.ZipFile(path) as archive:
        names = set(archive.namelist())
        for text in json.loads(archive.read('assets/licenses/provenance.json')):
            if text['path'].startswith(NOT_HERE): continue
            assert hashlib.sha256(archive.read('assets/licenses/' + text['path'])).hexdigest() == text['sha256'], f"Licence text changed: {text['path']}"
        assert archive.read('assets/shared/settings_description.json') == (ROOT.parent / 'resources/settings/settings_description.json').read_bytes()
        tables = 'assets/shared/librarySearchData.js'  # the title search reads its characters from it; no script is run
        assert tables in names, 'No tables for the title search'
        assert not [n for n in names if n.endswith(('.js', '.html')) and n != tables], 'The television edition has no web page'
        assert not [n for n in names if n.startswith(tuple('assets/licenses/' + x for x in NOT_HERE))] and b'Qt 6' not in archive.read('assets/licenses/NOTICE.txt')
        assert 'assets/cacert.pem' in names, 'No certificates for the player'
        for item in archive.infolist():
            if not item.filename.startswith('lib/'): continue
            data = archive.read(item); digest = hashlib.sha256(data).hexdigest()
            assert digest == wanted.get(item.filename), f'{item.filename}: not the pinned library'
            alignment = segment_alignment(data); assert alignment >= (16384 if 'arm64' in item.filename else 4096), f'{item.filename}: {alignment}'
            entries.append({'path': item.filename, 'packed': item.compress_size, 'loadSegmentAlignment': alignment, 'sha256': digest})
    assert {e['path'] for e in entries} == set(wanted), 'Missing or duplicate native library'
    aapt = pathlib.Path(os.environ['TIGEREST_ANDROID_DEPS']) / 'sdk/build-tools/36.0.0/aapt2.exe'
    badging = subprocess.run([str(aapt), 'dump', 'badging', str(path)], capture_output=True, check=True).stdout.decode('utf-8')
    package = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging)
    assert package[1] == 'top.tigerest.theater.tv' and re.fullmatch(r'\d+\.\d+\.\d+', package[3]) and int(package[2]) % 100 == 99, package[0]
    assert re.search(r"(?:minSdkVersion|sdkVersion):'28'", badging), 'The floor is Android 9'
    assert 'leanback-launchable-activity' in badging and "uses-feature-not-required: name='android.hardware.touchscreen'" in badging
    assert 'application-debuggable' not in badging, 'A debug build'
    assert re.search(r"banner='[^']+'", badging), 'No banner for the home screen of the television'
    report = {'apk': path.name, 'version': package[3], 'versionCode': int(package[2]), 'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'size': path.stat().st_size, 'libraries': entries}
    path.with_suffix('.verification.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps({k: v for k, v in report.items() if k != 'libraries'}, indent=2))

if __name__ == '__main__': verify(sys.argv[1])

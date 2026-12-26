"""Check the actual packaged native binaries and licence texts, not just inputs."""
import hashlib, json, pathlib, sys, zipfile
from bootstrap import elf_alignment

def verify(path):
    path = pathlib.Path(path)
    entries = []
    locked = {record['path']:record['sha256'] for record in json.loads((pathlib.Path(__file__).resolve().parents[1]/'native-runtime.lock.json').read_text())['libraries']}
    root = pathlib.Path(__file__).resolve().parents[1]
    qt = json.loads((root / "quick-runtime.lock.json").read_text())
    app = json.loads((root / "build/quick-runtime/compiled.json").read_text())
    assert set(app) == {f"libs/{abi}/libtigerestquick_{abi}.so" for abi in ("arm64-v8a", "x86_64")}
    for name, value in {**qt, **app}.items():
        if name.endswith(".so"):
            key = name.replace("libs/", "lib/", 1)
            assert key not in locked, f"Duplicate runtime: {key}"
            locked[key] = value
    with zipfile.ZipFile(path) as archive:
        assert archive.getinfo("assets/android_rcc_bundle.rcc").compress_type == zipfile.ZIP_STORED
        for script in ["mobilePages", "nativePages", "homeGallery", "homeModel", "wallModel", "workModel", "jellyfinPages"]:
            assert archive.read(f"assets/shared/{script}.js") == (root.parent / "native" / f"{script}.js").read_bytes()
        for text in json.loads(archive.read("assets/licenses/provenance.json")):
            assert hashlib.sha256(archive.read("assets/licenses/" + text["path"])).hexdigest() == text["sha256"], f"Licence text changed: {text['path']}"
        for item in archive.infolist():
            if not item.filename.startswith('lib/') or not item.filename.endswith('.so'): continue
            # The system unpacks them (useLegacyPackaging), so their place in the ZIP does not matter. Their segments do.
            assert item.compress_type == zipfile.ZIP_DEFLATED, f'{item.filename}: native library not compressed'
            data = archive.read(item)
            assert hashlib.sha256(data).hexdigest() == locked.get(item.filename), f'{item.filename}: binary differs from pinned upstream runtime'
            entries.append({'path':item.filename,'packed':item.compress_size,'loadSegmentAlignment':elf_alignment(data),'sha256':hashlib.sha256(data).hexdigest()})
    assert len(entries) == len(locked) and {item['path'] for item in entries} == set(locked), 'Missing or duplicate native library'
    report = {'apk':path.name,'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'size':path.stat().st_size,'libraries':entries,'native16KBAlignment':True}
    path.with_suffix('.verification.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps({key:value for key,value in report.items() if key!='libraries'},indent=2))

if __name__ == '__main__': verify(sys.argv[1])

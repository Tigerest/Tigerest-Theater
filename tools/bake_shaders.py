"""Bakes the shaders of the native pages.

    python tools/bake_shaders.py [--qsb path/to/qsb] [--fxc path/to/fxc.exe] [--check]

src/ui/native/shaders/*.vert|frag -> resources/shaders/*.qsb, with the hashes of both in
src/ui/native/shaders/baked.json. The baked files are committed: none of the build machines has qsb
(Qt's module qtshadertools). Any qsb of 6.4 or later will do; --qsbversion 64 keeps the files readable
for Qt 6.9. GLSL 130 is for OpenGL 3.0 and 3.1, all that some drivers and virtual machines have. -c needs fxc.exe (Windows SDK): without finished bytecode the first frame of the wall
compiles HLSL for 30 to 40 ms. --check only compares the hashes, as tests/test_native_kit does.
"""
import argparse
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / 'src/ui/native/shaders'
BAKED = ROOT / 'resources/shaders'
LIST = SOURCES / 'baked.json'


def digest(path):
    # Line ends do not count: a checkout may turn them round.
    data = path.read_bytes()
    return hashlib.sha256(data if path.suffix == '.qsb' else data.replace(b'\r\n', b'\n')).hexdigest()


def sources():
    return sorted(p for p in SOURCES.iterdir() if p.suffix in ('.vert', '.frag'))


def state():
    return {p.name: {'source': digest(p), 'baked': digest(BAKED / (p.name + '.qsb'))} for p in sources()}


def main():
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument('--qsb', default=os.environ.get('QSB') or shutil.which('qsb'))
    args.add_argument('--fxc', default=shutil.which('fxc'))
    args.add_argument('--check', action='store_true')
    args = args.parse_args()
    if args.check:
        same = json.loads(LIST.read_text(encoding='utf-8')) == state()
        print('the baked shaders are up to date' if same else 'the shaders have to be baked again')
        return 0 if same else 1
    if not args.qsb or not args.fxc:
        sys.exit('qsb and fxc are needed: --qsb, --fxc')
    path = os.pathsep.join([str(pathlib.Path(args.fxc).parent), str(pathlib.Path(args.qsb).parent), os.environ['PATH']])
    BAKED.mkdir(parents=True, exist_ok=True)
    for source in sources():
        batch = ['-b'] if source.suffix == '.vert' else []
        subprocess.run([args.qsb, *batch, '-c', '--qsbversion', '64', '--glsl', '300 es,130,150', '--hlsl', '50', '--msl', '12',
                        '-o', str(BAKED / (source.name + '.qsb')), str(source)], check=True, env={**os.environ, 'PATH': path})
    LIST.write_text(json.dumps(state(), indent=2) + '\n', encoding='utf-8', newline='\n')
    print(f'{len(sources())} shaders baked')
    return 0


if __name__ == '__main__':
    sys.exit(main())

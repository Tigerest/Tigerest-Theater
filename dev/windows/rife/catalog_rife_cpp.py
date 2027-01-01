"""Make the catalog entry of a rife.cpp release: python catalog_rife_cpp.py ARCHIVE VERSION COMMIT MIN_APP MAX_APP.

ARCHIVE is rife.cpp-VERSION-mpv-windows-x64.zip from the project's release page,
used as published. The entry pins the archive and every file in it; the player
makes the installed extension.json from the same entry (RifeExtensionArchive.cpp).
"""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

ABI = 'windows-rife-cpp-vapoursynth-v1'
IDENTITY = ('id', 'version', 'platform', 'architecture', 'abi', 'runtimeId', 'minAppVersion',
            'maxAppVersion', 'sourceSha', 'gpuArchitecture')


def manifest(item):
    """The bytes of extension.json, as Qt writes them: sorted keys, no spaces."""
    value = {'schemaVersion': 1, 'files': item['files'], **{key: item[key] for key in IDENTITY}}
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')


def entry(archive, version, commit, min_app, max_app):
    archive = Path(archive)
    with zipfile.ZipFile(archive) as source:
        files = [{'path': info.filename, 'size': info.file_size, 'sha256': hashlib.sha256(source.read(info)).hexdigest()}
                 for info in source.infolist() if not info.is_dir()]
    item = {'id': 'rife-cpp', 'version': version, 'platform': 'windows', 'architecture': 'x64', 'abi': ABI,
            'runtimeId': f'rife-cpp-{version}', 'sourceSha': commit, 'minAppVersion': min_app,
            'maxAppVersion': max_app, 'gpuArchitecture': 'full', 'files': files}
    header = manifest(item)
    data = archive.read_bytes()
    return dict(item, downloadSize=len(data), unpackedSize=len(header) + sum(file['size'] for file in files),
                fileCount=len(files) + 1, sha256=hashlib.sha256(data).hexdigest(),
                manifestSha256=hashlib.sha256(header).hexdigest(),
                siteUrl=f'https://rifecpp.playeriv65.com/files/v{version}/{archive.name}',
                url=f'https://github.com/playeriv65/rife.cpp/releases/download/v{version}/{archive.name}')


if __name__ == '__main__':
    print(json.dumps(entry(*sys.argv[1:]), ensure_ascii=False, indent=2))

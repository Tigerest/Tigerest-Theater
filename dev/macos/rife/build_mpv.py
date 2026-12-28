#!/usr/bin/env python3
"""Build the pinned libmpv with EOF-aware VS, safe CoreAudio hotplug, the
Apple-native interpolation filter (apple/NativeInterpolation), Dolby Atmos with
the system's decoder (apple/NativeAtmos) and a Cocoa window that never waits
forever for a fullscreen transition."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tarfile
from vapoursynth_runtime import inspect_runtime

VERSION='0.41.0'
SHA256='ee21092a5ee427353392360929dc64645c54479aefdb5babc5cfbb5fad626209'
HERE=Path(__file__).resolve().parent
NATIVE_INTERPOLATION=HERE.parents[2]/'apple/NativeInterpolation'
NATIVE_ATMOS=HERE.parents[2]/'apple/NativeAtmos'

def setup_meson(meson,out,source,arguments,env):
    # Meson ignores changed PKG_CONFIG_PATH on reconfigure and caches found
    # dependencies. Apply the ordered search paths as an option and rediscover
    # dependencies, including when reusing a build created with Homebrew R80.
    pkg_paths=[Path(p).as_posix() for p in env.get('PKG_CONFIG_PATH','').split(os.pathsep) if p]
    subprocess.run([meson,'setup',*(['--reconfigure','--clearcache'] if (out/'build.ninja').exists() else []),
                    str(out),str(source),*arguments,'-Dpkg_config_path='+json.dumps(pkg_paths)],env=env,check=True)

def build(destination,meson,runtime_python=None):
    destination=destination.resolve();destination.mkdir(parents=True,exist_ok=True)
    archive=destination/f'mpv-v{VERSION}.tar.gz'
    if not archive.exists():
        subprocess.run(['curl','--fail','--location','--retry','3','--output',str(archive),
                        f'https://codeload.github.com/mpv-player/mpv/tar.gz/refs/tags/v{VERSION}'],check=True)
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=SHA256:raise RuntimeError('mpv source hash mismatch')
    source=destination/f'mpv-{VERSION}'
    marker=source/'.tigerest-patches.json'
    patches=[HERE/'mpv-vapoursynth79.patch',HERE/'mpv-eof-aware.patch',
             HERE/'mpv-coreaudio-hotplug.patch',HERE/'mpv-tigerest-vtfi.patch',
             HERE/'mpv-mac-fullscreen-wait.patch',HERE/'mpv-tigerest-atmos.patch']
    # The Apple-native interpolation filter and the Atmos decoder are shared with
    # the iOS and tvOS apps; their sources are copied in, not duplicated in a patch.
    copies={NATIVE_INTERPOLATION/name:'video/filter' for name in
            ('vf_tigerest_vtfi.c','TigerestVTInterpolator.m','TigerestVTInterpolator.h','TigerestVTPace.h')}
    copies.update({NATIVE_ATMOS/name:'audio/decode' for name in
                   ('TigerestAtmos.m','TigerestAtmos.h','TigerestAtmosSilence.h')})
    hashes={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [*patches,*copies]}
    if not source.exists():
        with tarfile.open(archive) as tar:tar.extractall(destination,filter='data')
        for patch in patches:
            subprocess.run(['patch','-p1','-i',str(patch)],cwd=source,check=True)
        for file,folder in copies.items():
            shutil.copyfile(file,source/folder/file.name)
        marker.write_text(json.dumps(hashes,indent=2)+'\n')
    elif not marker.exists() or json.loads(marker.read_text())!=hashes:
        raise RuntimeError('Existing mpv source lacks this patch provenance; choose a fresh build directory')
    out=destination/'mpv-build'
    architecture='arm64' if platform.machine()=='arm64' else 'x86_64'
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    arguments=['-Dbuildtype=release','-Dlibmpv=true','-Djavascript=enabled','-Dlua=luajit',
        '-Dlibarchive=enabled','-Duchardet=enabled','-Dvulkan=enabled','-Dvapoursynth=enabled',
        '-Dmanpage-build=disabled',f'-Dswift-flags=-target {architecture}-apple-macos26.0',
        '-Dc_args=-mmacosx-version-min=26.0','-Dc_link_args=-mmacosx-version-min=26.0',
        '-Dobjc_args=-mmacosx-version-min=26.0','-Dobjc_link_args=-mmacosx-version-min=26.0']
    env=dict(os.environ,MACOSX_DEPLOYMENT_TARGET='26.0',SDKROOT=sdk)
    brew=Path(subprocess.check_output(['brew','--prefix'],text=True).strip())
    pkg_paths=[str(brew/'opt'/name/'lib/pkgconfig') for name in ('libarchive','luajit','vapoursynth','libplacebo')]
    runtime = inspect_runtime(runtime_python) if runtime_python else None
    if runtime:
        pkg_paths.insert(0,runtime['pkgconfig'])
    env['PKG_CONFIG_PATH']=os.pathsep.join(pkg_paths+[env.get('PKG_CONFIG_PATH','')])
    setup_meson(meson,out,source,arguments,env)
    subprocess.run([meson,'compile','-C',str(out),'-j',str(min(os.cpu_count() or 4,8))],env=env,check=True)
    (destination/'mpv-provenance.json').write_text(json.dumps({
        'version':VERSION,'archive_sha256':SHA256,'patches':hashes,'deployment_target':'26.0',
        'architecture':architecture,'vapoursynthVersion':runtime['vapoursynthVersion'] if runtime else None,
        'vapoursynthPkgConfig':runtime['pkgconfig'] if runtime else None},indent=2)+'\n')
    return out/'libmpv.dylib'

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--meson',default=shutil.which('meson'))
    parser.add_argument('--vapoursynth-python',type=Path)
    args=parser.parse_args()
    if not args.meson:parser.error('Install Meson 1.9.2 in the build environment')
    print(build(args.output,args.meson,args.vapoursynth_python))

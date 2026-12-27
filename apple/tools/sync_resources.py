#!/usr/bin/env python3
"""Build the iPad payload only from version-controlled application assets."""
import argparse, hashlib, json, shutil, subprocess, re
from pathlib import Path
from quality_resources import sync_quality
ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = 'serverKind liveMotion mpvVideoPlayer mpvAudioPlayer inputPlugin sessionNavigationPlugin communityClient communityBridge communitySession communityAvatar communityPublicClient communityAccount communityMessages communityPlugin watchTogetherClient watchTogetherSync watchTogether jellyfinPlugin connectivityHelper serverHistory nativeshell offline homeData homeGallery homeBackdrop homeTransitions homeMotion detailPage onboardingTour librarySearchData librarySearch animeIndex animeWall nativePages homeModel wallModel workModel jellyfinPages embySettings embycompat serverSkinFilter webAppearance updatePlugin'.split()
def source_revision(root):
    # An unpacked source snapshot can itself sit inside an unrelated checkout.
    # Never label its app with the enclosing repository's commit.
    if (root / ".git").exists():
        return subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
    marker = root / "SOURCE_REVISION"
    if marker.is_file():
        revision = marker.read_text(encoding="ascii").strip()
        if re.fullmatch("[0-9a-f]{40}", revision):
            return revision
    raise ValueError("Expected a Git checkout or an exported source tree with SOURCE_REVISION")


def sync(output):
    output.mkdir(parents=True, exist_ok=True)
    files = [ROOT/'native'/f'{name}.js' for name in SCRIPTS]
    # WebHost loads the transport before ipadBridge.js builds the shared API.
    files += [ROOT/'native/mobilePages.js', ROOT/'native/logo.png']   # the logo of the server page
    files += sorted((ROOT/'native').glob('*.css'))
    files += sorted((ROOT/'native'/'home-art').rglob('*'))
    files += list((ROOT/'apple'/'Resources').glob('*'))
    files += [ROOT/'resources/settings/settings_description.json']
    # Phone-width header and safe-area handling shared with Android; WebHost adds it on iPhone only.
    files += [ROOT/'android/app/src/main/assets'/name for name in ('androidResponsive.js','androidResponsive.css')]
    manifest = {'revision':source_revision(ROOT),'scripts':[f'{x}.js' for x in SCRIPTS], 'files':{}}
    for source in files:
        if not source.is_file(): continue
        relative = source.relative_to(ROOT/'native') if source.is_relative_to(ROOT/'native') else Path(source.name)
        target=output/relative
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(source,target)
        manifest['files'][relative.as_posix()]=hashlib.sha256(source.read_bytes()).hexdigest()
    # Qt is linked into the app: its notice, and the licence texts the Android package carries, too.
    licenses = [*sorted((ROOT/'apple/Resources/Licenses').glob('*.txt')),
                *(ROOT/'android/app/src/main/assets/licenses'/name for name in ('GPLv3.txt','LGPLv3.txt','Qt-third-party.txt'))]
    for source in licenses:
        target=output/'licenses'/source.name;target.parent.mkdir(exist_ok=True);shutil.copyfile(source,target)
        manifest['files']['licenses/'+source.name]=hashlib.sha256(source.read_bytes()).hexdigest()
    defaults=(ROOT/'native/find-webclient.js').read_text(encoding='utf-8')
    remote=re.search(r"const DEFAULT_REMOTE_SERVER = '([^']+)'",defaults).group(1)
    local_ip=re.search(r"const DEFAULT_LOCAL_SERVER_IP = '([^']+)'",defaults).group(1)
    port=re.search(r'DEFAULT_LOCAL_SERVER_IP}:(\d+)/',defaults).group(1)
    presets={'remote':remote,'local':f'http://{local_ip}:{port}/','localIP':local_ip}
    (output/'server_defaults.json').write_text(json.dumps(presets,indent=2)+'\n')
    manifest['files']['server_defaults.json']=hashlib.sha256((output/'server_defaults.json').read_bytes()).hexdigest()
    sync_quality(ROOT,output,manifest)
    (output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--output',type=Path,default=ROOT/'apple/Generated/Web');args=parser.parse_args();sync(args.output)

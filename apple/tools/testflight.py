#!/usr/bin/env python3
"""Archive the TestFlight variant and export it for, or upload it to, App Store Connect.

Run it from the release commit once the GitHub release is out:

    python3 apple/tools/testflight.py --upload

It builds iPhone / iPad and Apple TV from the same commit with
TIGEREST_DISTRIBUTION=testflight and a build number of <version>.<UTC date>.<time>,
after checking the hosts the apps name (testflight_hosts.py). A platform this commit
has already uploaded is skipped, so the command can be repeated.

Needs a paid Apple Developer Program team. Without --upload the signed IPA is only
exported locally; with --upload xcodebuild sends it to App Store Connect using the
account signed in to Xcode, or an App Store Connect API key when one is given.
"""
import argparse, datetime, json, os, plistlib, re, subprocess, sys
from pathlib import Path

# xcode-select may point at the Command Line Tools, which cannot archive.
if 'DEVELOPER_DIR' not in os.environ and Path('/Applications/Xcode.app/Contents/Developer').is_dir():
    os.environ['DEVELOPER_DIR'] = '/Applications/Xcode.app/Contents/Developer'

import generate_project, generate_tv_project, testflight_hosts

ROOT = generate_project.ROOT
PLATFORMS = {
    'ios': ('iPhone / iPad', 'TigerestTheater.xcodeproj', 'TigerestTheater', 'Config/Info.plist', 'generic/platform=iOS', generate_project.generate),
    'tvos': ('Apple TV', 'TigerestTV.xcodeproj', 'TigerestTV', 'Config/TVInfo.plist', 'generic/platform=tvOS', generate_tv_project.generate),
}
OUTPUT = ROOT/'DerivedDataTestFlight'
# What each platform last sent, so a repeated run of the same commit uploads nothing twice.
RECORD = OUTPUT/'uploads.json'


def arguments():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--platform', choices=[*PLATFORMS, 'all'], default='all')
    parser.add_argument('--team', help='Developer Program team ID (default: DEVELOPMENT_TEAM in apple/Local.xcconfig)')
    # iPhone/iPad and Apple TV share one App Store record, so both upload under one bundle
    # identifier. GitHub IPAs keep top.tigerest.theater.universal / .tv and can stay installed beside it.
    parser.add_argument('--bundle-id', default='top.tigerest.theater', help='bundle identifier registered in App Store Connect (default: %(default)s)')
    parser.add_argument('--upload', action='store_true', help='upload to App Store Connect instead of exporting an IPA')
    parser.add_argument('--force', action='store_true', help='upload even if this commit was already uploaded for the platform')
    parser.add_argument('--api-key-path', help='App Store Connect API key (.p8); default is the Xcode account')
    parser.add_argument('--api-key-id')
    parser.add_argument('--api-issuer')
    args = parser.parse_args()
    if bool(args.api_key_path) != bool(args.api_key_id) or bool(args.api_key_id) != bool(args.api_issuer):
        parser.error('--api-key-path, --api-key-id and --api-issuer go together')
    return args


def run(command, log, failure):
    """Run xcodebuild with its output in a log file; on failure show the end of it."""
    with log.open('w') as output:
        code = subprocess.call(command, stdout=output, stderr=subprocess.STDOUT)
    if code != 0:
        print(*log.read_text(errors='replace').splitlines()[-40:], sep='\n', file=sys.stderr)
        raise SystemExit(f'{failure}\n完整输出：{log}')


def git(*command):
    return subprocess.check_output(['git', *command], cwd=ROOT, text=True).strip()


def record():
    return json.loads(RECORD.read_text()) if RECORD.exists() else {}


def main():
    args = arguments()
    xcode = subprocess.check_output(['xcodebuild', '-version'], text=True)
    if not xcode.startswith('Xcode 27.'):
        raise SystemExit('请将 DEVELOPER_DIR 指向 Xcode 27')
    # App Store Connect rejects uploads from beta Xcode builds (build versions such as
    # 27B5028f end in a letter); released and RC builds (27A242) do not.
    if re.search(r'Build version \w+[a-z]\s*$', xcode):
        raise SystemExit('App Store Connect 不接受 beta 版 Xcode 编译的上传：请将 DEVELOPER_DIR 指向正式版或 RC 版 Xcode 27')
    team = args.team or (re.search(r'^DEVELOPMENT_TEAM\s*=\s*(\w+)', (ROOT/'Local.xcconfig').read_text(), re.M) or [None, None])[1]
    if not team:
        raise SystemExit('缺少开发者团队 ID：传入 --team，或写入 apple/Local.xcconfig')

    chosen = list(PLATFORMS) if args.platform == 'all' else [args.platform]
    for platform in chosen:
        PLATFORMS[platform][5]()
    # The generators have just refreshed the projects and the web payload from this checkout.
    changed = git('status', '--porcelain', '--untracked-files=no')
    if changed:
        message = '有未提交的改动，上传的包对不上任何提交：\n' + changed
        if args.upload:
            raise SystemExit(message)
        print(message, file=sys.stderr)
    problems, _ = testflight_hosts.check()
    if problems:
        raise SystemExit('上架版域名检查未通过，没有打包：\n  ' + '\n  '.join(problems) +
                         f'\n先由项目所有者决定上架版是否访问这些域名，再写入 {testflight_hosts.ALLOWLIST.relative_to(ROOT.parent)}。')

    versions = {platform: plistlib.loads((ROOT/PLATFORMS[platform][3]).read_bytes())['CFBundleShortVersionString'] for platform in chosen}
    version = versions[chosen[0]]
    if len(set(versions.values())) != 1:
        raise SystemExit(f'两个平台的版本号不一致：{versions}')
    # App Store Connect takes three numbers. A fix release such as 3.3.2.1 keeps 3.3.2
    # here and names itself in TigerestVersion; its later build number tells it apart.
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise SystemExit(f'CFBundleShortVersionString 是 {version}：App Store 只接受三段版本号，修复版的完整版本号写在 TigerestVersion 里')
    commit = git('rev-parse', 'HEAD')
    # Every upload needs a build number above the previous one for the same version.
    now = datetime.datetime.now(datetime.timezone.utc)
    build = f"{version.replace('.', '')}.{now:%Y%m%d}.{now:%H%M}"

    failed = []
    for platform in chosen:
        title, project, scheme, _, destination, _ = PLATFORMS[platform]
        sent = record().get(platform, {})
        if args.upload and not args.force and sent.get('commit') == commit:
            print(f"{title}：这个提交已在 {sent['uploaded']} 上传为 {sent['version']} ({sent['build']})，跳过。要再传一次加 --force。")
            continue
        output = OUTPUT/'Archives'/f'{platform}-{build}'
        output.mkdir(parents=True, exist_ok=True)
        archive = output/f'{scheme}.xcarchive'
        print(f'{title}：归档 {version} ({build})…', flush=True)
        run(['xcodebuild', '-project', str(ROOT/project), '-scheme', scheme, '-configuration', 'Release',
             '-destination', destination, '-derivedDataPath', str(OUTPUT), '-archivePath', str(archive),
             '-allowProvisioningUpdates', 'TIGEREST_DISTRIBUTION=testflight', f'TIGEREST_BUILD_NUMBER={build}',
             f'DEVELOPMENT_TEAM={team}', 'CODE_SIGN_STYLE=Automatic', f'PRODUCT_BUNDLE_IDENTIFIER={args.bundle_id}', 'archive'],
            output/'archive.log', f'{title}：Archive 失败。')
        # What was archived is what gets uploaded: check the variant before it leaves this Mac.
        info = plistlib.loads((archive/'Products/Applications'/f'{scheme}.app/Info.plist').read_bytes())
        expected = {'CFBundleShortVersionString': version, 'CFBundleVersion': build, 'TigerestDistribution': 'testflight', 'CFBundleIdentifier': args.bundle_id}
        wrong = {key: info.get(key) for key, value in expected.items() if info.get(key) != value}
        if wrong:
            raise SystemExit(f'{title}：归档出的包不是预期的上架版，没有上传：{wrong}（应为 {expected}）')

        options = output/'ExportOptions.plist'
        options.write_bytes(plistlib.dumps({'method': 'app-store-connect', 'teamID': team, 'signingStyle': 'automatic',
                                            'destination': 'upload' if args.upload else 'export',
                                            'uploadSymbols': True, 'manageAppVersionAndBuildNumber': False}))
        authentication = ['-authenticationKeyPath', args.api_key_path, '-authenticationKeyID', args.api_key_id,
                          '-authenticationKeyIssuerID', args.api_issuer] if args.api_key_path else []
        export = ['xcodebuild', '-exportArchive', '-archivePath', str(archive), '-exportPath', str(output/'export'),
                  '-exportOptionsPlist', str(options), '-allowProvisioningUpdates']
        print(f"{title}：{'上传' if args.upload else '导出'}…", flush=True)
        try:
            run(export + authentication, output/'export.log',
                f'{title}：Archive 已生成（{archive}），但{"上传" if args.upload else "导出"}失败。'
                f'网络超时等临时错误可只重跑这一步：{" ".join(export)}。'
                '免费的个人团队没有分发证书，需要已开通 Apple Developer Program 的团队。')
        except SystemExit as error:
            # The other platform is a separate upload: try it, then report this one.
            print(error, file=sys.stderr)
            failed.append(title)
            continue
        if args.upload:
            sent = {**record(), platform: {'version': version, 'build': build, 'commit': commit, 'uploaded': f'{now:%Y-%m-%d %H:%M} UTC'}}
            RECORD.write_text(json.dumps(sent, indent=2, ensure_ascii=False) + '\n')
            print(f'{title}：{version} ({build}) 已上传到 App Store Connect，处理完成后会出现在 TestFlight。')
        else:
            print(f'{title}：{version} ({build}) 已导出：{output/"export"}')
    if failed:
        raise SystemExit('未完成：' + '、'.join(failed))


if __name__ == '__main__':
    main()

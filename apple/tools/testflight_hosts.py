#!/usr/bin/env python3
"""List the hosts the iPhone / iPad and Apple TV apps name, against Config/testflight-hosts.json.

The TestFlight variant keeps to the project's own services and the servers the user
configures. A host that appears in the code or the web payload without an entry in
that file stops an upload until the owner has decided what the variant does with it.

It reads URL literals (http, https, ws, wss). A host assembled at run time, or one
that only a configured server hands back, is not seen: this is a tripwire for new
code, not a proof of what the app can reach. Run generate_project.py and
generate_tv_project.py first so Generated/ holds the current web payload.
"""
import ipaddress, json, os, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALLOWLIST = ROOT/'Config/testflight-hosts.json'
# What is compiled into or bundled with either app. Tests are left out.
SOURCES = ['App', 'TV', 'Core/Sources', 'Resources', 'Config', 'NativeRIFE', 'NativeInterpolation',
           'NativeAtmos', 'NativePictureInPicture', 'Generated/Web', 'Generated/TV/Web',
           # The pages that Qt draws on iPhone and iPad (since 3.5.0), built into TigerestPages.framework.
           'NativePages', '../mobile', '../src/ui/native']
# Licence texts, certificate bundles, shader comments and READMEs name hosts no code requests.
CODE = {'.qml', '.cpp', '.swift', '.m', '.mm', '.c', '.h', '.js', '.json', '.html', '.css', '.plist', '.xcprivacy'}
URL = re.compile(r'\b(?:https?|wss?)://([A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?)')
USES = {'own', 'blocked', 'link'}
GATE = 'Distribution.testFlight'


def outside(host):
    """Whether a host is a public name or address: LAN and loopback addresses and
    one-word placeholders (http://fixture) are nobody else's service."""
    try:
        address = ipaddress.ip_address(host)
        return not (address.is_private or address.is_loopback or address.is_link_local)
    except ValueError:
        return '.' in host


def scan(root=ROOT):
    """{host: [(path relative to apple/, line number)]} for every outside host."""
    found = {}
    for name in SOURCES:
        for path in sorted((root/name).rglob('*')):
            if path.suffix.lower() not in CODE or not path.is_file() or path == ALLOWLIST or 'tests' in path.relative_to(root/name).parts:
                continue
            for number, line in enumerate(path.read_text(errors='replace').splitlines(), 1):
                for match in URL.finditer(line):
                    host = match.group(1).lower()
                    if outside(host):
                        found.setdefault(host, []).append((Path(os.path.relpath(path, root)).as_posix(), number))
    return found


def check(root=ROOT):
    """Problems as lines of text; an empty list lets the upload go on."""
    hosts = json.loads(ALLOWLIST.read_text())['hosts']
    problems = [f'{host}: use 必须是 {", ".join(sorted(USES))} 之一' for host, entry in hosts.items() if entry.get('use') not in USES]
    found = scan(root)
    for host, places in sorted(found.items()):
        where = '、'.join(f'{path}:{line}' for path, line in places[:3]) + (' 等' if len(places) > 3 else '')
        if host not in hosts:
            problems.append(f'{host}: 不在白名单里（{where}）')
        elif hosts[host].get('use') == 'blocked':
            # A request to a blocked host needs the variant's switch in the same file.
            for path in sorted({path for path, _ in places}):
                if GATE not in (root/path).read_text(errors='replace'):
                    problems.append(f'{host}: 上架版应屏蔽，但 {path} 里没有 {GATE} 判断')
    return problems, found


def main():
    problems, found = check()
    hosts = json.loads(ALLOWLIST.read_text())['hosts']
    for host in sorted(found):
        entry = hosts.get(host, {})
        print(f"{entry.get('use', '未登记'):8} {host:28} {entry.get('note', '')}")
    for host in sorted(set(hosts) - set(found)):
        print(f"{'(未出现)':8} {host:28} 白名单里有，代码里已经没有")
    if problems:
        print('\n上架版域名检查未通过：', *problems, sep='\n  ', file=sys.stderr)
        print(f'\n先由项目所有者决定上架版是否访问这些域名，再写入 {ALLOWLIST.relative_to(ROOT.parent)}。', file=sys.stderr)
        return 2
    print(f'\n{len(found)} 个域名都已登记。')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())

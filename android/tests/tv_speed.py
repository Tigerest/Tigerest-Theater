"""How much processor time a page of the television client costs, and what that means for four Cortex-A53.

python tv_speed.py <serial> <server url> [--ratio 16]
Needs the "measure" build (gradle :tv:assembleMeasure) and tests/tv_server.py --recordings 1456. An emulator on a fast PC cannot show how
fluent a slow box is: slowed down as a whole it only stutters in its own rhythm. So this counts what does not depend on
that: the milliseconds the main thread works for each frame, times --ratio (one core of this PC against one A53 at about
1.5 GHz: some 16 in public integer benchmarks). The drawing thread is reported too, but the emulator hands its commands to
the PC through a pipe, so its number is an upper bound. Decoding pictures runs beside them on the other cores.
"""
import argparse, re, time
from tv import APP, KEYS, Tv

def threads(tv):
    pid = tv.shell(f'pidof {APP}').split()[0]
    out = tv.shell(f'cd /proc/{pid}/task; for t in *; do echo "$t|$(cat $t/comm)|$(cat $t/schedstat)"; done')
    result = {}
    for line in out.splitlines():
        parts = line.strip().split('|')
        if len(parts) == 3 and parts[2]:
            name = 'main' if parts[0] == pid else re.sub(r'[-_ ]?\d+$', '', parts[1]); result[name] = result.get(name, 0) + int(parts[2].split()[0]) / 1e6
    return result
def frames(tv):
    """(work of the main thread, of the drawing thread) in ms for each frame of the last run."""
    rows = []
    for block in tv.shell(f'dumpsys gfxinfo {APP} framestats').split('---PROFILEDATA---')[1::2]:
        lines = [l.strip().rstrip(',').split(',') for l in block.strip().splitlines()]; names = lines[0]
        for values in lines[1:]:
            row = dict(zip(names, map(int, values)))
            if row['Flags'] == 0: rows.append(((row['SyncQueued'] - row['HandleInputStart']) / 1e6, (row['SwapBuffers'] - row['SyncStart']) / 1e6))
    return rows
def share(values, part): return sorted(values)[min(len(values) - 1, int(len(values) * part))] if values else 0.0
def run(tv, name, keys, ratio, watch=0):
    """[keys] one after another without a pause, as a held key: the hardest thing a remote can do."""
    tv.shell(f'dumpsys gfxinfo {APP} reset > /dev/null'); before = threads(tv); start = time.time()
    if keys: tv.shell('input keyevent ' + ' '.join(str(KEYS[k]) for k in keys))
    time.sleep(watch or .4)
    after = threads(tv); seconds = time.time() - start; rows = frames(tv); ui = [r[0] for r in rows]; draw = [r[1] for r in rows]
    cost = {k: after[k] - before.get(k, 0) for k in after}; count = max(1, len(rows)); others = sum(v for k, v in cost.items() if k not in ('main', 'RenderThread'))
    late = sum(1 for u in ui if u * ratio > 1000 / 60 * 2)
    print(f'{name:<26} {len(rows):>4} frames in {seconds:4.1f} s | main per frame: middle {share(ui, .5):.2f}, 90 % {share(ui, .9):.2f}, worst {max(ui, default=0):.2f} ms → on an A53 {share(ui, .5) * ratio:5.1f} / {share(ui, .9) * ratio:5.1f} / {max(ui, default=0) * ratio:5.0f} ms, over two frames: {late}'
          f' | drawing ≤ {share(draw, .5):.2f} ms | in all: main {cost.get("main", 0):.0f}, drawing {cost.get("RenderThread", 0):.0f}, others {others:.0f} ms')
def main():
    parser = argparse.ArgumentParser(); parser.add_argument('serial'); parser.add_argument('url'); parser.add_argument('--ratio', type=float, default=16); args = parser.parse_args()
    tv = Tv(args.serial); tv.shell(f'cmd package compile -m speed -f {APP}'); tv.start(args.url); time.sleep(3)
    run(tv, 'home, along the rail', ['RIGHT'] * 14 + ['LEFT'] * 14, args.ratio)
    tv.start(args.url); time.sleep(4); tv.keys('OK', '6s')
    run(tv, 'the anime wall, down and up', ['DOWN'] * 14 + ['UP'] * 12, args.ratio)
    # A library the server sorts and hands out a part at a time, while the key is held: wide pictures, then lines.
    tv.start(args.url); time.sleep(4)
    while '直播回放' not in tv.focused(): tv.keys('DOWN', '.5s')
    tv.keys('OK', '5s'); run(tv, 'recordings, down and up', ['DOWN'] * 14 + ['UP'] * 12, args.ratio); run(tv, 'recordings, far down', ['DOWN'] * 40, args.ratio)
    tv.start(args.url); time.sleep(4); tv.keys('RIGHT', '.6s', 'OK', '5s')
    run(tv, 'a series, its page', ['DOWN'] + ['RIGHT'] * 8 + ['DOWN'] * 3 + ['UP'] * 4, args.ratio)
    # With the danmaku of the made-up server, some five a second: the drawing goes on by itself.
    tv.keys('BACK', '1.5s', 'OK', '4s', 'OK', '15s'); run(tv, 'a film with danmaku', [], args.ratio, 10)
    run(tv, 'a film, its bar', ['DOWN', 'DOWN'] + ['RIGHT'] * 6 + ['LEFT'] * 6, args.ratio)
    print(tv.shell(f'dumpsys meminfo {APP} | grep -E "TOTAL|Native Heap|Dalvik Heap|Graphics" | head -5'))
if __name__ == '__main__': main()

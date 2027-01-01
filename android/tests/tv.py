"""Drives the television client on an emulator, as a remote would.

python tv.py <serial> <command…> [, <command…>]…
  start [url]          (re)starts the app; with url signed in to tests/tv_server.py
  keys DOWN OK 2xLEFT  presses keys: UP DOWN LEFT RIGHT OK BACK MENU PLAY (play/pause) FF REW NEXT PREV HOME INFO CC (subtitles); 1.5s waits; long:OK holds
  text <words>         types (letters and digits only)
  wait <words> [s]     until these words are on the screen
  tree                 the texts on the screen, the focused view marked with >>
  shot <file.png>      a picture of the screen (halved to 960 × 540)
  crash                crash records of the app since the last start; fails when there are any
"""
import io, pathlib, re, subprocess, sys, time, xml.etree.ElementTree as ET
ADB = 'D:/CodexDeps/TigerestTheater/android/sdk/platform-tools/adb.exe'; APP = 'top.tigerest.theater.tv.debug'
KEYS = dict(UP=19, DOWN=20, LEFT=21, RIGHT=22, OK=23, BACK=4, MENU=82, PLAY=85, FF=90, REW=89, NEXT=87, PREV=88, HOME=3, ENTER=66, INFO=165, CC=175)
class Tv:
    def __init__(self, serial): self.serial = serial
    def adb(self, *args, binary=False):
        out = subprocess.run([ADB, '-s', self.serial, *args], capture_output=True, timeout=60).stdout
        return out if binary else out.decode('utf-8', 'replace')
    def shell(self, text): return self.adb('shell', text)
    def start(self, url=None):
        self.shell(f'am force-stop {APP}; logcat -b crash -c; logcat -c')
        self.shell(f'am start -W -n {APP}/top.tigerest.tv.MainActivity' + (f' --es fixture {url}' if url else ''))
    def keys(self, *names):
        for name in names:
            if re.fullmatch(r'[\d.]+s', name): time.sleep(float(name[:-1])); continue
            count, name = re.fullmatch(r'(?:(\d+)x)?(.+)', name).groups(); hold = name.startswith('long:'); code = KEYS[name.removeprefix('long:')]
            self.shell('; '.join([f'input dpad keyevent {"--longpress " if hold else ""}{code}'] * int(count or 1))); time.sleep(.15)
    def nodes(self):
        for _ in range(4):
            text = self.adb('exec-out', 'uiautomator dump /dev/tty 2>/dev/null'); start = text.find('<?xml')
            if start >= 0:
                try: return list(ET.fromstring(text[start:text.rindex('>') + 1]).iter('node'))
                except ET.ParseError: pass
            time.sleep(.5)
        return []
    def words(self): return [n.get('text') or n.get('content-desc') for n in self.nodes() if n.get('text') or n.get('content-desc')]
    def focused(self):
        node = next((n for n in self.nodes() if n.get('focused') == 'true'), None)
        return '' if node is None else ' | '.join(t for t in ((n.get('text') or n.get('content-desc')) for n in node.iter('node')) if t)
    def wait(self, words, seconds=15):
        end = time.time() + seconds
        while time.time() < end:
            if any(words in w for w in self.words()): return True
        raise SystemExit(f'not on the screen after {seconds} s: {words}\n' + '\n'.join(self.words()[:40]))
    def tree(self):
        inside = set()
        for n in self.nodes():
            if n.get('focused') == 'true': inside = set(map(id, n.iter('node')))
            t = n.get('text') or n.get('content-desc')
            if t or n.get('focused') == 'true': print(('>> ' if id(n) in inside or n.get('focused') == 'true' else '   ') + n.get('bounds') + ' ' + t.replace('\n', ' / ')[:110])
    def shot(self, path):
        from PIL import Image
        Image.open(io.BytesIO(self.adb('exec-out', 'screencap -p', binary=True))).convert('RGB').resize((960, 540)).save(path)
    def crash(self):
        text = self.adb('logcat', '-b', 'crash', '-d'); ours = [b for b in re.split(r'(?=^.*FATAL EXCEPTION|^.*\*\*\* \*\*\*)', text, flags=re.M) if APP in b]
        if ours: raise SystemExit('crashed:\n' + '\n'.join(ours)[:4000])
        print('no crash')
def main():
    tv = Tv(sys.argv[1]); parts = [[]]
    for word in sys.argv[2:]:
        if word == ',': parts.append([])
        else: parts[-1].append(word)
    for name, *rest in filter(None, parts):
        if name == 'start': tv.start(*rest)
        elif name == 'keys': tv.keys(*rest)
        elif name == 'text': tv.shell('input text ' + ' '.join(rest).replace(' ', '%s'))
        elif name == 'wait': tv.wait(rest[0], float(rest[1]) if len(rest) > 1 else 15)
        elif name == 'tree': tv.tree()
        elif name == 'shot': tv.shot(pathlib.Path(rest[0]))
        elif name == 'crash': tv.crash()
        elif name == 'install': print(tv.adb('install', '-r', *rest).strip()[-200:])
        else: raise SystemExit(__doc__)
if __name__ == '__main__': main()

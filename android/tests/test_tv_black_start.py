"""How a film starts and how it does not, on a television emulator: the black always has its sign, and a way out.

python test_tv_black_start.py <serial> <url of tv_server.py, as the emulator reaches it>

The server runs with --media <a film of a minute or more>; the work it opens is the
first one of the first library.
"""
import json, pathlib, sys, time, urllib.request
from tv import Tv

sys.stdout.reconfigure(encoding='utf-8')
tv, url = Tv(sys.argv[1]), sys.argv[2].rstrip('/')
def server(**state): urllib.request.build_opener(urllib.request.ProxyHandler({})).open(url + '/_set?' + '&'.join(f'{k}={v}' for k, v in state.items()), timeout=10).read()
# The words all clients share: a line for every start, and below it what is waited for.
texts = json.loads((pathlib.Path(__file__).resolve().parents[2] / 'tests/fixtures/wait-words.json').read_text('utf-8'))
def sign(words=None): return [w for w in words or tv.words() if w in texts['opening'] or w == texts['moving']['next']]
def waits(key): return texts['soon'][key] + '\n' + texts['leave'].replace('{leave}', texts['leaveWays']['television'])
def until(test, what, seconds=12):
    end = time.time() + seconds
    while time.time() < end:
        words = tv.words()
        if test(words): return words
    raise SystemExit(f'{what}: not within {seconds} s\n' + '\n'.join(words[:20]))
def page(): return until(lambda words: '选集' in words and '收藏' in words, 'the page of the work')
def run(name, scene):
    server(slow=0, stall=0, cut=0, fail='nothing'); page(); scene(); page(); assert tv.focused(), 'nothing has the focus'; print('ok', name)

def picture():
    tv.keys('OK'); until(lambda words: not sign(words) and '选集' not in words, 'the picture'); time.sleep(1); tv.keys('BACK')
def never():
    server(stall=300000); tv.keys('OK', '6s'); words = tv.words(); assert sign(words) and waits('pictureDry') in words, words; tv.keys('BACK')
def refused():
    server(fail='PlaybackInfo'); tv.keys('OK'); until(lambda words: '无法继续播放' in words, 'the failure is told'); assert not sign(); tv.keys('BACK')
def next_before_the_picture():
    """The film is open and has no picture yet; the next one begins in the black of this one."""
    server(stall=300000); tv.keys('OK', '6s'); assert sign() in [[line] for line in texts['opening']]; server(slow=5); tv.keys('NEXT', '1s')
    # It is another start, with the line of an episode that follows another, and that one stays.
    for _ in range(3): words = tv.words(); assert sign(words) == [texts['moving']['next']], words; time.sleep(1)
    server(slow=0, stall=0); until(lambda words: not sign(words) and '暂停' not in words, 'the picture of the next one'); tv.keys('BACK')

if __name__ == '__main__':
    server(slow=0, stall=0, cut=0, fail='nothing'); tv.start(f"'{url}'"); tv.wait('大河影院', 40); time.sleep(3)
    tv.keys('OK', '3s', 'OK'); page()
    for name, scene in dict(picture=picture, never=never, refused=refused, next=next_before_the_picture).items(): run(name, scene)
    tv.crash()

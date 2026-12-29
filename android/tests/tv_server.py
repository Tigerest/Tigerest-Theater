"""A made-up Emby server for the television client's tests, on loopback only.

python tv_server.py --port 18900 --media <file.mkv> [--series 60] [--browse 10000] [--slow 0]
The user is 河 with the password 1234 (also called he: adb types no Chinese). Reach it from an emulator with: adb reverse tcp:18900 tcp:18900
GET /_log answers what was asked since the last /_log?clear=1; GET /_set?slow=2&fail=PlaybackInfo changes its behaviour; token=other ends the sign-ins.
It also answers as a dandanplay service (/api/v2/...), for the setting danmaku.apiServer. Nothing here is a real work.
"""
import argparse, datetime, hashlib, http.server, io, json, pathlib, re, threading, time, urllib.parse
from PIL import Image, ImageDraw, ImageFont

parser = argparse.ArgumentParser(); parser.add_argument('--port', type=int, default=18900); parser.add_argument('--media', type=pathlib.Path, required=True)
parser.add_argument('--browse', type=int, default=0, help='adds a library of this many films and one of folders')
parser.add_argument('--series', type=int, default=60); parser.add_argument('--slow', type=float, default=0); args = parser.parse_args()
TICKS = 10_000_000
LENGTH = 90 * TICKS
state = {'slow': args.slow, 'fail': '', 'token': 'fixture-token'}; log = []; lock = threading.Lock()
TODAY = datetime.datetime(2026, 12, 29, 12, tzinfo=datetime.timezone.utc)
def date(days): return (TODAY - datetime.timedelta(days=days)).strftime('%Y-%m-%dT%H:%M:%S.0000000Z')

ANIME = ['灯火之海', '星尘邮差', '雨夜的钟表匠', '猫与图书馆', '第七号温室', '海雾列车', '纸飞机计划', '极光修理铺', '银杏街的早晨', '沉默的管风琴', '月面咖啡馆', '风筝与旧港', '蓝色的算盘', '玻璃森林', '无人岛来信', '夏末的投影仪']
items, children = {}, {}
def add(parent, item):
    item.setdefault('UserData', {'Played': False, 'PlaybackPositionTicks': 0, 'IsFavorite': False}); item['ParentId'] = parent
    items[item['Id']] = item; children.setdefault(parent, []).append(item['Id']); return item
VIEWS = [{'Id': 'lib1', 'Name': '番剧', 'Type': 'CollectionFolder', 'CollectionType': 'tvshows'}, {'Id': 'lib2', 'Name': '电影', 'Type': 'CollectionFolder', 'CollectionType': 'movies'}, {'Id': 'lib3', 'Name': '纪录片', 'Type': 'CollectionFolder', 'CollectionType': 'tvshows'}]
PEOPLE = [{'Name': '林晚', 'Type': 'Director', 'Id': 'p1'}, {'Name': '周远', 'Type': 'Actor', 'Role': '船长', 'Id': 'p2', 'PrimaryImageTag': 'x'}, {'Name': '许青', 'Type': 'Actor', 'Role': '钟表匠', 'Id': 'p3', 'PrimaryImageTag': 'x'}]
def streams(hdr=False): return [{'Type': 'Video', 'Index': 0, 'Codec': 'h264', 'Width': 1920, 'Height': 1080, 'VideoRange': 'HDR10' if hdr else 'SDR'},
    {'Type': 'Audio', 'Index': 1, 'Codec': 'aac', 'Channels': 2, 'Language': 'jpn', 'DisplayTitle': '日语 AAC 立体声', 'IsDefault': True}, {'Type': 'Audio', 'Index': 2, 'Codec': 'aac', 'Channels': 2, 'Language': 'chi', 'DisplayTitle': '国语 AAC 立体声'},
    {'Type': 'Subtitle', 'Index': 3, 'Codec': 'srt', 'Language': 'chi', 'DisplayTitle': '简体中文', 'IsDefault': True, 'IsTextSubtitleStream': True}, {'Type': 'Subtitle', 'Index': 4, 'Codec': 'srt', 'Language': 'jpn', 'DisplayTitle': '日本語', 'IsTextSubtitleStream': True},
    {'Type': 'Subtitle', 'Index': 5, 'Codec': 'srt', 'Language': 'chi', 'DisplayTitle': '外挂字幕（繁体）', 'IsExternal': True, 'IsTextSubtitleStream': True}]
def video(item): return dict(item, RunTimeTicks=LENGTH, MediaType='Video', Container='mkv', MediaSources=[{'Id': 'ms' + item['Id'], 'Name': '1080p', 'Container': 'mkv', 'Bitrate': 4_000_000, 'Size': 45_000_000, 'RunTimeTicks': LENGTH, 'MediaStreams': streams()}], Chapters=[{'StartPositionTicks': 0, 'Name': '开场'}, {'StartPositionTicks': 10 * TICKS, 'MarkerType': 'IntroStart', 'Name': '片头'}, {'StartPositionTicks': 30 * TICKS, 'MarkerType': 'IntroEnd', 'Name': '正片'}, {'StartPositionTicks': 70 * TICKS, 'Name': '片尾'}])
def works(library, prefix, count, names):
    for n in range(count):
        name = names[n % len(names)] + ('' if n < len(names) else f' 第{n // len(names) + 1}部'); sid = f'{prefix}{n}'
        year = 2026 - n % 9
        series = add(library, {'Id': sid, 'Type': 'Series', 'Name': name, 'SortName': name, 'OriginalTitle': f'Work {n}', 'ProductionYear': year, 'PremiereDate': f'{year}-{n % 12 + 1:02d}-05T00:00:00.0000000Z', 'CommunityRating': round(6 + n * 7 % 35 / 10, 1), 'OfficialRating': 'TV-14',
            'DateCreated': date(n * 3), 'Overview': f'《{name}》的故事从一座靠海的小城开始。' + '每到涨潮的夜晚，旧灯塔就会亮起来，有人说那是给迟归的船引路，也有人说灯塔里住着一位修理时间的人。' * 3, 'Genres': [['奇幻', '日常'], ['科幻', '悬疑'], ['冒险']][n % 3], 'Studios': [{'Name': '北岸动画'}], 'People': PEOPLE,
            'ImageTags': {'Primary': 'a', **({'Logo': 'a'} if n % 5 == 0 else {})}, 'BackdropImageTags': ['a'] if n % 4 != 3 else [], 'PrimaryImageAspectRatio': .667, 'ProviderIds': {'Tmdb': str(9000 + n)}, 'Status': 'Continuing' if n % 3 == 0 else 'Ended'})
        for s in range(1, 3 if n % 3 == 0 else 2):
            season = add(sid, {'Id': f'{sid}s{s}', 'Type': 'Season', 'Name': f'第 {s} 季', 'IndexNumber': s, 'SeriesId': sid, 'SeriesName': name, 'ImageTags': {'Primary': 'a'}, 'ParentBackdropItemId': sid, 'ParentBackdropImageTags': series['BackdropImageTags']})
            for e in range(1, 14 if n else 40):
                add(season['Id'], video({'Id': f'{sid}s{s}e{e}', 'Type': 'Episode', 'Name': f'第{e}夜 潮声' if e % 4 else f'{name}.S{s:02d}E{e:02d}.1080p.WEB-DL.mkv', 'IndexNumber': e, 'ParentIndexNumber': s, 'SeriesId': sid, 'SeriesName': name, 'SeasonId': season['Id'], 'SeasonName': season['Name'],
                    'DateCreated': date(n * 3 + (14 - min(e, 14)) / 14), 'PremiereDate': f'{year}-{(n + e // 5) % 12 + 1:02d}-{e % 27 + 1:02d}T00:00:00.0000000Z', 'Overview': '灯塔第一次亮起的那个晚上，港口停了一艘没有名字的船。', 'ImageTags': {'Primary': 'a'} if e % 6 else {}, 'SeriesPrimaryImageTag': 'a', 'ParentBackdropItemId': sid, 'ParentBackdropImageTags': series['BackdropImageTags'], 'CommunityRating': 7.8}))
works('lib1', 'a', args.series, ANIME); works('lib3', 'd', 12, ['深海观测', '一粒盐的旅行', '高原上的火车', '城市的夜班'])
for n in range(45): add('lib2', video({'Id': f'm{n}', 'Type': 'Movie', 'Name': ['潮汐档案', '最后一盏灯', '长夜电台', '回声旅馆', '白色航线'][n % 5] + ('' if n < 5 else f' {n // 5 + 1}'), 'SortName': f'm{n:03d}', 'ProductionYear': 2026 - n % 20, 'PremiereDate': f'{2026 - n % 20}-06-01T00:00:00.0000000Z', 'CommunityRating': 5 + n % 45 / 10, 'DateCreated': date(n * 2 + 1), 'Overview': '一部关于等待的电影。' * 6, 'Genres': ['剧情'], 'People': PEOPLE, 'ImageTags': {'Primary': 'a', 'Logo': 'a'}, 'BackdropImageTags': ['a'], 'ProviderIds': {'Tmdb': str(500 + n)}}))
if args.browse:  # For the walls: a long library, and folders in folders with things that are no works.
    VIEWS += [{'Id': 'lib4', 'Name': '大片库', 'Type': 'CollectionFolder', 'CollectionType': 'movies'}, {'Id': 'lib5', 'Name': '家庭视频', 'Type': 'CollectionFolder', 'CollectionType': 'homevideos'}]
    FIRST = ['潮汐', '长夜', '回声', '白色', '北岸', '第七', '无人', '蓝色', '沉默', '远方', '重庆']; LAST = ['档案', '电台', '旅馆', '航线', '温室', '来信', '森林', '算盘', '旧港', '列车', '乐园', '長安', '鲁路']
    for n in range(args.browse): add('lib4', video({'Id': f'n{n}', 'Type': 'Movie', 'Name': f'{FIRST[n % 11]}{LAST[n % 13]} {n + 1}', 'SortName': f'n{n:05d}', 'ProductionYear': 2026 - n % 60, 'PremiereDate': f'{2026 - n % 60}-06-01T00:00:00.0000000Z', 'CommunityRating': 5 + n % 45 / 10, 'DateCreated': date(n % 900), 'ImageTags': {'Primary': 'a'}, 'BackdropImageTags': []}))
    def folder(parent, id, name, **more): return add(parent, {'Id': id, 'Type': 'Folder', 'IsFolder': True, 'Name': name, 'SortName': name, 'DateCreated': date(3), **more})
    folder('lib5', 'f1', '一月 旅行'); folder('lib5', 'f2', '二月 运动会', ImageTags={'Primary': 'a'}); folder('f1', 'f3', '第一天'); folder('f1', 'f4', '空的文件夹'); folder('lib5', 'f5', '灯火系列', Type='BoxSet', ImageTags={'Primary': 'a'})
    for n in range(9): add('f3' if n < 6 else 'f2', video({'Id': f'v{n}', 'Type': 'Video', 'Name': f'片段 {n + 1}', 'SortName': f'v{n}', 'DateCreated': date(n), 'ImageTags': {'Primary': 'a'} if n % 3 else {}}))
    add('f2', {'Id': 'x1', 'Type': 'Audio', 'MediaType': 'Audio', 'Name': '校歌', 'SortName': 'x1'}); add('f2', {'Id': 'x2', 'Type': 'Photo', 'MediaType': 'Photo', 'Name': '合影', 'SortName': 'x2', 'ImageTags': {'Primary': 'a'}}); children['f5'] = ['a0', 'm1']
    # Something of every kind under one word that a test can type.
    folder('f1', 'f6', 'LIVE 合集', Type='BoxSet'); add('f6', video({'Id': 'l0', 'Type': 'Movie', 'Name': 'LIVE 剧场版', 'SortName': 'l0', 'ProductionYear': 2024, 'ImageTags': {'Primary': 'a'}})); add('f6', video({'Id': 'l1', 'Type': 'Video', 'Name': 'LIVE 片花', 'SortName': 'l1', 'ImageTags': {'Primary': 'a'}}))
    for n in range(90): add('f6', video({'Id': f'le{n}', 'Type': 'Episode', 'Name': f'LIVE 第{n + 1}夜', 'SortName': f'le{n:03d}', 'IndexNumber': n + 1, 'ParentIndexNumber': 1, 'SeriesId': 'a1', 'SeriesName': items['a1']['Name'], 'ImageTags': {'Primary': 'a'}}))
def watch(id, played, part=0, days=0): items[id]['UserData'].update(Played=played, PlaybackPositionTicks=int(LENGTH * part), LastPlayedDate=date(days))
for e in range(1, 5): watch(f'a1s1e{e}', True, 0, 6 - e)
watch('a1s1e5', False, .4, 1); watch('a4s1e2', False, .7, 2); watch('m3', False, .3, 3); watch('m1', True, 0, 9)
for e in range(1, 14): watch(f'a2s1e{e}', True, 0, 20 - e)
items['a0']['UserData']['IsFavorite'] = items['m2']['UserData']['IsFavorite'] = items['a3']['UserData']['IsFavorite'] = True

# For the detail page: a film in several versions with a large cast, and with TV_LONG=1000 in the environment a work whose only season is that long.
import os
items['m4'].update(MediaSources=[dict(items['m4']['MediaSources'][0], Id='ms4k', Name='4K HDR', Bitrate=42_000_000, Size=38_000_000_000, MediaStreams=[{'Type': 'Video', 'Index': 0, 'Codec': 'hevc', 'Width': 3840, 'Height': 1600, 'VideoRange': 'HDR', 'ExtendedVideoType': 'DolbyVision'}, *streams()[1:]]), items['m4']['MediaSources'][0]],
    People=PEOPLE + [{'Name': f'演员{n}', 'Type': 'Actor', 'Role': f'路人{n}', 'Id': f'p{n}'} for n in range(4, 40)], Overview='一部关于等待的电影。灯塔、码头和一班不再来的船。' * 40)
if os.environ.get('TV_LONG'):
    add('lib1', {'Id': 'long', 'Type': 'Series', 'Name': '漫长的航线', 'SortName': 'zz', 'ProductionYear': 1999, 'DateCreated': date(900), 'ImageTags': {'Primary': 'a'}, 'BackdropImageTags': ['a'], 'ProviderIds': {}})
    add('long', {'Id': 'longs1', 'Type': 'Season', 'Name': '第 1 季', 'IndexNumber': 1, 'SeriesId': 'long', 'SeriesName': '漫长的航线', 'ImageTags': {}, 'ParentBackdropItemId': 'long', 'ParentBackdropImageTags': ['a']})
    for e in range(1, int(os.environ['TV_LONG']) + 1): add('longs1', video({'Id': f'longs1e{e}', 'Type': 'Episode', 'Name': f'第 {e} 天', 'IndexNumber': e, 'ParentIndexNumber': 1, 'SeriesId': 'long', 'SeriesName': '漫长的航线', 'SeasonId': 'longs1', 'SeasonName': '第 1 季', 'DateCreated': date(900 - e / 10), 'ImageTags': {'Primary': 'a'}, 'UserData': {'Played': e < 640, 'PlaybackPositionTicks': 0, 'IsFavorite': False, **({'LastPlayedDate': date(700 - e / 10)} if e < 640 else {})}}))

def below(id): return [x for child in children.get(id, []) for x in (child, *below(child))]
def full(item):
    if item['Type'] in ('Series', 'Season'):
        eps = [items[x] for x in below(item['Id']) if items[x]['Type'] == 'Episode']; left = sum(not e['UserData']['Played'] for e in eps)
        item = dict(item, UserData=dict(item['UserData'], Played=left == 0, UnplayedItemCount=left), RecursiveItemCount=len(eps), ChildCount=len(children.get(item['Id'], [])))
    return item
def brief(item, fields):
    item = full(item); drop = {'MediaSources', 'Chapters', 'People', 'Overview', 'Genres', 'Studios'} - set(fields.split(','))
    return {k: v for k, v in item.items() if k not in drop}
def select(q):
    get = lambda name, other='': q.get(name, other)
    if get('Ids'): pool = [items[x] for x in get('Ids').split(',') if x in items]
    elif get('ParentId'): pool = [items[x] for x in (below(get('ParentId')) if get('Recursive') == 'true' else children.get(get('ParentId'), []))]
    else: pool = list(items.values())
    if get('IncludeItemTypes'): pool = [x for x in pool if x['Type'] in get('IncludeItemTypes').split(',')]
    if get('IsFavorite') == 'true': pool = [x for x in pool if x['UserData']['IsFavorite']]
    if get('MinDateLastSaved'): pool = [x for x in pool if x.get('DateLastSaved', x.get('DateCreated', '')) >= get('MinDateLastSaved')]
    if get('IsPlayed'): pool = [x for x in pool if full(x)['UserData']['Played'] == (get('IsPlayed') == 'true')]
    if get('SearchTerm'): pool = [x for x in pool if x['Name'].startswith(get('SearchTerm'))]  # As Emby: from the start of the name.
    keys = {'SortName': lambda x: x.get('SortName', x['Name']), 'DateCreated': lambda x: x.get('DateCreated', ''), 'PremiereDate': lambda x: x.get('PremiereDate', ''), 'CommunityRating': lambda x: x.get('CommunityRating', 0), 'DatePlayed': lambda x: x['UserData'].get('LastPlayedDate', '')}
    sort = get('SortBy').split(',')[0]
    if sort in keys: pool = sorted(pool, key=keys[sort], reverse=get('SortOrder') == 'Descending')
    return pool
def page(pool, q):
    start, limit = int(q.get('StartIndex', 0)), int(q.get('Limit', 100))
    return {'Items': [brief(x, q.get('Fields', '')) for x in pool[start:start + limit]], 'TotalRecordCount': len(pool)}

pictures = {}
def picture(id, kind, width):
    key = (id, kind, width)
    if key in pictures: return pictures[key]
    hue = int(hashlib.md5(id.encode()).hexdigest()[:4], 16) % 360; w = min(width, 1280 if kind == 'Backdrop' else 480)
    h = int(w * (9 / 16 if kind in ('Backdrop', 'Thumb') or items.get(id, {}).get('Type') == 'Episode' else 1.5)) if kind != 'Logo' else w // 3
    image = Image.new('RGBA' if kind == 'Logo' else 'RGB', (w, h), (0, 0, 0, 0) if kind == 'Logo' else None); draw = ImageDraw.Draw(image)
    if kind != 'Logo':
        top, bottom = (Image.new('HSV', (1, 1), (int((hue + d) % 360 * 255 / 360), 150, v)).convert('RGB').getpixel((0, 0)) for d, v in ((0, 190), (50, 60)))
        for y in range(h): draw.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * y / h) for a, b in zip(top, bottom)))
        draw.ellipse([w * .55, h * .1, w * .85, h * .1 + w * .3], fill=(250, 240, 210))
    text = items.get(id, {}).get('Name', id)[:9]
    draw.text((w * .06, h * (.3 if kind == 'Logo' else .78)), text, font=ImageFont.truetype('C:/Windows/Fonts/msyhbd.ttc', max(10, w // (9 if kind == 'Logo' or h > w else 16))), fill=(255, 255, 255))
    out = io.BytesIO(); image.save(out, 'PNG' if kind == 'Logo' else 'JPEG', quality=85); pictures[key] = out.getvalue(); return pictures[key]

SRT = '\n'.join(f'{n + 1}\n00:{n * 3 // 60:02d}:{n * 3 % 60:02d},000 --> 00:{(n * 3 + 2) // 60:02d}:{(n * 3 + 2) % 60:02d},800\n外挂字幕 第 {n + 1} 句\n' for n in range(30))
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def send(self, data=None, code=200, mime='application/json', headers=()):
        body = data if isinstance(data, bytes) else b'' if data is None else json.dumps(data, ensure_ascii=False).encode()
        self.send_response(code); self.send_header('Content-Type', mime); self.send_header('Content-Length', str(len(body)))
        for name, value in headers: self.send_header(name, value)
        self.end_headers(); self.wfile.write(body)
    def media(self):
        size = args.media.stat().st_size; match = re.match(r'bytes=(\d+)-(\d*)', self.headers.get('Range', '')); start = int(match[1]) if match else 0; end = min(size - 1, int(match[2])) if match and match[2] else size - 1
        if start >= size: return self.send(None, 416)
        self.send_response(206 if match else 200); self.send_header('Content-Type', 'video/x-matroska'); self.send_header('Accept-Ranges', 'bytes'); self.send_header('Content-Length', str(end - start + 1))
        if match: self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.end_headers()
        with args.media.open('rb') as file:
            file.seek(start); left = end - start + 1
            while left > 0:
                part = file.read(min(1 << 18, left))
                if not part: break
                self.wfile.write(part); left -= len(part)
    def handle_any(self):
        url = urllib.parse.urlsplit(self.path); path = url.path.strip('/'); q = dict(urllib.parse.parse_qsl(url.query)); parts = path.split('/')
        raw = self.rfile.read(int(self.headers.get('Content-Length') or 0)); body = json.loads(raw) if raw[:1] in (b'{', b'[') else {}
        if path == '_log':
            with lock: answer = list(log); q.get('clear') and log.clear()
            return self.send(answer)
        if path == '_set':
            state.update({k: float(v) if k == 'slow' else v for k, v in q.items()}); return self.send(state)
        with lock: log.append({'method': self.command, 'path': path, 'query': {k: v for k, v in q.items() if k.lower() not in ('api_key', 'apikey')}, 'body': body, 'client': self.headers.get('X-Emby-Authorization', '')})
        if state['slow'] and 'Images' not in path: time.sleep(state['slow'])
        if state['fail'] and state['fail'] in path: return self.send({'error': 'made to fail'}, 500)
        if path == 'System/Info/Public': return self.send({'ServerName': '测试影院', 'Id': 'fixture1', 'Version': '4.9.1.80', 'ProductName': 'Emby Server'})
        if path == 'Users/AuthenticateByName':
            if body.get('Username') not in ('河', 'he') or body.get('Pw') != '1234': return self.send(None, 401)
            return self.send({'User': {'Id': 'u1', 'Name': '河'}, 'AccessToken': state['token'], 'ServerId': 'fixture1'})
        if len(parts) == 4 and parts[0] == 'Items' and parts[2] == 'Images' or len(parts) == 5 and parts[2:3] == ['Images']: return self.send(picture(parts[1], parts[3], int(q.get('MaxWidth', 400))), mime='image/png' if parts[3] == 'Logo' else 'image/jpeg')
        if parts[:3] == ['api', 'v2', 'search']: return self.send({'success': True, 'animes': [{'type': 'tvseries', 'bangumiId': '77', 'animeId': 77, 'animeTitle': q.get('keyword', '')}, {'type': 'tvseries', 'bangumiId': '78', 'animeId': 78, 'animeTitle': q.get('keyword', '') + ' 第二季'}]})
        if parts[:3] == ['api', 'v2', 'bangumi']: return self.send({'success': True, 'bangumi': {'episodes': [{'episodeId': int(parts[3]) * 10000 + n, 'episodeNumber': str(n), 'episodeTitle': f'第{n}话 潮声'} for n in range(1, 41)]}})
        if parts[:3] == ['api', 'v2', 'comment']: return self.send({'count': 400, 'comments': [{'cid': n, 'p': f'{n * .22:.2f},{5 if n % 40 == 0 else 1},{[16777215, 16760888, 7648741][n % 3]},u', 'm': ['前方高能', '灯塔亮了', '这段配乐太好听了', '来了来了', '第一次看哭了哈哈哈'][n % 5] + str(n)} for n in range(400)]})
        if self.headers.get('X-Emby-Token', q.get('api_key')) != state['token']: return self.send(None, 401)
        if parts[0] == 'Videos' and parts[-1].startswith('Stream.'): return self.send(SRT.encode(), mime='text/plain; charset=utf-8')
        if parts[0].lower() == 'videos': return self.media()
        if parts[:2] == ['Users', 'u1']:
            rest = parts[2:]
            if not rest: return self.send({'Id': 'u1', 'Name': '河', 'Configuration': {'IntroSkipMode': 'ShowButton'}})
            if rest == ['Views']: return self.send({'Items': VIEWS, 'TotalRecordCount': len(VIEWS)})
            if rest == ['Items']: return self.send(page(select(q), q))
            if rest == ['Items', 'Resume']:
                pool = sorted((x for x in select(q) if x['UserData']['PlaybackPositionTicks'] > 0), key=lambda x: x['UserData'].get('LastPlayedDate', ''), reverse=True); return self.send(page(pool, q))
            if rest[0] == 'Items' and rest[1] in items: return self.send(full(items[rest[1]]))
            if rest[0] in ('FavoriteItems', 'PlayedItems') and rest[1] in items:
                on = self.command == 'POST'; target = items[rest[1]]
                if rest[0] == 'FavoriteItems': target['UserData']['IsFavorite'] = on
                else:
                    for x in [target, *(items[i] for i in below(target['Id']))]: x['UserData'].update(Played=on, PlaybackPositionTicks=0)
                return self.send(full(target)['UserData'])
        if parts[0] == 'Shows' and parts[1] == 'NextUp':
            eps = [items[x] for x in below(q['SeriesId']) if items[x]['Type'] == 'Episode']; last = max((i for i, e in enumerate(eps) if e['UserData']['Played']), default=None)
            return self.send(page([] if last is None else eps[last + 1:last + 2], q))
        if parts[0] == 'Shows' and parts[2] == 'Seasons': return self.send(page([items[x] for x in children[parts[1]]], q))
        if parts[0] == 'Shows' and parts[2] == 'Episodes':
            eps = [items[x] for x in (children.get(q['SeasonId'], []) if q.get('SeasonId') else [e for s in children[parts[1]] for e in children[s]])]
            if q.get('AdjacentTo'): at = next((i for i, e in enumerate(eps) if e['Id'] == q['AdjacentTo']), 0); eps = eps[max(0, at - 1):at + 2]
            return self.send(page(eps, q))
        if parts[0] == 'Items' and parts[-1] == 'PlaybackInfo':
            item = items[parts[1]]; source = json.loads(json.dumps(item['MediaSources'][0])); source.update(SupportsDirectPlay=True, SupportsDirectStream=True, DefaultAudioStreamIndex=1, DefaultSubtitleStreamIndex=3, DirectStreamUrl=f"/videos/{item['Id']}/stream.mkv?MediaSourceId={source['Id']}")
            source['MediaStreams'][-1].update(DeliveryMethod='External', DeliveryUrl=f"/Videos/{item['Id']}/{source['Id']}/Subtitles/5/Stream.srt"); return self.send({'MediaSources': [source], 'PlaySessionId': 'play-' + item['Id']})
        if parts[0] == 'Items' and parts[-1] == 'Similar': return self.send(page([x for x in items.values() if x['Type'] == items[parts[1]]['Type'] and x['Id'] != parts[1]][:int(q.get('Limit', 12))], q))
        if parts[0] == 'Sessions':
            item = items.get(body.get('ItemId'))
            if item and parts[-1] == 'Stopped': watched = body['PositionTicks'] > LENGTH * .9; item['UserData'].update(Played=watched or item['UserData']['Played'], PlaybackPositionTicks=0 if watched else body['PositionTicks'], LastPlayedDate=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.0000000Z'))
            return self.send(None, 204)
        if path == 'Registrations/dvr': return self.send({'IsRegistered': True, 'IsValid': True})
        self.send({'error': 'unknown ' + path}, 404)
    def safely(self):
        try: self.handle_any()
        except (ConnectionError, TimeoutError): self.close_connection = True
        except Exception as error:  # A test must see it, not wait for it.
            with lock: log.append({'broken': repr(error), 'path': self.path.split('?')[0]})
            self.close_connection = True
            try: self.send({'error': repr(error)}, 500)
            except OSError: pass
    do_GET = do_POST = do_DELETE = safely
class Server(http.server.ThreadingHTTPServer): daemon_threads = True; allow_reuse_address = True
print(f'{len(items)} items on http://127.0.0.1:{args.port}', flush=True); Server(('127.0.0.1', args.port), Handler).serve_forever()

"""A made-up Emby server for the television client's tests, on loopback only.

python tv_server.py --port 18900 --media <file.mkv> [--series 60] [--browse 10000] [--recordings 1456] [--slow 0]
The user is 河 with the password 1234 (also called he: adb types no Chinese). Reach it from an emulator with: adb reverse tcp:18900 tcp:18900
GET /_log answers what was asked since the last /_log?clear=1; GET /_set?slow=2&fail=PlaybackInfo changes its behaviour; token=other ends the sign-ins.
It also answers as a dandanplay service (/api/v2/...), for the setting danmaku.apiServer. Nothing here is a real work.
"""
import argparse, datetime, hashlib, http.server, io, json, pathlib, re, threading, time, urllib.parse
from PIL import Image, ImageDraw, ImageFont

parser = argparse.ArgumentParser(); parser.add_argument('--port', type=int, default=18900); parser.add_argument('--media', type=pathlib.Path, required=True)
parser.add_argument('--many', type=pathlib.Path, help='the file of the film with nine subtitles, see fault_case')
parser.add_argument('--browse', type=int, default=0, help='adds a library of this many films and one of folders')
parser.add_argument('--recordings', type=int, default=0, help='adds a library of this many recordings: wide pictures, some of another shape, some without')
parser.add_argument('--over', action='store_true', help='the last week of a season: most of what airs has finished')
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
if args.recordings:  # Home videos of every shape; GET /_set?bare=1 takes all their pictures away, as on a server that makes none. A folder of each year lies beside them.
    VIEWS += [{'Id': 'lib6', 'Name': '直播回放', 'Type': 'CollectionFolder', 'CollectionType': 'homevideos'}]; TALKS = ['深夜闲聊', '唱歌会', '新年特别节目', '一起看星星', '联机合作通关', '生日会', '杂谈与来信', '做菜直播']
    for year in range(2020, 2027): add('lib6', {'Id': f'ry{year}', 'Type': 'Folder', 'IsFolder': True, 'Name': f'{year} 年', 'SortName': f'{year}', 'DateCreated': date((2026 - year) * 365 + 1)})
    for n in range(args.recordings):
        day = TODAY - datetime.timedelta(days=n * 1.5); shape = 'none' if n % 7 == 3 else 'tall' if n % 23 == 5 else 'thumb' if n % 29 == 6 else 'wide'; seconds = 1800 + n * 7919 % 14000; name = f'{day:%Y%m%d} {TALKS[n % 8]}' + ('（含收益关闭后的加场与观众来信朗读完整版）' if n % 11 == 0 else '')
        add(f'ry{day.year}' if day.year >= 2020 else 'ry2020', {**video({'Id': f'r{n}'}), 'Type': 'Video', 'Name': name, 'SortName': name, 'DateCreated': day.strftime('%Y-%m-%dT%H:%M:%S.0000000Z'), 'RunTimeTicks': seconds * TICKS, **({'ProductionYear': day.year, 'PremiereDate': day.strftime('%Y-%m-%dT00:00:00.0000000Z')} if n % 5 else {}), 'Genres': [['杂谈'], ['歌回', '音乐'], ['游戏']][n % 3] if n % 4 else [],
            'ImageTags': {'none': {}, 'thumb': {'Thumb': 'a'}}.get(shape, {'Primary': 'a'}), 'BackdropImageTags': [], **({'PrimaryImageAspectRatio': .67 if shape == 'tall' else 1.7777} if shape in ('tall', 'wide') else {}),
            'UserData': {'Played': n % 6 == 1, 'PlaybackPositionTicks': seconds * TICKS // 3 if n % 40 == 2 else 0, 'IsFavorite': n % 50 == 4, **({'LastPlayedDate': date(n / 9)} if n % 6 == 1 or n % 40 == 2 else {})}})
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
    if state.get('bare') == '1' and item['Id'][0] == 'r': item = dict(item, ImageTags={})
    return {k: v for k, v in item.items() if k not in drop}
FILTERS = {'IsUnplayed': lambda x: not full(x)['UserData']['Played'], 'IsPlayed': lambda x: full(x)['UserData']['Played'], 'IsResumable': lambda x: x['UserData']['PlaybackPositionTicks'] > 0, 'IsFavorite': lambda x: x['UserData']['IsFavorite']}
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
    for name in filter(None, get('Filters').split(',')): pool = [x for x in pool if FILTERS[name](x)]
    if get('Years'): pool = [x for x in pool if str(x.get('ProductionYear')) in get('Years').split(',')]
    if get('Genres'): pool = [x for x in pool if set(x.get('Genres', [])) & set(get('Genres').split('|'))]
    keys = {'SortName': lambda x: x.get('SortName', x['Name']), 'DateCreated': lambda x: x.get('DateCreated', ''), 'PremiereDate': lambda x: x.get('PremiereDate', ''), 'CommunityRating': lambda x: x.get('CommunityRating', 0), 'DatePlayed': lambda x: x['UserData'].get('LastPlayedDate', ''), 'Runtime': lambda x: x.get('RunTimeTicks', 0)}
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
    h = int(w * (9 / 16 if kind in ('Backdrop', 'Thumb') or items.get(id, {}).get('Type') == 'Episode' else 1 / items.get(id, {}).get('PrimaryImageAspectRatio', 1 / 1.5))) if kind != 'Logo' else w // 3
    image = Image.new('RGBA' if kind == 'Logo' else 'RGB', (w, h), (0, 0, 0, 0) if kind == 'Logo' else None); draw = ImageDraw.Draw(image)
    if kind != 'Logo':
        top, bottom = (Image.new('HSV', (1, 1), (int((hue + d) % 360 * 255 / 360), 150, v)).convert('RGB').getpixel((0, 0)) for d, v in ((0, 190), (50, 60)))
        for y in range(h): draw.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * y / h) for a, b in zip(top, bottom)))
        draw.ellipse([w * .55, h * .1, w * .85, h * .1 + w * .3], fill=(250, 240, 210))
    text = items.get(id, {}).get('Name', id)[:9]
    draw.text((w * .06, h * (.3 if kind == 'Logo' else .78)), text, font=ImageFont.truetype('C:/Windows/Fonts/msyhbd.ttc', max(10, w // (9 if kind == 'Logo' or h > w else 16))), fill=(255, 255, 255))
    out = io.BytesIO(); image.save(out, 'PNG' if kind == 'Logo' else 'JPEG', quality=85); pictures[key] = out.getvalue(); return pictures[key]

# For the anime wall: the anime service (/community/v1/anime/...), and works that air this very week by the computer's clock.
# a5 to a18 air weekly, some late at night; the library holds what has been broadcast so far, of some not yet the newest one.
NOW = datetime.datetime.now(datetime.timezone.utc); JST = datetime.timezone(datetime.timedelta(hours=9)); MONDAY = (NOW.astimezone(JST) - datetime.timedelta(hours=5)).replace(hour=0, minute=0, second=0, microsecond=0); MONDAY -= datetime.timedelta(days=MONDAY.weekday())
def stamp(moment): return moment.astimezone(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.0000000Z')
def quarter(day): return f'{day[:4]}-{(int(day[5:7]) - 1) // 3 * 3 + 1:02d}'
WEEKDAY = [5, 5, 2, 6, 3, 1, 4, 2, 0, 5, 6, 3, 1, 5]; CLOCK = [(23, 0), (24, 30), (22, 30), (17, 0), (25, 5), (23, 45), (24, 0), (18, 25), (22, 0), (9, 30), (23, 30), (25, 35), (24, 55), (21, 0)]
class Show:
    """A broadcast: `number` is the episode of this week, day texts are those of the programme, where 25:05 belongs to the evening before."""
    def __init__(self, subject, title, weekday, clock, number, episodes, week=0):
        self.subject, self.title, self.episodes = subject, title, episodes; first = MONDAY + datetime.timedelta(days=weekday + 7 * week - 7 * (number - 1)); self.moments = [first + datetime.timedelta(days=7 * n, hours=clock[0], minutes=clock[1]) for n in range(episodes)]
        self.days = [(first + datetime.timedelta(days=7 * n)).strftime('%Y-%m-%d') for n in range(episodes)]
    def broadcast(self): return {'start': self.moments[0].astimezone(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}
TAGS = ['奇幻', '日常', '科幻', '悬疑', '冒险', '治愈', '校园', '音乐', '恋爱', '战斗', '历史', '美食', '搞笑', '机战', '旅行', '职场']; MAKERS = ['北岸动画', '青灯工作室', '第七映画', '白鹿制作', '潮汐社']; SHOWS = {}
def last_season(n): return 2 if n % 3 == 0 else 1
for n in range(5, 19):
    sid, season = f'a{n}', f'a{n}s{last_season(n)}'
    if sid not in items: break
    number = 17 if n == 9 else 13 if args.over and n % 4 != 1 else 3 + n * 7 % 10; show = SHOWS[season] = Show(f'{9000 + n}{season[-1]}', items[sid]['Name'], WEEKDAY[n - 5], CLOCK[n - 5], number, 24 if n % 4 == 1 else 12)
    held = sum(moment + datetime.timedelta(hours=1) < NOW for moment in show.moments) - (n % 5 == 3); seen = [0, held, held - 2, held - 1, 0, max(0, held - 4)][n % 6]
    items[season]['PremiereDate'] = show.days[0] + 'T00:00:00.0000000Z'; items[sid].update(Status='Continuing', ProductionYear=int(show.days[0][:4]))
    if last_season(n) == 1: items[sid]['PremiereDate'] = items[season]['PremiereDate']
    for e in range(14, held + 1): add(season, video(dict(items[f'{season}e13'], Id=f'{season}e{e}', Name=f'第{e}夜 潮声', IndexNumber=e, UserData={'Played': False, 'PlaybackPositionTicks': 0, 'IsFavorite': False})))
    for at, id in enumerate(list(children[season])):
        if at >= held: children[season].remove(id); del items[id]; continue
        items[id].update(PremiereDate=show.days[at] + 'T00:00:00.0000000Z', DateCreated=stamp(show.moments[at] + datetime.timedelta(hours=1)))
        if at < seen: items[id]['UserData'].update(Played=True, LastPlayedDate=stamp(min(NOW, show.moments[at] + datetime.timedelta(hours=20))))
for sid, seen in (('a20', 13), ('a23', 13), ('a29', 4), ('a31', 6)):  # Watched through, and left lying.
    for e in range(1, seen + 1):
        if sid in items: items[f'{sid}s1e{e}']['UserData'].update(Played=True, LastPlayedDate=stamp(NOW - datetime.timedelta(days=200 - e)))
# What the library does not hold: this week's, three that have ended (with --over 23), two that have not begun.
OUTSIDE = [Show(f'x{n}', title, n * 2 % 7, CLOCK[(n * 3 + 1) % 14], 16 if n < 2 else 4 + n % 7, 24 if n < 2 else 12) for n, title in enumerate(['风穴电台', '旧城巡夜人', '云上邮局', '雪线以北', '糖纸星球', '钟楼合唱团', '盐湖列车长', '明日的裁缝'])]
OUTSIDE += [Show(f'x{8 + n}', title, 2 + n, (23, 0), 13 + n, 12) for n, title in enumerate(['晚归的鲸', '花火计时员', '松果侦探社'])] + [Show(f'x{11 + n}', title, 3 + n, (22, 30), 1, 12, 1) for n, title in enumerate(['冬眠旅馆', '零点的面包师'])]
if args.over: OUTSIDE += [Show(f'x{20 + n}', f'{ANIME[n % len(ANIME)]}{"的后来" if n < len(ANIME) else " 特别篇"}', n % 7, (23, 0), 13, 12) for n in range(20)]
def subject(n, season, name, day, episodes, show=None):
    """What the service says of an entry; the numbers follow from the name, so they stay the same from run to run."""
    seed = int(hashlib.md5(name.encode()).hexdigest()[:6], 16)
    return {'name': f'Work {n}' + (f' {season}' if season > 1 else ''), 'nameCn': name + (f' 第{season}季' if season > 1 else ''), 'aliases': [f'Alias {n}', '别名' + name[:2]], 'date': day, 'eps': episodes, 'score': round(5.6 + seed % 32 / 10, 1), 'votes': 80 + seed % 24000, 'rank': 1 + seed % 6000, 'collects': 300 + seed % 60000,
        'tags': list(dict.fromkeys(TAGS[(seed >> k) % 16] for k in (0, 3, 6, 9, 12))), 'source': ['漫画', '小说', '原创', '游戏'][seed % 4], 'studios': [MAKERS[seed % 5]], 'directors': [['林晚', '周远', '许青', '陈渡', '沈未'][seed // 5 % 5]],
        **({'broadcast': show.broadcast(), 'end': show.days[-1]} if show else {}), 'summary': f'{name}讲的是一座靠海的小城里，几个人在等一艘不会准时的船。' * (1 + seed % 4)}
def works_answer(body):
    tv, movie, subjects = {}, {}, {}
    for asked in body.get('tv', []):
        n = int(asked['id']) - 9000; sid = f'a{n}'
        if sid not in items or n > 18 and n % 5 == 4: continue  # Works the service cannot place.
        seasons = {}
        for number in asked.get('seasons', []):
            season = f'{sid}s{number}'; eps = [items[x] for x in children.get(season, [])]; show = SHOWS.get(season)
            if not eps: continue
            days = show.days if show else [e['PremiereDate'][:10] for e in eps]; id = f'{asked["id"]}{number}'
            seasons[str(number)] = [{'subject': id, 'episodes': [1, len(days)], 'airs': [days[0], days[-1]], 'match': 'guess' if n % 7 == 6 else 'medium'}]; subjects[id] = subject(n, number, items[sid]['Name'], days[0], len(days), show)
        if seasons: tv[asked['id']] = {'seasons': seasons}
    for id in body.get('movie', []):
        n = int(id) - 500
        if f'm{n}' in items and n % 9 != 7: movie[id] = {'subject': f'm{n}', 'match': 'medium'}; subjects[f'm{n}'] = subject(f'm{n}', 1, items[f'm{n}']['Name'], items[f'm{n}']['PremiereDate'][:10], 1)
    return {'tv': tv, 'movie': movie, 'subjects': subjects}
def schedule_answer(asked):
    listed = [(show, asked == quarter(MONDAY.strftime('%Y-%m-%d'))) for show in OUTSIDE[8:]] + [(show, False) for show in [*SHOWS.values(), *OUTSIDE[:8]]]
    return {'quarter': asked, 'items': [{'subject': show.subject, **{k: v for k, v in subject(show.subject, 1, show.title, show.days[0], show.episodes, show).items() if k != 'summary'}, 'episodes': [{'sort': n + 1, 'airdate': day} for n, day in enumerate(show.days)], 'image': f'/community/v1/anime/images/{show.subject}', 'carried': not always and quarter(show.days[0]) < asked}
        for show, always in listed if always or quarter(show.days[0]) <= asked <= quarter(show.days[-1])]}
def anime_service(handler, rest, q, body):
    if rest == ['works']: return handler.send({'data': works_answer(body)})
    if rest == ['schedule']: return handler.send({'data': schedule_answer(q.get('quarter', ''))})
    title = next((show.title for show in [*SHOWS.values(), *OUTSIDE] if rest == ['images', show.subject]), None)
    return handler.send(picture(title, 'Primary', 300), mime='image/jpeg') if title else handler.send({'error': 'unknown'}, 404)
# The filters the index asks for its news with. Emby stamps what a user watches or marks; here that is seen at the next question about it.
marks = {}; plain_select = select
def select(q):
    pool = plain_select(q)
    if q.get('MinPremiereDate'): pool = [x for x in pool if x.get('PremiereDate', '') >= q['MinPremiereDate']]
    if q.get('MinDateLastSaved'): pool = [x for x in pool if x.get('DateLastSaved', x.get('DateCreated', '')) >= q['MinDateLastSaved']]
    if q.get('MinDateLastSavedForUser'):
        for x in items.values():
            now = json.dumps(x['UserData'], sort_keys=True)
            if marks.get(x['Id'], ('',))[0] != now: marks[x['Id']] = (now, stamp(datetime.datetime.now(datetime.timezone.utc)) if x['Id'] in marks else '')
        pool = [x for x in pool if marks[x['Id']][1] >= q['MinDateLastSavedForUser']]
    return pool

SRT = '\n'.join(f'{n + 1}\n00:{n * 3 // 60:02d}:{n * 3 % 60:02d},000 --> 00:{(n * 3 + 2) // 60:02d}:{(n * 3 + 2) % 60:02d},800\n外挂字幕 第 {n + 1} 句\n' for n in range(30))
# The comments service: community/v1 (the known server's own discussion, read only) and community/v2 (everybody's). The account is river / 1234.
# GET /_set?comments=<words> changes it (ok: nothing special): terms (not agreed to yet), muted, empty, down, lost (what is posted next is kept, but its answer is not sent), busy.
KNOWN_SERVER = '11111111111111111111111111111111'  # Not the server above: its viewers sign in with an account of their own.
for item in items.values():
    if item['Type'] == 'Series': item['DisplayOrder'] = 'Aired'
class Comments:
    people = [{'id': f'p{n}', 'name': name} for n, name in enumerate(['林晚', '周远', '许青', 'harbor_light', '钟表匠的学徒', '一个名字特别特别长的观众用来看看会不会挤到时间'])]
    mine = {'id': 'river', 'name': 'river'}
    texts = ['灯塔第一次亮起来的时候我真的起鸡皮疙瘩了。', '这一段的配乐是谁写的？想找来单独听。', '第二遍看才发现，开头那艘船的名字在第三集的信里出现过。',
             '长评：' + '导演没有急着解释灯塔里住着谁，而是让每个角色用自己的方式去猜。' * 14 + '\n\n所以最后一幕的沉默才那么有分量。', 'The harbour at dawn is gorgeous. Best background art this season!', '前半段有点慢，但是值得等。\n分三行写\n看看换行。']
    def __init__(self): self.topics, self.tokens, self.flags, self.blocked, self.kinds, self.sent, self.agreed, self.count, self.lock = {}, {}, set(), {}, {}, {}, False, 0, threading.RLock()
    def new(self, author, text, minutes, root=None, to=None, **more):
        self.count += 1; id = f'c{self.count}'
        return {'id': id, 'rootId': root or id, 'author': author, 'body': text, 'createdAt': (TODAY - datetime.timedelta(minutes=minutes)).strftime('%Y-%m-%dT%H:%M:%S.000Z'), 'state': 'visible', 'replyToAuthor': to, 'viewerFlagged': False, **more}
    def topic(self, id, title):
        if id not in self.topics:
            rows = []
            for n in range(23):
                root = self.new(self.people[n % 6], f'{self.texts[n % 6]}', 37 * n + 3, all=[])
                if n % 4 == 0: root['all'] = [self.new(self.people[(n + r + 1) % 6], ['同感！', '我也是这么想的，第二集那里更明显。', '求出处。'][r % 3] + f'（{r + 1}）', 37 * n + 2 - r / 10, root['id'], root['author'] if r else None) for r in range([7, 2, 1][n // 4 % 3])]
                if n == 5: root.update(state='pending_review', author=self.mine)
                if n == 6: root.update(state='deleted', body=None, author=None)
                rows.append(root)
            self.topics[id] = {'id': id, 'title': title, 'rows': [] if 'empty' in state.get('comments', '') else rows}
        return self.topics[id]
    def every(self): return [c for t in self.topics.values() for root in t['rows'] for c in (root, *root['all'])]
    def shown(self, comment, write):
        c = {k: v for k, v in comment.items() if k != 'all'}; author = c['author'] or {}
        if author.get('id') in self.blocked: c.update(author=None, body=None, state='blocked_by_viewer')
        elif c['id'] in self.flags: c.update(viewerFlagged=True, body=None)
        live = c['state'] in ('visible', 'pending_review'); c['permissions'] = {'canReply': write and c['state'] == 'visible', 'canDelete': write and live and author.get('id') == 'river'}
        if 'all' in comment: c.update(replies=[self.shown(r, write) for r in comment['all'][:3]], repliesNextCursor='3' if len(comment['all']) > 3 else None)
        return c
    def sign_in(self, kind):
        self.count += 1; access, refresh = f'access-{self.count}', f'refresh-{self.count}'; self.tokens[access] = refresh; self.kinds[access] = kind
        when = lambda hours: (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=hours)).strftime('%Y-%m-%dT%H:%M:%SZ')
        return {'accessToken': access, 'refreshToken': refresh, 'tokenType': 'Bearer', 'expiresAt': when(1), 'refreshExpiresAt': when(720), 'author': self.mine}
    def answer(self, handler, version, path, q, body):
        """(status, data or error code)"""
        word, method, header = state.get('comments', ''), handler.command, handler.headers.get
        if path == ['terms']: return 200, ('<html><style>p{}</style><h1>使用条款</h1>' + '<p>对不当内容和辱骂行为零容忍，违规内容会被删除，违规账号会被禁言或封禁。</p><p>你可以举报评论或屏蔽用户。</p>' * 12).encode()
        if 'down' in word: return 503, 'NETWORK_UNAVAILABLE'
        if path == ['capabilities']: return 200, {'enabled': True, 'auth': ['password', 'emby-exchange'], 'mediaIdentity': 'tmdb-aired', 'embyExchangeServerId': KNOWN_SERVER, 'moderation': {'flagReasons': ['spam', 'harassment', 'sexual', 'illegal', 'other'], 'blocks': True, 'accountDeletion': {'authKinds': ['password', 'emby']},
            'terms': {'version': '2026-10-24', 'url': f'http://127.0.0.1:{args.port}/community/v2/terms', 'contact': 'mailto:owner@example.com'}}}
        emby = header('X-Emby-Token') == 'fixture-token' and header('X-Emby-Server-Id') == KNOWN_SERVER and header('X-Emby-User-Id') == 'u1'
        if path == ['auth', 'login']: return (200, self.sign_in('password')) if (body.get('username'), body.get('password')) == ('river', '1234') else (401, 'AUTH_INVALID')
        if path == ['auth', 'emby']: return (200, self.sign_in('emby')) if emby else (401, 'AUTH_INVALID')
        if path == ['auth', 'refresh']:
            old = next((a for a, r in self.tokens.items() if r == body.get('refreshToken')), None)
            return (200, self.sign_in(self.kinds[old])) if old and not self.tokens.update({old: None}) else (401, 'AUTH_INVALID')
        access = header('Authorization', '')[7:]
        if version == 'v1' and not emby or version == 'v2' and access not in self.tokens: return 401, 'AUTH_INVALID'
        write = version == 'v2'
        if path == ['auth', 'logout']: self.tokens.pop(access); return 200, {}
        if path == ['me']: return 200, {'author': self.mine, 'muted': 'muted' in word, 'account': {'authKind': self.kinds.get(access)}, 'termsAcceptedVersion': '2026-10-24' if self.agreed or 'terms' not in word else None}
        if path == ['me', 'terms']: self.agreed = True; return 200, {}
        if path == ['me', 'delete']: return (200, {'deleted': True}) if self.kinds[access] == 'emby' or body.get('password') == '1234' else (401, 'AUTH_INVALID')
        if path[:2] == ['me', 'blocks']:
            if method == 'GET': return 200, {'items': [{'author': a} for a in self.blocked.values()], 'nextCursor': None}
            if method == 'PUT': self.blocked[path[2]] = next(p for p in self.people if p['id'] == path[2])
            else: self.blocked.pop(path[2], None)
            return 200, {'ok': True}
        if path == ['topics', 'resolve']:
            item = items.get(body.get('itemId')); id = 'own-' + item['Id'] + '-' + body['scope'] if version == 'v1' else '-'.join(str(body[k]) for k in ('mediaType', 'tmdbId', 'scope', 'season', 'episode') if k in body)
            if not item: item = next(x for x in items.values() if x['Type'] == {'tv': 'Series', 'movie': 'Movie'}[body['mediaType']] and x['ProviderIds']['Tmdb'] == body['tmdbId'])
            return 200, {'id': id, 'scope': body['scope'], 'title': self.topic(id, item['Name'] + (f" · 第{body['season']}季第{body['episode']}集" if 'season' in body else ''))['title']}
        rows = self.topics[path[1]]['rows'] if path[0] == 'topics' else None
        if method == 'GET' and path[2] in ('comments', 'replies'):
            pool = rows if rows is not None else next(c for c in self.every() if c['id'] == path[1])['all']; at, size = int(q.get('cursor', 0)), int(q['limit'])
            return 200, {'items': [self.shown(c, write) for c in pool[at:at + size]], 'nextCursor': str(at + size) if at + size < len(pool) else None}
        if not write: return 410, 'COMMENT_API_RETIRED'
        if method == 'POST' and path[2] in ('comments', 'replies'):
            if 'terms' in word and not self.agreed: return 403, 'TERMS_NOT_ACCEPTED'
            if 'busy' in word: return 429, 'RATE_LIMITED'
            if body['clientRequestId'] in self.sent: return 200, {'comment': self.sent[body['clientRequestId']], 'replayed': True}
            if rows is not None: comment = self.new(self.mine, body['body'], 0, all=[]); rows.insert(0, comment)
            else:
                root = next(c for c in self.every() if c['id'] == path[1]); to = next(c for c in self.every() if c['id'] == body['replyToId']); comment = self.new(self.mine, body['body'], 0, root['id'], to['author']); root['all'].append(comment)
            self.sent[body['clientRequestId']] = self.shown(comment, True)
            if 'lost' in word: state['comments'] = word.replace('lost', ''); raise ConnectionError
            return 201, {'comment': self.sent[body['clientRequestId']], 'replayed': False}
        comment = next((c for c in self.every() if c['id'] == path[1]), None)
        if not comment: return 404, 'NOT_FOUND'
        if method == 'DELETE':
            if comment.get('all'): comment.update(state='deleted', body=None, author=None)
            else:
                for topic in self.topics.values():
                    topic['rows'] = [c for c in topic['rows'] if c is not comment]
                    for root in topic['rows']: root['all'] = [c for c in root['all'] if c is not comment]
            return 200, {'rootId': comment['rootId']}
        if path[2] == 'flags': self.flags.add(comment['id']); return 201, {'ok': True}
        return 404, 'NOT_FOUND'
    def handle(self, handler, parts, q, body):
        with self.lock: status, data = self.answer(handler, parts[1], parts[2:], q, body)
        if isinstance(data, bytes): return handler.send(data, mime='text/html; charset=utf-8')
        handler.send({'data': data} if status < 300 else {'error': {'code': data}}, status, headers=[('Retry-After', '5')] if status == 429 else ())
comments = Comments()

# Faults seen on a real television. The film `many` (--many <file.mkv> with nine subtitle streams) is answered as Emby answers one with SRT inside: every one of them
# DeliveryMethod External, and what is asked for them never comes. Beside it lie a file that takes _set?subtitle=<seconds> (8) and one that is not there; _set?default=12 begins with the first of them.
# `bare` has no TMDB number. _set?comments=bare: the known server's own discussion holds nothing. _set?reports=down|log|big|login: reports fail, or only their log.
# Open the app on http://127.0.0.1:18900?server=11111111111111111111111111111111 to be a viewer of the known server.
SPOKEN = ['English', 'English SDH', '简体中文', '繁體中文', '日本語', '한국어', 'Français', 'Deutsch', 'Español']
def beside(index, title): return {'Type': 'Subtitle', 'Index': index, 'Codec': 'srt', 'Language': 'chi', 'DisplayTitle': title, 'IsExternal': True, 'IsTextSubtitleStream': True}
def extra_film(id, name, streams, **more):
    film = add('lib2', video(dict(json.loads(json.dumps({k: v for k, v in items['m0'].items() if k not in ('MediaSources', 'Chapters', 'UserData')})), Id=id, Name=name, SortName=id, DateCreated=stamp(NOW), **more)))
    film['MediaSources'][0].update(Id='ms' + id, MediaStreams=streams); film['UserData'].update(LastPlayedDate=stamp(NOW)); return film
extra_film('many', '九条字幕', [{**streams()[0], 'Codec': 'hevc', 'Profile': 'Main 10', 'Level': 153, 'Width': 3840, 'Height': 2160, 'BitDepth': 10, 'RealFrameRate': 23.976, 'VideoRange': 'HDR 10'}, *streams()[1:3],
    *({'Type': 'Subtitle', 'Index': 3 + n, 'Codec': 'subrip', 'Language': language, 'DisplayTitle': title, 'IsExternal': False, 'IsTextSubtitleStream': True} for n, (title, language) in enumerate(zip(SPOKEN, ['eng', 'eng', 'chi', 'chi', 'jpn', 'kor', 'fre', 'ger', 'spa']))), beside(12, '外挂字幕（慢）'), beside(13, '外挂字幕（坏）')])['UserData'].update(PlaybackPositionTicks=int(LENGTH * .2))
extra_film('bare', '没有编号的片子', streams(), ProviderIds={})
reports = []
earlier_select = select
def select(q): return [x for x in earlier_select(q) if q.get('Filters') != 'IsPlayed' or x['UserData']['Played']]
def report_service(handler, path, q, body):
    word, method, header = state.get('reports', ''), handler.command, handler.headers.get
    def fail(status, code): handler.send({'error': {'code': code}}, status, headers=[('Retry-After', '5')] if status == 429 else ())
    if 'login' in word or (header('X-Emby-Token'), header('X-Emby-Server-Id'), header('X-Emby-User-Id')) != ('fixture-token', KNOWN_SERVER, 'u1'): return fail(401, 'AUTH_INVALID')
    if 'down' in word: return fail(503, 'NETWORK_UNAVAILABLE')
    if path == ['reports'] and method == 'POST':
        old = next((r for r in reports if r['request'] == body['clientRequestId']), None); item = items.get(body['itemId'])
        if not item or item['Type'] not in ('Movie', 'Series', 'Episode'): return fail(404, 'NOT_FOUND')
        if set(body) - {'itemId', 'category', 'description', 'clientRequestId', 'context'} or not 3 <= len(body['description']) <= 2000 or body['category'] not in ('playback_error', 'subtitle_missing', 'subtitle_error', 'other'): return fail(400, 'INVALID_REQUEST')
        place = {'workTitle': item.get('SeriesName', item['Name']), 'title': item['Name'], 'seasonNumber': item.get('ParentIndexNumber'), 'episodeNumber': item.get('IndexNumber'), 'itemId': item['Id']}
        row = old or {'request': body['clientRequestId'], 'id': f'report{len(reports) + 1}', 'category': body['category'], 'description': body['description'], 'context': body.get('context'), 'status': 'open', 'createdAt': stamp(datetime.datetime.now(datetime.timezone.utc))[:19] + 'Z', 'resolvedAt': None, 'resolution': None, 'location': place, 'diagnostics': None}
        if not old: reports.insert(0, row)
        return handler.send({'data': {'report': row, 'replayed': bool(old)}}, 200 if old else 201)
    if path[0] == 'reports' and path[2:] == ['diagnostics'] and method == 'PUT':
        if 'log' in word: return fail(503, 'DIAGNOSTICS_STORAGE_UNAVAILABLE')
        if 'big' in word and len(body['logText']) > 6000: return fail(413, 'DIAGNOSTICS_TOO_LARGE')
        next(r for r in reports if r['id'] == path[1])['diagnostics'] = {'bytes': len(body['logText'].encode()), 'truncated': body['truncated']}; return handler.send({'data': {'diagnostics': {}, 'replayed': False}}, 201)
    if path == ['me', 'reports']:
        told = {**(reports[-1] if reports else {}), 'request': '', 'id': 'report0', 'category': 'subtitle_missing', 'description': '没有中文字幕', 'status': 'resolved', 'createdAt': '2026-12-20T12:00:00Z', 'resolvedAt': '2026-12-21T09:30:00Z', 'resolution': '已经补上简体中文字幕，请重新打开这一集。', 'location': {'workTitle': '灯火之海', 'seasonNumber': 1, 'episodeNumber': 3}}
        rows = [*reports, told]; at = int(q.get('cursor', 0)); return handler.send({'data': {'items': [{k: v for k, v in r.items() if k != 'request'} for r in rows[at:at + int(q['limit'])]], 'nextCursor': None, 'totalCount': len(rows)}})
    return fail(404, 'NOT_FOUND')
def fault_case(handler, parts, q, body):
    """True when the request was answered here."""
    if parts[:2] == ['community', 'v1'] and (parts[2] == 'reports' or parts[2:4] == ['me', 'reports']): report_service(handler, parts[2:], q, body); return True
    if parts[:3] == ['community', 'v1', 'topics'] and parts[-1] == 'comments' and 'bare' in state.get('comments', ''): handler.send({'data': {'items': [], 'nextCursor': None}}); return True
    if parts[:2] == ['Items', 'many'] and parts[-1] == 'PlaybackInfo':
        source = json.loads(json.dumps(items['many']['MediaSources'][0])); source.update(SupportsDirectPlay=True, SupportsDirectStream=True, DefaultAudioStreamIndex=1, DefaultSubtitleStreamIndex=int(state.get('default', 3)), DirectStreamUrl='/videos/many/stream.mkv?MediaSourceId=msmany')
        for stream in source['MediaStreams'][3:]: stream.update(DeliveryMethod='External', DeliveryUrl=f"/Videos/many/msmany/Subtitles/{stream['Index']}/Stream.srt")
        handler.send({'MediaSources': [source], 'PlaySessionId': 'play-many'}); return True
    if parts[:2] == ['Videos', 'many'] and parts[-1].startswith('Stream.'):
        index = int(parts[-2]); time.sleep(300 if index < 12 else float(state.get('subtitle', 8)) if index == 12 else 1)
        handler.send(SRT.encode(), mime='text/plain; charset=utf-8') if index == 12 else handler.send(None, 404); return True
    return False

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def send(self, data=None, code=200, mime='application/json', headers=()):
        body = data if isinstance(data, bytes) else b'' if data is None else json.dumps(data, ensure_ascii=False).encode()
        self.send_response(code); self.send_header('Content-Type', mime); self.send_header('Content-Length', str(len(body)))
        for name, value in headers: self.send_header(name, value)
        self.end_headers(); self.wfile.write(body)
    def media(self):
        file = args.many if args.many and '/many/' in self.path else args.media; size = file.stat().st_size; match = re.match(r'bytes=(\d+)-(\d*)', self.headers.get('Range', '')); start = int(match[1]) if match else 0; end = min(size - 1, int(match[2])) if match and match[2] else size - 1
        if start >= size: return self.send(None, 416)
        self.send_response(206 if match else 200); self.send_header('Content-Type', 'video/x-matroska'); self.send_header('Accept-Ranges', 'bytes'); self.send_header('Content-Length', str(end - start + 1))
        if match: self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.end_headers()
        with file.open('rb') as file:
            file.seek(start); left = end - start + 1
            while left > 0:
                part = file.read(min(1 << 18, left))
                if not part: break
                self.wfile.write(part); left -= len(part)
    # For the player: the comments of a work's second episode come only between 40 and 50 s; _set?stall=<bytes> sends no more of a
    # film than that and leaves the line open, _set?cut=<bytes> hangs up there (0: as usual).
    def player_case(self, parts):
        if parts[:3] == ['api', 'v2', 'comment'] and parts[3].endswith('0002'):
            self.send({'count': 40, 'comments': [{'cid': n, 'p': f'{40 + n * .25:.2f},1,16777215,u', 'm': f'只在这里{n}'} for n in range(40)]}); return True
        stall = lambda: int(state.get('stall', 0)); limit = stall() or int(state.get('cut', 0))
        if parts[0].lower() != 'videos' or not limit or parts[-1].startswith('Stream.'): return False
        size = args.media.stat().st_size; match = re.match(r'bytes=(\d+)-', self.headers.get('Range', '')); start = int(match[1]) if match else 0
        self.send_response(206 if match else 200); self.send_header('Content-Type', 'video/x-matroska'); self.send_header('Accept-Ranges', 'bytes'); self.send_header('Content-Length', str(size - start))
        if match: self.send_header('Content-Range', f'bytes {start}-{size - 1}/{size}')
        self.end_headers()
        with args.media.open('rb') as file: file.seek(start); self.wfile.write(file.read(max(0, limit - start)))
        while stall(): time.sleep(.2)
        self.close_connection = True; return True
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
        if fault_case(self, parts, q, body) or self.player_case(parts): return
        if path == 'System/Info/Public': return self.send({'ServerName': '测试影院', 'Id': 'fixture1', 'Version': '4.9.1.80', 'ProductName': 'Emby Server'})
        if path == 'Users/AuthenticateByName':
            if body.get('Username') not in ('河', 'he') or body.get('Pw') != '1234': return self.send(None, 401)
            return self.send({'User': {'Id': 'u1', 'Name': '河'}, 'AccessToken': state['token'], 'ServerId': 'fixture1'})
        if len(parts) == 4 and parts[0] == 'Items' and parts[2] == 'Images' or len(parts) == 5 and parts[2:3] == ['Images']: return self.send(picture(parts[1], parts[3], int(q.get('MaxWidth', 400))), mime='image/png' if parts[3] == 'Logo' else 'image/jpeg')
        if parts[:3] == ['api', 'v2', 'search']: return self.send({'success': True, 'animes': [{'type': 'tvseries', 'bangumiId': '77', 'animeId': 77, 'animeTitle': q.get('keyword', '')}, {'type': 'tvseries', 'bangumiId': '78', 'animeId': 78, 'animeTitle': q.get('keyword', '') + ' 第二季'}]})
        if parts[:3] == ['api', 'v2', 'bangumi']: return self.send({'success': True, 'bangumi': {'episodes': [{'episodeId': int(parts[3]) * 10000 + n, 'episodeNumber': str(n), 'episodeTitle': f'第{n}话 潮声'} for n in range(1, 41)]}})
        if parts[:3] == ['api', 'v2', 'comment']: return self.send({'count': 400, 'comments': [{'cid': n, 'p': f'{n * .22:.2f},{5 if n % 40 == 0 else 1},{[16777215, 16760888, 7648741][n % 3]},u', 'm': ['前方高能', '灯塔亮了', '这段配乐太好听了', '来了来了', '第一次看哭了哈哈哈'][n % 5] + str(n)} for n in range(400)]})
        if parts[:3] == ['community', 'v1', 'anime']: return anime_service(self, parts[3:], q, body)
        if parts[0] == 'community': return comments.handle(self, parts, q, body)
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
        if path in ('Genres', 'Years'):
            pool = select({k: v for k, v in q.items() if k != 'SortBy'}); names = {g for x in pool for g in x.get('Genres', [])} if path == 'Genres' else {str(x['ProductionYear']) for x in pool if x.get('ProductionYear')}
            return self.send(page([{'Id': 'g' + n, 'Type': path[:-1], 'Name': n, 'UserData': {}} for n in sorted(names)], q))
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
    do_GET = do_POST = do_DELETE = do_PUT = safely
class Server(http.server.ThreadingHTTPServer): daemon_threads = True; allow_reuse_address = __import__('os').name != 'nt'  # On Windows two servers would share the port, and the older one answer.
print(f'{len(items)} items on http://127.0.0.1:{args.port}', flush=True); Server(('127.0.0.1', args.port), Handler).serve_forever()

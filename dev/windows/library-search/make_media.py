"""Build a throwaway media tree of .strm files with NFO titles for the local Emby test server."""
import random
import sys
from pathlib import Path
from xml.sax.saxutils import escape

root = Path(sys.argv[1])
bulk_movies = int(sys.argv[2]) if len(sys.argv) > 2 else 2500
bulk_series = int(sys.argv[3]) if len(sys.argv) > 3 else 300

# (name, original title, year)
MOVIES = [
    ('进击的巨人 剧场版 前篇', '劇場版 進撃の巨人 前編', 2014),
    ('长安三万里', '', 2023),
    ('重庆森林', '重慶森林', 1994),
    ('流浪地球2', 'The Wandering Earth II', 2023),
    ('绿皮书', 'Green Book', 2018),
    ('你的名字。', '君の名は。', 2016),
    ('千与千寻', '千と千尋の神隠し', 2001),
    ('天气之子', '天気の子', 2019),
    ('铃芽之旅', 'すずめの戸締まり', 2022),
    ('霸王别姬', '', 1993),
    ('無間道', 'Infernal Affairs', 2002),
    ('臥虎藏龍', 'Crouching Tiger, Hidden Dragon', 2000),
    ('让子弹飞', '', 2010),
    ('Pokémon: The First Movie', '', 1998),
    ('The Dark Knight', '', 2008),
    ('Dark City', '', 1998),
    ('星际穿越', 'Interstellar', 2014),
    ('哪吒之魔童降世', '', 2019),
    ('哪吒之魔童闹海', '', 2025),
    ('我不是药神', '', 2018),
    ('大话西游之月光宝盒', '西遊記第壹佰零壹回之月光寶盒', 1995),
    ('女神异闻录3 剧场版', 'PERSONA3 THE MOVIE', 2013),
    ('鬼灭之刃 无限列车篇', '劇場版「鬼滅の刃」無限列車編', 2020),
    ('航海王：红发歌姬', 'ONE PIECE FILM RED', 2022),
    ('２００１太空漫游', '2001: A Space Odyssey', 1968),
    ('Ａ計劃', 'Project A', 1983),
]
SERIES = [
    ('进击的巨人', '進撃の巨人', 2013),
    ('航海王', 'ONE PIECE', 1999),
    ('鬼灭之刃', '鬼滅の刃', 2019),
    ('乾隆王朝', '', 2003),
    ('芸汐传', '', 2018),
    ('長安十二時辰', '', 2019),
    ('Re:从零开始的异世界生活', 'Re:ゼロから始める異世界生活', 2016),
    ('葬送的芙莉莲', '葬送のフリーレン', 2023),
    ('孤独摇滚！', 'ぼっち・ざ・ろっく！', 2022),
    ('三体', '', 2023),
    ('甄嬛传', '', 2011),
    ('琅琊榜', '', 2015),
    ('漫长的季节', '', 2023),
    ('Breaking Bad', '', 2008),
    ('咒术回战', '呪術廻戦', 2020),
    ('间谍过家家', 'SPY×FAMILY', 2022),
    ('我推的孩子', '【推しの子】', 2023),
    ('繁花', '', 2023),
]

random.seed(20261201)
COMMON = ('的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经'
          '十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间'
          '样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常')

def nfo(tag, name, original, year):
    body = f'<title>{escape(name)}</title>' + (f'<originaltitle>{escape(original)}</originaltitle>' if original else '') + f'<year>{year}</year>'
    return f'<?xml version="1.0" encoding="utf-8" standalone="yes"?>\n<{tag}>{body}</{tag}>\n'

def safe(name):
    return ''.join('_' if c in '\\/:*?"<>|' else c for c in name).rstrip('. ')

def movie(name, original, year, index):
    stem = f'{safe(name)} ({year})'
    folder = root / 'Movies' / f'{index:05d} {stem}'
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f'{stem}.strm').write_text('http://127.0.0.1:9/none.mkv', encoding='utf-8')
    (folder / f'{stem}.nfo').write_text(nfo('movie', name, original, year), encoding='utf-8')

def series(name, original, year, index, episodes=2):
    folder = root / 'TV' / f'{index:05d} {safe(name)} ({year})'
    season = folder / 'Season 01'
    season.mkdir(parents=True, exist_ok=True)
    (folder / 'tvshow.nfo').write_text(nfo('tvshow', name, original, year), encoding='utf-8')
    for episode in range(1, episodes + 1):
        (season / f'{safe(name)} S01E{episode:02d}.strm').write_text('http://127.0.0.1:9/none.mkv', encoding='utf-8')

def title():
    return ''.join(random.choice(COMMON) for _ in range(random.randint(2, 9)))

index = 0
for entry in MOVIES:
    index += 1; movie(*entry, index)
for _ in range(bulk_movies):
    index += 1; movie(title(), '', random.randint(1960, 2026), index)
for entry in SERIES:
    index += 1; series(*entry, index)
for _ in range(bulk_series):
    index += 1; series(title(), '', random.randint(1980, 2026), index, 1)
# Added later; they come last so the folders above keep their numbers.
for entry in [('反叛的鲁路修', 'コードギアス 反逆のルルーシュ', 2006)]:
    index += 1; series(*entry, index)
print(index, 'works')

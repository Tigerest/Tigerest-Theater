#!/usr/bin/env python3
"""Generate native/librarySearchData.js, the character tables of the local title search.

Two tables come out of it:

  fold    pairs of characters, a variant followed by the simplified character
          the search reads it as: traditional forms (OpenCC's table, the copy
          the danmaku plugin already ships) and Japanese shinjitai (OpenCC's
          JPShinjitaiCharacters.txt, through the traditional form).
  pinyin  toneless Mandarin readings, each followed by the characters read
          that way. A character the fold table maps away has no entry of its
          own; its readings are listed under the character it becomes, so
          乾隆 (read as 干隆) still answers to "qianlong".

Sources, neither of them kept in the repository:

  Unihan_Readings.txt        https://www.unicode.org/Public/UCD/latest/ucd/Unihan.zip
  JPShinjitaiCharacters.txt  https://github.com/BYVoid/OpenCC (data/dictionary)

Usage:
  python tools/generate_search_tables.py --unihan <folder with Unihan_Readings.txt> \
      --shinjitai <JPShinjitaiCharacters.txt>
"""
import argparse
import re
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
T2S = ROOT / 'resources/mpv/plugins/uosc_danmaku/dicts/t2s_chars.lua'
OUTPUT = ROOT / 'native/librarySearchData.js'
# Readings in present-day use: the Unicode preferred reading, the 2013 list of
# standard characters, Xiandai Hanyu Cidian and the frequency list. kHanyuPinyin
# is left out; its historical readings would only add false matches.
READING_FIELDS = ('kMandarin', 'kTGHZ2013', 'kXHC1983', 'kHanyuPinlu')
COMMON_FIELDS = ('kTGHZ2013', 'kXHC1983', 'kHanyuPinlu')


def bmp(text):
    return len(text) == 1 and ord(text) < 0x10000


def han(code):
    return 0x3400 <= code <= 0x9FFF or code == 0x3007


def toneless(reading):
    # Decomposed, ü is u + a combining diaeresis; it is typed as v.
    text = unicodedata.normalize('NFD', reading.lower()).replace('u\u0308', 'v')
    text = ''.join(c for c in text if not unicodedata.combining(c))
    return text if re.fullmatch('[a-z]+', text) else ''


def read_readings(path):
    readings, common = {}, set()
    for line in path.read_text(encoding='utf-8').splitlines():
        if not line.startswith('U+'):
            continue
        point, field, value = line.split('\t')
        if field not in READING_FIELDS:
            continue
        code = int(point[2:], 16)
        if not han(code):
            continue
        if field in COMMON_FIELDS:
            common.add(code)
        for part in value.split():
            # "0352.091:gān", "105.130,105.140:gān", "gàn(1464)" and plain "gàn".
            syllable = toneless(part.split(':')[-1].split('(')[0])
            if not syllable:
                continue
            found = readings.setdefault(code, [])
            for name in (syllable, syllable.replace('v', 'u') if syllable[0] in 'ln' else syllable):
                if name not in found:
                    found.append(name)
    # The ideographic zero is a symbol to Unicode and has no reading there.
    readings.setdefault(0x3007, ['ling'])
    return readings, common


def read_t2s(path):
    pairs = {}
    for source, target in re.findall(r'\["(.+?)"\]\s*=\s*"(.+?)"', path.read_text(encoding='utf-8')):
        if bmp(source) and bmp(target) and source != target:
            pairs[source] = target
    return pairs


def read_shinjitai(path):
    pairs = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        if not line.strip() or line.startswith('#'):
            continue
        source, targets = line.split('\t')
        target = next((t for t in targets.split() if t != source), '')
        if bmp(source) and bmp(target):
            pairs[source] = target
    return pairs


def build_fold(t2s, shinjitai):
    def resolve(char):
        seen = set()
        while char not in seen:
            seen.add(char)
            # A character that is itself a traditional form follows that table.
            char = t2s.get(char) or (t2s.get(shinjitai[char], shinjitai[char]) if char in shinjitai else char)
        return char
    fold = {}
    for source in sorted(set(t2s) | set(shinjitai)):
        target = resolve(source)
        if target != source and han(ord(source)) and han(ord(target)):
            fold[source] = target
    return fold


def build_pinyin(readings, common, fold):
    groups = {}
    members = {}
    for source, target in fold.items():
        members.setdefault(target, []).append(source)
    for code in sorted(readings):
        char = chr(code)
        if char in fold:
            continue
        family = [code] + [ord(c) for c in members.get(char, [])]
        # Rare extension-A characters stay out unless a dictionary lists them.
        if code < 0x4E00 and code != 0x3007 and not any(c in common for c in family):
            continue
        names = []
        for member in family:
            for name in readings.get(member, []):
                if name not in names:
                    names.append(name)
        for name in names:
            groups.setdefault(name, []).append(char)
    return groups


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--unihan', required=True, type=Path, help='folder holding Unihan_Readings.txt')
    parser.add_argument('--shinjitai', required=True, type=Path, help='OpenCC JPShinjitaiCharacters.txt')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()

    readings, common = read_readings(args.unihan / 'Unihan_Readings.txt')
    fold = build_fold(read_t2s(T2S), read_shinjitai(args.shinjitai))
    groups = build_pinyin(readings, common, fold)
    fold_text = ''.join(source + target for source, target in sorted(fold.items()))
    pinyin_text = ''.join(name + ''.join(chars) for name, chars in sorted(groups.items()))
    assert "'" not in fold_text + pinyin_text and '\\' not in fold_text + pinyin_text
    text = ('// Generated by tools/generate_search_tables.py; do not edit by hand.\n'
            '// fold: pairs of a variant character and the simplified character the search reads it as,\n'
            '// from OpenCC (Apache 2.0). pinyin: toneless Mandarin readings, each followed by the\n'
            '// characters read that way, from the Unicode Han Database (Unicode License v3).\n'
            'window.TigerestSearchData = {\n'
            "    fold: '" + fold_text + "',\n"
            "    pinyin: '" + pinyin_text + "'\n"
            '};\n')
    with open(args.output, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(text)
    characters = sum(len(chars) for chars in groups.values())
    print(f'{args.output}: {len(fold)} folded characters, {len(groups)} readings, '
          f'{characters} character readings, {len(text.encode("utf-8"))} bytes')


if __name__ == '__main__':
    main()

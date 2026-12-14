#!/usr/bin/env python3
"""The danmaku emoji tables must describe the bundled Noto Emoji exactly.

modules/emoji.lua sends a code point to Noto Emoji only when the font has it;
a stale table would either send libass back into the per-frame fallback search
(a code point the font lacks) or leave a drawable emoji as a box.
"""

from __future__ import annotations

import hashlib
import re
import struct
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
FONT = ROOT / "resources/mpv/fonts/NotoEmoji-Variable.ttf"
LICENSE = ROOT / "resources/misc/NotoEmoji-OFL.txt"
MODULE = ROOT / "resources/mpv/plugins/uosc_danmaku/modules/emoji.lua"
FONT_SHA256 = "de6c18832938afc99caf132b39d6a30a19bac7f2e812e28db2535b4608d27551"
JOINERS = {0x200D, 0x20E3, 0xFE0E, 0xFE0F}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def cmap_code_points(data: bytes) -> set[int]:
    """Code points of the Windows Unicode full-repertoire (format 12) subtable."""
    tables = struct.unpack_from(">H", data, 4)[0]
    offset = None
    for index in range(tables):
        tag, _, start, _ = struct.unpack_from(">4sIII", data, 12 + index * 16)
        if tag == b"cmap":
            offset = start
    require(offset is not None, "font has no cmap table")
    count = struct.unpack_from(">H", data, offset + 2)[0]
    for index in range(count):
        platform, encoding, sub = struct.unpack_from(">HHI", data, offset + 4 + index * 8)
        if (platform, encoding) == (3, 10):
            table = offset + sub
            require(struct.unpack_from(">H", data, table)[0] == 12, "3/10 cmap is not format 12")
            groups = struct.unpack_from(">I", data, table + 12)[0]
            points: set[int] = set()
            for group in range(groups):
                first, last, _ = struct.unpack_from(">III", data, table + 16 + group * 12)
                points.update(range(first, last + 1))
            return points
    raise AssertionError("font has no Windows full-repertoire cmap")


def lua_ranges(source: str, name: str) -> set[int]:
    match = re.search(rf"local {name} = \{{(.*?)\n\}}", source, re.S)
    require(match is not None, f"{name} table not found in emoji.lua")
    numbers = [int(value, 16) for value in re.findall(r"0x([0-9A-Fa-f]+)", match.group(1))]
    require(len(numbers) % 2 == 0, f"{name} has an unpaired bound")
    points: set[int] = set()
    for first, last in zip(numbers[::2], numbers[1::2]):
        require(first <= last, f"{name} range {first:X}-{last:X} is reversed")
        points.update(range(first, last + 1))
    return points


def main() -> int:
    data = FONT.read_bytes()
    require(hashlib.sha256(data).hexdigest() == FONT_SHA256,
            "NotoEmoji-Variable.ttf differs from the font licenses.txt describes")
    require("SIL OPEN FONT LICENSE Version 1.1" in LICENSE.read_text(encoding="utf-8"),
            "Noto Emoji's OFL text is missing")
    require("misc/NotoEmoji-OFL.txt" in (ROOT / "resources/misc/licenses.txt").read_text(encoding="utf-8"),
            "licenses.txt does not name Noto Emoji")

    font = cmap_code_points(data)
    source = MODULE.read_text(encoding="utf-8")
    supplementary = lua_ranges(source, "SUPPLEMENTARY")
    bmp = lua_ranges(source, "BMP")
    presentation = lua_ranges(source, "PRESENTATION")

    expected_supplementary = {cp for cp in font if 0x10000 <= cp < 0xF0000}
    expected_bmp = {cp for cp in font if 0x80 <= cp < 0x10000} - JOINERS
    require(supplementary == expected_supplementary,
            "SUPPLEMENTARY differs from the font: "
            f"extra {sorted(hex(c) for c in supplementary - expected_supplementary)[:8]}, "
            f"missing {sorted(hex(c) for c in expected_supplementary - supplementary)[:8]}")
    require(bmp == expected_bmp,
            f"BMP differs from the font: extra {sorted(hex(c) for c in bmp - expected_bmp)[:8]}, "
            f"missing {sorted(hex(c) for c in expected_bmp - bmp)[:8]}")
    require(presentation <= font, f"PRESENTATION names code points the font lacks: "
            f"{sorted(hex(c) for c in presentation - font)}")
    require(JOINERS <= font and set(map(ord, "#*0123456789")) <= font,
            "font lacks the joiners or keycap bases emoji.lua sends to it")
    require('M.FONT = "Noto Emoji"' in source, "emoji.lua names another family")
    print(f"PASS emoji.lua covers the {len(font)} code points of Noto Emoji")
    return 0


if __name__ == "__main__":
    sys.exit(main())

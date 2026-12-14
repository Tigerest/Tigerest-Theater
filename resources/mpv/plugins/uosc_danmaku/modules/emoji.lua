-- Emoji runs of a comment, drawn with the bundled monochrome Noto Emoji.
--
-- libass draws comments from glyph outlines. On macOS the system answers an
-- emoji with Apple Color Emoji, which has bitmaps only, so libass draws the
-- danmaku font's empty box instead. libass also keeps no record of a failed
-- search: it repeats the whole font fallback for every such glyph on every OSD
-- render (about 3 ms per emoji, 40 ms with a dozen emoji comments on screen),
-- and the video drops frames while that runs. Naming Noto Emoji, which mpv
-- loads from its fonts directory, avoids the search entirely.
--
-- Windows is left alone: DirectWrite falls back to Segoe UI Emoji, whose
-- outlines libass can draw, and libass keeps a successful fallback.

local M = {}

M.FONT = "Noto Emoji"

-- Code points of NotoEmoji-Variable.ttf (Noto Emoji 3.002, Unicode 15.0),
-- as inclusive ranges. tests/test_danmaku_emoji_font.py checks these against
-- the font's cmap. Code points outside them stay with the danmaku font, whose
-- system fallback draws them today (mahjong tiles, alchemical symbols, ...).
local SUPPLEMENTARY = {
    0x1F004,0x1F004, 0x1F0CF,0x1F0CF, 0x1F170,0x1F171, 0x1F17E,0x1F17F, 0x1F18E,0x1F18E, 0x1F191,0x1F19A,
    0x1F1E6,0x1F1FF, 0x1F201,0x1F202, 0x1F21A,0x1F21A, 0x1F22F,0x1F22F, 0x1F232,0x1F23A, 0x1F250,0x1F251,
    0x1F300,0x1F321, 0x1F324,0x1F393, 0x1F396,0x1F397, 0x1F399,0x1F39B, 0x1F39E,0x1F3F0, 0x1F3F3,0x1F3F5,
    0x1F3F7,0x1F4FD, 0x1F4FF,0x1F53D, 0x1F549,0x1F54E, 0x1F550,0x1F567, 0x1F56F,0x1F570, 0x1F573,0x1F57A,
    0x1F587,0x1F587, 0x1F58A,0x1F58D, 0x1F590,0x1F590, 0x1F595,0x1F596, 0x1F5A4,0x1F5A5, 0x1F5A8,0x1F5A8,
    0x1F5B1,0x1F5B2, 0x1F5BC,0x1F5BC, 0x1F5C2,0x1F5C4, 0x1F5D1,0x1F5D3, 0x1F5DC,0x1F5DE, 0x1F5E1,0x1F5E1,
    0x1F5E3,0x1F5E3, 0x1F5E8,0x1F5E8, 0x1F5EF,0x1F5EF, 0x1F5F3,0x1F5F3, 0x1F5FA,0x1F64F, 0x1F680,0x1F6C5,
    0x1F6CB,0x1F6D2, 0x1F6D5,0x1F6D7, 0x1F6DC,0x1F6E5, 0x1F6E9,0x1F6E9, 0x1F6EB,0x1F6EC, 0x1F6F0,0x1F6F0,
    0x1F6F3,0x1F6FC, 0x1F7E0,0x1F7EB, 0x1F7F0,0x1F7F0, 0x1F90C,0x1F93A, 0x1F93C,0x1F945, 0x1F947,0x1F9FF,
    0x1FA70,0x1FA7C, 0x1FA80,0x1FA88, 0x1FA90,0x1FABD, 0x1FABF,0x1FAC5, 0x1FACE,0x1FADB, 0x1FAE0,0x1FAE8,
    0x1FAF0,0x1FAF8, 0xE0030,0xE0039, 0xE0061,0xE007A, 0xE007F,0xE007F
}

-- Covered below U+10000, without ASCII and the joiners handled below. These
-- start a run only when followed by U+FE0F, which asks for the emoji form.
local BMP = {
    0x00A9,0x00A9, 0x00AE,0x00AE, 0x203C,0x203C, 0x2049,0x2049, 0x2122,0x2122, 0x2139,0x2139, 0x2194,0x2199,
    0x21A9,0x21AA, 0x231A,0x231B, 0x2328,0x2328, 0x23CF,0x23CF, 0x23E9,0x23F3, 0x23F8,0x23FA, 0x24C2,0x24C2,
    0x25AA,0x25AB, 0x25B6,0x25B6, 0x25C0,0x25C0, 0x25FB,0x25FE, 0x2600,0x2604, 0x260E,0x260E, 0x2611,0x2611,
    0x2614,0x2615, 0x2618,0x2618, 0x261D,0x261D, 0x2620,0x2620, 0x2622,0x2623, 0x2626,0x2626, 0x262A,0x262A,
    0x262E,0x262F, 0x2638,0x263A, 0x2640,0x2640, 0x2642,0x2642, 0x2648,0x2653, 0x265F,0x2660, 0x2663,0x2663,
    0x2665,0x2666, 0x2668,0x2668, 0x267B,0x267B, 0x267E,0x267F, 0x2692,0x2697, 0x2699,0x2699, 0x269B,0x269C,
    0x26A0,0x26A1, 0x26A7,0x26A7, 0x26AA,0x26AB, 0x26B0,0x26B1, 0x26BD,0x26BE, 0x26C4,0x26C5, 0x26C8,0x26C8,
    0x26CE,0x26CF, 0x26D1,0x26D1, 0x26D3,0x26D4, 0x26E9,0x26EA, 0x26F0,0x26F5, 0x26F7,0x26FA, 0x26FD,0x26FD,
    0x2702,0x2702, 0x2705,0x2705, 0x2708,0x270D, 0x270F,0x270F, 0x2712,0x2712, 0x2714,0x2714, 0x2716,0x2716,
    0x271D,0x271D, 0x2721,0x2721, 0x2728,0x2728, 0x2733,0x2734, 0x2744,0x2744, 0x2747,0x2747, 0x274C,0x274C,
    0x274E,0x274E, 0x2753,0x2755, 0x2757,0x2757, 0x2763,0x2764, 0x2795,0x2797, 0x27A1,0x27A1, 0x27B0,0x27B0,
    0x27BF,0x27BF, 0x2934,0x2935, 0x2B05,0x2B07, 0x2B1B,0x2B1C, 0x2B50,0x2B50, 0x2B55,0x2B55, 0x3030,0x3030,
    0x303D,0x303D, 0x3297,0x3297, 0x3299,0x3299
}

-- Emoji_Presentation=Yes below U+10000 (Unicode emoji-data): drawn as emoji
-- without a selector. On macOS the ones the system cannot draw as text are
-- 23E9-23EC 2705 270A 270B 2728 274C 274E 2753-2755 2757 2795-2797 27B0 27BF
-- 2B55; the rest of this list follows the same rule for one look.
local PRESENTATION = {
    0x231A,0x231B, 0x23E9,0x23EC, 0x23F0,0x23F0, 0x23F3,0x23F3, 0x25FD,0x25FE, 0x2614,0x2615,
    0x2648,0x2653, 0x267F,0x267F, 0x2693,0x2693, 0x26A1,0x26A1, 0x26AA,0x26AB, 0x26BD,0x26BE,
    0x26C4,0x26C5, 0x26CE,0x26CE, 0x26D4,0x26D4, 0x26EA,0x26EA, 0x26F2,0x26F3, 0x26F5,0x26F5,
    0x26FA,0x26FA, 0x26FD,0x26FD, 0x2705,0x2705, 0x270A,0x270B, 0x2728,0x2728, 0x274C,0x274C,
    0x274E,0x274E, 0x2753,0x2755, 0x2757,0x2757, 0x2795,0x2797, 0x27B0,0x27B0, 0x27BF,0x27BF,
    0x2B1B,0x2B1C, 0x2B50,0x2B50, 0x2B55,0x2B55,
}

local ZWJ, VS15, VS16, KEYCAP = 0x200D, 0xFE0E, 0xFE0F, 0x20E3
-- After a backslash libass reads "{" as a literal brace, so a tag there would
-- show as text. A word joiner separates them and draws nothing.
local WORD_JOINER = "\226\129\160"

local function within(ranges, cp)
    local lo, hi = 1, #ranges / 2
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if cp < ranges[mid * 2 - 1] then hi = mid - 1
        elseif cp > ranges[mid * 2] then lo = mid + 1
        else return true end
    end
    return false
end

local function keycap_base(cp)
    return cp == 0x23 or cp == 0x2A or (cp >= 0x30 and cp <= 0x39)
end

local function covered(cp)
    return within(SUPPLEMENTARY, cp) or within(BMP, cp) or keycap_base(cp)
end

-- UTF-8 code points with their byte spans. Malformed bytes become U+FFFD of
-- one byte, so the spans always tile the string.
local function decode(text)
    local cps, starts, stops = {}, {}, {}
    local i, n = 1, #text
    while i <= n do
        local b = text:byte(i)
        local len, cp = 1, 0xFFFD
        if b < 0x80 then cp = b
        elseif b >= 0xC2 and b < 0xE0 then len = 2
        elseif b >= 0xE0 and b < 0xF0 then len = 3
        elseif b >= 0xF0 and b < 0xF5 then len = 4
        end
        if len > 1 then
            local value, ok = b % (2 ^ (7 - len)), i + len - 1 <= n
            for k = i + 1, i + len - 1 do
                local c = ok and text:byte(k)
                if not c or c < 0x80 or c > 0xBF then ok = false break end
                value = value * 64 + (c - 0x80)
            end
            if ok then cp = value else len, cp = 1, 0xFFFD end
        end
        cps[#cps + 1], starts[#starts + 1], stops[#stops + 1] = cp, i, i + len - 1
        i = i + len
    end
    return cps, starts, stops
end

local function starts_run(cps, i)
    local cp, nxt = cps[i], cps[i + 1]
    if cp >= 0xE0000 then return false end -- tag characters only follow a flag
    if within(SUPPLEMENTARY, cp) or within(PRESENTATION, cp) then return true end
    if nxt == VS16 and covered(cp) then return true end
    return nxt == KEYCAP and keycap_base(cp)
end

local function continues(cps, i)
    local cp = cps[i]
    if cp == nil then return 0 end
    if cp == VS16 or cp == VS15 or cp == KEYCAP or (cp >= 0xE0020 and cp <= 0xE007F) then return 1 end
    if cp == ZWJ and cps[i + 1] and covered(cps[i + 1]) then return 2 end
    if starts_run(cps, i) then return 1 end
    return 0
end

-- Byte spans {first, last} of the emoji runs in text.
function M.runs(text)
    local cps, starts, stops = decode(text)
    local runs, i = {}, 1
    while i <= #cps do
        if starts_run(cps, i) then
            local first = i
            i = i + 1
            local step = continues(cps, i)
            while step > 0 do
                i = i + step
                step = continues(cps, i)
            end
            runs[#runs + 1] = {starts[first], stops[i - 1]}
        else
            i = i + 1
        end
    end
    return runs
end

-- escape(text) is the plugin's ASS escaping. Returns the escaped comment with
-- each emoji run set in M.FONT and the text after it back in base_font.
function M.ass_text(text, escape, base_font)
    local runs = M.runs(text)
    if #runs == 0 then return (escape(text)) end
    local out, last = {}, 1
    for _, run in ipairs(runs) do
        local plain = text:sub(last, run[1] - 1)
        out[#out + 1] = (escape(plain))
        if plain:sub(-1) == "\\" then out[#out + 1] = WORD_JOINER end
        out[#out + 1] = "{\\fn" .. M.FONT .. "}"
        out[#out + 1] = (escape(text:sub(run[1], run[2])))
        last = run[2] + 1
        if last <= #text then out[#out + 1] = "{\\fn" .. base_font .. "}" end
    end
    out[#out + 1] = (escape(text:sub(last)))
    return table.concat(out)
end

return M

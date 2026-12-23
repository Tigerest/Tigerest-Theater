-- The drawing of the control bar with stubs. mpv lays every line of the interface out again at
-- each refresh of the display, so a sign with its soft dark edge has to be one line, not two.
local root = arg[1]
package.path = root .. '/?.lua;' .. root .. '/?/init.lua;' .. package.path
local ass_mt = {} ass_mt.__index = ass_mt
function ass_mt:new_event() if #self.text > 0 then self.text = self.text .. '\n' end end
assdraw = {ass_new = function() return setmetatable({text = '', scale = 4}, ass_mt) end}
function clamp(low, value, high) return math.max(low, math.min(value, high)) end
function round(n) return math.floor(n + 0.5) end
function ass_escape(s) return s end
function opacity_to_alpha(n) return 255 - math.ceil(255 * n) end
mp = {get_property_native = function() end}
fg, bg, fgt, bgt, fga = 'ffffff', '000000', '000000', 'ffffff', 'ffffff'
config = {font = 'Microsoft YaHei UI', opacity = {}}
state = {platform = 'windows', scale = 1, hidpi_scale = 1, radius = 4}
display = {width = 1920, height = 1080}

local function draw(shaded)
  options = {font_bold = false, text_border = 1.2, bar_shade = shaded}
  dofile(root .. '/lib/ass.lua')
  local stage = dofile(root .. '/lib/stage.lua')
  local pen = stage.bar_pen(1, 1)
  pen:text(100, 200, '选集', 22, {an = 5})
  pen:icon(300, 200, 'fullscreen', 31, {alpha = 0.86})
  local lines = {}
  for line in pen.ass.text:gmatch('[^\n]+') do lines[#lines + 1] = line end
  return lines, stage
end

local lines, stage = draw(false)
assert(#lines == 2, 'one line for the text and one for the icon, got ' .. #lines)
for _, line in ipairs(lines) do
  assert(tonumber(line:match('\\bord([%d.]+)')) > 1, 'a dark edge: ' .. line)
  assert(tonumber(line:match('\\blur([%d.]+)')) > 1, 'a soft one: ' .. line)
  assert(line:find('\\3c&H000000', 1, true) and line:find('\\3a&H', 1, true), 'black, with an opacity of its own: ' .. line)
end
-- On the shade nothing needs an edge; what asks for one still gets it.
lines, stage = draw(true)
for _, line in ipairs(lines) do assert(tonumber(line:match('\\bord([%d.]+)')) == 0, line) end
local pen = stage.bar_pen(1, 1)
pen:text(10, 10, '06:49', 28, {halo = true})
assert(tonumber(pen.ass.text:match('\\bord([%d.]+)')) > 1, pen.ass.text)
print('PASS a sign on the picture is one line with a soft edge')

-- A plot: Latin words stay whole, Chinese breaks anywhere, and nothing is lost.
local plot = "Tomoki lives alone at his parents' house, since his childhood; an angel-like girl falls from the sky."
local broken, words = stage.lines(plot, 20, 220, 99), {}
for word in plot:gmatch('[^ ]+') do words[#words + 1] = word end
assert(#broken > 4 and table.concat(broken, ' '):gsub('%- ', '-') == plot, table.concat(broken, '/'))
for _, line in ipairs(broken) do
  assert(stage.width(line, 20) <= 240, line)
  for word in line:gmatch('[^ ]+') do
    local whole = false
    for _, w in ipairs(words) do whole = whole or w == word or (w == 'angel-like' and (word == 'angel-' or word == 'like')) end
    assert(whole, 'a word in two: ' .. line)
  end
end
local mixed = stage.lines('平凡的少年樱井智树遇见了从天而降的Ikaros，日常从此改变。', 20, 200, 9)
assert(#mixed >= 3 and table.concat(mixed) == '平凡的少年樱井智树遇见了从天而降的Ikaros，日常从此改变。', table.concat(mixed, '/'))
assert(table.concat(mixed, '/'):find('Ikaros', 1, true), table.concat(mixed, '/'))
assert(stage.width(mixed[1], 20) > 170, 'Chinese fills its line: ' .. mixed[1])
local long = stage.lines(('w'):rep(80), 20, 200, 9)
assert(#long > 3 and table.concat(long) == ('w'):rep(80), 'a word wider than a line breaks')
local cut = stage.lines(plot, 20, 300, 2)
assert(#cut == 2 and cut[2]:sub(-3) == '…', table.concat(cut, '/'))
print('PASS words are not broken between lines')

-- mpv uploads every shape as a picture of the shape's size: a frame may not be one of a card's size.
local shapes
function ass_mt:draw_start() shapes[#shapes + 1] = {math.huge, math.huge, -math.huge, -math.huge} end
function ass_mt:draw_stop() end
local function points(_, ...)
  local all, box = {...}, shapes[#shapes]
  for i = 1, #all - 1, 2 do
    box[1], box[2] = math.min(box[1], all[i]), math.min(box[2], all[i + 1])
    box[3], box[4] = math.max(box[3], all[i]), math.max(box[4], all[i + 1])
  end
end
ass_mt.move_to, ass_mt.line_to, ass_mt.bezier_curve, ass_mt.rect_cw = points, points, points, points
function ass_mt:round_rect_cw(ax, ay, bx, by) points(self, ax, ay, bx, by) end
ass_mt.round_rect_ccw = ass_mt.round_rect_cw
local function frame(k, on, ...)
  options.page_frames, shapes = on, {}
  local on_page = stage.pen(k, 1)
  on_page:frame(...)
  return shapes, on_page.ass.text
end
for _, k in ipairs({1, 1.5, 2}) do
  local card = frame(k, true, 1309, 64, 547, 952)
  assert(#card == 4, 'four sides, got ' .. #card)
  local ax, ay, bx, by = math.huge, math.huge, -math.huge, -math.huge
  for _, s in ipairs(card) do
    assert((s[3] - s[1]) * (s[4] - s[2]) <= 12000 * k, 'a thin one: ' .. table.concat(s, ' '))
    for i = 1, 4 do assert(s[i] == round(s[i]), 'on whole pixels: ' .. s[i]) end
    ax, ay, bx, by = math.min(ax, s[1]), math.min(ay, s[2]), math.max(bx, s[3]), math.max(by, s[4])
  end
  assert(ax == round(1309 * k) and ay == round(64 * k) and bx == round(1856 * k) and by == round(1016 * k), 'as large as the card')
  assert(#frame(k, true, 1480, 900, 340, 36, {cells = {60, 130}}) == 1, 'a small one, with its cells, is one shape')
end
local none, text = frame(1, false, 1309, 64, 547, 952)
assert(#none == 0 and text == '', 'page_frames=no draws none')
-- An upright video leaves the plot no room on the page of the next episode. That was the end of uosc.
assert(#stage.lines('一二三四五六七八九十', 20, 100, 0) == 0, 'no line where there is room for none')
assert(#stage.lines('一二三四五六七八九十', 20, 100, 2) == 2, 'as many as there is room for')
print('PASS a frame is four thin strips and nothing as large as the card')

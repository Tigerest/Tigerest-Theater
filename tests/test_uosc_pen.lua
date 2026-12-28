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

-- An upright video on the pages: at the end of an episode the card under it had no height left, and
-- beside the settings the time ran into the buttons.
package.preload['elements/Element'] = function() return {} end
package.preload['lib/emby_playlist'] = function() return {} end
function class(base) return setmetatable({}, {__index = base}) end
function format_time(_, most) return most < 3600 and '05:23' or '00:05:23' end
function mp.get_property() return 'bt.1886' end
_G.stage, seek_picture = stage, {hide = function() end}
config.timeline_step, state.time, state.duration = 0, 323, 330
local video, pages = dofile(root .. '/elements/TigerestStage.lua'), dofile(root .. '/elements/TigerestPages.lua')
Elements = {tigerest_stage = video, tigerest_pages = pages, timeline = {}, v = function() end}
pages.stills, pages.details, pages.at = {}, {items = {b = {minutes = 24, plot = ('很长的内容，'):rep(40)}}}, 2
pages.queue = {{Name = '一'}, {Name = '二'}, {Name = '第三集', PlaylistItemId = 'b'}}

local drawn
local paper = {k = 1, box = function() end, zone = function() end, column = function() end} -- a pen that takes notes
function paper:frame(x, y, w, h) drawn.frames[#drawn.frames + 1] = {x = x, y = y, w = w, h = h} end
function paper:text(x, y, words) drawn[words] = {x = x, y = y} end
function paper:button(x, y, words) drawn[words] = {x = x, y = y} end
function paper:icon(x, _, name, size) drawn[name] = {left = x - size / 2, right = x + size / 2} end

for _, window in ipairs({{1920, 1080}, {1280, 720}, {1350, 1080}, {3840, 1080}, {1080, 1920}, {1000, 1000}, {1100, 900}}) do
  display.width, display.height = window[1], window[2]
  local vw, vh, _, upright = stage.page_size()
  for _, aspect in ipairs({2.39, 16 / 9, 4 / 3, 1, 9 / 16, 9 / 21}) do
    local case = ('%dx%d %.2f '):format(window[1], window[2], aspect)
    video.aspect, drawn = aspect, {frames = {}}
    pages:draw_next(paper, vw, vh, upright)
    local left, _, right, bottom = video:seat('next')
    for _, card in ipairs(drawn.frames) do assert(card.w > 100 and card.h > 90 and card.y + card.h < vh, case .. 'a card in the window') end
    local said, stay, facts = drawn['这一集快放完了'], drawn['留在片尾'], drawn['24 分钟']
    if upright then
      assert(said.x > right and drawn['第三集'].y + 24 < vh, case .. 'beside the video, and all of it in the window')
    else
      assert(bottom + 30 < said.y and stay.y + 30 < facts.y and facts.y < drawn.frames[1].y + drawn.frames[1].h, case .. 'one under the other')
      if window[1] < 3000 and aspect > 1.2 then assert(math.abs(right - left - vw / 4) < 0.01, case .. 'as large as it was') end
      for _, duration in ipairs({330, 7200}) do
        state.duration, drawn = duration, {frames = {}}
        stage.page = 'set'
        pages:draw_around(paper, vh)
        local from, _, to = video:seat('set')
        for words, at in pairs(drawn) do
          if words:find('^%d') then assert(at.x + stage.width(words, 21) + 10 < drawn.skip_previous.left, case .. words .. ' ends before the buttons') end
        end
        assert(from + 24 <= drawn.skip_previous.left and drawn.skip_next.right <= to - 24, case .. 'all buttons under the video')
        assert(drawn.skip_previous.right + 8 < drawn.replay_10.left and drawn.replay_10.right + 8 < drawn.pause.left, case .. 'apart')
        local all = format_time(323, duration)
        if aspect > 1.2 then assert(drawn[all .. ' / ' .. all], case .. 'with the length') end
      end
      state.duration = 330
    end
  end
end
print('PASS an upright video leaves the pages their room')

-- A preset chosen while the picture is on its way stands, also the one without filters, which is just what stands
-- there meanwhile.
local values = {}
mp.get_property_native = function(name) return values[name] end
mp.get_property = mp.get_property_native
mp.set_property_native = function(name, value) values[name] = value end
local current, switching = 'user-data/profile_menu/current', 'user-data/profile_menu/switching'
local function is(shaders, scale, case)
  assert(#values['glsl-shaders'] == shaders and values.scale == scale, case .. ': ' .. #values['glsl-shaders'] .. ' ' .. values.scale)
end
local function preset(name, shaders, scale)
  values[current], values['glsl-shaders'] = name, shaders
  values.scale, values.cscale, values.dscale = scale, scale, scale
end
preset('default', {'a', 'b'}, 'ewa_lanczos')
video:light(true); is(0, 'bilinear', 'light on the way')
video:light(false); is(2, 'ewa_lanczos', 'as it was')
video:light(true); preset('original', {}, 'bilinear')
video:light(false); is(0, 'bilinear', 'without filters, chosen on the way')
video:light(true); preset('mine', {}, 'spline36')
video:light(false); is(0, 'spline36', 'another one without shaders')
preset('default', {'a', 'b'}, 'ewa_lanczos')
video:light(true); values[current] = 'mine'   -- which says nothing of the scalers
video:light(false); is(0, 'bilinear', 'nothing told apart from the one without filters')
-- Half of it is there when the move begins: nothing is kept, nothing put back.
preset('default', {}, 'ewa_lanczos'); values[switching] = true
video:light(true); is(0, 'ewa_lanczos', 'left alone')
preset('original', {}, 'bilinear'); values[switching] = false
video:light(false); is(0, 'bilinear', 'and not put back')
-- Or when it ends.
preset('default', {'a', 'b'}, 'ewa_lanczos')
video:light(true); values[switching] = true
video:light(false); is(0, 'bilinear', 'the rest comes from the client')
print('PASS a preset chosen on the way stands')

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

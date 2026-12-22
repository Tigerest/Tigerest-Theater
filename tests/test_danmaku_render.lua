-- Drive uosc_danmaku's renderer with stubs: a comment that stands still is sent to mpv once,
-- one that crosses the screen at every step, and nothing but mpv's own fields is in an overlay
-- (mpv refuses the whole overlay otherwise).
local root = arg[1]
package.path = root .. '/?.lua;' .. root .. '/modules/?.lua;' .. package.path
local noop = function() end
package.preload['mp.msg'] = function() return {info=noop, verbose=noop, warn=noop, debug=noop, log=noop, error=function(m) error(m) end} end
package.preload['mp.utils'] = function() return setmetatable({}, {__index=function() return noop end}) end

local overlays, observers = {}, {}
local FIELDS = {format=true, id=true, data=true, res_x=true, res_y=true, z=true, hidden=true, compute_bounds=true, sent=true, update=true, remove=true}
mp = setmetatable({}, {__index=function() return noop end})
rawset(mp, 'create_osd_overlay', function(format)
  local o = {format=format, data='', res_x=0, res_y=720, z=0, sent={}}
  function o:update()
    for k in pairs(self) do assert(FIELDS[k], 'mpv does not know the field ' .. tostring(k)) end
    self.sent[#self.sent + 1] = self.data
  end
  function o:remove() self.data = '' self.sent[#self.sent + 1] = false end
  overlays[#overlays + 1] = o
  return o
end)
rawset(mp, 'observe_property', function(name, _, fn) observers[name] = fn end)
rawset(mp, 'add_timeout', function(_, fn) return {timeout=0, kill=noop, resume=noop, is_enabled=function() return false end, fn=fn} end)
rawset(mp, 'get_time', function() return 0 end)

options = {fontname='sans-serif', fontsize=50, scrolltime=10, fixtime=5, displayarea=1.0, opacity=0.7, outline=1, shadow=0, bold=false, message_x=30, message_y=84}
ENABLED, DELAY, DELAY_PROPERTY, HAS_DANMAKU, DANMAKU_COUNT = true, 0, 'user-data/d', 'user-data/h', 'user-data/c'
function binary_search(list, target, key)
  for i, item in ipairs(list) do if key(item) >= target then return i end end
  return #list + 1
end
get_danmaku_visibility, set_danmaku_visibility = function() return true end, noop
dofile(root .. '/modules/render.lua')
assert(#overlays >= 2, 'one overlay for what moves, one for what stands still')
observers['osd-width'](nil, 1920)
observers['osd-height'](nil, 1080)

COMMENTS = {
  {start_time=10, end_time=20, layer=0, style='R2L', move={2000, 60, -100, 60}, text='{\\move(2000,60,-100,60)}{\\c&HFFFFFF&}慢慢看'},
  {start_time=10, end_time=15, layer=1, style='TOP', pos={960, 30}, text='{\\pos(960,30)}{\\c&HFFFFFF&}名场面'},
}
local low, high = overlays[1], overlays[2]
low.sent, high.sent = {}, {}
for step = 0, 9 do render(11 + step / 60) end
assert(#low.sent == 10, 'a moving comment goes at every step, got ' .. #low.sent)
assert(#high.sent == 1, 'a still comment goes once, got ' .. #high.sent)
local seen = {}
for _, data in ipairs(low.sent) do
  local x = assert(tonumber(data:match('\\pos%((%-?[%d.]+),')), data)
  assert(not data:find('\\move', 1, true), 'the place is worked out here: ' .. data)
  assert(not seen[#seen] or x < seen[#seen], 'to the left at every step')
  seen[#seen + 1] = x
end
-- Gone, and back at the same place: it has to be sent again.
render(16)
assert(high.sent[#high.sent] == '', 'the still comment is over')
render(11)
assert(high.sent[#high.sent]:find('名场面', 1, true), 'and comes back after seeking')
-- The picture has made room for a page: comments shrink into it with the text they had.
observers['user-data/tigerest/stage/rect'](nil, {l=0.25, t=0.25, s=0.5})
render(11)
local x, y = high.sent[#high.sent]:match('\\pos%(([%d.]+),([%d.]+)%)')
assert(high.res_x == 3840 and high.res_y == 2160, 'half the size, got ' .. high.res_x .. 'x' .. high.res_y)
assert(tonumber(x) == 960 * 2 and tonumber(y) == 30 + 0.25 * 2160, 'inside the picture, got ' .. x .. ',' .. y)
print('PASS comments are sent to mpv only when they change')

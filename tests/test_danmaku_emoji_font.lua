-- Drive uosc_danmaku's ASS conversion with stubs: on macOS emoji runs name the
-- bundled Noto Emoji, the lanes stay those of the plain text, and other
-- platforms keep the text as it was.
local root = arg[1]
package.path = root .. '/?.lua;' .. root .. '/modules/?.lua;' .. package.path
local noop = function() end
package.preload['mp.msg'] = function() return {info=noop, verbose=noop, warn=noop, error=noop, debug=noop} end
package.preload['mp.utils'] = function() return setmetatable({}, {__index=function() return function() return nil end end}) end

local function convert(platform)
  for _, name in ipairs({'modules/parse', 'modules/emoji', 'modules/utils'}) do package.loaded[name] = nil end
  mp = setmetatable({}, {__index=function() return function() return nil end end})
  local fields = {get_property=function() return nil end, get_property_number=function() return nil end,
        get_property_native=function(name) if name == 'platform' then return platform end end,
        register_event=noop, observe_property=noop, add_key_binding=noop, register_script_message=noop,
        command_native=function() return '/nonexistent/blacklist' end, get_script_directory=function() return root end}
  for k, v in pairs(fields) do rawset(mp, k, v) end
  options = {fontsize=50, scrolltime=15, fixtime=5, max_screen_danmaku=0, merge_tolerance=-1, merge_without_style=false,
             displayarea=1.0, chConvert=0, blacklist_path='', bold=true, outline=1, shadow=0, opacity=0.7,
             fontname='Hiragino Sans GB'}
  show_message = noop
  dofile(root .. '/modules/utils.lua')
  dofile(root .. '/modules/parse.lua')
  DANMAKU = {sources = {['fixture'] = {data = {
    {time=10, type=1, color=0xffffff, text='一個讚👍🏻'},
    {time=10, type=1, color=0xffffff, text='👍👍👍'},
    {time=11, type=1, color=0xffffff, text='ok 👌 好'},
    {time=11, type=5, color=0xffffff, text='😼帥'},
    {time=12, type=1, color=0xffffff, text='♥ ☆ ○ 文字'},
    {time=12, type=1, color=0xffffff, text='👨‍👩‍👧 🇨🇳 1️⃣ ✅'},
    {time=13, type=1, color=0xffffff, text='反斜杠\\😺'},
    {time=13, type=1, color=0xffffff, text='{x}🐱'},
  }}}}
  convert_danmaku_to_ass_events(true)
  assert(type(COMMENTS) == 'table' and #COMMENTS == 8, 'eight events, got ' .. tostring(COMMENTS and #COMMENTS))
  local by = {}
  for _, e in ipairs(COMMENTS) do by[e.clean_text] = e end
  return by
end

local mac, windows = convert('darwin'), convert('windows')
local function body(e) return (e.text:gsub('^{\\move%b()}{\\c&H%x+&}', ''):gsub('^{\\pos%b()}{\\c&H%x+&}', '')) end

local wanted = {
  ['一個讚👍🏻'] = '一個讚{\\fnNoto Emoji}👍🏻',
  ['👍👍👍'] = '{\\fnNoto Emoji}👍👍👍',
  ['ok 👌 好'] = 'ok {\\fnNoto Emoji}👌{\\fnHiragino Sans GB} 好',
  ['😼帥'] = '{\\fnNoto Emoji}😼{\\fnHiragino Sans GB}帥',
  ['♥ ☆ ○ 文字'] = '♥ ☆ ○ 文字',
  ['👨‍👩‍👧 🇨🇳 1️⃣ ✅'] = '{\\fnNoto Emoji}👨‍👩‍👧{\\fnHiragino Sans GB} {\\fnNoto Emoji}🇨🇳{\\fnHiragino Sans GB} '
      .. '{\\fnNoto Emoji}1️⃣{\\fnHiragino Sans GB} {\\fnNoto Emoji}✅',
  -- A word joiner keeps the backslash from turning the tag into text.
  ['反斜杠\\😺'] = '反斜杠\\\\\226\129\160{\\fnNoto Emoji}😺',
  ['{x}🐱'] = '\\{x\\}{\\fnNoto Emoji}🐱',
}
for clean, text in pairs(wanted) do
  local m, w = mac[clean], windows[clean]
  assert(m and w, 'missing event ' .. clean)
  assert(body(m) == text, ('macOS %q: got %q'):format(clean, body(m)))
  assert(not w.text:find('Noto Emoji', 1, true), 'windows keeps the system fallback: ' .. w.text)
  assert(m.style == w.style and m.start_time == w.start_time, 'same timing for ' .. clean)
  assert((m.move and m.move[1] == w.move[1] and m.move[2] == w.move[2] and m.move[3] == w.move[3])
      or (m.pos and m.pos[1] == w.pos[1] and m.pos[2] == w.pos[2]), 'same lane and width for ' .. clean)
end
print('PASS macOS danmaku name Noto Emoji for emoji runs; lanes and Windows text unchanged')

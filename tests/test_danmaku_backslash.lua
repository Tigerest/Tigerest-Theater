-- Drive uosc_danmaku's ASS conversion with stubs: a backslash in a comment is
-- drawn once, and neither it nor the comment's own braces turn into a line
-- break, a hard space or a style tag (libass reads \N, \n, \h, \{ and \}).
local root = arg[1]
package.path = root .. '/?.lua;' .. root .. '/modules/?.lua;' .. package.path
local noop = function() end
package.preload['mp.msg'] = function() return {info=noop, verbose=noop, warn=noop, error=noop, debug=noop} end
package.preload['mp.utils'] = function() return setmetatable({}, {__index=function() return function() return nil end end}) end
mp = setmetatable({}, {__index=function() return function() return nil end end})
local fields = {get_property=function() return nil end, get_property_number=function() return nil end, get_property_native=function() return nil end,
      register_event=noop, observe_property=noop, add_key_binding=noop, register_script_message=noop,
      command_native=function() return '/nonexistent/blacklist' end, get_script_directory=function() return root end}
for k, v in pairs(fields) do rawset(mp, k, v) end
options = {fontsize=50, scrolltime=15, fixtime=5, max_screen_danmaku=0, merge_tolerance=-1, merge_without_style=false, displayarea=1.0,
           chConvert=0, blacklist_path='', bold=false, outline=1, shadow=0, opacity=0.7}
show_message = noop
dofile(root .. '/modules/utils.lua')
dofile(root .. '/modules/parse.lua')

local WJ = '\226\129\160'
-- The comment as typed, and the text libass is given after the position and colour tags.
local cases = {
  {'C:\\Users\\番剧', 'C:\\Users\\番剧'},
  {'¯\\_(ツ)_/¯', '¯\\_(ツ)_/¯'},
  {'不换行\\N不空格\\h不\\n', '不换行\\' .. WJ .. 'N不空格\\' .. WJ .. 'h不\\' .. WJ .. 'n'},
  {'{\\b1}不加粗', '\\{\\b1\\}不加粗'},
  {'\\{括号\\}', '\\' .. WJ .. '\\{括号\\' .. WJ .. '\\}'},
  {'结尾\\', '结尾\\' .. WJ},
  {'两道\\\\', '两道\\\\' .. WJ},
  {'换\nline', '换\\Nline'},
  -- A merged comment's count is appended to its text and set in bold italics.
  {'斜杠\\x3', '斜杠\\' .. WJ .. '{\\b1\\i1}x3'},
  {'普通x12', '普通{\\b1\\i1}x12'},
}
local data = {}
for i, case in ipairs(cases) do data[i] = {time=10 + i, type=1, color=0xffffff, text=case[1]} end
DANMAKU = {sources = {['fixture'] = {data = data}}}
convert_danmaku_to_ass_events(true)
assert(type(COMMENTS) == 'table' and #COMMENTS == #cases, #cases .. ' events, got ' .. tostring(COMMENTS and #COMMENTS))
local by = {}
for _, e in ipairs(COMMENTS) do by[e.clean_text] = e end
local function body(e) return (e.text:gsub('^{\\move%b()}{\\c&H%x+&}', '')) end
for _, case in ipairs(cases) do
  local e = by[case[1]]
  assert(e, 'an event for ' .. case[1])
  assert(body(e) == case[2], ('%q became %q, not %q'):format(case[1], body(e), case[2]))
end
print('PASS a danmaku backslash is drawn once and reads as nothing else')

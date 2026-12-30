-- The menu of the picture settings with stubs for mpv: what it offers, and what a choice sends.
local values, sent = {}, {}
local bindings, messages = {}, {}
package.preload.mp = function()
  return {
    get_property = function(name) return values[name] end,
    get_property_native = function(name) return values[name] end,
    commandv = function(...) sent[#sent + 1] = {...} end,
    register_script_message = function(name, fn) messages[name] = fn end,
    add_key_binding = function(_, name, fn) bindings[name] = fn end,
    observe_property = function() end,
    register_event = function() end,
  }
end
package.preload['mp.utils'] = function() return {format_json = function(t) return t end, parse_json = function() end} end
dofile(arg[1] .. '/profile_menu.lua')

local function open()
  sent = {}
  bindings.open()
  local last = sent[#sent]
  assert(last[1] == 'script-message-to' and last[2] == 'uosc' and last[3] == 'open-menu', 'a menu')
  return last[4].items
end
local function entry()
  for _, item in ipairs(open()) do if item.title == 'NVIDIA 帧生成' then return item end end
end

-- Not on a computer that cannot do it, nor before that is known.
assert(#open() == 4 and not entry())
values['user-data/tigerest/vfg'] = {available = false, mode = -1, factor = 0}
assert(#open() == 4 and not entry())
print('PASS nothing is offered that cannot run')

for mode, name in pairs({[-1] = '关', [0] = '低', [1] = '中', [2] = '高'}) do
  values['user-data/tigerest/vfg'] = {available = true, mode = mode, factor = mode < 0 and 0 or 2.5}
  local item = entry()
  assert(#open() == 5 and item and item.hint == name, name)
  local active = {}
  for _, choice in ipairs(item.items) do
    if choice.active then active[#active + 1] = choice.title end
    assert(choice.value[1] == 'script-message' and choice.value[2] == 'tigerest-vfg' and #choice.value == 3)
  end
  assert(#item.items == 4 and #active == 1 and active[1] == name, 'the state is marked: ' .. name)
  assert(item.items[1].value[3] == '-1' and item.items[4].value[3] == '2')
end
print('PASS frame generation can be switched for this film, and its state is shown')

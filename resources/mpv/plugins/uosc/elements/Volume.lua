local TigerestSide = require('elements/TigerestSide')
local TigerestVolume = require('elements/TigerestVolume')

---@class Volume : TigerestSide
local Volume = class(TigerestSide)

function Volume:new() return Class.new(self) --[[@as Volume]] end
function Volume:init() TigerestSide.init(self, 'volume', options.volume) end

function Volume:is_available() return (state.is_idle or state.has_audio) and state.volume ~= nil and state.volume_max ~= nil end
function Volume:on_prop_volume_max() self:update_dimensions() end

-- Changed by key, or by the wheel over the picture: it shows for a moment. Not when the row of
-- buttons is there and shows it already, and not for the volume a file begins with.
function Volume:notice(what, value)
	local before = self[what]
	self[what] = value
	if before == nil or value == nil or before == value or not state.time or self.pressed then return end
	if stage.bar < 0.5 or not Elements:v('tigerest_volume', 'enabled') then self:flash() end
end
function Volume:on_prop_volume(value) self:notice('was_volume', value) end
function Volume:on_prop_mute(value) self:notice('was_mute', value) end

---@return number part, number zero, string value, string icon, boolean dim, number|nil tick
function Volume:read()
	local most = math.max(state.volume_max, 1)
	return clamp(0, state.volume / most, 1), 0, tostring(round(state.volume * 10) / 10), TigerestVolume.icon(), state.mute == true,
		most > 100 and 100 / most or nil
end

function Volume:set_part(part) TigerestVolume.set(part * state.volume_max) end
function Volume:step(by) TigerestVolume.set(state.volume + by * options.volume_step) end
function Volume:press_icon() mp.commandv('cycle', 'mute') end
function Volume:reset()
	mp.set_property_native('mute', false)
	mp.set_property_native('volume', 100)
end

return Volume

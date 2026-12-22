local TigerestSide = require('elements/TigerestSide')

-- mpv's `brightness`, -100 to 100, at the edge across from the volume. The icon and a right
-- click take it back to 0.
---@class TigerestBrightness : TigerestSide
local TigerestBrightness = class(TigerestSide)

function TigerestBrightness:new() return Class.new(self) --[[@as TigerestBrightness]] end
function TigerestBrightness:init()
	self.value = nil
	TigerestSide.init(self, 'brightness', options.volume == 'left' and 'right' or 'left')
	self:observe_mp_property('brightness', 'number', function(_, value)
		local changed = self.value ~= nil and value ~= nil and value ~= self.value
		self.value = value
		if changed then self:flash() end
		request_render()
	end)
end

function TigerestBrightness:is_available() return state.is_video and self.value ~= nil end

function TigerestBrightness:read()
	local value = round(self.value)
	return (value + 100) / 200, 0.5, (value > 0 and '+' or '') .. value, 'brightness_6', false, 0.5
end

function TigerestBrightness:set(value)
	value = clamp(-100, round(value), 100)
	if value ~= self.value then mp.set_property_number('brightness', value) end
end
-- 0 holds a little, so that it can be found again.
function TigerestBrightness:set_part(part)
	local value = part * 200 - 100
	self:set(math.abs(value) < 5 and 0 or value)
end
function TigerestBrightness:step(by) self:set(self.value + by * 2) end
function TigerestBrightness:press_icon() self:set(0) end
function TigerestBrightness:reset() self:set(0) end

return TigerestBrightness

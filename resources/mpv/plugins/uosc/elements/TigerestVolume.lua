local Element = require('elements/Element')

-- The volume in the row of buttons: the speaker mutes, the line beside it sets the volume. The
-- slider at the right edge of the window (Volume.lua) stays, for the wheel and the keys.
---@class TigerestVolume : Element
local TigerestVolume = class(Element)

TigerestVolume.WIDE, TigerestVolume.NARROW = 184, 50
local LINE = 104

---@param props? ElementProps
function TigerestVolume:new(props) return Class.new(self, props) --[[@as TigerestVolume]] end
function TigerestVolume:init(props)
	Element.init(self, 'tigerest_volume', props)
	self.pressed = false
end

---@return string
function TigerestVolume.icon()
	if state.mute then return 'volume_off' end
	local volume = state.volume or 0
	return volume <= 0 and 'volume_mute' or volume <= 60 and 'volume_down' or 'volume_up'
end

function TigerestVolume.set(volume)
	mp.commandv('set', 'volume', clamp(0, round(volume / options.volume_step) * options.volume_step, state.volume_max or 100))
end

function TigerestVolume:set_from_cursor()
	local u = stage.unit()
	local x = self.ax + 50 * u
	if state.mute then mp.set_property_native('mute', false) end
	TigerestVolume.set(clamp(0, (cursor.x - x) / (LINE * u), 1) * (state.volume_max or 100))
end

function TigerestVolume:on_global_mouse_move() if self.pressed then self:set_from_cursor() end end
function TigerestVolume:on_global_mouse_leave() self.pressed = false end

function TigerestVolume:render()
	local visibility = self:get_visibility()
	if visibility <= 0 or not state.volume then return end
	local u = stage.unit()
	local pen = stage.bar_pen(u, visibility)
	local x, y = self.ax / u, (self.ay + self.by) / 2 / u
	local hover = self.proximity_raw <= 0

	cursor:zone('wheel_up', self, function() TigerestVolume.set(state.volume + math.max(options.volume_step, 2)) end)
	cursor:zone('wheel_down', self, function() TigerestVolume.set(state.volume - math.max(options.volume_step, 2)) end)
	cursor:zone('secondary_click', self, function()
		mp.set_property_native('mute', false)
		mp.set_property_native('volume', 100)
	end)

	local on_icon = pen:zone('primary_down', x, y - 26, 48, 52, function() mp.commandv('cycle', 'mute') end)
	pen:icon(x + 25, y, TigerestVolume.icon(), 31, {alpha = not state.has_audio and 0.35 or on_icon and 1 or 0.86})
	if (self.bx - self.ax) / u < 100 then return pen.ass end

	local x0, most = x + 50, state.volume_max or 100
	pen:zone('primary_down', x0 - 6, y - 20, LINE + 12, 40, function()
		self.pressed = true
		self:set_from_cursor()
		cursor:once('primary_up', function() self.pressed = false end)
	end)
	local part, tall = clamp(0, state.volume / most, 1), (hover or self.pressed) and 5 or 3
	local shown = state.mute and 0.35 or 1
	pen:box(x0, y - tall / 2, LINE, tall, 0.3, {halo = pen.soft})
	pen:box(x0, y - tall / 2, LINE * part, tall, shown, {color = fga})
	if most > 100 then pen:box(x0 + LINE * 100 / most - 1, y - 5, 2, 10, 0.5) end
	if hover or self.pressed then
		pen:box(x0 + LINE * part - 6, y - 6, 12, 12, 1, {round = 6, color = fga})
		pen.ass:tooltip({ax = (x0 + LINE * part) * u, bx = (x0 + LINE * part) * u, ay = self.ay + 8 * u, by = self.by}, round(state.volume), {
			size = round(17 * u), offset = 0,
		})
	end
	return pen.ass
end

return TigerestVolume

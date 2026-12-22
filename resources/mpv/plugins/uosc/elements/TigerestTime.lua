local Element = require('elements/Element')

-- Elapsed and total time in the row of buttons, then what is left at the current speed. While
-- the player is short of loaded video, how many seconds of it there are.
---@class TigerestTime : Element
local TigerestTime = class(Element)

---@param props? ElementProps
function TigerestTime:new(props) return Class.new(self, props) --[[@as TigerestTime]] end
function TigerestTime:init(props) Element.init(self, 'tigerest_time', props) end

-- Widths in units, for the longest time this file can show.
function TigerestTime:widths()
	local digits = (state.duration or 0) >= 3600 and '0:00:00' or '00:00'
	return stage.width(digits .. ' / ' .. digits, 21) + 14, stage.width('-' .. digits, 19) + 18
end

function TigerestTime:render()
	local visibility = self:get_visibility()
	if visibility <= 0 or not state.time_human or not state.duration then return end
	local u = stage.unit()
	local pen = stage.bar_pen(u, visibility)
	local y, x = (self.ay + self.by) / 2 / u, self.ax / u
	pen:text(x, y, state.time_human .. ' / ' .. format_time(state.duration, state.duration), 21, {alpha = 0.92})
	local first = self:widths()
	local rest = (self.bx - self.ax) / u - first
	if rest > 20 then
		local loaded = state.cache_duration and state.cache_duration / state.speed or nil
		if loaded and options.buffered_time_threshold > 0 and loaded < options.buffered_time_threshold and state.is_stream then
			pen:text(x + first, y, '已缓冲 ' .. round(loaded) .. ' 秒', 19, {alpha = pen.soft and 0.8 or 0.62})
		elseif state.destination_time_human and options.destination_time ~= 'total' then
			pen:text(x + first, y, state.destination_time_human, 19, {alpha = pen.soft and 0.8 or 0.62})
		end
	end
	return pen.ass
end

return TigerestTime

local Element = require('elements/Element')

-- The speed in the row of buttons. Under the cursor it opens a scale above it, which stays for
-- as long as the cursor is on either: a click or a drag on the scale sets the speed, as do the
-- wheel and a drag that starts on the label. A right click goes back to 1×.
---@class Speed : Element
local Speed = class(Element)

local LOW, HIGH = 0.25, 3 -- the ends of the scale; keys and the wheel go further
local WIDE, TALL, INSET = 340, 64, 24 -- in the bar's units
local STAY = 0.3 -- seconds it stays open after the cursor has left

---@param props? ElementProps
function Speed:new(props) return Class.new(self, props) --[[@as Speed]] end
function Speed:init(props)
	Element.init(self, 'speed', props)
	---@type nil|{x: number, speed: number, scale: boolean}
	self.dragging = nil
	self.open = false
	self.panel = {ax = 0, ay = 0, bx = 0, by = 0}
	self.leave_timer = mp.add_timeout(STAY, function()
		self.open = false
		request_render()
	end)
	self.leave_timer:kill()
end

function Speed:destroy()
	self.leave_timer:kill()
	Element.destroy(self)
end

function Speed:speed_step(speed, up)
	if options.speed_step_is_factor then
		return up and speed * options.speed_step or speed / options.speed_step
	end
	return up and speed + options.speed_step or speed - options.speed_step
end

function Speed:set(speed)
	speed = clamp(0.01, speed, 100)
	if math.abs(speed - state.speed) > 0.001 then mp.set_property_native('speed', speed) end
end

-- Where the cursor is on the scale, or how far a drag from the label has gone.
function Speed:set_from_cursor()
	local each = (WIDE - 2 * INSET) / (HIGH - LOW) * stage.unit() -- pixels for 1×
	local speed
	if self.dragging.scale then
		speed = clamp(LOW, LOW + (cursor.x - self.panel.ax - INSET * stage.unit()) / each, HIGH)
	else
		speed = math.max(0.05, self.dragging.speed + (cursor.x - self.dragging.x) / each)
		if math.abs(cursor.x - self.dragging.x) < 3 then return end
	end
	self:set(round(speed * 20) / 20)
end

function Speed:handle_cursor_down(scale)
	self.dragging = {x = cursor.x, speed = state.speed, scale = scale}
	if scale then self:set_from_cursor() end
	cursor:once('primary_up', function() self:release() end)
end
function Speed:release()
	self.dragging = nil
	request_render()
end

-- Whether the scale has the cursor: what lies under it then leaves it alone.
function Speed:holds_cursor()
	return self.dragging ~= nil or self.open and not cursor.hidden and point_collides_with(cursor, self.panel)
end

function Speed:on_global_mouse_move()
	if self.dragging then self:set_from_cursor() end
	if self.dragging or self.proximity_raw <= 0 or self:holds_cursor() then
		self.leave_timer:kill()
		self.open = true
	elseif self.open and not self.leave_timer:is_enabled() then
		self.leave_timer:resume()
	end
end

function Speed:on_global_mouse_leave()
	self.leave_timer:kill()
	self.open = false
	self:release()
end

function Speed:render()
	local visibility = self:get_visibility()
	if self.dragging then visibility = 1 end
	if visibility <= 0 then
		self.open = false
		return
	end

	local u, m = stage.unit(), stage.measures()
	local pen = stage.bar_pen(u, visibility)
	local x, y = (self.ax + self.bx) / 2 / u, (self.ay + self.by) / 2 / u
	local set = math.abs(state.speed - 1) > 0.001
	local function zones(hitbox, scale)
		cursor:zone('primary_down', hitbox, function() self:handle_cursor_down(scale) end)
		cursor:zone('secondary_click', hitbox, function() self:set(1) end)
		cursor:zone('wheel_down', hitbox, function() self:set(self:speed_step(state.speed, false)) end)
		cursor:zone('wheel_up', hitbox, function() self:set(self:speed_step(state.speed, true)) end)
	end
	pen:text(x, y, (round(state.speed * 100) / 100) .. '×', 22, {
		an = 5, bold = set, alpha = (self.open or set) and 1 or 0.88, color = set and fga or fg,
	})
	if self.open then
		-- The scale. It has a ground of its own, and reaches down to the label.
		pen.soft = false
		local left = clamp(m.ax / u, x - WIDE / 2, m.bx / u - WIDE)
		local top = self.ay / u - TALL
		self.panel = {ax = left * u, ay = top * u, bx = (left + WIDE) * u, by = self.ay}
		zones(self.panel, true)
		pen:box(left, top, WIDE, TALL - 4, 0.82, {color = bg, round = 8})
		local x0, each, line = left + INSET, (WIDE - 2 * INSET) / (HIGH - LOW), top + 42
		local function at(speed) return x0 + (clamp(LOW, speed, HIGH) - LOW) * each end
		for tenths = 5, 30, 5 do
			local speed = tenths / 10
			local on = math.abs(speed - state.speed) < 0.001
			pen:text(at(speed), top + 19, string.format('%g', speed), 17, {an = 5, bold = on, alpha = on and 1 or 0.72})
			pen:box(at(speed) - 1, line - 6, 2, 12, 0.5)
		end
		pen:box(x0, line - 1.5, each * (HIGH - LOW), 3, 0.35)
		local from, to = at(math.min(1, state.speed)), at(math.max(1, state.speed))
		pen:box(from, line - 1.5, to - from, 3, 1, {color = fga})
		local r = self.dragging and 10 or 8
		pen:box(at(state.speed) - r, line - r, r * 2, r * 2, 1, {round = r, color = fga})
	end
	zones(self, false)
	return pen.ass
end

return Speed

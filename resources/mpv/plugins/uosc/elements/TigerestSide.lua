local Element = require('elements/Element')

-- An upright line at an edge of the window, with its icon below and its value above. It comes
-- when the cursor is near that edge, and for a moment when its value changes otherwise.
-- What derives from it says which side, and reads and sets the value.
---@class TigerestSide : Element
local TigerestSide = class(Element)

---@param id string
---@param side 'left'|'right'
function TigerestSide:init(id, side)
	Element.init(self, id, {render_order = 7})
	self.side = side
	self.is_side = true
	self.pressed = false
	self:update_dimensions()
end

function TigerestSide:get_visibility()
	if not self:is_available() then return 0 end
	return self.pressed and 1 or Element.get_visibility(self)
end

function TigerestSide:update_dimensions()
	local m = stage.measures()
	local u, border = m.u, Elements:v('window_border', 'size', 0)
	local top = border + round(84 * u)
	local room = m.top - round(16 * u) - top
	local height = math.min(round(400 * u), room)
	self.unit = u
	self.enabled = height > 150 * u
	local width, margin = round(60 * u), border + round(16 * u)
	local ax = self.side == 'left' and margin or display.width - margin - width
	local ay = top + round((room - height) / 2)
	self:set_coordinates(ax, ay, ax + width, ay + height)
	-- The line itself
	self.line_ay, self.line_by = self.ay + round(44 * u), self.by - round(52 * u)
end

function TigerestSide:set_from_cursor()
	self:set_part(clamp(0, (self.line_by - cursor.y) / (self.line_by - self.line_ay), 1))
end

function TigerestSide:on_display() self:update_dimensions() end
function TigerestSide:on_options() self:update_dimensions() end
function TigerestSide:on_prop_border() self:update_dimensions() end
function TigerestSide:on_prop_title_bar() self:update_dimensions() end
function TigerestSide:on_prop_fullormaxed() self:update_dimensions() end
function TigerestSide:on_controls_reflow() self:update_dimensions() end
function TigerestSide:on_global_mouse_move() if self.pressed then self:set_from_cursor() end end
function TigerestSide:on_global_mouse_leave() self.pressed = false end

function TigerestSide:render()
	local visibility = self:get_visibility()
	if visibility <= 0 then return end
	local pen = stage.pen(self.unit, visibility)
	local u = self.unit
	local x, top, bottom = (self.ax + self.bx) / 2 / u, self.line_ay / u, self.line_by / u
	-- In the middle of a page's margin, not across the edge of the picture
	if stage.page then
		local _, _, k = stage.page_size()
		x = (self.side == 'left' and 32 * k or display.width - 32 * k) / u
	end

	-- Pages take the whole window, and the wheel with it; the line still shows what changed.
	if not stage.page then
		cursor:zone('primary_down', {ax = self.ax, bx = self.bx, ay = self.ay, by = self.line_by + round(14 * u)}, function()
			self.pressed = true
			self:set_from_cursor()
			cursor:once('primary_up', function() self.pressed = false end)
		end)
		cursor:zone('primary_down', {ax = self.ax, bx = self.bx, ay = self.line_by + round(15 * u), by = self.by}, function() self:press_icon() end)
		cursor:zone('secondary_click', self, function() self:reset() end)
		cursor:zone('wheel_up', self, function() self:step(1) end)
		cursor:zone('wheel_down', self, function() self:step(-1) end)
	end

	local part, zero, value, icon, dim, tick = self:read()
	local hot = self.pressed or self.proximity_raw <= 0
	local wide, tall = hot and 6 or 4, bottom - top
	pen:box(x - wide / 2, top, wide, tall, 0.34, {halo = true})
	local from, to = math.min(part, zero), math.max(part, zero)
	pen:box(x - wide / 2, bottom - tall * to, wide, tall * (to - from), dim and 0.4 or 1, {color = fga})
	if tick then pen:box(x - 9, bottom - tall * tick - 1, 18, 2, 0.6) end
	local r = hot and 9 or 7
	pen:box(x - r, bottom - tall * part - r, r * 2, r * 2, 1, {round = r, color = fga})
	pen:text(x, top - 26, value, 20, {an = 5, bold = true, halo = true})
	pen:icon(x, bottom + 34, icon, 30, {alpha = dim and 0.5 or 0.9, halo = true})
	return pen.ass
end

return TigerestSide

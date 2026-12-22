local Element = require('elements/Element')

---@alias ButtonProps {icon: string; on_click?: function; is_clickable?: boolean; anchor_id?: string; active?: boolean; badge?: string|number; tooltip?: string; label?: string; size?: number; halo?: boolean}

---@class Button : Element
local Button = class(Element)

---@param id string
---@param props ButtonProps
function Button:new(id, props) return Class.new(self, id, props) --[[@as Button]] end
---@param id string
---@param props ButtonProps
function Button:init(id, props)
	self.icon = props.icon
	self.active = props.active
	self.tooltip = props.tooltip
	self.badge = props.badge
	-- Shown in place of the icon, unless the bar is short of room (`compact`).
	self.label = props.label
	self.compact = false
	self.off = false
	self.is_clickable = true
	---@type fun()|nil
	self.on_click = props.on_click
	Element.init(self, id, props)
end

function Button:handle_cursor_click()
	if not self.on_click or not self.is_clickable then return end
	-- We delay the callback to next tick, otherwise we are risking race
	-- conditions as we are in the middle of event dispatching.
	-- For example, handler might add a menu to the end of the element stack, and that
	-- than picks up this click event we are in right now, and instantly closes itself.
	mp.add_timeout(0.01, self.on_click)
end

function Button:render()
	local visibility = self:get_visibility()
	if visibility <= 0 then return end
	cursor:zone('primary_down', self, function() self:handle_cursor_click() end)

	local is_hover = self.proximity_raw <= 0 and self.is_clickable and self.on_click ~= nil
	local k = stage.unit()
	local x, y = (self.ax + self.bx) / 2 / k, (self.ay + self.by) / 2 / k
	local pen = stage.bar_pen(k, visibility, y < 120)
	-- Those in the row at the top lie on the picture itself, the others on the bar's shade.
	local colour, halo = self.active and fga or fg, self.halo or y < 120

	if self.label and not self.compact then
		pen:text(x, y, self.label, 22, {an = 5, alpha = self.off and (is_hover and 0.7 or 0.42) or is_hover and 1 or 0.88, color = colour, halo = halo})
		return pen.ass
	end

	local size = self.size or 31
	if is_hover then size = size * 1.08 end
	pen:icon(x, y, self.icon, size, {alpha = self.off and 0.42 or is_hover and 1 or 0.86, color = colour, halo = halo})
	-- A switch that is on: the accent may be white, so a dot says it too.
	if self.active then pen:box(x - 2.5, y + size / 2 + 3, 5, 5, 1, {round = 2.5, color = fga}) end
	if self.badge then pen:text(x + size * 0.46, y - size * 0.36, self.badge, 14, {an = 5, bold = true, halo = true}) end

	if is_hover then
		local tooltip = self.tooltip or self.label
		if tooltip then pen.ass:tooltip(self, tooltip, {size = round(17 * k), offset = round(3 * k)}) end
	end
	return pen.ass
end

return Button

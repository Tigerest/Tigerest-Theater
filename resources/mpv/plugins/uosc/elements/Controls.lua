local Element = require('elements/Element')
local Button = require('elements/Button')
local CycleButton = require('elements/CycleButton')
local ManagedButton = require('elements/ManagedButton')
local Speed = require('elements/Speed')
local TigerestTime = require('elements/TigerestTime')
local TigerestVolume = require('elements/TigerestVolume')

-- sizing:
--   static - `width` units of the bar, hidden when there is no room for it
--   gap - `ratio` of a button
--   space - takes what is left
-- A `~word` at the end of an item shows the word in place of the icon: `command:tune:...~设置`.
-- Items after `top` go into the row at the top of the window.
---@alias ControlItem {element?: Element; kind: string; name: string; sizing: 'space' | 'static' | 'gap'; width?: number; least?: number; ratio?: number; upper?: boolean; hide: boolean; dispositions?: {[string]: boolean}[]}

---@class Controls : Element
local Controls = class(Element)

function Controls:new() return Class.new(self) --[[@as Controls]] end
function Controls:init()
	Element.init(self, 'controls', {render_order = 6, in_bar = true})
	---@type ControlItem[] All control elements serialized from `options.controls`.
	self.controls = {}
	---@type ControlItem[] Only controls that match current dispositions.
	self.layout = {}

	self:init_options()
end

function Controls:destroy()
	self:destroy_elements()
	Element.destroy(self)
end

function Controls:init_options()
	-- Serialize control elements
	local shorthands = {
		['play-pause'] = 'cycle:pause:pause:no/yes=play_arrow',
		menu = 'command:menu:script-binding uosc/menu-blurred?' .. t('Menu'),
		subtitles = 'command:subtitles:script-binding uosc/subtitles#sub>0?' .. t('Subtitles'),
		audio = 'command:graphic_eq:script-binding uosc/audio#audio>1?' .. t('Audio'),
		['audio-device'] = 'command:speaker:script-binding uosc/audio-device?' .. t('Audio device'),
		video = 'command:theaters:script-binding uosc/video#video>1?' .. t('Video'),
		playlist = 'command:list_alt:script-binding uosc/playlist?' .. t('Playlist'),
		chapters = 'command:bookmark:script-binding uosc/chapters#chapters>0?' .. t('Chapters'),
		['editions'] = 'command:bookmarks:script-binding uosc/editions#editions>1?' .. t('Editions'),
		['stream-quality'] = 'command:high_quality:script-binding uosc/stream-quality?' .. t('Stream quality'),
		['open-file'] = 'command:file_open:script-binding uosc/open-file?' .. t('Open file'),
		['items'] = 'command:list_alt:script-binding uosc/items?' .. t('Playlist/Files'),
		prev = 'command:skip_previous:script-binding uosc/prev?' .. t('Previous'),
		next = 'command:skip_next:script-binding uosc/next?' .. t('Next'),
		first = 'command:first_page:script-binding uosc/first?' .. t('First'),
		last = 'command:last_page:script-binding uosc/last?' .. t('Last'),
		['loop-playlist'] = 'cycle:repeat:loop-playlist:no/inf!?' .. t('Loop playlist'),
		['loop-file'] = 'cycle:repeat_one:loop-file:no/inf!?' .. t('Loop file'),
		shuffle = 'toggle:shuffle:shuffle?' .. t('Shuffle'),
		autoload = 'toggle:hdr_auto:autoload@uosc?' .. t('Autoload'),
		fullscreen = 'cycle:fullscreen:fullscreen:no/yes=fullscreen_exit?' .. t('Fullscreen'),
	}

	-- Parse out disposition/config pairs
	local items = {}
	local in_disposition = false
	local current_item = nil
	for c in options.controls:gmatch('.') do
		if not current_item then current_item = {disposition = '', config = ''} end
		if c == '<' and #current_item.config == 0 then
			in_disposition = true
		elseif c == '>' and #current_item.config == 0 then
			in_disposition = false
		elseif c == ',' and not in_disposition then
			items[#items + 1] = current_item
			current_item = nil
		else
			local prop = in_disposition and 'disposition' or 'config'
			current_item[prop] = current_item[prop] .. c
		end
	end
	items[#items + 1] = current_item

	-- Create controls
	self.controls = {}
	local upper = false
	for i, item in ipairs(items) do
		local raw, label = item.config:match('^(.-)~([^?]+)')
		if raw then item.config = raw .. item.config:sub(#raw + #label + 2) end
		local config = shorthands[item.config] and shorthands[item.config] or item.config
		local config_tooltip = split(config, ' *%? *')
		local tooltip = config_tooltip[2]
		config = shorthands[config_tooltip[1]]
			and split(shorthands[config_tooltip[1]], ' *%? *')[1] or config_tooltip[1]
		local config_badge = split(config, ' *# *')
		config = config_badge[1]
		local badge = config_badge[2]
		local parts = split(config, ' *: *')
		local kind, params = parts[1], itable_slice(parts, 2)

		-- Serialize dispositions into OR groups of AND conditions
		---@type {[string]: boolean}[]
		local dispositions = {}
		---@type string[]
		local disposition_props = {}
		for _, or_group in ipairs(comma_split(item.disposition)) do
			local group = {}
			for _, condition in ipairs(split(or_group, ' *+ *')) do
				if #condition > 0 then
					local value = condition:sub(1, 1) ~= '!'
					local name = not value and condition:sub(2) or condition
					if name:sub(1, 4) == 'has_' or itable_has({'idle', 'image', 'audio', 'video', 'stream'}, name) then
						local prop = name:sub(1, 4) == 'has_' and name or 'is_' .. name
						group[prop] = value
					else
						disposition_props[#disposition_props + 1] = name
						group[name] = value
					end
				end
			end
			dispositions[#dispositions + 1] = group
		end

		-- Convert toggles into cycles
		if kind == 'toggle' then
			kind = 'cycle'
			params[#params + 1] = 'no/yes!'
		end

		-- Create a control element
		local name = item.config:gsub('%?.*$', '')
		if kind == 'command' and params[1] then name = 'command:' .. params[1] end
		if shorthands[item.config] then name = item.config end
		local control = {dispositions = dispositions, kind = kind, name = name, upper = upper, width = 50}

		if kind == 'top' then
			upper = true
			control.sizing = 'gap'
			control.ratio = 0
		elseif kind == 'space' then
			control.sizing = 'space'
		elseif kind == 'gap' then
			table_assign(control, {sizing = 'gap', ratio = tonumber(params[1]) or 0.3})
		elseif kind == 'command' then
			if #params ~= 2 then
				mp.error(string.format(
					'command button needs 2 parameters, %d received: %s', #params, table.concat(params, '/')
				))
			else
				local element = Button:new('control_' .. i, {
					render_order = self.render_order,
					icon = params[1],
					anchor_id = 'controls',
					on_click = function() mp.command(params[2]) end,
					tooltip = tooltip,
					label = label,
				})
				table_assign(control, {element = element, sizing = 'static'})
				if badge then self:register_badge_updater(badge, element) end
			end
		elseif kind == 'cycle' then
			if #params ~= 3 then
				mp.error(string.format(
					'cycle button needs 3 parameters, %d received: %s',
					#params, table.concat(params, '/')
				))
			else
				local state_configs = split(params[3], ' */ *')
				local states = {}

				for _, state_config in ipairs(state_configs) do
					local active = false
					if state_config:sub(-1) == '!' then
						active = true
						state_config = state_config:sub(1, -2)
					end
					local state_params = split(state_config, ' *= *')
					local value, icon = state_params[1], state_params[2] or params[1]
					states[#states + 1] = {value = value, icon = icon, active = active}
				end

				local element = CycleButton:new('control_' .. i, {
					render_order = self.render_order,
					prop = params[2],
					anchor_id = 'controls',
					states = states,
					tooltip = tooltip,
					label = label,
					size = item.config == 'play-pause' and 44 or nil,
				})
				table_assign(control, {element = element, sizing = 'static'})
				if item.config == 'play-pause' then control.width = 56 end
				if badge then self:register_badge_updater(badge, element) end
			end
		elseif kind == 'button' then
			if #params ~= 1 then
				mp.error(string.format(
					'managed button needs 1 parameter, %d received: %s', #params, table.concat(params, '/')
				))
			else
				local element = ManagedButton:new('control_' .. i, {
					name = params[1],
					render_order = self.render_order,
					anchor_id = 'controls',
					label = label,
					on_hide = function() self:reflow() end,
				})
				table_assign(control, {element = element, sizing = 'static'})
			end
		elseif kind == 'speed' then
			if not Elements.speed then
				local element = Speed:new({anchor_id = 'controls', render_order = self.render_order})
				table_assign(control, {element = element, sizing = 'static', width = 72})
			else
				msg.error('there can only be 1 speed slider')
			end
		elseif kind == 'time' then
			table_assign(control, {
				element = TigerestTime:new({anchor_id = 'controls', render_order = self.render_order}), sizing = 'static',
			})
		elseif kind == 'volume' then
			table_assign(control, {
				element = TigerestVolume:new({anchor_id = 'controls', render_order = self.render_order}), sizing = 'static',
			})
		else
			msg.error('unknown element kind "' .. kind .. '"')
			break
		end

		if control.element then
			control.element.in_bar = true
			for _, prop in ipairs(disposition_props) do
				control.element:observe_mp_property(prop, function() self:reflow() end)
			end
		end
		self.controls[#self.controls + 1] = control
	end

	self:reflow()
end

function Controls:reflow()
	-- Populate the layout only with items that are not hidden and match current disposition
	self.layout = {}
	for _, control in ipairs(self.controls) do
		local matches = false
		local conditions_num = 0

		-- Check against OR groups of AND conditions
		for _, group in pairs(control.dispositions) do
			local group_matches = true
			for prop, value in pairs(group) do
				conditions_num = conditions_num + 1
				---@type boolean
				local current_value
				if prop:sub(1, 4) == 'has_' or prop:sub(1, 3) == 'is_' then
					current_value = state[prop]
				else
					current_value = mp.get_property_bool(prop, false)
				end
				if current_value ~= value then
					group_matches = false
					break
				end
			end
			if group_matches then
				matches = true
				break
			end
		end

		if conditions_num == 0 then matches = true end
		local show = matches and (not control.element or control.element.hide ~= true)
		if control.element then control.element.enabled = show end
		if show then self.layout[#self.layout + 1] = control end
	end

	self:update_dimensions()
end

---@param badge string
---@param element Element An element that supports `badge` property.
function Controls:register_badge_updater(badge, element)
	local prop_and_limit = split(badge, ' *> *')
	local prop, limit = prop_and_limit[1], tonumber(prop_and_limit[2] or -1)
	local observable_name, serializer, is_external_prop = prop, nil, false

	if itable_index_of({'sub', 'audio', 'video'}, prop) then
		observable_name = 'track-list'
		serializer = function(value)
			local count = 0
			for _, track in ipairs(value) do if track.type == prop then count = count + 1 end end
			return count
		end
	else
		local parts = split(prop, '@')
		-- Support both new `prop@owner` and old `@prop` syntaxes
		if #parts > 1 then prop, is_external_prop = parts[1] ~= '' and parts[1] or parts[2], true end
		serializer = function(value) return value and (type(value) == 'table' and #value or tostring(value)) or nil end
	end

	local function handler(_, value)
		local new_value = serializer(value) --[[@as nil|string|integer]]
		local value_number = tonumber(new_value)
		if value_number then new_value = value_number > limit and value_number or nil end
		element.badge = new_value
		request_render()
	end

	if is_external_prop then
		element['on_external_prop_' .. prop] = function(_, value) handler(prop, value) end
	else
		element:observe_mp_property(observable_name, handler)
	end
end

-- A drag that began in the bar keeps the bar, wherever the cursor goes.
function Controls:is_held()
	return Elements:v('speed', 'dragging') or Elements:v('timeline', 'pressed') or Elements:v('tigerest_volume', 'pressed')
end

function Controls:get_visibility()
	if self:is_held() then return 1 end
	return Element.get_visibility(self)
end

-- What gives way in a narrow window, first to last. Everything left out is still in the menu.
local GIVES_WAY = {
	'loop-file', 'loop-playlist', 'shuffle', 'button:diagnostics', 'speed', 'audio', 'command:replay_10', 'command:forward_10', 'prev',
	'subtitles', 'next', 'time', 'volume', 'button:pro-mode',
}

---@param control ControlItem
---@return number width in units
local function width_of(control)
	if control.sizing == 'space' then return 0 end
	if control.sizing == 'gap' then return control.ratio * 40 end
	local element = control.element
	if element.label then return element.compact and 48 or stage.width(element.label, 22) + 30 end
	return control.width
end

-- The buttons are one row under the timeline, those of less use a second one at the top right
-- of the window. Both are laid out in the bar's units.
function Controls:update_dimensions()
	local m = stage.measures()
	local u = m.u
	self.enabled = display.height > 190 * u

	-- Reset hide/enabled flags
	for _, control in ipairs(self.layout) do
		control.hide = false
		if control.element then
			control.element.enabled = self.enabled
			control.element.compact = false
		end
	end
	if not self.enabled then return end

	-- The bar's own rectangle, for the cursor
	self.ax, self.bx, self.by = m.ax - round(14 * u), m.bx + round(14 * u), m.row + round(28 * u)
	self.ay = m.row - round(28 * u)

	local lower, upper = {}, {}
	for _, control in ipairs(self.layout) do
		local row = control.upper and upper or lower
		row[#row + 1] = control
	end

	local function total(row)
		local sum = 0
		for _, control in ipairs(row) do if not control.hide then sum = sum + width_of(control) end end
		return sum
	end
	local function fit(row, room)
		if total(row) <= room then return end
		-- Words become icons first
		for _, control in ipairs(row) do if control.element and control.element.label then control.element.compact = true end end
		for _, name in ipairs(GIVES_WAY) do
			for _, control in ipairs(row) do
				if total(row) <= room then return end
				if control.name == name and not control.hide then
					-- The time gives up what is left, and the volume its line, before they go.
					if control.least and control.width > control.least and total(row) - control.width + control.least <= room then
						control.width = control.least
						return
					end
					control.hide = true
					control.element.enabled = false
				end
			end
		end
		for i = #row, 1, -1 do
			if total(row) <= room then return end
			local control = row[i]
			if control.element and not control.hide and control.name ~= 'play-pause' then
				control.hide = true
				control.element.enabled = false
			end
		end
	end
	local function place(row, x, room, y)
		fit(row, room)
		local spaces, free = 0, room - total(row)
		for _, control in ipairs(row) do if control.sizing == 'space' then spaces = spaces + 1 end end
		for _, control in ipairs(row) do
			if not control.hide then
				local width = control.sizing == 'space' and math.max(0, free / spaces) or width_of(control)
				if control.element then
					control.element:set_coordinates(round(x * u), y - round(26 * u), round((x + width) * u), y + round(26 * u))
				end
				x = x + width
			end
		end
	end

	for _, control in ipairs(self.layout) do
		if control.name == 'time' then
			local first, rest = control.element:widths()
			control.width, control.least = first + rest, first
		elseif control.name == 'volume' then
			control.width, control.least = control.element.WIDE, control.element.NARROW
		end
	end

	-- An icon stands in the middle of its box, so the outer boxes reach over the margin to
	-- bring the icons themselves in line with the timeline.
	local x, room = m.ax / u - 14, (m.bx - m.ax) / u + 28
	place(lower, x, room, m.row)
	local want = math.min(total(upper), room * 0.6)
	fit(upper, want)
	want = total(upper)
	self.upper_ax = round((x + room - want) * u)
	place(upper, x + room - want, want, m.upper)
	self.upper_by = m.upper + round(26 * u)

	Elements:trigger('controls_reflow')
	Elements:update_proximities()
	request_render()
end

function Controls:on_prop_duration() self:update_dimensions() end
function Controls:on_dispositions() self:reflow() end
function Controls:on_display() self:update_dimensions() end
function Controls:on_prop_border() self:update_dimensions() end
function Controls:on_prop_title_bar() self:update_dimensions() end
function Controls:on_prop_fullormaxed() self:update_dimensions() end
function Controls:on_timeline_enabled() self:update_dimensions() end

function Controls:destroy_elements()
	for _, control in ipairs(self.controls) do
		if control.element then control.element:destroy() end
	end
end

function Controls:on_options()
	self:destroy_elements()
	self:init_options()
end

return Controls

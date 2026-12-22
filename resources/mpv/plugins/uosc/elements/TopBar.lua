local Element = require('elements/Element')

---@alias TopBarButtonProps {icon: string; hover_fg?: string; hover_bg?: string; command: (fun():string)}

---@class TopBar : Element
local TopBar = class(Element)

function TopBar:new() return Class.new(self) --[[@as TopBar]] end
function TopBar:init()
	Element.init(self, 'top_bar', {render_order = 4, in_bar = true})
	self.size, self.title_by, self.unit = 0, 0, 1
	self.show_alt_as_main = false
	self.main_title, self.alt_title = nil, nil
	---@type table<string, string|nil>
	self.render_titles = {}
	---@type {index: number; title: string}|nil
	self.current_chapter = nil

	local function maximized_command()
		if state.platform == 'windows' then
			mp.command(state.border
				and (state.fullscreen and 'set fullscreen no;cycle window-maximized' or 'cycle window-maximized')
				or 'set window-maximized no;cycle fullscreen')
		else
			mp.command(state.fullormaxed and 'set fullscreen no;set window-maximized no' or 'set window-maximized yes')
		end
	end

	local close = {icon = 'close', hover_bg = '2311e8', hover_fg = 'ffffff', command = function() mp.command('stop') end}
	local max = {icon = 'crop_square', command = maximized_command}
	local min = {icon = 'minimize', command = function() mp.command('cycle window-minimized') end}
	self.buttons = options.top_bar_controls == 'left' and {close, max, min} or {min, max, close}

	self:register_observers()
	self:decide_enabled()
	self:update_dimensions()
end

---@return string|nil
local function expand_template(template)
	-- escape ASS, and strip newlines and trailing slashes and trim whitespace
	local tmp = mp.command_native({'expand-text', template}):gsub('\\n', ' '):gsub('[\\%s]+$', ''):gsub('^%s+', '')
	return tmp and tmp ~= '' and ass_escape(tmp) or nil
end

function TopBar:add_template_listener(template, callback)
	local props = get_expansion_props(template)
	for prop, _ in pairs(props) do
		self:observe_mp_property(prop, 'native', callback)
	end
	if not next(props) then callback() end
end

function TopBar:register_observers()
	-- Main title
	if #options.top_bar_title > 0 and options.top_bar_title ~= 'no' then
		if options.top_bar_title == 'yes' then
			local template = nil
			local function update_main_title()
				self.main_title = expand_template(template)
				self:update_render_titles()
			end
			local function remove_template_listener(callback) mp.unobserve_property(callback) end

			self:observe_mp_property('title', 'string', function(_, title)
				remove_template_listener(update_main_title)
				template = title
				if template then
					if template:sub(-6) == ' - mpv' then template = template:sub(1, -7) end
					self:add_template_listener(template, update_main_title)
				end
			end)
		elseif type(options.top_bar_title) == 'string' then
			self:add_template_listener(options.top_bar_title, function()
				self.main_title = expand_template(options.top_bar_title)
				self:update_render_titles()
			end)
		end
	end

	-- Alt title
	if #options.top_bar_alt_title > 0 and options.top_bar_alt_title ~= 'no' then
		self:add_template_listener(options.top_bar_alt_title, function()
			self.alt_title = expand_template(options.top_bar_alt_title)
			self:update_render_titles()
		end)
	end
end

function TopBar:decide_enabled()
	if options.top_bar == 'no-border' then
		self.enabled = not state.border or state.title_bar == false or state.fullscreen
	else
		self.enabled = options.top_bar == 'always'
	end
	self.enabled = self.enabled and (options.top_bar_controls or options.top_bar_title ~= 'no' or state.has_playlist)
end

-- Set titles. Both have to be passed at the same time so that they can be normalized & deduplicated.
function TopBar:update_render_titles()
	local main, alt = self.main_title, self.alt_title

	if main == 'No file' then
		main = t('No file')
	end

	-- Fall back to alt title if main is empty
	if not main or main == '' then
		main, alt = alt, nil
	end

	-- Deduplicate the main and alt titles by checking if one completely
	-- contains the other, and using only the longer one.
	if main and alt and not self.show_alt_as_main then
		local longer_title, shorter_title
		if #main < #alt then
			longer_title, shorter_title = alt, main
		else
			longer_title, shorter_title = main, alt
		end

		local escaped_shorter_title = regexp_escape(shorter_title --[[@as string]])
		if string.match(longer_title --[[@as string]], escaped_shorter_title) then
			main, alt = longer_title, nil
		end
	end

	if self.show_alt_as_main and alt and alt ~= '' then
		main, alt = alt, nil
	end

	self.render_titles.main, self.render_titles.alt = main, alt
	self:update_dimensions()
	request_render()
end

function TopBar:select_current_chapter()
	local current_chapter_index = self.current_chapter and self.current_chapter.index
	local current_chapter
	if state.time and state.chapters then
		_, current_chapter = itable_find(state.chapters, function(c) return state.time >= c.time end, #state.chapters, 1)
	end
	local new_chapter_index = current_chapter and current_chapter.index
	if current_chapter_index ~= new_chapter_index then
		self.current_chapter = current_chapter
		if itable_has(config.top_bar_flash_on, 'chapter') then
			self:flash()
		end
		self:update_dimensions()
	end
end

-- Heights of the lines in the bar's units: the title beside the exit button, the rest under it.
local TITLE, SMALL = 52, 30

function TopBar:update_dimensions()
	local m = stage.measures()
	self.unit = m.u
	self.size = m.upper + round(TITLE / 2 * m.u)
	self.ax = m.ax + round(48 * m.u)
	self.ay = m.upper - round(TITLE / 2 * m.u)
	-- The buttons at the top right
	self.bx = math.min(m.bx, (Elements:v('controls', 'upper_ax') or m.bx)) - round(20 * m.u)
	local lines = (self.render_titles.alt and options.top_bar_alt_title_place == 'below' and 1 or 0) + (self.current_chapter and 1 or 0)
	self.by = self.size + round(lines * SMALL * m.u)
	self.title_by = self.by
end

function TopBar:on_controls_reflow() self:update_dimensions() end

function TopBar:toggle_title()
	if options.top_bar_alt_title_place ~= 'toggle' then return end
	self.show_alt_as_main = not self.show_alt_as_main
	self:update_render_titles()
end

function TopBar:on_prop_time()
	self:select_current_chapter()
end

function TopBar:on_prop_chapters()
	self:select_current_chapter()
end

function TopBar:on_prop_border()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_title_bar()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_fullscreen()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_maximized()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_has_playlist()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_display() self:update_dimensions() end

function TopBar:on_options()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:render()
	local visibility = self:get_visibility()
	if visibility <= 0 then return end
	local u = self.unit
	local pen = stage.pen(u, visibility)
	pen:slide(true)
	local x, right, y = self.ax / u, self.bx / u, (self.ay + self.size) / 2 / u

	-- Window controls
	if options.top_bar_controls and options.top_bar_controls ~= '' then
		for i, button in ipairs(self.buttons) do
			local left = options.top_bar_controls == 'left' and x + (i - 1) * 48 or right - (#self.buttons - i + 1) * 48
			local hot = pen:zone('primary_down', left, y - 24, 48, 48, button.command)
			pen:icon(left + 24, y, button.icon, 26, {alpha = hot and 1 or 0.8, halo = true})
		end
		if options.top_bar_controls == 'left' then x = x + #self.buttons * 48 else right = right - #self.buttons * 48 end
	end

	-- Playlist position
	if state.has_playlist then
		local text = state.playlist_pos .. ' / ' .. state.playlist_count
		local width = stage.width(text, 20)
		local hot = pen:zone('primary_down', x - 6, y - 24, width + 16, 48, function() mp.command('script-binding uosc/playlist') end)
		pen:text(x, y, text, 20, {bold = true, alpha = hot and 1 or 0.75, halo = true})
		x = x + width + 22
	end

	-- Titles
	local main, alt = self.render_titles.main, self.render_titles.alt
	-- The episode is named over the timeline; up here is what it is an episode of.
	local series = Elements:v('tigerest_pages', 'details', {}).series
	if type(series) == 'string' and series ~= '' then main, alt = ass_escape(series), nil end
	if options.top_bar_title ~= 'no' and right - x > 60 then
		if main then
			local clip = string.format('\\clip(%d,%d,%d,%d)', 0, 0, self.bx, self.size)
			if options.top_bar_alt_title_place == 'toggle' then
				pen:zone('primary_down', x, y - 24, right - x, 48, function() self:toggle_title() end)
			end
			pen:text(x, y, main, 24, {alpha = 0.95, halo = true, clip = clip, escaped = true})
		end
		local ly = y + TITLE / 2 + SMALL / 2 - 8
		x = self.ax / u
		if alt and options.top_bar_alt_title_place == 'below' then
			pen:text(x, ly, alt, 19, {alpha = 0.8, halo = true, escaped = true, clip = string.format('\\clip(%d,%d,%d,%d)', 0, 0, self.bx, self.by)})
			ly = ly + SMALL
		end

		-- Current chapter, and how long it still goes
		if self.current_chapter then
			local next_chapter = state.chapters[self.current_chapter.index + 1]
			local chapter_end = next_chapter and next_chapter.time or state.duration or 0
			local remaining = ((state.time or 0) - chapter_end) / (options.destination_time == 'time-remaining' and 1 or state.speed)
			local text = stage.short(self.current_chapter.index .. '  ' .. self.current_chapter.title, 19, right - x - 90)
				.. '   ' .. format_time(remaining, math.abs(remaining))
			local hot = pen:zone('primary_down', x - 6, ly - SMALL / 2, stage.width(text, 19) + 12, SMALL, function()
				mp.command('script-binding uosc/chapters')
			end)
			pen:text(x, ly, text, 19, {alpha = hot and 1 or 0.72, halo = true})
		end
	end

	return pen.ass
end

return TopBar

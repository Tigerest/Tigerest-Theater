local Element = require('elements/Element')

-- A thin line above the buttons, with the title over it. While the cursor is on the line, the
-- time under the cursor, its chapter and its thumbnail take the title's place.
---@class Timeline : Element
local Timeline = class(Element)

function Timeline:new() return Class.new(self) --[[@as Timeline]] end
function Timeline:init()
	Element.init(self, 'timeline', {render_order = 5, in_bar = true})
	---@type false|{pause: boolean, distance: number, last: {x: number, y: number}}
	self.pressed = false
	self.obstructed = false
	self.progress_size = 0
	self.min_progress_size = 0 -- used for `flash-progress`
	self.is_hovered = false
	self.has_thumbnail = false
	self.thick = 0 -- 0-1, the line grows under the cursor
	self.heatmap = nil
	---@type string|nil, string|nil
	self.title, self.number = nil, nil
	---@type {ax: number, width: number}|nil A page's own line, while there is one (TigerestPages).
	self.elsewhere = nil

	self:decide_progress_size()
	self:update_dimensions()

	-- Load Youtube heatmap data if available
	self:register_mp_event('file-loaded', function()
		self.heatmap = load_youtube_heatmap()
	end)
	-- Release any dragging and clear heatmap when file gets unloaded
	self:register_mp_event('end-file', function()
		self.pressed = false
		self.heatmap = nil
	end)
	-- The queue names the episode; anything else goes by mpv's title.
	self:observe_mp_property('user-data/tigerest/web-playlist', 'native', function() self:update_title() end)
	self:observe_mp_property('media-title', 'string', function() self:update_title() end)
end

function Timeline:update_title()
	local queue = require('lib/emby_playlist').read()
	self.title, self.number = nil, nil
	for _, item in ipairs(queue and queue.items or {}) do
		if item.PlaylistItemId == queue.currentItemId then
			if type(item.Name) == 'string' and item.Name ~= '' then self.title = item.Name end
			if type(item.IndexNumber) == 'number' then
				self.number = item.ParentIndexNumber == 0 and '特别篇 ' .. item.IndexNumber or '第 ' .. item.IndexNumber .. ' 集'
			end
		end
	end
	self.title = self.title or mp.get_property('media-title')
	request_render()
end

function Timeline:get_visibility()
	-- The bar shows as one, also while something in it is held.
	return math.max(Elements:maybe('controls', 'get_visibility') or 0, Element.get_visibility(self))
end

function Timeline:decide_enabled()
	local previous = self.enabled
	self.enabled = not self.obstructed and state.duration ~= nil and state.duration > 0 and state.time ~= nil
	-- Without a line there is nobody left to take its picture away.
	if not self.enabled then seek_picture.hide('timeline') end
	if self.enabled ~= previous then Elements:trigger('timeline_enabled', self.enabled) end
end

-- How far the title reaches from the left, and where the number at the other end begins.
---@return {[1]: number, [2]: number}|nil
function Timeline:title_ends()
	if not (self.title_y and self.title and state.is_video) then return nil end
	local number = self.number and stage.width(self.number, 21) + 40 or 0
	local title = stage.width(stage.short(self.title, 38, self.width / self.unit - number), 38)
	return {self.line_ax + title * self.unit, self.line_bx - math.max(0, number - 40) * self.unit}
end

function Timeline:get_is_hovered() return self.enabled and self.is_hovered end

function Timeline:update_dimensions()
	local m = stage.measures()
	self.unit = m.u
	self.font_size = round(20 * m.u * options.font_scale)
	self.line_y = m.line
	self.title_y = m.titled and m.title or nil
	self.line_ax, self.line_bx = m.ax, m.bx
	self.width = m.bx - m.ax
	-- What the cursor has to hit is much larger than the line.
	self:set_coordinates(m.ax - round(12 * m.u), m.line - round(20 * m.u), m.bx + round(12 * m.u), m.line + round(16 * m.u))

	-- Disable if not enough space
	self.obstructed = display.height < 190 * m.u or self.width < 100 * m.u
	self:decide_enabled()
end

function Timeline:decide_progress_size()
	local show = options.progress == 'always'
		or (options.progress == 'fullscreen' and state.fullormaxed)
		or (options.progress == 'windowed' and not state.fullormaxed)
	self.progress_size = show and options.progress_size or 0
end

function Timeline:toggle_progress()
	local current = self.progress_size
	self:tween_property('progress_size', current, current > 0 and 0 or options.progress_size)
	request_render()
end

function Timeline:flash_progress()
	if self.enabled and options.flash_duration > 0 then
		if not self._flash_progress_timer then
			self._flash_progress_timer = mp.add_timeout(options.flash_duration / 1000, function()
				self:tween_property('min_progress_size', options.progress_size, 0)
			end)
			self._flash_progress_timer:kill()
		end

		self:tween_stop()
		self.min_progress_size = options.progress_size
		request_render()
		self._flash_progress_timer.timeout = options.flash_duration / 1000
		self._flash_progress_timer:kill()
		self._flash_progress_timer:resume()
	end
end

function Timeline:get_time_at_x(x)
	local line = self.elsewhere
	return state.duration * clamp(0, (x - (line and line.ax or self.line_ax)) / (line and line.width or self.width), 1)
end

---@param fast? boolean
function Timeline:set_from_cursor(fast)
	if state.time and state.duration then
		mp.commandv('seek', self:get_time_at_x(cursor.x), fast and 'absolute+keyframes' or 'absolute+exact')
	end
end

function Timeline:clear_thumbnail()
	if self.has_thumbnail then
		mp.commandv('script-message-to', 'thumbfast', 'clear')
		self.has_thumbnail = false
	end
end

function Timeline:handle_cursor_down()
	-- A watch-together room is told of every pause and play. Held, the
	-- timeline paused and then played again, and one click reached the others
	-- as a pause, a seek and a play. In a room the sync stops the player for
	-- the seek itself, and takes the room to the keyframe before it, so the
	-- timeline seeks to keyframes too.
	local room = mp.get_property_native('user-data/tigerest/room-timeline') == true
	self.pressed = {pause = state.pause, room = room, distance = 0, last = {x = cursor.x, y = cursor.y}}
	if not room then mp.set_property_native('pause', true) end
	self:set_from_cursor(room)
end
function Timeline:on_prop_duration() self:decide_enabled() end
function Timeline:on_prop_time() self:decide_enabled() end
function Timeline:on_prop_border() self:update_dimensions() end
function Timeline:on_prop_title_bar() self:update_dimensions() end
function Timeline:on_prop_fullormaxed()
	self:decide_progress_size()
	self:update_dimensions()
end
function Timeline:on_display() self:update_dimensions() end
function Timeline:on_options()
	self:decide_progress_size()
	self:update_dimensions()
end
function Timeline:handle_cursor_up()
	if self.pressed then
		if not self.pressed.room then mp.set_property_native('pause', self.pressed.pause) end
		self.pressed = false
	end
end
function Timeline:on_global_mouse_leave()
	-- The button is let go outside of the window: play on as before.
	self:handle_cursor_up()
end

function Timeline:on_global_mouse_move()
	if self.pressed then
		self.pressed.distance = self.pressed.distance + get_point_to_point_proximity(self.pressed.last, cursor)
		self.pressed.last.x, self.pressed.last.y = cursor.x, cursor.y
		if self.pressed.room or state.is_video and math.abs(cursor:get_velocity().x) / self.width * state.duration > 30 then
			self:set_from_cursor(true)
		else
			self:set_from_cursor()
		end
	end
end

function Timeline:on_tigerest_bar() seek_picture.warm() end
function Timeline:on_mouse_enter() self:grow(1) end
function Timeline:on_mouse_leave() self:grow(0) end
function Timeline:grow(to)
	if self.stop_growing then self.stop_growing() end
	self.stop_growing = tween(self.thick, to, function(value) self.thick = value end, 90, function() self.stop_growing = nil end)
end

-- The line at the bottom edge of the window while the bar is away.
function Timeline:draw_progress(pen, hidden)
	local size = math.max(self.min_progress_size, self.progress_size) * state.scale
	if size < 0.5 or hidden <= 0 then return end
	local k, border = pen.k, Elements:v('window_border', 'size', 0)
	local ax, bx, y = border, display.width - border, display.height - border - size
	pen:box(ax / k, y / k, (bx - ax) / k, size / k, 0.5 * hidden, {color = bg})
	pen:box(ax / k, y / k, round((bx - ax) * clamp(0, state.time / state.duration, 1)) / k, size / k, hidden, {color = fga})
end

function Timeline:render()
	local visibility = self:get_visibility()
	local pen = stage.bar_pen(self.unit)
	self.is_hovered = false
	if not stage.page then self:draw_progress(pen, 1 - visibility) end
	if visibility <= 0 then
		self:clear_thumbnail()
		seek_picture.hide('timeline')
		return pen.ass
	end

	self.is_hovered = self.proximity_raw <= 0 and not Elements:maybe('speed', 'holds_cursor')
	cursor:zone('primary_down', self, function()
		self:handle_cursor_down()
		cursor:once('primary_up', function() self:handle_cursor_up() end)
	end)
	if config.timeline_step ~= 0 then
		cursor:zone('wheel_down', self, function()
			mp.commandv('seek', -config.timeline_step, config.timeline_step_flag)
		end)
		cursor:zone('wheel_up', self, function()
			mp.commandv('seek', config.timeline_step, config.timeline_step_flag)
		end)
	end

	pen.fade = visibility
	pen:slide()
	local ass, u = pen.ass, self.unit
	local x0, wide, y = self.line_ax / u, self.width / u, self.line_y / u
	local tall = 4 + 4 * math.max(self.thick, self.pressed and 1 or 0)
	local top = y - tall / 2
	local function t2x(time) return x0 + wide * clamp(0, time / state.duration, 1) end

	-- Youtube heatmap
	if options.timeline_heatmap ~= 'no' and self.heatmap and config.opacity.heatmap > 0 then
		ass:smooth_curve(self.line_ax, self.line_y - 40 * u + pen.lift, self.line_bx, self.line_y - 4 * u + pen.lift, self.heatmap, {
			color = config.color.heatmap, opacity = config.opacity.heatmap * visibility,
			clip = string.format('\\clip(%d,%d,%d,%d)', self.line_ax, self.line_y - 50 * u, self.line_bx, self.line_y),
		})
	end

	-- The track: brighter where it is loaded already
	pen:box(x0, top, wide, tall, 0.3, {halo = pen.soft})
	if state.uncached_ranges and options.timeline_cache then
		local from = 0
		local function loaded(to)
			if to - from > 0.5 then pen:box(t2x(from), top, t2x(to) - t2x(from), tall, 0.22) end
		end
		for _, range in ipairs(state.uncached_ranges) do
			loaded(range[1])
			from = math.max(from, range[2])
		end
		loaded(state.duration)
	end

	-- Openings and endings
	for _, range in ipairs(state.chapter_ranges) do
		local ax, bx = t2x(range.start < 0.1 and 0 or range.start), t2x(math.min(range['end'], state.duration))
		pen:box(ax, top, bx - ax, tall, clamp(0, range.opacity * 2, 0.7), {color = range.color})
	end

	-- By whole pixels: where nothing has moved nothing is drawn anew, which would otherwise be
	-- the entire interface, for every frame of the video.
	local now = round(t2x(state.time) * u) / u
	pen:box(x0, top, now - x0, tall, 1, {color = fga})
	if self.thick > 0.05 or self.pressed then
		local r = 8 * math.max(self.thick, self.pressed and 1 or 0)
		pen:box(now - r, y - r, r * 2, r * 2, 1, {round = r, color = fga})
	end

	-- Chapters: a gap in the line, and a mark over it that can be clicked
	local hovered_chapter, reach = nil, 9
	if config.opacity.chapters > 0 and #state.chapters > 0 then
		local closest = math.huge
		if self.is_hovered and not self.pressed then
			for _, chapter in ipairs(state.chapters) do
				local delta = math.abs(cursor.x / u - t2x(chapter.time))
				if delta <= reach and delta < closest then hovered_chapter, closest = chapter, delta end
			end
		end
		for _, chapter in ipairs(state.chapters) do
			if chapter.time > 0.5 then
				local x, hot = t2x(chapter.time), chapter == hovered_chapter
				pen:box(x - 1.5, top - (hot and 10 or 5), 3, tall + (hot and 14 or 6), hot and 1 or 0.85, {color = hot and fga or fg})
			end
		end
		if hovered_chapter then
			cursor:zone('primary_down', {
				ax = (t2x(hovered_chapter.time) - reach) * u, bx = (t2x(hovered_chapter.time) + reach) * u, ay = self.ay, by = self.by,
			}, function() mp.commandv('seek', hovered_chapter.time, 'absolute+exact') end)
		end
	end

	-- A-B loop
	local has_a, has_b = state.ab_loop_a and state.ab_loop_a >= 0, state.ab_loop_b and state.ab_loop_b > 0
	if has_a and has_b then
		local a, b = t2x(math.min(state.ab_loop_a, state.ab_loop_b)), t2x(math.max(state.ab_loop_a, state.ab_loop_b))
		pen:box(a, y + tall / 2 + 3, b - a, 2, 0.9, {color = fga})
	end
	for _, mark in ipairs({{has_a and state.ab_loop_a, 'A'}, {has_b and state.ab_loop_b, 'B'}}) do
		if mark[1] then
			pen:box(t2x(mark[1]) - 1, top - 6, 2, tall + 14, 1, {color = fga})
			pen:text(t2x(mark[1]) + (mark[2] == 'A' and -10 or 10), y + 14, mark[2], 15, {an = 5, bold = true})
		end
	end

	-- What the cursor points at, or the title
	local rendered_thumbnail, pictured = false, false
	if (self.is_hovered or self.pressed) and not Elements:v('speed', 'dragging') then
		local seconds = hovered_chapter and hovered_chapter.time or self:get_time_at_x(cursor.x)
		local at = hovered_chapter and t2x(hovered_chapter.time) or clamp(x0, cursor.x / u, x0 + wide)
		if not hovered_chapter then pen:box(at - 1, y - 10, 2, 20, 0.9) end

		local label, name = format_time(seconds, state.duration), nil
		if config.opacity.chapters > 0 and #state.chapters > 0 then
			local _, chapter = itable_find(state.chapters, function(c) return seconds >= c.time end, #state.chapters, 1)
			if chapter and not chapter.is_end_only then name = stage.short(chapter.title, 20, 460) end
		end
		local size = 26
		local label_width = stage.width(label, size)
		local total = label_width + (name and stage.width(name, 20) + 16 or 0)
		local left = clamp(x0, at - total / 2, x0 + wide - total)
		pen:text(left, y - 38, label, size, {bold = true, halo = true})
		if name then pen:text(left + label_width + 16, y - 37, name, 20, {alpha = 0.9, halo = true}) end

		-- What it shows there, from the server's previews or a viewer's own thumbfast
		if seek_picture.show('timeline', seconds, at, y - 62, x0, x0 + wide, u) then
			pictured = true
			seek_picture.edge(pen)
		elseif not thumbnail.disabled
			and (not self.pressed or self.pressed.distance < 5)
			and thumbnail.width ~= 0
			and thumbnail.height ~= 0
		then
			local w, h = thumbnail.width / u, thumbnail.height / u
			local x, top = clamp(x0, at - w / 2, x0 + wide - w), y - 62 - h
			pen:box(x - 2, top - 2, w + 4, h + 4, 0.6, {color = bg})
			local thumb_seconds = (state.rebase_start_time == false and state.start_time) and (seconds - state.start_time) or seconds
			mp.commandv('script-message-to', 'thumbfast', 'thumb', thumb_seconds, round(x * u), round(top * u))
			self.has_thumbnail, rendered_thumbnail = true, true
		end
	elseif self.title_y and self.title and state.is_video then
		local ty, room = self.title_y / u, wide
		if self.number then
			pen:text(x0 + wide, ty + 4, self.number, 21, {an = 6, alpha = 0.9, halo = true})
			room = room - stage.width(self.number, 21) - 40
		end
		pen:text(x0, ty, stage.short(self.title, 38, room), 38, {font = stage.SERIF, halo = true})
	end
	if not pictured then seek_picture.hide('timeline') end
	if not rendered_thumbnail then self:clear_thumbnail() end

	return ass
end

return Timeline

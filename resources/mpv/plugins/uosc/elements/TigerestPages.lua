local Element = require('elements/Element')
local emby_playlist = require('lib/emby_playlist')

-- The pages beside the picture: the season's episodes, the settings of what is playing, and
-- the next episode at the end of one. TigerestStage moves the picture; this draws the rest.
--
-- The queue comes from Emby through the client (`web-playlist`). What else a page shows is
-- published by the client too, and may come later or not at all:
--   user-data/tigerest/episodes  JSON {series, offer_next, items: {<PlaylistItemId>: {plot, minutes, played, date}}}
--   user-data/tigerest/stills    JSON {row: {file, dim, first, count, w, h, gap}, next: {file, w, h, id}, tone, hues}
-- Addresses of pictures stay in the client; this side gets files of raw pixels.
---@class TigerestPages : Element
local TigerestPages = class(Element)

local EDGE = 64
local TILE = {w = 288, h = 162, step = 307.8, y = 290} -- y: from the bottom
-- overlay-add numbers. Pictures lie above all text, so nothing can be written on one.
local ROW, FOCUS, NEXT, ROW_END = 20, 21, 22, 23
local REST = 0.3
local COUNTDOWN = 10
local SERIF = stage.SERIF

function TigerestPages:new() return Class.new(self) --[[@as TigerestPages]] end
function TigerestPages:init()
	Element.init(self, 'tigerest_pages', {render_order = 950, ignores_curtain = true})
	self.queue, self.at = {}, nil
	self.details, self.stills = {}, {}
	self.focus, self.scroll, self.scroll_to = 1, 0, 0
	self.by_key = false -- the focus was moved by key, so the resting cursor does not take it back
	self.shown = {}
	self.asked = nil
	self.declined = false -- the viewer wants to see the end of this one
	---@type fun(x: number)|nil, fun()|nil
	self.drag, self.dropped = nil, nil
	self.preview = {}
	self:observe_mp_property(emby_playlist.property, 'native', function() self:read_queue() end)
	self:observe_mp_property('user-data/tigerest/episodes', 'native', function(_, value)
		local data = type(value) == 'string' and value ~= '' and utils.parse_json(value)
		self.details = type(data) == 'table' and data or {}
		request_render()
	end)
	self:observe_mp_property('user-data/tigerest/stills', 'native', function(_, value)
		local data = type(value) == 'string' and value ~= '' and utils.parse_json(value)
		self.stills = type(data) == 'table' and data or {}
		if type(self.stills.tone) == 'string' and self.stills.tone:match('^%x%x%x%x%x%x$') then
			Elements:maybe('tigerest_stage', 'set_tone', self.stills.tone:upper(), self.stills.hues)
		end
		request_render()
	end)
	for _, name in ipairs({'sid', 'sub-delay', 'sub-visibility', 'aid', 'track-list', 'user-data/uosc_danmaku/style',
		'user-data/uosc_danmaku/danmaku-switch-on', 'user-data/profile_menu/current', 'user-data/tigerest/danmaku/available'}) do
		self:observe_mp_property(name, 'native', function() if stage.page == 'set' then request_render() end end)
	end
	self:register_mp_event('start-file', function() self.declined, self.asked = false, nil end)
end

function TigerestPages:destroy()
	self:put_away()
	Element.destroy(self)
end

function TigerestPages:read_queue()
	local data = emby_playlist.read()
	self.queue, self.at = data and data.items or {}, nil
	for i, item in ipairs(self.queue) do
		if item.PlaylistItemId == data.currentItemId then self.at = i end
	end
	self.asked = nil
	if stage.page == 'list' and #self.queue == 0 then self:close() end
	request_render()
end

---@return string title, string|nil number
function TigerestPages:name_of(i)
	local item = self.queue[i]
	local title = type(item.Name) == 'string' and item.Name ~= '' and item.Name or '第 ' .. i .. ' 项'
	return title, type(item.IndexNumber) == 'number' and item.IndexNumber or nil
end

function TigerestPages:number_words(i)
	local _, number = self:name_of(i)
	if not number then return nil end
	return (self.queue[i].ParentIndexNumber == 0 and '特别篇' or '第') .. stage.numeral(number) .. (self.queue[i].ParentIndexNumber == 0 and '' or '集')
end

function TigerestPages:detail(i)
	local item = self.queue[i]
	local all = type(self.details.items) == 'table' and self.details.items or {}
	return item and type(all[item.PlaylistItemId]) == 'table' and all[item.PlaylistItemId] or {}
end

-- ---- opening and closing -----------------------------------------------------------------

local NAMES = {list = 'emby-playlist', set = 'tigerest-settings', next = 'tigerest-next'}

---@param page 'list'|'set'|'next'
---@return boolean opened
function TigerestPages:toggle(page)
	if stage.page == page then self:close() return true end
	if page == 'list' and (#self.queue == 0 or not self.at) then return false end
	if not stage.can_open() then return false end
	-- Without an animation: the picture goes from the menu's place to the page's.
	if Elements.menu then Elements.menu:close(true) end
	return Elements.tigerest_stage ~= nil and Elements.tigerest_stage:enter(page)
end
function TigerestPages:close() Elements:maybe('tigerest_stage', 'leave') end

function TigerestPages:on_tigerest_page(page)
	self:no_picture()
	seek_picture.hide('page')
	if Elements.timeline then Elements.timeline.elsewhere = nil end
	if page == 'set' or page == 'menu' then seek_picture.warm() end
	if not page then Elements.tigerest_stage:lend('image-subs-hdr-peak', nil) end
	self.drag, self.dropped, self.preview = nil, nil, {}
	self:remove_key_bindings()
	local mine = page and NAMES[page]
	-- The host asks this property whether Esc belongs to something open in the player.
	if mine then
		mp.set_property_native('user-data/uosc/menu/type', mine)
	else
		local now = mp.get_property_native('user-data/uosc/menu/type')
		for _, name in pairs(NAMES) do
			if now == name and not Elements.menu then mp.set_property_native('user-data/uosc/menu/type', nil) end
		end
	end
	if not mine then return end

	local function bind(keys, action, repeated)
		for _, key in ipairs(keys) do self:add_key_binding(key, {action, repeated and {repeatable = true} or nil}) end
	end
	bind({'ESC', 'BS'}, function() if page == 'next' then self:stay() else self:close() end end)
	if page == 'list' then
		self.focus = self.at or 1
		self.scroll = clamp(0, self.focus - 3.5, self:furthest())
		self.scroll_to, self.by_key = self.scroll, true
		self:ask()
		bind({'LEFT'}, function() self:move_focus(-1) end, true)
		bind({'RIGHT'}, function() self:move_focus(1) end, true)
		bind({'PGUP'}, function() self:move_focus(-6) end, true)
		bind({'PGDWN'}, function() self:move_focus(6) end, true)
		bind({'HOME'}, function() self:move_focus(-#self.queue) end)
		bind({'END'}, function() self:move_focus(#self.queue) end)
		bind({'ENTER', 'KP_ENTER'}, function() self:choose(self.focus) end)
	elseif page == 'next' then
		self:ask()
		bind({'ENTER', 'KP_ENTER'}, function() self:play_next() end)
	end
end

function TigerestPages:put_away()
	self:no_picture()
	self:remove_key_bindings()
end

function TigerestPages:choose(i)
	if i == self.at then return self:close() end
	local item = self.queue[i]
	if item then emby_playlist.select(item.PlaylistItemId) end
end

-- ---- around the picture ---------------------------------------------------------------------
-- Beside the settings or a menu the picture leaves a band above and below. Over it stands what
-- is playing; under it are the line and the buttons, so that a setting can be tried at another
-- moment, or in the next episode, without closing it.

-- Words that can be clicked, with a symbol before them.
local function action(pen, x, y, symbol, words, size, press)
	local wide = size * 1.7 + stage.width(words, size)
	local hot = pen:zone('primary_down', x - 10, y - 23, wide + 20, 46, function() mp.add_timeout(0.01, press) end)
	pen:icon(x + size * 0.6, y, symbol, size * 1.35, {alpha = hot and 1 or 0.86})
	pen:text(x + size * 1.7, y, words, size, {alpha = hot and 1 or 0.86, bold = hot})
end

function TigerestPages:series()
	return type(self.details.series) == 'string' and self.details.series or ''
end

function TigerestPages:draw_around(pen, vh)
	local left, top, right, bottom = Elements.tigerest_stage:seat(stage.page)
	local wide = right - left

	local title, number, series = Elements:v('timeline', 'title'), nil, ''
	if self.at then title, number, series = self:name_of(self.at), self:number_words(self.at), self:series() end
	if title and top >= 84 then
		local size = top >= 150 and 46 or 32
		local y = top - (top >= 150 and 50 or 40)
		local room = wide
		if number then
			pen:text(right, y + size * 0.14, number, 25, {an = 6, font = SERIF, alpha = 0.9})
			room = wide - stage.width(number, 25) - 48
		end
		pen:text(left, y, stage.short(title, size, room), size, {font = SERIF})
		if top >= 150 and series ~= '' then pen:text(left + 2, y - 52, stage.short(series, 21, wide), 21, {alpha = 0.72}) end
	end

	local below = vh - bottom
	local timeline = Elements.timeline
	if below < 84 or not timeline or not state.time then return end
	local roomy = below >= 150
	local seekable = (state.duration or 0) > 0
	local line, row = bottom + (roomy and 46 or 30), bottom + (roomy and 112 or 72)
	if not seekable then row = bottom + below / 2 end

	local function control(x, symbol, size, press)
		local hot = pen:zone('primary_down', x - 34, row - 30, 68, 60, press)
		pen:icon(x, row, symbol, size, {alpha = hot and 1 or 0.84})
	end
	local middle = (left + right) / 2
	control(middle, state.pause and 'play_arrow' or 'pause', 46, function() mp.commandv('cycle', 'pause') end)
	if seekable then
		control(middle - 80, 'replay_10', 32, function() mp.command('no-osd seek -10') end)
		control(middle + 80, 'forward_10', 32, function() mp.command('no-osd seek 10') end)
	end
	if self.at and self.queue[self.at - 1] then control(middle - 158, 'skip_previous', 34, function() mp.command('script-binding uosc/prev') end) end
	if self.at and self.queue[self.at + 1] then control(middle + 158, 'skip_next', 34, function() mp.command('script-binding uosc/next') end) end
	if not seekable then return end

	pen:text(left, row, format_time(state.time, state.duration) .. ' / ' .. format_time(state.duration, state.duration), 21, {alpha = 0.86})
	local rest = self:remaining()
	if rest and wide > 760 then pen:text(right, row, '约 ' .. os.date('%H:%M', os.time() + round(rest)) .. ' 播完', 20, {an = 6, alpha = 0.72}) end

	timeline.elsewhere = {ax = left * pen.k, width = wide * pen.k}
	local over = pen:zone('primary_down', left - 10, line - 18, wide + 20, 36, function()
		timeline:handle_cursor_down()
		cursor:once('primary_up', function() timeline:handle_cursor_up() end)
	end)
	if config.timeline_step ~= 0 then
		pen:zone('wheel_up', left - 10, line - 18, wide + 20, 36, function() mp.commandv('seek', config.timeline_step, config.timeline_step_flag) end)
		pen:zone('wheel_down', left - 10, line - 18, wide + 20, 36, function() mp.commandv('seek', -config.timeline_step, config.timeline_step_flag) end)
	end
	local hot = over or timeline.pressed
	local tall = hot and 6 or 4
	local now = round(wide * clamp(0, state.time / state.duration, 1) * pen.k) / pen.k
	pen:box(left, line - tall / 2, wide, tall, 0.28)
	pen:box(left, line - tall / 2, now, tall, 1, {color = fga})
	local r = hot and 9 or 7
	pen:box(left + now - r, line - r, r * 2, r * 2, 1, {round = r, color = fga})
	local pictured = false
	if hot then
		local seconds = timeline:get_time_at_x(cursor.x)
		local at = clamp(left, cursor.x / pen.k, right)
		local label = format_time(seconds, state.duration)
		local half = stage.width(label, 22) / 2
		pen:box(at - 1, line - 9, 2, 18, 0.9)
		pictured = seek_picture.show('page', seconds, at, bottom - 10, left, right, pen.k)
		pen:text(clamp(left + half, at, right - half), line - (roomy and 25 or 18), label, 22, {an = 5, bold = true})
	end
	if not pictured then seek_picture.hide('page') end
end

-- Drawn with the menu, whose click zones lie over those of everything before it.
function TigerestPages:beside_menu()
	local _, vh, k, upright = stage.page_size()
	if upright or stage.moving then return end
	local pen = stage.pen(k, stage.fade)
	self:draw_around(pen, vh)
	return pen.ass
end

-- ---- pictures ------------------------------------------------------------------------------

function TigerestPages:space()
	-- What the filters put out: RTX HDR turns an SDR video into a PQ one.
	local gamma = mp.get_property('video-out-params/gamma') or mp.get_property('video-params/gamma', '')
	-- Untried with HLG: the page does without pictures there.
	return gamma == 'pq' and 'pq' or gamma ~= 'hlg' and 'sdr' or nil
end

-- Asks the client for pictures in the sizes this window needs. A picture nobody scales is a
-- sharp one, and a row is one picture: mpv uploads all of them again when one changes.
function TigerestPages:ask()
	if not self.at or #self.queue == 0 or not display.initialized then return end
	local _, _, k = stage.page_size()
	local space = self:space()
	if not space then return end
	local count = math.min(#self.queue, 20)
	local center = stage.page == 'list' and round(self.scroll_to + 3.5) or self.at
	local first = clamp(1, center - math.floor(count / 2), #self.queue - count + 1)
	local row = self.stills.row
	-- What is there already will do as long as it reaches a page further than what is on show.
	if row and row.space == space and row.k == round(k * 100) and row.queue == self.queue[1].PlaylistItemId then
		local last = math.ceil(self.scroll_to + 8)
		if (row.first <= math.max(1, self.scroll_to - 1) and row.first + row.count - 1 >= math.min(#self.queue, last)) then first = row.first end
	end
	local _, _, w, h = Elements.tigerest_stage:next_still()
	local key = table.concat({first, count, round(TILE.w * k), round(TILE.h * k), round((TILE.step - TILE.w) * k), round(w * k), round(h * k), space}, ' ')
	if key == self.asked then return end
	self.asked = key
	mp.commandv('script-message', 'tigerest-stills', utils.format_json({
		queue = self.queue[1].PlaylistItemId, k = round(k * 100), space = space, first = first, count = count,
		w = round(TILE.w * k), h = round(TILE.h * k), gap = round((TILE.step - TILE.w) * k), next_w = round(w * k), next_h = round(h * k),
	}))
end
function TigerestPages:on_tigerest_bar() self:ask() end

---@param id integer
---@param file string
---@param w integer width in pixels; `sx` and `stride` are the source's
function TigerestPages:picture(id, file, x, y, w, h, sx, stride)
	if stage.moving or w <= 0 or h <= 0 then return end
	-- Otherwise mpv shows pictures over an HDR video at that video's peak. Until the page closes.
	if self:space() == 'pq' then Elements.tigerest_stage:lend('image-subs-hdr-peak', 'sdr') end
	local key = table.concat({file, x, y, w, h, sx}, '|')
	if self.shown[id] == key then return end
	self.shown[id] = key
	mp.command_native_async({'overlay-add', id, x, y, file, sx * 4, 'bgra', w, h, stride * 4}, function(ok, _, problem)
		if not ok then
			msg.warn('A picture could not be shown: ' .. tostring(problem))
			if self.shown[id] == key then self.shown[id] = nil end
		elseif self.shown[id] ~= key and self.shown[id] == nil then
			mp.commandv('overlay-remove', id) -- put away while it was on its way
		end
	end)
end
-- Whether the row has looked like this for a moment.
---@param look string
function TigerestPages:at_rest(look)
	if look ~= self.look then
		self.look, self.rested = look, false
		if self.rest_timer then self.rest_timer:kill() end
		self.rest_timer = mp.add_timeout(REST, function()
			self.rested = true
			request_render()
		end)
	end
	return self.rested
end
function TigerestPages:no_picture(id)
	for i in pairs(self.shown) do
		if not id or i == id then
			self.shown[i] = nil
			mp.commandv('overlay-remove', i)
		end
	end
end

-- ---- episodes -------------------------------------------------------------------------------

function TigerestPages:furthest()
	local vw = stage.page_size()
	return math.max(0, #self.queue - (vw - EDGE - 20) / TILE.step)
end

function TigerestPages:move_focus(by)
	self.by_key = true
	self.focus = clamp(1, self.focus + by, #self.queue)
	local fit = math.floor((stage.page_size() - EDGE) / TILE.step) - 1
	if self.focus - 1 < self.scroll_to then self:scroll_by(self.focus - 1 - self.scroll_to)
	elseif self.focus - 1 > self.scroll_to + fit then self:scroll_by(self.focus - 1 - fit - self.scroll_to) end
	request_render()
end

function TigerestPages:scroll_by(by)
	self.scroll_to = clamp(0, self.scroll_to + by, self:furthest())
	self:ask()
	if self.slide then return end
	self.slide = mp.add_periodic_timer(1 / 60, function()
		self.scroll = self.scroll + (self.scroll_to - self.scroll) * 0.28
		if math.abs(self.scroll_to - self.scroll) < 0.004 or stage.page ~= 'list' then
			self.scroll = self.scroll_to
			self.slide:kill()
			self.slide = nil
		end
		request_render()
	end)
end

---@param pen table
function TigerestPages:draw_title_card(pen, i, x1, top, tall, big)
	local title = self:name_of(i)
	local number = self:number_words(i)
	local x
	if stage.upright_title(title) then
		local n = 0
		for _ in stage.chars(title) do n = n + 1 end
		local size = clamp(34, math.min(tall, 700) / (n * 1.14), big)
		x = x1 - size / 2
		if n * size * 1.14 > tall + 1 then
			-- Too long for one column: break it after a mark, or in the middle
			local at, cut, a, b = 0, math.ceil(n / 2), '', ''
			for c in stage.chars(title) do
				at = at + 1
				if at > n * 0.4 and at < n * 0.7 and ('，。、！？… '):find(c, 1, true) then cut = at end
			end
			at = 0
			for c in stage.chars(title) do
				at = at + 1
				if at <= cut then a = a .. c else b = b .. c end
			end
			size = clamp(26, tall / ((math.max(cut, n - cut) + 1) * 1.14), big)
			x = x1 - size / 2
			pen:column(x, top, a, size)
			x = x - size * 1.45
			pen:column(x, top + size * 1.14, b, size)
		else
			pen:column(x, top, title, size)
		end
		x = x - size / 2 - 46
		if number then
			pen:column(x, top + 5, number, 24, {alpha = 0.9, track = 1.3})
			x = x - 48
		end
		return x, true
	end
	return x1, false
end

-- How long it is, when it was first shown, whether it has been watched.
---@return string
function TigerestPages:facts(detail)
	local out = {}
	if type(detail.minutes) == 'number' and detail.minutes > 0 then out[1] = round(detail.minutes) .. ' 分钟' end
	local year, month, day = tostring(detail.date or ''):match('^(%d%d%d%d)-(%d%d)-(%d%d)')
	if year then out[#out + 1] = string.format('%d 年 %d 月 %d 日', year, month, day) end
	if detail.played == true then out[#out + 1] = '已看过' end
	return table.concat(out, '　')
end

-- What can be done with the episode in focus, beside the picture.
---@param y number
---@param heading boolean
---@return number bottom
function TigerestPages:draw_list_actions(pen, i, x, y, wide, heading)
	if wide < 200 then return y end
	if heading then
		y = y + 14
		pen:text(x, y, '选集', 27, {font = SERIF})
		local seen = 0
		for n = 1, #self.queue do if self:detail(n).played == true then seen = seen + 1 end end
		-- Of a long queue only what is near is known.
		pen:text(x + 74, y + 2, '共 ' .. #self.queue .. ' 集' .. (#self.queue <= 30 and seen > 0 and '，看过 ' .. seen .. ' 集' or ''), 18, {alpha = 0.6})
		y = y + 62
	end
	if i == self.at then
		action(pen, x, y, 'play_arrow', '继续播放', 21, function() self:close() end)
		action(pen, x, y + 48, 'replay', '从头播放', 21, function()
			mp.commandv('seek', 0, 'absolute')
			self:close()
		end)
	else
		action(pen, x, y, 'play_arrow', '播放这一集', 21, function() self:choose(i) end)
		if self.at then action(pen, x, y + 48, 'my_location', '回到正在播放的', 21, function() self:move_focus(self.at - self.focus) end) end
	end
	return y + 78
end

function TigerestPages:draw_list(pen, vw, vh, upright)
	local left, top, right, bottom = Elements.tigerest_stage:seat('list')
	local i = clamp(1, self.focus, #self.queue)
	local title = self:name_of(i)
	local number, detail = self:number_words(i), self:detail(i)
	local series = self:series()
	local plot = type(detail.plot) == 'string' and detail.plot or ''
	if upright then
		local y = bottom + 66
		pen:text(EDGE, y, number or '', 26, {font = SERIF, alpha = 0.9})
		pen:text(vw - EDGE, y, stage.short(series, 20, vw * 0.6), 20, {an = 6, alpha = 0.72})
		pen:text(EDGE, y + 62, stage.short(title, 48, vw - 2 * EDGE), 48, {font = SERIF})
		for n, line in ipairs(stage.lines(plot, 22, vw - 2 * EDGE, 3)) do pen:text(EDGE, y + 124 + (n - 1) * 37, line, 22, {alpha = 0.82}) end
	else
		local tall = bottom - top
		local x, set = self:draw_title_card(pen, i, vw - EDGE, top, tall, 64)
		local words = right + 56
		local wide, floor
		if set then
			if series ~= '' and stage.upright_title(series) and stage.width(series, 20) * 1.26 <= tall then
				pen:column(x, top + 5, series, 20, {alpha = 0.72, track = 1.26})
				x = x - 48
			end
			wide = math.min(540, x - 24 - words)
			floor = self:draw_list_actions(pen, i, words, top, wide, true)
		else
			-- Latin letters read left to right
			wide = vw - EDGE - words
			local y = top + 20
			pen:text(words, y, (number and number .. '　' or '') .. stage.short(series, 20, wide * 0.7), 20, {alpha = 0.72})
			local broken = stage.lines(title, 44, wide, 4)
			for n, line in ipairs(broken) do pen:text(words, y + 62 + (n - 1) * 58, line, 44, {font = SERIF}) end
			floor = self:draw_list_actions(pen, i, words, y + 62 + #broken * 58 + 20, wide, false)
		end
		local lines = stage.lines(plot, 20, wide, clamp(1, math.floor((bottom - 50 - floor) / 35), 7))
		for n, line in ipairs(lines) do pen:text(words, top + tall - 12 - (#lines - n) * 35, line, 20, {alpha = 0.82}) end
		pen:text(words, top + tall - 12 - #lines * 35 - (#lines > 0 and 10 or 0), self:facts(detail), 18, {alpha = 0.6})
	end

	-- The season
	local w, h, step, y = TILE.w, TILE.h, TILE.step, vh - TILE.y
	local first = EDGE - self.scroll * step
	local k, row = pen.k, self.stills.row
	local usable = row and row.k == round(k * 100) and row.space == self:space() and row.queue == self.queue[1].PlaylistItemId and stage.fade > 0.6
	local ry = round(y * k)
	if usable then
		local pitch = row.w + row.gap
		local origin = round((first + (row.first - 1) * step) * k) -- where the strip starts, in pixels
		local from, to = math.max(0, -origin), math.min(row.count * pitch - row.gap, display.width - origin)
		local fx = origin + (i - row.first) * pitch
		local cut = math.max(0, -fx)
		local width = math.min(row.w, display.width - fx) - cut
		local focused = i >= row.first and i < row.first + row.count and width > 0 and not itable_index_of(row.missing or {}, i)
		local function strip(id, a, b)
			if b > a then self:picture(id, row.dim, origin + a, ry, b - a, row.h, a, row.count * pitch) else self:no_picture(id) end
		end
		-- mpv puts all pictures into one sheet and sends the sheet to the graphics card at each
		-- refresh of the display. The strip and the picture in focus are too wide to lie side by
		-- side in it, which doubles its height. Without the part that is covered anyway they fit.
		-- Only at rest, and never with a hole: a part comes before the other one gives it up.
		if focused and self:at_rest(table.concat({i, origin, row.dim}, ' ')) then
			local tile = (i - row.first) * pitch
			strip(ROW_END, math.max(from, tile + pitch), to)
			strip(ROW, from, math.min(to, tile - row.gap))
		else
			strip(ROW, from, to)
			self:no_picture(ROW_END)
		end
		if focused then
			self:picture(FOCUS, row.file, fx + cut, ry, width, row.h, (i - row.first) * pitch + cut, row.count * pitch)
		else self:no_picture(FOCUS) end
	else
		self:no_picture(ROW)
		self:no_picture(ROW_END)
		self:no_picture(FOCUS)
	end
	pen:zone('wheel_up', 0, 0, vw, vh, function() self:scroll_by(-1) end)
	pen:zone('wheel_down', 0, 0, vw, vh, function() self:scroll_by(1) end)
	local from = math.max(1, math.floor(self.scroll))
	for n = from, math.min(#self.queue, from + math.ceil(vw / step) + 1) do
		local x = first + (n - 1) * step
		if x > -w and x < vw then
			local on = n == i
			local has = usable and n >= row.first and n < row.first + row.count and not itable_index_of(row.missing or {}, n)
			if not has then
				pen:box(x, y, w, h, on and 0.16 or 0.07)
				local words = self:number_words(n)
				if words then pen:text(x + w / 2, y + h / 2, words, 30, {an = 5, font = SERIF, alpha = on and 0.8 or 0.4}) end
			end
			local over = pen:zone('primary_down', x, y, w, h + 60, function() mp.add_timeout(0.01, function() self:choose(n) end) end)
			if over and not self.by_key and self.focus ~= n and self.scroll == self.scroll_to then
				self.focus = n
				request_render()
			end
			if n == self.at then
				pen:box(x, y + h + 7, w, 3, 0.3)
				local part = (state.duration or 0) > 0 and clamp(0, (state.time or 0) / state.duration, 1) or 0
				pen:box(x, y + h + 7, round(w * part * pen.k) / pen.k, 3, 1, {color = fga})
			end
			local name, num = self:name_of(n)
			local nx = 0
			if num then
				pen:text(x, y + h + 34, num, 20, {alpha = on and 1 or 0.62, bold = true})
				nx = stage.width(num, 20) + 12
			end
			pen:text(x + nx, y + h + 34, stage.short(name, 20, w - nx), 20, {alpha = on and 1 or self:detail(n).played == true and 0.45 or 0.66})
		end
	end
end

-- ---- settings ---------------------------------------------------------------------------------

local PITCH = 52

function TigerestPages:start_drag(slide, drop)
	self.drag, self.dropped = slide, drop
	cursor:once('primary_up', function()
		if self.dropped then self.dropped() end
		self.drag, self.dropped = nil, nil
		request_render()
	end)
end
function TigerestPages:on_global_mouse_move()
	if not stage.page or stage.page == 'menu' then return end
	self.by_key = false
	if self.drag then self.drag(cursor.x) end
	request_render()
end
function TigerestPages:on_global_mouse_leave()
	if self.dropped then self.dropped() end
	self.drag, self.dropped = nil, nil
end

-- One column of rows. Each kind of row takes the height it needs and returns nothing.
local Column = {}
Column.__index = Column

function Column:heading(words, y_gap)
	self.y = self.y + (self.first and 0 or y_gap or 26)
	self.first = false
	self.pen:text(self.x, self.y, words, 27, {font = SERIF})
	self.heading_y = self.y
	self.y = self.y + PITCH + 2
end
function Column:label(words) self.pen:text(self.x, self.y, words, 20, {alpha = 0.72}) end

function Column:switch(on, press)
	local pen, x, y = self.pen, self.x + self.w, self.heading_y
	pen:zone('primary_down', x - 62, y - 22, 74, 44, press)
	pen:box(x - 50, y - 14, 50, 28, on and 0.95 or 0.28, {round = 14, color = on and fga or fg})
	pen:box(x - (on and 25 or 47), y - 11, 22, 22, on and 0.85 or 0.5, {round = 11, color = bg})
end

---@param list {[1]: string, [2]: any}[]
function Column:choices(words, list, current, pick)
	local pen, x = self.pen, self.x + self.w
	self:label(words)
	for i = #list, 1, -1 do
		local name, on = list[i][1], list[i][2] == current
		local w = stage.width(name, 20)
		local hot = pen:zone('primary_down', x - w - 13, self.y - 22, w + 26, 44, function() pick(list[i][2]) request_render() end)
		pen:text(x - w / 2, self.y, name, 20, {an = 5, alpha = on and 1 or hot and 0.85 or 0.5, bold = on})
		if on then pen:box(x - w, self.y + 18, w, 2, 1, {color = fga}) end
		x = x - w - 28
	end
	self.y = self.y + PITCH
end

---@param o {low: number; high: number; value: number; step: number; words: fun(v: number): string; set: fun(v: number); late?: boolean; zero?: number; reset?: number}
function Column:slider(words, o)
	local pen, page = self.pen, self.page
	local x0, x1, y = self.x + 150, self.x + self.w - 86, self.y
	local value = page.preview[words] or o.value
	local function part_of(v) return clamp(0, (v - o.low) / (o.high - o.low), 1) end
	self:label(words)
	pen:text(self.x + self.w, y, o.words(value), 20, {an = 6, alpha = 0.92})
	local function slide(px)
		local v = o.low + clamp(0, (px / pen.k - x0) / (x1 - x0), 1) * (o.high - o.low)
		v = math.floor(v / o.step + 0.5) * o.step
		if v == page.preview[words] then return end
		page.preview[words] = v
		-- What makes the player lay everything out anew waits for the button to be let go.
		if not o.late then o.set(v) end
	end
	local hot = pen:zone('primary_down', x0 - 14, y - 22, x1 - x0 + 28, 44, function()
		page:start_drag(slide, function()
			local v = page.preview[words]
			page.preview[words] = nil
			if v and o.late then o.set(v) end
		end)
		slide(cursor.x)
	end)
	pen:zone('wheel_up', self.x, y - 24, self.w, 48, function() o.set(clamp(o.low, o.value + o.step, o.high)) end)
	pen:zone('wheel_down', self.x, y - 24, self.w, 48, function() o.set(clamp(o.low, o.value - o.step, o.high)) end)
	if o.reset then pen:zone('secondary_click', self.x, y - 24, self.w, 48, function() o.set(o.reset) end) end
	local at, zero = part_of(value), part_of(o.zero or o.low)
	pen:box(x0, y - 1.5, x1 - x0, 3, 0.3)
	pen:box(x0 + (x1 - x0) * math.min(at, zero), y - 1.5, (x1 - x0) * math.abs(at - zero), 3, 1, {color = fga})
	local r = (hot or page.preview[words]) and 10 or 8
	pen:box(x0 + (x1 - x0) * at - r, y - r, r * 2, r * 2, 1, {round = r, color = fga})
	self.y = self.y + PITCH
end

-- A row that opens one of the menus: everything this page has no room for.
function Column:more(words, list)
	local pen, x = self.pen, self.x + self.w
	self:label(words)
	for i = #list, 1, -1 do
		local w = stage.width(list[i][1], 20)
		local hot = pen:zone('primary_down', x - w - 13, self.y - 22, w + 26, 44, function()
			mp.add_timeout(0.01, function() mp.command(list[i][2]) end)
		end)
		pen:text(x - w / 2, self.y, list[i][1], 20, {an = 5, alpha = hot and 1 or 0.78})
		x = x - w - 28
	end
	self.y = self.y + PITCH
end

local LANGUAGES = {zh = '中文', chi = '中文', zho = '中文', ja = '日语', jpn = '日语', en = '英语', eng = '英语', ko = '韩语', kor = '韩语'}
local function track_name(track, size, wide)
	local title, lang = track.title or '', tostring(track.lang or '')
	local lower = title:lower()
	if lower:find('simplified') or title:find('简') or lower:find('chs') or lang:lower():find('hans') then return '简体' end
	if lower:find('traditional') or title:find('繁') or lower:find('cht') or lang:lower():find('hant') then return '繁体' end
	return stage.short(LANGUAGES[lang:sub(1, 3)] or LANGUAGES[lang:sub(1, 2)] or title ~= '' and title or lang ~= '' and lang or '轨道 ' .. track.id, size, wide)
end

---@return {[1]: string, [2]: any}[] choices, integer total
local function tracks(kind, current, most)
	local all, out, names = {}, {}, {}
	for _, track in ipairs(mp.get_property_native('track-list', {})) do
		if track.type == kind then all[#all + 1] = track end
	end
	for _, track in ipairs(all) do
		-- The chosen one always has a place
		if #out < most and (#out < most - 1 or track.id == current or not itable_find(all, function(t) return t.id == current end)
			or itable_find(out, function(o) return o[2] == current end)) then
			local name = track_name(track, 20, 110)
			names[name] = (names[name] or 0) + 1
			if names[name] > 1 then name = name .. names[name] end
			out[#out + 1] = {name, track.id}
		end
	end
	return out, #all
end

local function danmaku_style(key, value) mp.commandv('script-message-to', 'uosc_danmaku', 'tigerest-style', key, tostring(value)) end
local function percent(v) return round(v * 100) .. '%' end

---@param comments integer rows
local function set_height(comments, subs, audio)
	local rows = comments + (subs and 3 or 0) + 2 + (audio and 2 or 1) + 2
	local headings = (comments > 0 and 1 or 0) + (subs and 1 or 0) + 3
	return rows * PITCH + headings * (PITCH + 2) + (headings - 1) * 26 - PITCH, headings
end
-- What an upright window has to leave free under the picture
function TigerestPages:set_room() return (set_height(5, true, true)) + 110 end

function TigerestPages:draw_set(pen, vw, vh, upright)
	local _, _, right, bottom = Elements.tigerest_stage:seat('set')
	local x = upright and EDGE or right + 64
	local w = vw - EDGE - x
	if w > 620 and not upright then x, w = x + (w - 620) / 2, 620 end
	local column = setmetatable({pen = pen, page = self, x = x, w = w, y = 0, first = true}, Column)
	if not upright then self:draw_around(pen, vh) end

	local comments = mp.get_property_bool('user-data/tigerest/danmaku/available', false)
		and not mp.get_property_bool('user-data/tigerest/local-playback', false)
	local style = comments and mp.get_property_native('user-data/uosc_danmaku/style') or {}
	comments = comments and type(style) == 'table' and tonumber(style.fontsize) ~= nil
	local subs, sub_count = tracks('sub', mp.get_property_native('sid'), 3)
	local audio, audio_count = tracks('audio', mp.get_property_native('aid'), 3)
	local on = comments and mp.get_property_bool('user-data/uosc_danmaku/danmaku-switch-on', true)
	-- How high all of it is, to stand in the middle
	local tall, headings = set_height(comments and (on and 5 or 1) or 0, sub_count > 0, audio_count > 1)
	column.y = upright and bottom + 70 or math.max(56, (vh - tall) / 2)
	local squeeze = not upright and tall > vh - 100
	local gap = squeeze and math.max(4, 26 - (tall - vh + 100) / (headings - 1)) or nil

	if comments then
		column:heading('弹幕', gap)
		column:switch(on, function() mp.commandv('script-message-to', 'uosc_danmaku', 'set', 'show_danmaku', on and 'off' or 'on') end)
		if on then
			column:slider('显示范围', {low = 0.1, high = 1, step = 0.05, value = tonumber(style.displayarea) or 0.5,
				words = percent, set = function(v) danmaku_style('displayarea', string.format('%.2f', v)) end})
			column:slider('大小', {low = 20, high = 100, step = 1, value = tonumber(style.fontsize), late = true,
				words = function(v) return tostring(round(v)) end, set = function(v) danmaku_style('fontsize', round(v)) end})
			column:slider('不透明度', {low = 0.1, high = 1, step = 0.05, value = tonumber(style.opacity) or 1,
				words = percent, set = function(v) danmaku_style('opacity', string.format('%.2f', v)) end})
			column:slider('滚动时间', {low = 5, high = 30, step = 1, value = tonumber(style.scrolltime) or 12, late = true,
				words = function(v) return round(v) .. ' 秒' end, set = function(v) danmaku_style('scrolltime', round(v)) end})
		end
		column:more('更多', {{'搜索弹幕', 'script-message open_search_danmaku_menu'}, {'全部弹幕设置', 'script-message open_add_total_menu'}})
	end

	if sub_count > 0 then
		column:heading('字幕', gap)
		if sub_count > #subs then subs[#subs + 1] = {'更多…', 'more'} end
		subs[#subs + 1] = {'关', false}
		column:choices('语言', subs, mp.get_property_bool('sub-visibility', true) and mp.get_property_native('sid') or false, function(v)
			if v == 'more' then return mp.add_timeout(0.01, function() mp.command('script-binding uosc/subtitles') end) end
			if v then mp.set_property_bool('sub-visibility', true) end
			mp.set_property_native('sid', v or 'no')
		end)
		local stagehand = Elements.tigerest_stage
		column:slider('大小 ', {low = 0.4, high = 2, step = 0.05, value = stagehand.home['sub-scale'] or 1, reset = 1,
			words = percent, set = function(v)
				-- The page scales text subtitles down with the picture; the viewer's own size is what is set.
				stagehand.home['sub-scale'] = v
				stagehand.lent['sub-scale'] = stagehand.lent['sub-scale'] or v
				stagehand:fit_subtitles()
				if stagehand.lent['sub-scale'] == nil then mp.set_property_number('sub-scale', v) end
			end})
		column:slider('提前 / 推后', {low = -5, high = 5, step = 0.1, value = mp.get_property_number('sub-delay', 0), zero = 0, reset = 0,
			words = function(v) return math.abs(v) < 0.05 and '0 秒' or string.format('%+.1f 秒', v) end, set = function(v) mp.set_property_number('sub-delay', v) end})
	end

	column:heading('画面', gap)
	local brightness = mp.get_property_number('brightness', 0)
	column:slider('亮度', {low = -100, high = 100, step = 1, value = brightness, zero = 0, reset = 0,
		words = function(v) return (round(v) > 0 and '+' or '') .. round(v) end, set = function(v) mp.set_property_number('brightness', v) end})
	local presets, preset = {}, mp.get_property_native('user-data/profile_menu/current')
	local given = mp.get_property_native('user-data/profile_menu/profiles')
	given = type(given) == 'string' and utils.parse_json(given) or {}
	for i = 1, math.min(3, #given) do
		-- Its name without the remark: 「默认（2D 动画）」
		local name = tostring(given[i].title):gsub('（.*$', ''):gsub('%s*%(.*$', '')
		presets[i] = {stage.short(name ~= '' and name or given[i].title, 20, 112), given[i].profile}
	end
	if #given > 3 then presets[#presets + 1] = {'更多…', 'more'} end
	if #presets > 0 then
		column:choices('滤镜', presets, preset, function(v)
			if v == 'more' then return mp.add_timeout(0.01, function() mp.command('script-binding profile_menu/open') end) end
			mp.commandv('script-message', 'tigerest-apply-profile', v)
		end)
	end

	column:heading('声音', gap)
	local most = state.volume_max or 100
	column:slider('音量', {low = 0, high = most, step = 1, value = state.volume or 100, reset = 100,
		words = function(v) return state.mute and '静音' or tostring(round(v)) end, set = function(v)
			if state.mute then mp.set_property_native('mute', false) end
			mp.set_property_number('volume', v)
		end})
	if audio_count > 1 then
		if audio_count > #audio then audio[#audio + 1] = {'更多…', 'more'} end
		column:choices('音轨', audio, mp.get_property_native('aid'), function(v)
			if v == 'more' then return mp.add_timeout(0.01, function() mp.command('script-binding uosc/audio') end) end
			mp.set_property_native('aid', v)
		end)
	end

	column:heading('播放', gap)
	column:choices('速度', {{'0.5', 0.5}, {'0.75', 0.75}, {'1', 1}, {'1.25', 1.25}, {'1.5', 1.5}, {'2', 2}}, state.speed,
		function(v) mp.set_property_number('speed', v) end)
	column:more('其他', {{'播放器菜单', 'script-binding uosc/menu-blurred'}, {'播放诊断', 'script-binding stats/display-stats-toggle'}})
end

-- ---- the end of an episode -----------------------------------------------------------------------

function TigerestPages:remaining()
	if not state.duration or not state.time then return nil end
	return (state.duration - state.time) / math.max(0.01, state.speed or 1)
end

-- The last seconds bring up the next episode. The client only offers it where Emby would, and
-- Emby itself moves on at the end of the file: the count is what is left, not a clock of its own.
function TigerestPages:on_prop_time()
	local left = self:remaining()
	if not left then return end
	if stage.page == 'next' then
		if left > COUNTDOWN + 3 then self:close() end
		return
	end
	if left > COUNTDOWN + 3 then self.declined = false end
	if stage.page or self.declined or left > COUNTDOWN or left < 2 or state.pause then return end
	if self.details.offer_next ~= true or not self.at or not self.queue[self.at + 1] or state.duration < 300 then return end
	if Elements.menu or mp.get_property('loop-file', 'no') ~= 'no' or not stage.can_open() then return end
	Elements:maybe('tigerest_stage', 'enter', 'next')
end
function TigerestPages:stay()
	self.declined = true
	self:close()
end
function TigerestPages:play_next()
	if self.at and self.queue[self.at + 1] then self:choose(self.at + 1) end
end

function TigerestPages:draw_next(pen, vw, vh, upright)
	local i = self.at and self.queue[self.at + 1] and self.at + 1
	if not i then return end
	local x, y, w, h = Elements.tigerest_stage:next_still()
	local _, _, right, bottom = Elements.tigerest_stage:seat('next')
	local tx, ty = EDGE, bottom + 34
	if upright then tx, ty = right + 44, bottom - 62 end
	pen:text(tx, ty, (self:number_words(self.at) or '这一集') .. '快放完了', 21, {alpha = 0.72})
	local function word(wx, wy, words, size, bold, press, right_side)
		local wide = stage.width(words, size)
		local left = right_side and wx - wide or wx
		local hot = pen:zone('primary_down', left - 14, wy - 24, wide + 28, 48, function() mp.add_timeout(0.01, press) end)
		pen:text(right_side and wx or left, wy, words, size, {an = right_side and 6 or 4, alpha = hot and 1 or 0.86, bold = bold})
	end
	word(tx, ty + 46, '留在片尾', 23, false, function() self:stay() end)
	if not upright then
		-- The column under the small picture has what there is to say about the next one.
		local detail, floor = self:detail(i), y + h
		local lines = stage.lines(type(detail.plot) == 'string' and detail.plot or '', 20, right - tx, clamp(0, math.floor((floor - ty - 130) / 35), 8))
		for n, line in ipairs(lines) do pen:text(tx, floor - 12 - (#lines - n) * 35, line, 20, {alpha = 0.82}) end
		pen:text(tx, floor - 12 - #lines * 35 - (#lines > 0 and 10 or 0), self:facts(detail), 18, {alpha = 0.6})
		if y > 90 then
			pen:text(tx, y - 40, stage.short(self:series(), 25, right - tx), 25, {font = SERIF, alpha = 0.9})
			if stage.upright_title((self:name_of(i))) then pen:text(x, y - 40, '下一集', 25, {font = SERIF, alpha = 0.9}) end
		end
	end

	local k, still = pen.k, self.stills.next
	pen:zone('primary_down', x, y, w, h, function() mp.add_timeout(0.01, function() self:play_next() end) end)
	if still and still.id == self.queue[i].PlaylistItemId and still.space == self:space() and still.w == round(w * k) then
		if stage.fade > 0.6 then self:picture(NEXT, still.file, round(x * k), round(y * k), still.w, still.h, 0, still.w) end
	else
		pen:box(x, y, w, h, 0.08)
		pen:text(x + w / 2, y + h / 2, self:number_words(i) or '下一集', 60, {an = 5, font = SERIF, alpha = 0.6})
	end
	local left = clamp(0, self:remaining() or 0, COUNTDOWN)
	if self.details.auto_next ~= false then
		pen:box(x, y + h + 16, w, 3, 0.3)
		pen:box(x, y + h + 16, w * left / COUNTDOWN, 3, 1, {color = fga})
		pen:text(x, y + h + 52, math.ceil(left) .. ' 秒后播放', 22, {alpha = 0.82})
	else
		pen:text(x, y + h + 52, '下一集', 22, {alpha = 0.82})
	end
	word(x + w, y + h + 52, '现在就看', 24, true, function() self:play_next() end, true)
	local title, number = self:name_of(i), self:number_words(i)
	if upright then
		pen:text(x, y + h + 124, number or '', 26, {font = SERIF, alpha = 0.9})
		pen:text(x, y + h + 186, stage.short(title, 48, vw - 2 * EDGE), 48, {font = SERIF})
		return
	end
	local _, set = self:draw_title_card(pen, i, vw - EDGE, y, h, 62)
	if not set then pen:text(x, y - 40, stage.short((number and number .. '　' or '') .. title, 34, w), 34, {font = SERIF}) end
end

-- ---- all of them ----------------------------------------------------------------------------------

function TigerestPages:on_display() self:no_picture() end

function TigerestPages:render()
	local page = stage.page
	if not page or page == 'menu' or stage.moving then return end
	local vw, vh, k, upright = stage.page_size()
	local pen = stage.pen(k, stage.fade)
	-- Clicks beside the page's own things end here instead of reaching the player's bindings;
	-- one on the picture goes back to it.
	cursor:zone('primary_down', display, function() end)
	local r = stage.rect
	cursor:zone('primary_down', {
		ax = r[1] * display.width, ay = r[2] * display.height, bx = (r[1] + r[3]) * display.width, by = (r[2] + r[4]) * display.height,
	}, function() mp.add_timeout(0.01, function() if page == 'next' then self:stay() else self:close() end end) end)
	if page == 'list' then
		self:draw_list(pen, vw, vh, upright)
	elseif page == 'set' then
		self:draw_set(pen, vw, vh, upright)
	elseif page == 'next' then
		self:draw_next(pen, vw, vh, upright)
	end
	-- The way back, for the mouse
	local hot = pen:zone('primary_down', 6, 6, 52, 52, function()
		mp.add_timeout(0.01, function() if page == 'next' then self:stay() else self:close() end end)
	end)
	pen:icon(32, 32, 'close', 26, {alpha = hot and 1 or 0.6})
	return pen.ass
end

return TigerestPages

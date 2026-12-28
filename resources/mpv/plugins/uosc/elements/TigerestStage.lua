local Element = require('elements/Element')

-- The ground of the player interface: when the control bar shows, and where the picture is.
--
-- One rule for every page: the picture, with the comments and subtitles on it, moves into a
-- place of its own proportions, and the page gets the rest of the window, in one dark colour.
-- That colour is mpv's own background, which costs nothing, and the light on it a small picture
-- that mpv enlarges (PageGround.cpp). mpv packs and uploads everything
-- drawn as ASS again whenever any overlay changes, and comments change at every refresh: a
-- shade over the whole window took 8% of the playback speed that way (4K, 240 Hz, RIFE). So
-- nothing here covers the window; the bar has a shade of its own height only.
---@class TigerestStage : Element
local TigerestStage = class(Element)

local EDGE = 64 -- a page's margin, in page units
local FADE = 0.09 -- seconds the bar takes to come or go when the cursor is there, or gone, at once
local MOVE = 0.3 -- seconds the picture is on its way
local GROUND = 19 -- overlay-add's number for the light on the ground; the page's pictures lie over it
-- Lua: {l, t, s, clip} for the comments, in parts of the window. See uosc_danmaku's render.lua.
local RECT_PROPERTY = 'user-data/tigerest/stage/rect'
local PAGE_PROPERTY = 'user-data/tigerest/stage/page'
-- Where mpv puts its own messages, and the bar it shows with some of them.
local MESSAGES = {'osd-align-x', 'osd-align-y', 'osd-margin-x', 'osd-margin-y', 'osd-scale', 'osd-bar-align-x', 'osd-bar-align-y', 'osd-bar-w', 'osd-bar-h'}

function TigerestStage:new() return Class.new(self) --[[@as TigerestStage]] end
function TigerestStage:init()
	Element.init(self, 'tigerest_stage', {render_order = 2, ignores_curtain = true})
	self.aspect = 16 / 9
	self.rotated = false
	self.aim = 0 -- how much of the bar there should be, `stage.bar` is on its way there
	self.clear = false -- whether there is enough of it for the subtitles to make room
	self.bar_timer = mp.add_timeout(state.render_delay, function() self:step_bar() end)
	self.bar_timer:kill()
	self.mover = nil
	---@type table<string, any>|nil What the scalers were before a move.
	self.full_quality = nil
	---@type table<string, any> What the user has where a page or the bar sets a value of its own.
	self.home = {}
	self.lent = {}
	self.ground = {} -- JSON {file, w, h, x, y, dw, dh, steps, key} from the client
	self.ground_asked, self.ground_shown = nil, nil
	self.hues = nil
	self.ours = {} -- every value lent since the user's own was last seen: word of one can come late
	self.seen = {} -- what mpv last told each of them is

	self.menu_timer = mp.add_timeout(0.06, function() if stage.page == 'menu' then self:leave() end end)
	self.menu_timer:kill()
	self.check_timer, self.checks = mp.add_timeout(0.1, function() self:check_messages() end), 0
	self.check_timer:kill()
	self.over_title, self.on_timeline = false, false
	self.rest_timer = mp.add_timeout(0.2, function()
		self.on_timeline = self.rests
		if self.raised then self:fit_subtitles() end
	end)
	self.rest_timer:kill()
	self:observe_mp_property('sub-text', 'string', function() if self.raised and not stage.page then self:fit_subtitles() end end)
	-- Text and ASS subtitles are sized differently on a page, where another one can be chosen.
	self:observe_mp_property('current-tracks/sub/codec', 'string', function() if stage.page then self:fit_subtitles() end end)

	self:observe_mp_property('video-out-params', 'native', function(_, params)
		if not params or not params.aspect or params.aspect <= 0 then return end
		local aspect = (params.rotate or 0) % 180 == 90 and 1 / params.aspect or params.aspect
		local other = math.abs(aspect - self.aspect) >= 0.0005
		if other then self.aspect = aspect end
		self:room_for_menu()
		if not other then return end
		if stage.page and not stage.moving then
			self:place(self:room(stage.page))
			self:fit_messages()
			self:ask_ground()
		end
	end)
	-- mpv blends in the codes the screen gets.
	for _, name in ipairs({'video-target-params/gamma', 'video-out-params/gamma'}) do
		self:observe_mp_property(name, 'string', function()
			if stage.page and not stage.moving then self:ask_ground() end
		end)
	end
	self:observe_mp_property('user-data/tigerest/page-ground', 'native', function(_, value)
		local data = type(value) == 'string' and value ~= '' and utils.parse_json(value)
		self.ground = type(data) == 'table' and data or {}
		self:show_ground()
		request_render()
	end)
	for _, name in ipairs(itable_join({'sub-pos', 'sub-scale', 'sub-use-margins', 'background-color', 'image-subs-hdr-peak'}, MESSAGES)) do
		self.home[name] = mp.get_property_native(name)
		self:observe_mp_property(name, 'native', function(_, value)
			if value == nil then return end
			local lent = self.lent[name]
			self.seen[name] = value
			if self:known(name, value) then
				-- An earlier value, written by someone else while a page has it, as update_margins() does.
				if name:sub(1, 4) == 'osd-' and lent ~= nil and not self:same(value, lent) then mp.set_property_native(name, lent) end
				return
			end
			-- Changed by someone else while it is on loan: that is what it goes back to.
			self.home[name], self.lent[name], self.ours[name] = value, nil, nil
			if stage.page and not stage.moving and name:sub(1, 4) == 'osd-' then self:fit_messages() end
		end)
	end
	-- A menu can stay open while another file takes over (the same episode in another quality). The
	-- picture makes room for it again as soon as there is one, or the menu would lie over all of it.
	self.menu_waits = false
	local function another_file()
		self.menu_waits = self.menu_waits or stage.page == 'menu'
		self:reset()
	end
	self:register_mp_event('start-file', another_file)
	self:register_mp_event('end-file', another_file)
	self:register_mp_event('file-loaded', function() self:room_for_menu() end)
	self:observe_mp_property('user-data/tigerest/pro/active', 'native', function(_, active) if active == true then self:reset() end end)
	mp.set_property_native(PAGE_PROPERTY, '')
	self:publish({0, 0, 1, 1})
end

function TigerestStage:destroy()
	self:reset()
	Element.destroy(self)
end

-- ---- values on loan --------------------------------------------------------------------

function TigerestStage:same(a, b)
	if type(a) == 'number' and type(b) == 'number' then return math.abs(a - b) < 0.0001 end
	return a == b
end

-- The user's own value, or one of those that the page has written.
function TigerestStage:known(name, value)
	if self:same(value, self.home[name]) then return true end
	for _, ours in ipairs(self.ours[name] or {}) do if self:same(value, ours) then return true end end
	return false
end

-- mpv tells of a change only when the value is another one than the last it told of. Written back to that
-- one right after the page has set its own, it changes without a word: look until mpv has told of ours.
function TigerestStage:check_messages()
	local waits = false
	for _, name in ipairs(MESSAGES) do
		local lent = self.lent[name]
		if lent ~= nil and not self:same(self.seen[name], lent) then
			local now = mp.get_property_native(name)
			waits = true
			if not self:same(now, lent) and self:known(name, now) then mp.set_property_native(name, lent) end
		end
	end
	self.checks = self.checks + 1
	if waits and self.checks < 50 then self.check_timer:resume() end
end

---@param value any nil gives the user's own value back.
function TigerestStage:lend(name, value)
	if value == nil then
		if self.lent[name] == nil then return end
		self.lent[name] = nil
		mp.set_property_native(name, self.home[name])
	elseif self.lent[name] == nil or not self:same(self.lent[name], value) then
		self.lent[name] = value
		mp.set_property_native(name, value)
		-- mpv has a spelling of its own for some: '#26221F' reads '#FF26221F'.
		local ours = self.ours[name] or {}
		if #ours > 7 then table.remove(ours, 1) end
		ours[#ours + 1] = mp.get_property_native(name)
		self.ours[name] = ours
	end
end

-- ---- the bar ---------------------------------------------------------------------------
-- A row at the bottom of the window and one at the top. The nearer the cursor is to one of them,
-- the more there is of both; away from them there is nothing.

---@param to number 0-1
function TigerestStage:show_bar(to)
	if self.aim == to then return end
	local comes = self.aim <= 0
	self.aim = to
	-- Two marks, so that they do not jump to and fro while the cursor rests on one.
	if to >= 0.35 then self.clear = true elseif to <= 0.15 then self.clear = false end
	if self.raised ~= self:bar_there() then self:fit_subtitles() end
	if not self.bar_timer:is_enabled() then
		self.stepped = mp.get_time() - state.render_delay
		self:step_bar()
	end
	if comes then Elements:trigger('tigerest_bar') end
end

-- It follows the cursor, but not faster than FADE for all of it.
function TigerestStage:step_bar()
	local now = mp.get_time()
	local most = math.min(now - self.stepped, 0.05) / FADE
	self.stepped = now
	stage.bar = stage.bar + clamp(-most, self.aim - stage.bar, most)
	self.bar_timer.timeout = state.render_delay
	if stage.bar ~= self.aim then self.bar_timer:resume() end
	request_render()
end

---@param at_once? boolean
function TigerestStage:hide_bar(at_once)
	self:show_bar(0)
	if at_once then
		self.bar_timer:kill()
		stage.bar = 0
	end
end

---@return number How near the cursor is to one of the two rows, 0-1.
function TigerestStage:near()
	if cursor.hidden then return 0 end
	local m = stage.measures()
	local upper = Elements:v('controls', 'upper_by') or m.upper + 26 * m.u
	if Elements:v('top_bar', 'enabled') then upper = math.max(upper, Elements:v('top_bar', 'by', 0)) end
	local away = math.min(m.top - cursor.y, cursor.y - upper) / m.u
	local range = options.proximity_out - options.proximity_in
	return 1 - clamp(0, away - options.proximity_in, range) / range
end

-- Only a cursor that moves brings the bar: not one that was left there when a page closed.
---@param moved boolean
function TigerestStage:follow(moved)
	if stage.page or not moved and self.aim <= 0 then return end
	local to = Elements:maybe('controls', 'is_held') and 1 or self:near()
	if to < self.aim or moved and not state.is_idle then self:show_bar(to) end
end

function TigerestStage:on_global_mouse_move() self:follow(true) end
function TigerestStage:on_global_mouse_leave() self:follow(false) end

-- ---- places ----------------------------------------------------------------------------

-- Where the picture is when it has the window to itself, in parts of the window.
function TigerestStage:whole()
	local w = math.min(1, self.aspect * display.height / display.width)
	local h = math.min(1, display.width / display.height / self.aspect)
	return {(1 - w) / 2, (1 - h) / 2, w, h}
end

-- Where the next episode's picture goes, in page units.
---@return number x, number y, number w, number h
function TigerestStage:next_still()
	local vw, vh, _, upright = stage.page_size()
	if upright then
		local y = EDGE + math.min(0.4 * vw / self.aspect, 0.4 * vh) + 70
		local w = math.min(vw - 2 * EDGE, (vh - y - 300) * 16 / 9)
		return EDGE, y, w, w * 9 / 16
	end
	local x = EDGE + 0.25 * vw + 72
	-- Beside it is a card with the name, under it one with the count.
	local w = math.min(vw - EDGE - 190 - x, (vh - 330) * 16 / 9)
	local h = w * 9 / 16
	return x, (vh - h - 108) / 2 + 14, w, h
end

-- The picture's place on a page: left, top, width, height in parts of the window.
function TigerestStage:room(page)
	if not page then return self:whole() end
	local vw, vh, _, upright = stage.page_size()
	local x, y, w, h, middle = EDGE, EDGE, vw, vh, false
	if page == 'list' then
		if upright then w, h = vw - 2 * EDGE, vh - EDGE - 290 - 330 else w, h = 0.6 * vw, 0.6 * vh end
	elseif page == 'next' then
		local _, top, _, still = self:next_still()
		w = (upright and 0.4 or 0.25) * vw
		-- What the still and the card with the count take, 108 more, less 200 for the card under an upright video.
		h = upright and 0.4 * vh or still + 108 - 200
		y = upright and EDGE or top
	else -- settings, menus
		if upright then w, h = vw - 2 * EDGE, vh - EDGE - (page == 'set' and Elements.tigerest_pages:set_room() or 750) else w, h, middle = 0.64 * vw, 0.8 * vh, true end
	end
	if w > h * self.aspect then w = h * self.aspect end
	h = w / self.aspect
	if middle then y = (vh - h) / 2 end
	return {x / vw, y / vh, w / vw, h / vh}
end

-- The same in page units: left, top, right, bottom.
function TigerestStage:seat(page)
	local r, vw, vh = self:room(page), stage.page_size()
	return r[1] * vw, r[2] * vh, (r[1] + r[3]) * vw, (r[2] + r[4]) * vh
end

-- Where the comments' window would lie, and where they end. With black bars above the picture
-- they start at the bar's top; on a page, at the picture's.
function TigerestStage:publish(r)
	local home = self:whole()
	local s = r[3] / home[3]
	if s > 0.999 then return mp.set_property_native(RECT_PROPERTY, {l = 0, t = 0, s = 1}) end
	local drop = home[2] * s * (1 - math.min(1, (1 - s) * 6))
	mp.set_property_native(RECT_PROPERTY, {
		l = r[1] - home[1] * s, t = r[2] - drop, s = s, clip = {r[1], r[2], r[1] + r[3], r[2] + r[4]},
	})
end

-- One command for all four margins: set one by one, mpv can draw the shapes in between.
function TigerestStage:place(r)
	stage.rect = r
	self:publish(r)
	local full = r[3] / self:whole()[3] > 0.999
	local m = full and {0, 0, 0, 0} or {r[1], r[2], math.max(0, 1 - r[1] - r[3]), math.max(0, 1 - r[2] - r[4])}
	mp.command(string.format(
		'no-osd set video-margin-ratio-left %.5f; no-osd set video-margin-ratio-top %.5f; '
		.. 'no-osd set video-margin-ratio-right %.5f; no-osd set video-margin-ratio-bottom %.5f', m[1], m[2], m[3], m[4]
	))
end

-- The bottom margin of the subtitles on show and the width of their longest line, in pixels.
-- mpv moves them by sub-pos from where their style puts them.
function TigerestStage:subtitle_box()
	local h, text, longest = display.height, mp.get_property('sub-text', ''), 0
	local function measure(size)
		for line in (text .. '\n'):gmatch('(.-)\n') do longest = math.max(longest, stage.width(line, size * 0.9)) end
		return longest
	end
	if mp.get_property('current-tracks/sub/codec', '') ~= 'ass' then
		local size = mp.get_property_number('sub-font-size', 38) * mp.get_property_number('sub-scale', 1)
		return mp.get_property_number('sub-margin-y', 34) * h / 720, measure(size * h / 720)
	end
	-- The styles at the foot of the picture; the smallest margin is the one that may touch the bar.
	local header = mp.get_property('sub-ass-extradata', '')
	if header ~= self.ass_header then
		self.ass_header, self.ass_margin, self.ass_size = header, nil, nil
		local tall, fields = tonumber(header:match('PlayResY:%s*(%d+)')) or 288, {}
		for line in header:gmatch('[^\r\n]+') do
			local names, values = line:match('^Format:%s*(.+)'), line:match('^Style:%s*(.+)')
			if names and names:find('MarginV', 1, true) then
				fields = {}
				for name in names:gmatch('[^,]+') do fields[#fields + 1] = name:match('^%s*(.-)%s*$') end
			elseif values and #fields > 0 then
				local style, n = {}, 0
				for value in (values .. ','):gmatch('([^,]*),') do n = n + 1 if fields[n] then style[fields[n]] = tonumber(value) end end
				if style.Alignment and style.Alignment <= 3 and style.MarginV then
					self.ass_margin = math.min(self.ass_margin or 1, style.MarginV / tall)
					self.ass_size = math.max(self.ass_size or 0, (style.Fontsize or 0) / tall)
				end
			end
		end
	end
	return (self.ass_margin or 0) * h, measure((self.ass_size or 0.07) * h)
end

-- Where they stand while the lower bar is there: right above the timeline. One that would reach
-- into the title or the number stands above these, and so do the next ones until the bar goes.
-- So it is as long as the cursor rests on the timeline, whose time and picture need the place.
function TigerestStage:subtitle_pos()
	local m, ends = stage.measures(), Elements:maybe('timeline', 'title_ends')
	local margin, width = self:subtitle_box()
	local left = (display.width - width) / 2
	if ends and (left < ends[1] + 24 * m.u or display.width - left > ends[2] - 24 * m.u) then self.over_title = true end
	local foot = (self.over_title or self.on_timeline) and m.top or m.line - 16 * m.u
	return math.floor(100 * (foot + margin) / display.height)
end

-- Text subtitles are laid out for the window, ASS ones follow the picture already. Over the bar
-- they stand a little higher.
function TigerestStage:fit_subtitles()
	local page = stage.page
	if page then
		local size = self:room(page)[3] / self:whole()[3]
		local plain = mp.get_property('current-tracks/sub/codec', '') ~= 'ass'
		self:lend('sub-use-margins', false)
		self:lend('sub-scale', plain and (self.home['sub-scale'] or 1) * size or nil)
		self:lend('sub-pos', nil)
	else
		self:lend('sub-use-margins', nil)
		self:lend('sub-scale', nil)
		local home = self.home['sub-pos'] or 100
		self.raised = self:bar_there()
		if not self.raised then self.over_title, self.on_timeline = false, false end
		local over = self.raised and state.is_video and home <= 100 and self:subtitle_pos()
		self:lend('sub-pos', over and home > over and over or nil)
	end
end

-- mpv's own messages (show-text) and its bar stand in the picture too, and are smaller with it. In
-- the window's corner they would lie over the page's title. They have to be read: never less than half.
function TigerestStage:fit_messages()
	if not stage.page then
		for _, name in ipairs(MESSAGES) do self:lend(name, nil) end
		return
	end
	local r, home = self:room(stage.page), self.home
	local size, wide = math.max(r[3] / self:whole()[3], 0.5), 720 * display.width / display.height
	self:lend('osd-align-x', 'left')
	self:lend('osd-align-y', 'top')
	self:lend('osd-margin-x', math.min(300, round(r[1] * wide + config.osd_margin_x * size)))
	self:lend('osd-margin-y', math.min(600, round(r[2] * 720 + config.osd_margin_y * size)))
	self:lend('osd-scale', (home['osd-scale'] or 1) * size)
	-- The bar has the place in the picture that it has in the window. Aligned is what it leaves free.
	for name, side in pairs({['osd-bar-align-x'] = {'osd-bar-w', r[1], r[3]}, ['osd-bar-align-y'] = {'osd-bar-h', r[2], r[4]}}) do
		local long = (home[side[1]] or 0) / 100
		local before = ((home[name] or 0) + 1) / 2 * (1 - long)
		self:lend(side[1], math.max(0.1, long * side[3] * 100))
		self:lend(name, clamp(-1, 2 * (side[2] + before * side[3]) / (1 - long * side[3]) - 1, 1))
	end
	self.checks = 0
	self.check_timer:kill()
	self.check_timer:resume()
end

-- There by the pointer, or held by the key that shows everything.
function TigerestStage:bar_there()
	return self.clear or (Elements.controls and Elements.controls.min_visibility or 0) > 0.5
end
function TigerestStage:on_display()
	self.fit_after = true
	if stage.page and not stage.moving then
		if stage.can_open() then
			self:place(self:room(stage.page))
			self:fit_messages()
			self:ask_ground()
		else
			self:leave(true)
		end
	end
	self:fit_subtitles()
end

-- ---- moving ----------------------------------------------------------------------------
-- Every step makes mpv scale the picture anew, so on the way the shaders are off and nothing
-- else is drawn; the page fades in once the picture has arrived. Without that the first move
-- through each size froze for 0.3 s, compiling the shaders for it. The curve starts and ends
-- gently, and a late step does not catch up all at once, so it does not show as a jump.

local LIGHT = {['glsl-shaders'] = {}, scale = 'bilinear', dscale = 'bilinear', cscale = 'bilinear'}

local function is_light(name, value) return type(value) == 'table' and #value == 0 or value == LIGHT[name] end

function TigerestStage:light(on)
	-- The client is putting another preset in place: what is read or written here now would mix two of them.
	local switching = mp.get_property_native('user-data/profile_menu/switching') == true
	local preset = mp.get_property_native('user-data/profile_menu/current')
	if on and not self.full_quality then
		if switching then return end
		self.full_quality, self.preset = {}, preset
		for name, value in pairs(LIGHT) do
			-- As text: a cscale nobody has set reads as a number, and mpv does not take that back.
			self.full_quality[name] = type(value) == 'table' and mp.get_property_native(name) or mp.get_property(name)
			mp.set_property_native(name, value)
		end
	elseif not on and self.full_quality then
		-- A preset chosen on the way stands. 原片 is exactly what stands here on the way, so the values alone do not tell.
		local now, chosen, all = {}, preset ~= self.preset, true
		for name in pairs(LIGHT) do
			now[name] = is_light(name, mp.get_property_native(name))
			all = all and now[name]
		end
		for name, value in pairs(self.full_quality) do
			if now[name] and not switching and not (chosen and (all or name == 'glsl-shaders')) then
				mp.set_property_native(name, value)
			end
		end
		self.full_quality = nil
	end
end

---@param target number[]
---@param arrive fun()
function TigerestStage:move_to(target, arrive)
	if self.mover then self.mover:kill() end
	local from, far = stage.rect, 0
	if from[3] == 1 and from[4] == 1 then from = self:whole() end
	for i = 1, 4 do far = math.max(far, math.abs(from[i] - target[i])) end
	local function done()
		if self.mover then self.mover:kill() end
		self.mover, stage.moving = nil, false
		self:light(false)
		arrive()
		request_render()
	end
	if far < 0.0005 or options.animation_duration <= 1 then
		self:place(target)
		return done()
	end
	local progress, before = 0, mp.get_time()
	stage.moving = true
	self:hide_ground()
	self:light(true)
	-- In brackets: where mpv does not know the rate it gives an error text as a second value.
	self.mover = mp.add_periodic_timer(1 / math.min(120, math.max(24, (mp.get_property_number('display-fps', 60)))), function()
		local now = mp.get_time()
		local gone = now - before
		progress, before = math.min(1, progress + math.max(math.min(1 / 60, gone), gone * 0.6) / MOVE), now
		local eased, at = progress * progress * (3 - 2 * progress), {}
		for i = 1, 4 do at[i] = from[i] + (target[i] - from[i]) * eased end
		self:place(at)
		if progress == 1 then done() end
	end)
end

local function fade_in(self)
	if self.stop_fade then self.stop_fade() end
	stage.fade = 0
	self:show_ground()
	self.stop_fade = tween(0, 1, function(value)
		stage.fade = value
		self:show_ground()
	end, 140, function() self.stop_fade = nil end)
end

---@param page string
---@return boolean opened
function TigerestStage:enter(page)
	if not stage.can_open() then return false end
	self.menu_timer:kill()
	if stage.page == page then return true end
	self:hide_bar(true)
	stage.page = page
	if self.stop_fade then self.stop_fade() end
	stage.fade = 0
	mp.set_property_native(PAGE_PROPERTY, page)
	self:lend('background-color', '#' .. stage.tone)
	self:fit_subtitles()
	self:ask_ground()
	self:move_to(self:room(page), function()
		if stage.page ~= page then return end
		-- The picture or the window may have changed its shape on the way.
		self:place(self:room(page))
		self:ask_ground()
		self:fit_messages()
		fade_in(self)
	end)
	Elements:trigger('tigerest_page', page)
	return true
end

---@param at_once? boolean
function TigerestStage:leave(at_once)
	if not stage.page then return end
	stage.page = nil
	self:hide_ground()
	mp.set_property_native(PAGE_PROPERTY, '')
	self:fit_subtitles()
	self:fit_messages()
	Elements:trigger('tigerest_page', nil)
	-- The window or the video may have changed on the way: the picture fills what is there now.
	local function home()
		if stage.page then return end
		self:place(self:whole())
		self:lend('background-color', nil)
	end
	if at_once then
		if self.mover then self.mover:kill() end
		self.mover, stage.moving = nil, false
		self:light(false)
		home()
	else
		self:move_to(self:whole(), home)
	end
	request_render()
end

function TigerestStage:reset()
	self.menu_timer:kill()
	self:leave(true)
	self:hide_bar()
end

-- A menu has the side of the window, with the picture beside it. False where there is no room
-- for that: the menu then opens over a darkened picture, as uosc has it.
function TigerestStage:menu_opened()
	return self:enter('menu')
end
function TigerestStage:room_for_menu()
	if not self.menu_waits then return end
	if not Menu:is_open() then self.menu_waits = false
	elseif stage.page or self:enter('menu') then self.menu_waits = false end
end
function TigerestStage:menu_closed()
	self.menu_waits = false
	-- Menus replace each other; the picture stays where it is in between.
	if stage.page == 'menu' then
		self.menu_timer:kill()
		self.menu_timer:resume()
	end
end

---@param hues? number[] two colours for the light on it
function TigerestStage:set_tone(tone, hues)
	local same = tone == stage.tone and utils.format_json(hues or {}) == utils.format_json(self.hues or {})
	if same then return end
	stage.tone, self.hues = tone, hues
	if stage.page then
		self:lend('background-color', '#' .. tone)
		self:ask_ground()
	end
end

-- ---- the light on the ground -----------------------------------------------------------

-- Has the client make it for this window, with the place of the picture left out.
function TigerestStage:ask_ground()
	local space = options.page_gradient and Elements:maybe('tigerest_pages', 'space')
	if not stage.page or not space or not display.initialized then
		self.ground_asked = nil
		return self:hide_ground()
	end
	local r, w, h = self:room(stage.page), display.width, display.height
	local _, _, k = stage.page_size()
	local ask = {w = w, h = h, left = round(r[1] * w), top = round(r[2] * h), right = round((r[1] + r[3]) * w), bottom = round((r[2] + r[4]) * h),
		tone = stage.tone, hues = self.hues, space = space, screen = mp.get_property('video-target-params/gamma', '') == 'pq' and 'pq' or 'sdr',
		line = math.max(1, round(k)), corner = round(stage.CORNER * k)}
	ask.key = table.concat({w, h, ask.line, ask.corner, ask.left, ask.top, ask.right, ask.bottom, ask.tone, space, ask.screen, table.concat(self.hues or {}, ',')}, ' ')
	if ask.key == self.ground_asked then return self:show_ground() end
	self.ground_asked = ask.key
	mp.commandv('script-message', 'tigerest-page-ground', utils.format_json(ask))
end

-- As strong as the page is visible, in a few steps.
function TigerestStage:show_ground()
	local ground = self.ground
	if not stage.page or stage.moving or not self.ground_asked or ground.key ~= self.ground_asked then return end
	local step = math.ceil(stage.fade * ground.steps)
	if step < 1 then return end
	local look = ground.file .. '|' .. step
	if look == self.ground_shown then return end
	self.ground_shown = look
	-- Otherwise mpv shows pictures over an HDR video at that video's peak. Until the page closes.
	if Elements:maybe('tigerest_pages', 'space') == 'pq' then self:lend('image-subs-hdr-peak', 'sdr') end
	mp.command_native_async({'overlay-add', GROUND, ground.x, ground.y, ground.file, (step - 1) * ground.w * ground.h * 4, 'bgra',
		ground.w, ground.h, ground.w * 4, ground.dw, ground.dh}, function(ok)
		if self.ground_shown == nil then mp.commandv('overlay-remove', GROUND) end -- put away while it was on its way
		if not ok and self.ground_shown == look then self.ground_shown = nil end
	end)
end

-- The page's long lines come with it.
function TigerestStage:begin_lines()
	local fits = self.ground_asked and self.ground.key == self.ground_asked and not stage.moving
	page_lines.give(fits and self.ground or nil)
	page_lines.begin()
end

function TigerestStage:hide_ground()
	page_lines.clear()
	if not self.ground_shown then return end
	self.ground_shown = nil
	mp.commandv('overlay-remove', GROUND)
end

-- ---- the bar's shade -------------------------------------------------------------------

function TigerestStage:render()
	if not stage.page and self.raised ~= self:bar_there() then self:fit_subtitles() end
	local timeline = Elements.timeline
	local rests = timeline and (timeline.is_hovered or timeline.pressed) and true or false
	if rests ~= self.rests then
		self.rests = rests
		self.rest_timer:kill()
		self.rest_timer:resume()
	end
	-- Something held may have been let go with the cursor outside of the bar.
	self:follow(false)
	-- The second click of two on the picture finds it on its way: it is not a click on the player.
	if stage.moving then cursor:zone('primary_down', display, function() end) end
	if stage.page or not state.is_video or not stage.shaded then return end
	local visibility = Elements:maybe('timeline', 'get_visibility') or stage.bar
	if visibility <= 0 then return end
	local m = stage.measures()
	local u = m.u
	-- One soft edge instead of a gradient in steps. Its blur is part of the cached shape, so
	-- fading it costs nothing more.
	local ass = assdraw.ass_new()
	local function shade(ay, by, alpha, blur)
		ass:new_event()
		ass.text = ass.text .. string.format('{\\pos(0,0)\\rDefault\\an7\\bord0\\shad0\\blur%.1f\\1c&H000000&%s}', blur * u, ass.opacity(nil, alpha * visibility))
		ass:draw_start()
		ass:rect_cw(-200 * u, ay, display.width + 200 * u, by)
		ass:draw_stop()
	end
	shade(m.title - 6 * u, display.height + 160 * u, 0.78, 44)
	shade(-160 * u, m.upper - 4 * u, 0.42, 36)
	return ass
end

return TigerestStage

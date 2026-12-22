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
local IDLE = 2.5 -- seconds until the bar goes
local MOVE = 0.3 -- seconds the picture is on its way
local GROUND = 19 -- overlay-add's number for the light on the ground; the page's pictures lie over it
-- Lua: {l, t, s, clip} for the comments, in parts of the window. See uosc_danmaku's render.lua.
local RECT_PROPERTY = 'user-data/tigerest/stage/rect'
local PAGE_PROPERTY = 'user-data/tigerest/stage/page'

function TigerestStage:new() return Class.new(self) --[[@as TigerestStage]] end
function TigerestStage:init()
	Element.init(self, 'tigerest_stage', {render_order = 2, ignores_curtain = true})
	self.aspect = 16 / 9
	self.rotated = false
	self.shown = false -- what the bar is heading for
	---@type fun()|nil
	self.stop_bar = nil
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

	self.idle_timer = mp.add_timeout(IDLE, function() self:rest() end)
	self.idle_timer:kill()
	self.menu_timer = mp.add_timeout(0.06, function() if stage.page == 'menu' then self:leave() end end)
	self.menu_timer:kill()

	self:observe_mp_property('video-out-params', 'native', function(_, params)
		if not params or not params.aspect or params.aspect <= 0 then return end
		local aspect = (params.rotate or 0) % 180 == 90 and 1 / params.aspect or params.aspect
		if math.abs(aspect - self.aspect) < 0.0005 then return end
		self.aspect = aspect
		if stage.page and not stage.moving then
			self:place(self:room(stage.page))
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
	end)
	for _, name in ipairs({'sub-pos', 'sub-scale', 'sub-use-margins', 'background-color', 'image-subs-hdr-peak'}) do
		self.home[name] = mp.get_property_native(name)
		self:observe_mp_property(name, 'native', function(_, value)
			-- Changed by someone else while it is on loan: that is what it goes back to.
			if value == nil or self:same(value, self.home[name]) then return end
			for _, ours in ipairs(self.ours[name] or {}) do if self:same(value, ours) then return end end
			self.home[name], self.lent[name], self.ours[name] = value, nil, nil
		end)
	end
	self:register_mp_event('start-file', function() self:reset() end)
	self:register_mp_event('end-file', function() self:reset() end)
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

function TigerestStage:show_bar(to)
	if self.shown == to then return end
	self.shown = to
	if self.stop_bar then self.stop_bar() end
	self.stop_bar = tween(stage.bar, to and 1 or 0, function(value) stage.bar = value end, to and 90 or 180, function() self.stop_bar = nil end)
	self:fit_subtitles()
	if to then Elements:trigger('tigerest_bar') end
end

function TigerestStage:wake()
	if stage.page or state.is_idle or cursor.hidden then return end
	self:show_bar(true)
	self.idle_timer:kill()
	self.idle_timer:resume()
end

-- Not while something in the bar is held or pointed at.
function TigerestStage:rest()
	local m = stage.measures()
	local busy = Elements:v('timeline', 'pressed') or Elements:v('speed', 'dragging') or Elements:v('speed', 'open') or Elements:v('tigerest_volume', 'pressed')
		or not cursor.hidden and (cursor.y > m.line - 30 * m.u
			or cursor.y < Elements:v('controls', 'upper_by', 0) and cursor.x > Elements:v('controls', 'upper_ax', display.width)
			or Elements:v('tigerest_exit', 'proximity_raw', 1) <= 0)
	if busy and self.shown then self.idle_timer:resume() else self:show_bar(false) end
end

function TigerestStage:on_global_mouse_move() self:wake() end
function TigerestStage:on_global_mouse_leave()
	self.idle_timer:kill()
	self:show_bar(false)
end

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
		local y = EDGE + 0.4 * vw / self.aspect + 70
		local w = math.min(vw - 2 * EDGE, (vh - y - 300) * 16 / 9)
		return EDGE, y, w, w * 9 / 16
	end
	local x = EDGE + 0.25 * vw + 72
	local w = math.min(vw - EDGE - 150 - x, 1180)
	local h = w * 9 / 16
	return x, (vh - h) / 2 - 24, w, h
end

-- The picture's place on a page: left, top, width, height in parts of the window.
function TigerestStage:room(page)
	if not page then return self:whole() end
	local vw, vh, _, upright = stage.page_size()
	local x, y, w, h, middle = EDGE, EDGE, vw, vh, false
	if page == 'list' then
		if upright then w, h = vw - 2 * EDGE, vh - EDGE - 290 - 330 else w, h = 0.6 * vw, 0.6 * vh end
	elseif page == 'next' then
		local _, top = self:next_still()
		w = (upright and 0.4 or 0.25) * vw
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
		local m, home = stage.measures(), self.home['sub-pos'] or 100
		local over = 100 * (m.top / display.height)
		self:lend('sub-pos', self.shown and state.is_video and home > over and home <= 100 and math.floor(over) or nil)
	end
end
function TigerestStage:on_display()
	self.fit_after = true
	if stage.page and not stage.moving then
		if stage.can_open() then
			self:place(self:room(stage.page))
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

function TigerestStage:light(on)
	if on and not self.full_quality then
		self.full_quality = {}
		for name, value in pairs(LIGHT) do
			self.full_quality[name] = mp.get_property_native(name)
			mp.set_property_native(name, value)
		end
	elseif not on and self.full_quality then
		for name, value in pairs(self.full_quality) do
			-- A preset chosen on the way stands.
			local now = mp.get_property_native(name)
			local untouched = type(now) == 'table' and #now == 0 or now == LIGHT[name]
			if untouched then mp.set_property_native(name, value) end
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
	self.mover = mp.add_periodic_timer(1 / math.min(120, math.max(24, mp.get_property_number('display-fps', 60))), function()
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
	self.idle_timer:kill()
	self:show_bar(false)
	if self.stop_bar then self.stop_bar() end
	stage.page = page
	if self.stop_fade then self.stop_fade() end
	stage.fade = 0
	mp.set_property_native(PAGE_PROPERTY, page)
	self:lend('background-color', '#' .. stage.tone)
	self:fit_subtitles()
	self:ask_ground()
	self:move_to(self:room(page), function() if stage.page == page then fade_in(self) end end)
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
	Elements:trigger('tigerest_page', nil)
	local function home()
		if not stage.page then self:lend('background-color', nil) end
	end
	if at_once then
		if self.mover then self.mover:kill() end
		self.mover, stage.moving = nil, false
		self:light(false)
		self:place(self:whole())
		home()
	else
		self:move_to(self:whole(), home)
	end
	request_render()
end

function TigerestStage:reset()
	self.menu_timer:kill()
	self:leave(true)
	if self.shown then self:show_bar(false) end
end

-- A menu has the side of the window, with the picture beside it. False where there is no room
-- for that: the menu then opens over a darkened picture, as uosc has it.
function TigerestStage:menu_opened()
	return self:enter('menu')
end
function TigerestStage:menu_closed()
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
	local ask = {w = w, h = h, left = round(r[1] * w), top = round(r[2] * h), right = round((r[1] + r[3]) * w), bottom = round((r[2] + r[4]) * h),
		tone = stage.tone, hues = self.hues, space = space, screen = mp.get_property('video-target-params/gamma', '') == 'pq' and 'pq' or 'sdr'}
	ask.key = table.concat({w, h, ask.left, ask.top, ask.right, ask.bottom, ask.tone, space, ask.screen, table.concat(self.hues or {}, ',')}, ' ')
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

function TigerestStage:hide_ground()
	if not self.ground_shown then return end
	self.ground_shown = nil
	mp.commandv('overlay-remove', GROUND)
end

-- ---- the bar's shade -------------------------------------------------------------------

function TigerestStage:render()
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

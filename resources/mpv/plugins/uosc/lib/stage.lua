-- What the parts of the Tigerest player interface share: the measures of the control bars, how
-- visible they are, which page is open, and the drawing of text and shapes in page units.
--
-- Two units. The bar is laid out for a window 1920 units wide and keeps a readable size in
-- small windows, `unit()`. A page (episodes, settings, next episode) is laid out 1080 high, or
-- higher where the window is narrower than 16:9, so that it is always at least 1920 wide.
local stage = {
	bar = 0, -- how visible the control bar is, 0-1: the rows at the bottom and at the top of the window
	page = nil, -- the open page: 'list', 'set', 'next', or 'menu' while a menu has the side
	fade = 1, -- how visible the page is, 0-1
	moving = false, -- the picture is on its way
	rect = {0, 0, 1, 1}, -- the picture: left, top, width, height in parts of the window
	tone = '26221F', -- the page's colour, RRGGBB
	-- Whether the bar lies on a shade across the window, or each thing in it has a soft edge of
	-- its own. mpv lays the interface out again, and sends all of it to the graphics card, each
	-- time a comment moves: at 4K the shade alone took a fifth of the time there is between two
	-- refreshes at 240 Hz. So the shade is off unless `bar_shade=yes` asks for it.
	shaded = options.bar_shade,
}

-- {font name, line height of the font / size of a character, bold}
local SANS = ({
	windows = {'Microsoft YaHei UI', 1.32, false},
	darwin = {'PingFang SC', 1.4, false},
})[state.platform] or {'Noto Sans CJK SC', 1.448, false}
stage.SERIF = {'Source Han Serif SC X120% Y120%', 1.205, true}
stage.SANS = SANS

function stage.unit()
	local hidpi = state.hidpi_scale or 1
	local fit = math.min(display.width / 1920, display.height / 1080)
	return clamp(0.72 * hidpi, fit, 1.15 * math.max(state.scale, hidpi))
end

-- Where the bar's lines are, in pixels. `top` is the highest thing in it.
function stage.measures()
	local u = stage.unit()
	local border = Elements:v('window_border', 'size', 0)
	local bottom = display.height - border
	local edge = round(clamp(20, display.width / u * 0.0333, 64) * u)
	local titled = display.height > 420 * u
	return {
		u = u,
		edge = edge,
		ax = border + edge,
		bx = display.width - border - edge,
		row = bottom - round(56 * u), -- middle of the buttons
		line = bottom - round(112 * u), -- middle of the timeline
		title = bottom - round(160 * u), -- middle of the title
		titled = titled,
		top = bottom - round((titled and 190 or 134) * u),
		upper = border + round(48 * u), -- middle of the row at the top of the window
	}
end

function stage.can_open()
	-- Professional mode leaves the player a part of the window and has controls of its own.
	if not state.is_video or not display.initialized then return false end
	if mp.get_property_native('user-data/tigerest/pro/active') == true then return false end
	local _, _, k = stage.page_size()
	return k >= 0.6 * (state.hidpi_scale or 1)
end

-- The page's width and height in its own units, the size of a unit in pixels, and whether the
-- window is upright: the panel then goes under the picture.
function stage.page_size()
	local w, h = display.width, display.height
	local upright = w / h < 1.25
	local vh = upright and math.max(1400, 1180 * h / w) or math.max(1080, 1920 * h / w)
	return vh * w / h, vh, h / vh, upright
end

-- ---- text -----------------------------------------------------------------------------

function stage.chars(value) return tostring(value):gmatch('[%z\1-\127\194-\244][\128-\191]*') end

-- Close enough to place things by; what has to line up exactly is aligned by libass.
function stage.width(value, size)
	local w = 0
	for c in stage.chars(value) do w = w + (#c > 2 and 1 or c == ' ' and 0.26 or 0.56) end
	return w * size
end

function stage.short(value, size, wide)
	if stage.width(value, size) <= wide then return value end
	local out = ''
	for c in stage.chars(value) do
		if stage.width(out .. c, size) > wide - size then break end
		out = out .. c
	end
	return out .. '…'
end

local HANGING = '，。、！？；：」』）…,.!?)'
-- Broken where the script allows it: between any two Chinese characters, but a word of Latin
-- letters goes to the next line whole, unless it is wider than a line.
function stage.lines(value, size, wide, most)
	local out, line, cut = {}, '', 0
	if most < 1 then return out end
	local function put(rest)
		out[#out + 1] = line
		line, cut = rest, 0
		if #out < most then return false end
		out[most] = out[most]:gsub('[%z\1-\127\194-\244][\128-\191]*$', '…')
		return true
	end
	for c in stage.chars(value) do
		-- Chinese and Japanese; the quotes and dashes between Latin words (E2 80 xx) are part of these.
		local free = #c > 2 and c:sub(1, 2) ~= '\226\128'
		if c == '\n' then
			if line ~= '' and put('') then return out end
		elseif stage.width(line .. c, size) > wide and not HANGING:find(c, 1, true) then
			local rest = c == ' ' and '' or c
			if rest ~= '' and not free and cut > 0 and #out + 1 < most then
				rest = line:sub(cut + 1) .. c
				line = line:sub(1, cut):gsub(' +$', '')
			end
			if put(rest) then return out end
			if free then cut = #line end
		else
			line = line .. c
			if free or c == ' ' or c == '-' then cut = #line end
		end
	end
	if line ~= '' then out[#out + 1] = line end
	return out
end

local NUMERALS = {'一', '二', '三', '四', '五', '六', '七', '八', '九', '十'}
function stage.numeral(n)
	if n ~= math.floor(n) or n < 1 or n >= 100 then return tostring(n) end
	if n <= 10 then return NUMERALS[n] end
	return (n >= 20 and NUMERALS[math.floor(n / 10)] or '') .. '十' .. (n % 10 > 0 and NUMERALS[n % 10] or '')
end

-- ---- drawing ----------------------------------------------------------------------------
-- A pen draws in units of `k` pixels. Text is placed by the middle of its line, and its size is
-- the height of a character.

local Pen = {}
Pen.__index = Pen

function stage.pen(k, fade)
	return setmetatable({k = k, fade = fade or 1, lift = 0, ass = assdraw.ass_new()}, Pen)
end

-- For what lies on the picture: text and symbols get their soft edge unasked.
---@param upper? boolean In the row at the top of the window.
function stage.bar_pen(k, fade, upper)
	local pen = stage.pen(k, fade)
	pen.soft = not stage.shaded
	pen:slide(upper)
	return pen
end

-- The rows of the control bar come in from their edge of the window: the less there is of them,
-- the closer to it they are drawn. By whole pixels, so that no letter has to be made anew. What
-- can be clicked stays where it will be.
local SLIDE = 44
function Pen:slide(upper)
	self.lift = round((1 - clamp(0, self.fade, 1)) * SLIDE * self.k) * (upper and -1 or 1)
end

---@param o? {an?: number; font?: table; alpha?: number; bold?: boolean; color?: string; halo?: boolean; clip?: string; escaped?: boolean}
function Pen:text(x, y, value, size, o)
	o = o or {}
	local alpha = (o.alpha or 1) * self.fade
	if alpha <= 0 or value == nil or value == '' then return end
	local k, font = self.k, o.font or SANS
	value = o.escaped and value or ass_escape(tostring(value))
	local bold = o.bold
	if bold == nil then bold = font[3] end
	local opts = {
		font = font[1], size = size * font[2] * k, bold = bold, color = o.color or fg, wrap = 2, opacity = alpha, clip = o.clip,
	}
	if o.halo or self.soft then self:halo(opts, size) end
	self.ass:txt(x * k, y * k + self.lift, o.an or 4, value, opts)
end

-- A soft dark edge, for what lies on the picture itself. It is the text's own border, not a
-- second text under it: mpv lays every line of the interface out again at each refresh of the
-- display, so what counts is how many there are.
function Pen:halo(opts, size)
	-- Small signs on a white picture need more of it than a title does.
	local wide, dark = 0.09, 0.6
	if self.soft then wide, dark = clamp(0.06, 2.6 / size, 0.13), 0.85 end
	opts.border, opts.blur, opts.border_color = size * self.k * wide, size * self.k * wide * 1.5, '000000'
	opts.opacity = {main = opts.opacity, border = opts.opacity * dark}
end

---@param o? {alpha?: number; color?: string; halo?: boolean; clip?: string}
function Pen:icon(x, y, name, size, o)
	o = o or {}
	local alpha = (o.alpha or 1) * self.fade
	if alpha <= 0 then return end
	local k = self.k
	local opts = {color = o.color or fg, opacity = alpha, clip = o.clip}
	if o.halo or self.soft then self:halo(opts, size) end
	self.ass:icon(x * k, y * k + self.lift, size * k, name, opts)
end

---@param o? {color?: string; round?: number; border?: number; border_color?: string; clip?: string; halo?: boolean}
function Pen:box(x, y, w, h, alpha, o)
	alpha = alpha * self.fade
	if w <= 0 or h <= 0 or alpha <= 0 then return end
	o = o or {}
	local k = self.k
	y = y + self.lift / k
	if o.halo then
		self.ass:new_event()
		self.ass.text = self.ass.text .. string.format('{\\pos(0,0)\\rDefault\\an7\\bord%.1f\\shad0\\blur%.1f\\1c&H000000&\\3c&H000000&%s}',
			2 * k, 3 * k, self.ass.opacity(nil, math.min(1, alpha * 2) * 0.4))
		self.ass:draw_start()
		self.ass:rect_cw(x * k, y * k, (x + w) * k, (y + h) * k)
		self.ass:draw_stop()
	end
	self:put(function(ass)
		ass:rect(x * k, y * k, (x + w) * k, (y + h) * k, {
			color = o.color or fg, opacity = alpha, radius = o.round and o.round * k or nil,
			border = o.border and o.border * k or nil, border_color = o.border_color, clip = o.clip,
		})
	end)
end

-- ---- frames ----------------------------------------------------------------------------
-- Thin lines around what belongs together, after the cards of the professional mode. Only the
-- lines are drawn. To mpv a shape is a picture as large as the shape, uploaded again at each
-- refresh while comments move: so nothing fills a card, and its lines are pictures that the
-- graphics card stretches (page_lines), or four strips where there are none.

stage.GAP, stage.PAD = 16, 28 -- between two cards, and inside one
local CORNER = 5
local LARGE = 60000 -- pixels
stage.CORNER = CORNER

-- assdraw appends each point to all there is, a copy of the whole page every time. So a shape is
-- drawn on a sheet of its own first.
local sheet = assdraw.ass_new()
function Pen:put(draw)
	sheet.text = ''
	draw(sheet)
	self.ass:new_event()
	self.ass.text = self.ass.text .. sheet.text
end

function Pen:shape(alpha, color, draw)
	self:put(function(ass)
		ass.text = '{\\pos(0,0)\\rDefault\\an7\\blur0\\bord0\\shad0\\1c&H' .. (color or fg) .. ass.opacity(nil, alpha) .. '}'
		ass:draw_start()
		draw(ass)
		ass:draw_stop()
	end)
end

---@param o? {alpha?: number; color?: string; cells?: number[]} cells: where lines divide it, from its left
function Pen:frame(x, y, w, h, o)
	o = o or {}
	local alpha = (o.alpha or 0.2) * self.fade
	if not options.page_frames or w <= 0 or h <= 0 or alpha <= 0 then return end
	local k = self.k
	local ax, ay, bx, by = round(x * k), round(y * k), round((x + w) * k), round((y + h) * k)
	local t, r = math.max(1, round(k)), round(CORNER * k)
	if (bx - ax) * (by - ay) <= LARGE then
		return self:shape(alpha, o.color, function(ass)
			ass:round_rect_cw(ax, ay, bx, by, r)
			ass:round_rect_ccw(ax + t, ay + t, bx - t, by - t, r - t)
			for _, cell in ipairs(o.cells or {}) do
				local at = round((x + cell) * k)
				ass:rect_cw(at, ay + t, at + t, by - t)
			end
		end)
	end
	if not o.color and page_lines and page_lines.frame(ax, ay, bx, by, self.fade) then return end
	-- An end with its two corners. `s`: 1 at the top, -1 at the bottom
	local function cap(edge, s)
		self:shape(alpha, o.color, function(ass)
			local c, i = r * 0.448, r - t
			local d = i * 0.448
			ass:move_to(ax, edge + s * r)
			ass:bezier_curve(ax, edge + s * c, ax + c, edge, ax + r, edge)
			ass:line_to(bx - r, edge)
			ass:bezier_curve(bx - c, edge, bx, edge + s * c, bx, edge + s * r)
			ass:line_to(bx - t, edge + s * r)
			ass:bezier_curve(bx - t, edge + s * (t + d), bx - t - d, edge + s * t, bx - r, edge + s * t)
			ass:line_to(ax + r, edge + s * t)
			ass:bezier_curve(ax + t + d, edge + s * t, ax + t, edge + s * (t + d), ax + t, edge + s * r)
		end)
	end
	cap(ay, 1)
	cap(by, -1)
	self:shape(alpha, o.color, function(ass) ass:rect_cw(ax, ay + r, ax + t, by - r) end)
	self:shape(alpha, o.color, function(ass) ass:rect_cw(bx - t, ay + r, bx, by - r) end)
end

-- A line between two groups.
function Pen:rule(x, y, w, alpha)
	alpha = (alpha or 0.13) * self.fade
	if not options.page_frames or w <= 0 or alpha <= 0 then return end
	local k = self.k
	local left, top, right = round(x * k), round(y * k), round((x + w) * k)
	if page_lines and page_lines.rule(left, top, right - left, self.fade) then return end
	self:shape(alpha, nil, function(ass) ass:rect_cw(left, top, right, top + math.max(1, round(k))) end)
end

---@param y number its middle
---@param press fun()
---@param o? {symbol?: string; primary?: boolean; right?: boolean; h?: number} right: `x` is its right end
---@return number width
function Pen:button(x, y, words, press, o)
	o = o or {}
	local size, h = 20, o.h or 40
	local lead = o.symbol and size * 1.45 or 0
	local w = stage.width(words, size) + lead + 32
	if o.right then x = x - w end
	local hot = self:zone('primary_down', x, y - h / 2, w, h, function() mp.add_timeout(0.01, press) end)
	if o.primary then
		self:box(x, y - h / 2, w, h, hot and 1 or 0.9, {round = CORNER, color = fga})
	else
		self:frame(x, y - h / 2, w, h, {alpha = hot and 0.7 or 0.3})
	end
	local o2 = {alpha = (hot or o.primary) and 1 or 0.86, color = o.primary and fgt or nil}
	if o.symbol then self:icon(x + 14 + size * 0.6, y, o.symbol, size * 1.3, o2) end
	self:text(x + 16 + lead, y, words, size, o2)
	return w
end

-- A title set the way anime set theirs: top to bottom. The marks have upright forms of their own.
local UPRIGHT = {
	['。'] = '︒', ['，'] = '︐', ['、'] = '︑', ['：'] = '︓', ['；'] = '︔', ['！'] = '︕', ['？'] = '︖', ['「'] = '﹁', ['」'] = '﹂', ['『'] = '﹃',
	['』'] = '﹄', ['（'] = '︵', ['）'] = '︶', ['《'] = '︽', ['》'] = '︾', ['〈'] = '︿', ['〉'] = '﹀', ['—'] = '︱', ['～'] = '︴',
	['('] = '︵', [')'] = '︶', ['ー'] = '丨',
}
---@param o? {font?: table; alpha?: number; track?: number}
---@return number y where the column ends
function Pen:column(x, y, value, size, o)
	o = o or {}
	local step = size * (o.track or 1.14)
	for c in stage.chars(value) do
		if c == '…' then
			for i = -1, 1 do
				self:box(x - size * 0.045, y + size * (0.5 + i * 0.28) - size * 0.045, size * 0.09, size * 0.09, o.alpha or 1)
			end
		elseif c ~= ' ' then
			self:text(x, y + size / 2, UPRIGHT[c] or c, size, {an = 5, font = o.font or stage.SERIF, alpha = o.alpha})
		end
		y = y + (c == ' ' and step / 2 or step)
	end
	return y
end

-- Whether a title can be set top to bottom at all: words in Latin letters cannot.
function stage.upright_title(value)
	local all, wide = 0, 0
	for c in stage.chars(value) do
		if c ~= ' ' then
			all = all + 1
			if #c > 2 then wide = wide + 1 end
		end
	end
	return all > 0 and all <= 34 and wide / all >= 0.6
end

-- A zone in units, for a handler.
function Pen:zone(event, x, y, w, h, handler)
	local k = self.k
	local rect = {ax = x * k, ay = y * k, bx = (x + w) * k, by = (y + h) * k}
	if handler then cursor:zone(event, rect, handler) end
	return not cursor.hidden and get_point_to_rectangle_proximity(cursor, rect) <= 0
end

-- mpv's own default stands for any font, and falls back between two of them within a word.
if config.font == 'sans-serif' or config.font == 'sans' then config.font = SANS[1] end

return stage

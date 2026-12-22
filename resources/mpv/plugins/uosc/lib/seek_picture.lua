-- The picture over a seek line: what the video shows at the time under the cursor. The client
-- takes it from the previews the server has made (SeekPreviews.cpp): told a time and a size, it
-- answers with a file of raw pixels.
--   user-data/tigerest/seek-picture   JSON {there, file, w, h, space, at, every}; empty: none
local seek = {
	---@type {x: number; y: number; w: number; h: number}|nil Where it is, in the units it was asked for in.
	place = nil,
}

local OVERLAY = 24 -- overlay-add's number for it; the pages have those before
local WIDE, HIGH = 256, 144
local given, asked, shown = {}, nil, nil
---@type string|nil The line the cursor is on.
local owner = nil
local live = false -- whether it has been shown since the cursor came there

mp.observe_property('user-data/tigerest/seek-picture', 'native', function(_, value)
	local data = type(value) == 'string' and value ~= '' and utils.parse_json(value)
	given = type(data) == 'table' and data or {}
	if given.there ~= true then asked = nil end
	if owner then request_render() end
end)

-- Has the client fetch them before they are needed.
function seek.warm()
	if options.seek_pictures and given.there == true and not given.file then
		mp.commandv('script-message', 'tigerest-seek-picture', '{}')
	end
end

---@param who string
function seek.hide(who)
	if owner ~= who then return end
	owner, asked, live, seek.place = nil, nil, false, nil
	if not shown then return end
	shown = nil
	mp.commandv('overlay-remove', OVERLAY)
	if not stage.page then Elements:maybe('tigerest_stage', 'lend', 'image-subs-hdr-peak', nil) end
end

-- Everything in units of `u` pixels. `x` is where its middle should be, `bottom` its lower edge.
---@param who string
---@return boolean shown
function seek.show(who, seconds, x, bottom, low, high, u)
	local space = options.seek_pictures and given.there == true and Elements:maybe('tigerest_pages', 'space')
	if not space then
		seek.hide(who)
		return false
	end
	owner = who
	local w = round(WIDE * u)
	local key = table.concat({round(seconds / (given.every or 1)), w, space}, ' ')
	if key ~= asked then
		asked = key
		mp.commandv('script-message', 'tigerest-seek-picture', utils.format_json({at = seconds, w = w, h = round(HIGH * u), space = space}))
	end
	-- Coming to the line, the picture of the last visit is not shown; along the line the one
	-- before stays until the next is here.
	local fits = given.file and given.space == space and given.w <= w and given.h <= round(HIGH * u)
	if fits and not live and math.abs(given.at - seconds) > (given.every or 0) then fits = false end
	if not fits then return shown ~= nil end
	live = true
	local px = clamp(round(low * u), round(x * u - given.w / 2), round(high * u) - given.w)
	local py = round(bottom * u) - given.h
	local look = table.concat({given.file, px, py}, '|')
	if look ~= shown then
		-- Otherwise mpv shows pictures over an HDR video at that video's peak.
		if space == 'pq' then Elements:maybe('tigerest_stage', 'lend', 'image-subs-hdr-peak', 'sdr') end
		shown = look
		if not mp.commandv('overlay-add', OVERLAY, px, py, given.file, 0, 'bgra', given.w, given.h, given.w * 4) then
			shown, asked, seek.place = nil, nil, nil -- the file has just made room for newer ones
			return false
		end
	end
	seek.place = {x = px / u, y = py / u, w = given.w / u, h = given.h / u}
	return true
end

-- A thin line around it. It lies under the picture, like everything a pen draws.
function seek.edge(pen)
	local at, line = seek.place, math.max(1, round(pen.k)) / pen.k
	if at then pen:frame(at.x - line, at.y - line, at.w + 2 * line, at.h + 2 * line, {alpha = 0.6}) end
end

return seek

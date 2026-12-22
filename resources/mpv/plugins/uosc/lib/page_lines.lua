-- The long thin lines on a page: its cards and the rules between groups. The client sends a few
-- pixels of them behind the light on the ground (PageGround::edging), and the graphics card
-- stretches those to the length of each line. Drawn as ASS, a line as high as the window made mpv
-- upload twice as much with every refresh while comments move; that stays for when there is no
-- such picture (page_gradient=no, HLG).
--
-- A page draws everything anew each time. `begin` and `finish` stand around that, and only what
-- has changed in between goes to mpv.
local lines = {}

local IDS = {} -- overlay-add's numbers: above the page's pictures and without thumbfast's 42
for id = 25, 63 do if id ~= 42 then IDS[#IDS + 1] = id end end
---@type {file: string; from: integer; reach: integer; line: integer; corner: integer}|nil
local given = nil
local shown, count, drawing = {}, 0, false

---@param ground table|nil what the client has sent, for the window as it is now
function lines.give(ground)
	local edges = ground and ground.lines
	given = edges and {file = ground.file, from = edges.from, reach = edges.reach, line = edges.line, corner = edges.corner} or nil
end

function lines.begin() count, drawing = 0, given ~= nil and options.page_frames end

local function put(x, y, w, h, offset, sw, sh)
	count = count + 1
	local id = IDS[count]
	if not id then return end
	local key = table.concat({given.file, offset, x, y, w, h}, '|')
	if shown[id] == key then return end
	shown[id] = key
	mp.command_native_async({'overlay-add', id, x, y, given.file, given.from + offset * 4, 'bgra', sw, sh, sw * 4, w, h}, function(ok)
		if not ok and shown[id] == key then shown[id] = nil end
	end)
end

-- Both in pixels. False where they have to be drawn. They have no strength of their own: once
-- the page is mostly there, like its pictures.
---@param fade number
---@return boolean
function lines.frame(ax, ay, bx, by, fade)
	if not drawing then return false end
	if fade <= 0.6 then return true end
	local t, r, reach = given.line, given.corner, given.reach
	put(ax + r, ay, bx - ax - 2 * r, t, 0, reach, t)
	put(ax + r, by - t, bx - ax - 2 * r, t, 0, reach, t)
	put(ax, ay + r, t, by - ay - 2 * r, 0, t, reach)
	put(bx - t, ay + r, t, by - ay - 2 * r, 0, t, reach)
	local corners = 2 * reach * t
	for i = 0, 3 do put(i % 2 == 0 and ax or bx - r, i < 2 and ay or by - r, r, r, corners + i * r * r, r, r) end
	return true
end
---@return boolean
function lines.rule(x, y, w, fade)
	if not drawing then return false end
	if fade <= 0.6 then return true end
	put(x, y, w, given.line, given.reach * given.line, given.reach, given.line)
	return true
end

local function away(id)
	shown[id] = nil
	-- Not at once: one that is being put there has gone the same way.
	mp.command_native_async({'overlay-remove', id}, function() end)
end
function lines.finish()
	for i = count + 1, #IDS do if shown[IDS[i]] then away(IDS[i]) end end
	drawing = false
end
function lines.clear()
	for id in pairs(shown) do away(id) end
	drawing = false
end

return lines

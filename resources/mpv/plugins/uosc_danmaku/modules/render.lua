-- modified from https://github.com/rkscv/danmaku/blob/main/danmaku.lua
local msg = require('mp.msg')
local utils = require("mp.utils")
local unpack = unpack or table.unpack

local osd_width, osd_height, pause = 0, 0, true
local time_pos_observer_active = false
local shown = false
local buffering, seeking = false, false
local anchor_pos, anchor_time
local speed, speed_correction = 1, 1
local clock_correction = 1
local render_timer, frame_timer
local frame_interval, next_frame_time = 1 / 120, nil
local frame_locked, frame_pos = false, nil
local owned_sync
local overlay_low = mp.create_osd_overlay('ass-events')
local overlay_high = mp.create_osd_overlay('ass-events')
-- Diagnostics only: with mpv's --dump-stats, each comment position is logged
-- on the same clock as the frames mpv queues, so pacing can be checked.
local trace_pacing = (mp.get_property('options/dump-stats') or '') ~= ''

-- The player chose audio pacing itself: for RIFE, or because this display's
-- refreshes cannot be counted (display-vdrop counts the same refreshes).
local function native_audio_clock()
    return mp.get_property_bool('user-data/tigerest/rife-clock-owned', false)
        or mp.get_property_bool('user-data/tigerest/display-sync-fallback', false)
end

local function update_presentation()
    if native_audio_clock() then
        -- The native side selects stable audio pacing and restores the
        -- user's preference. Never compete with that owner.
        owned_sync = nil
        return
    end
    local mode = mp.get_property('video-sync')
    if shown and ENABLED and COMMENTS ~= nil and #COMMENTS > 0 then
        if mode == 'audio' then
            -- mpv's ordinary audio path coalesces OSD into video frames.
            -- display-vdrop keeps audio unresampled while presenting repeats
            -- at display cadence, so comments can move between video frames.
            if mp.set_property('video-sync', 'display-vdrop') then owned_sync = 'audio' end
        elseif mode ~= 'display-vdrop' then
            owned_sync = nil -- a newer manual clock choice belongs to the user
        end
    elseif owned_sync then
        local previous = owned_sync
        owned_sync = nil
        if mode == 'display-vdrop' then mp.set_property('video-sync', previous) end
    end
end

-- Tigerest: a page of the player interface gives the picture a place of its own, and the
-- comments go with it. `user-data/tigerest/stage/rect` says where the window they are laid out
-- for would lie now (l, t and the size s, in parts of the window) and where they end (clip).
-- The overlay is made larger instead of the text smaller: size, outline and spacing all follow.
local stage = {l = 0, t = 0, s = 1, ox = 0, oy = 0, clip = ''}

local function place_stage(width, height)
    if stage.s == 1 then
        stage.ox, stage.oy, stage.clip = 0, 0, ''
        return width, height
    end
    local w, h = width / stage.s, height / stage.s
    local edge = stage.edge
    stage.ox, stage.oy = stage.l * w, stage.t * h
    stage.clip = edge and string.format('\\clip(%.1f,%.1f,%.1f,%.1f)', edge[1] * w, edge[2] * h, edge[3] * w, edge[4] * h) or ''
    return w, h
end

-- A fixed comment carries its place in its text.
local function placed(text)
    if stage.s == 1 then return text end
    return (text:gsub('\\pos%((%-?[%d.]+), *(%-?[%d.]+)%)', function(x, y)
        return string.format('\\pos(%.1f,%.1f)', x + stage.ox, y + stage.oy)
    end))
end

-- What a comment says stays the same while it crosses the screen: worked out once, not at
-- every refresh.
local function prepared(event)
    if event.prepared_from ~= event.text then
        local text = event.text
        if event.move then text = text:gsub("\\move%(.-%)", "") end
        text = text:gsub("&#%d+;", "")
        event.prepared = text:gsub("\\fs(%d+)", function(size)
            return string.format("\\fs%d", math.floor((tonumber(size) or 0) * 1.5))
        end)
        event.prepared_from = event.text
    end
    return event.prepared
end

local function realtime_position_text(event, pos, displayarea)
    if not event.move then
        local _, current_y = unpack(event.pos)
        if not current_y or tonumber(current_y) > displayarea then return end
        if event.style ~= "SP" and event.style ~= "MSG" then
            return "{\\an8}" .. placed(prepared(event))
        else
            return "{\\an7}" .. placed(prepared(event))
        end
    end

    local x1, y1, x2, y2 = unpack(event.move)
    -- 计算移动的时间范围
    local duration = event.end_time - event.start_time  --mean: options.scrolltime
    local progress = (pos - event.start_time) / duration  -- 移动进度 [0, 1]

    -- 计算当前坐标
    local current_x = tonumber(x1 + (x2 - x1) * progress)
    local current_y = tonumber(y1 + (y2 - y1) * progress)

    if current_y > displayarea then return end
    local clean_text = prepared(event)
    if event.style ~= "SP" and event.style ~= "MSG" then
        return string.format("{\\pos(%.1f,%.1f)\\an8}%s", current_x + stage.ox, current_y + stage.oy, clean_text)
    else
        return string.format("{\\pos(%.1f,%.1f)\\an7}%s", current_x + stage.ox, current_y + stage.oy, clean_text)
    end
end

-- Comments at the top and bottom stand still, and mostly there are none: mpv lays all of its
-- overlays out again whenever one of them changes.
local on_screen = {} -- not kept in the overlay: mpv is sent every field of it
local function present(overlay, res_x, res_y, z, data)
    if on_screen[overlay] == data and overlay.res_x == res_x and overlay.res_y == res_y then return end
    overlay.res_x, overlay.res_y, overlay.z, overlay.data = res_x, res_y, z, data
    on_screen[overlay] = data
    overlay:update()
end

local function clear()
    overlay_low:remove()
    overlay_high:remove()
    on_screen = {}
end

function render(pos_arg)
    if COMMENTS == nil then return end

    local pos, err
    if pos_arg == nil then
        pos, err = mp.get_property_number('time-pos')
        if err ~= nil then
            return msg.error(err)
        end
    else
        pos = pos_arg
    end

    if not pos then
        clear()
        return
    end

    local fontname = options.fontname
    local fontsize = options.fontsize
    local opacity = tonumber(options.opacity)
    local alpha = string.format("%02X", (1 - (opacity or 0)) * 255)

    local width, height = 1920, 1080
    local ratio = osd_width / osd_height
    if width / height < ratio then
        height = width / ratio
        fontsize = options.fontsize - ratio * 2
    end

    local res_x, res_y = place_stage(width, height)
    local ass_events_low = {}
    local ass_events_high = {}
    local max_display = math.max(options.scrolltime, options.fixtime)
    local window_start = pos - max_display

    -- 跳过已结束的弹幕
    local lo = binary_search(COMMENTS, window_start, function(item) return item.start_time end)

    local ass_prefix = string.format("{\\rDefault\\fn%s\\fs%d\\c&HFFFFFF&\\alpha&H%s\\bord%s\\shad%s\\b%s\\q2%s}",
        fontname, fontsize, alpha, options.outline, options.shadow, options.bold and "1" or "0", stage.clip)

    for i = lo, #COMMENTS do
        local event = COMMENTS[i]
        if not event then break end

        if event.start_time > pos then break end  -- 后续弹幕提前退出
        if event.end_time >= pos then
            -- The bottom fifth of the picture stays clear for subtitles.
            local text = realtime_position_text(event, pos, height * math.min(options.displayarea, 0.8))
            -- 构建 ASS 字符串
            local ass_text = text and (ass_prefix .. text)
            if ass_text then
                if event.layer == nil or tonumber(event.layer) == 0 then
                    table.insert(ass_events_low, ass_text)
                else
                    table.insert(ass_events_high, ass_text)
                end
            end
        end
    end

    -- 写入低层（滚动）和高层（顶/底）overlay，并设置 z 值以控制堆叠
    present(overlay_low, res_x, res_y, 0, table.concat(ass_events_low, '\n'))
    present(overlay_high, res_x, res_y, 1, table.concat(ass_events_high, '\n'))
    if trace_pacing then msg.log('stats', string.format('value %.6f danmaku-pos', pos)) end
end

local function clock_position(now)
    if not anchor_pos then return nil end
    local elapsed = math.min(math.max(now - anchor_time, 0), 0.25)
    return anchor_pos + elapsed * speed * speed_correction * clock_correction
end

local function time_pos_callback(_, time_pos)
    local now = mp.get_time()
    local predicted = clock_position(now)
    if time_pos and predicted and not pause and not buffering and not seeking
        and math.abs(time_pos - predicted) < 0.25 then
        -- Slew small timing errors instead of snapping to quantized/delayed
        -- video timestamps, which can otherwise move scrolling text backwards.
        clock_correction = math.max(0.9, math.min(1.1, 1 + (time_pos - predicted) * 2))
        anchor_pos = predicted
    else
        anchor_pos, clock_correction = time_pos, 1
    end
    anchor_time = now
    if time_pos then
        if pause or buffering or seeking then
            render(time_pos)
        elseif frame_locked and shown and ENABLED and COMMENTS ~= nil then
            -- mpv has just queued this frame while the VO draws the previous
            -- one with its OSD. Half a frame later is clear of both captures.
            frame_pos = time_pos
            frame_timer:kill()
            frame_timer.timeout = frame_interval / 2
            frame_timer:resume()
        end
    else
        clear()
    end
end

local function reset_clock()
    anchor_pos = mp.get_property_number('time-pos')
    anchor_time = mp.get_time()
    clock_correction = 1
end

local function animate()
    if not shown or not ENABLED or COMMENTS == nil then return end
    if anchor_pos then
        -- Extrapolate only between player timestamps, with a stall bound so a
        -- delayed cache/seek notification cannot let comments drift away.
        render(clock_position(mp.get_time()))
    end
    -- Anchor deadlines to the refresh cadence instead of the previous wakeup.
    -- A periodic timer adds every scheduler delay to the following frame.
    local now = mp.get_time()
    next_frame_time = (next_frame_time or now) + frame_interval
    if next_frame_time <= now then
        -- Skip missed deadlines after a stall; never spin to catch up.
        next_frame_time = next_frame_time +
            (math.floor((now - next_frame_time) / frame_interval) + 1) * frame_interval
    end
    render_timer.timeout = math.max(0.001, next_frame_time - now)
    render_timer:resume()
end

render_timer = mp.add_timeout(frame_interval, animate, true)
frame_timer = mp.add_timeout(frame_interval / 2, function()
    if shown and ENABLED and COMMENTS ~= nil and frame_pos then render(frame_pos) end
end, true)

local function restart_timer()
    next_frame_time = mp.get_time() + frame_interval
    render_timer.timeout = frame_interval
    render_timer:resume()
end

local function update_animation()
    render_timer:kill()
    frame_timer:kill()
    reset_clock()
    if shown and ENABLED and COMMENTS ~= nil and not pause and not buffering and not seeking
        and not frame_locked then
        restart_timer()
    end
end

local function update_frame_lock()
    -- Audio-clock presentation draws the OSD only with each new video frame.
    -- A free-running timer beats against that clock (60 vs 59.94 Hz), so a
    -- comment would stall or jump a step every few seconds. Render once per
    -- queued frame instead, at that frame's own timestamp.
    local locked = mp.get_property('video-sync') == 'audio'
    if locked == frame_locked then return end
    frame_locked = locked
    update_animation()
end

local function update_display_fps()
    local fps = mp.get_property_number('display-fps')
    -- Estimated refresh may be stale in audio mode; use the physical display
    -- report, falling back to 120 only when the display reports no usable rate.
    if not fps or fps <= 0 or fps ~= fps or fps == math.huge then fps = 120 end
    if native_audio_clock() and mp.get_property('video-sync') == 'audio' then
        -- Audio-clock presentation consumes OSD with video frames. Avoid
        -- building 240 overlays per second for a 60 fps RIFE video.
        local video_fps = mp.get_property_number('estimated-vf-fps', 60)
        if not video_fps or video_fps ~= video_fps or video_fps == math.huge then video_fps = 60 end
        fps = math.min(fps, math.max(60, video_fps))
    end
    local interval = 1 / fps
    if math.abs(interval - frame_interval) < 0.0001 then return end
    local running = render_timer:is_enabled()
    render_timer:kill()
    frame_interval = interval
    if running then restart_timer() end
end

local function start_time_observer()
    if not time_pos_observer_active then
        mp.observe_property('time-pos', 'number', time_pos_callback)
        time_pos_observer_active = true
    end
end

local function stop_time_observer()
    if time_pos_observer_active then
        mp.unobserve_property(time_pos_callback)
        time_pos_observer_active = false
    end
end

function render_danmaku(from_menu, no_osd)
    if ENABLED and (from_menu or get_danmaku_visibility()) then
        if not no_osd then
            show_loaded(true)
        end
        toggle_danmaku_switch("on")
        show_danmaku_func()
    else
        show_message("")
        hide_danmaku_func()
    end
end

local function filter_state(label, name)
    local filters = mp.get_property_native("vf")
    for _, filter in pairs(filters) do
        if filter.label == label or filter.name == name
        or filter.params[name] ~= nil then
            return true
        end
    end
    return false
end

function show_danmaku_func()
    shown = true
    update_presentation()
    mp.set_property_bool(HAS_DANMAKU, true)
    set_danmaku_visibility(true)
    render()
    start_time_observer()
    update_animation()
    if options.vf_fps then
        local display_fps = mp.get_property_number('display-fps')
        local video_fps = mp.get_property_number('estimated-vf-fps')
        if (display_fps and display_fps < 58) or (video_fps and video_fps > 58) then
            return
        end
        if not filter_state("danmaku", "fps") then
            mp.commandv("vf", "append", string.format("@danmaku:fps=fps=%s", options.fps))
        end
    end
end

function hide_danmaku_func()
    shown = false
    update_presentation()
    render_timer:kill()
    frame_timer:kill()
    anchor_pos = nil
    stop_time_observer()
    mp.set_property_bool(HAS_DANMAKU, false)
    set_danmaku_visibility(false)
    clear()
    if filter_state("danmaku") then
        mp.commandv("vf", "remove", "@danmaku")
    end
end

local message_overlay = mp.create_osd_overlay('ass-events')
local message_text -- while one is on show
local message_timer = mp.add_timeout(3, function()
    message_text = nil
    message_overlay:remove()
end, true)

-- libass breaks lines at the edge of the window only. `room` is the width in heights of a line.
local function broken(text, room)
    local lines = {}
    for line in (text .. '\\N'):gmatch('(.-)\\N') do
        local out, used = '', 0
        for char in line:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            local wide = #char > 2 and 0.78 or 0.5
            if used + wide > room then out, used = out .. '\\N', 0 end
            out, used = out .. char, used + wide
        end
        lines[#lines + 1] = out
    end
    return table.concat(lines, '\\N')
end

-- A place in the window, taken into the picture: near an edge it keeps its distance, times `size`.
local function inside(at, whole, from, to, size)
    if at < whole / 4 then return math.floor(from * whole + at * size) end
    if at > whole * 3 / 4 then return math.floor(to * whole - (whole - at) * size) end
    return math.floor(from * whole + at * (to - from))
end

-- With a page open the notice stands in the small picture where it stands in the window otherwise:
-- the page's title is in that corner. It is smaller with the picture, but has to be read.
local function put_message()
    local width, height = 1920, 1080
    local ratio = osd_width / osd_height
    if width / height < ratio then
        height = width / ratio
    end
    local x, y, text, style = options.message_x, options.message_y, message_text, ''
    local edge = stage.s < 1 and stage.edge
    if edge then
        local smaller = math.max(stage.s, 0.5)
        local size = smaller * mp.get_property_number('osd-font-size', 30) * height / 720
        x, y = inside(x, width, edge[1], edge[3], smaller), inside(y, height, edge[2], edge[4], smaller)
        text = broken(text, width * (edge[3] - edge[1]) * 0.94 / size)
        style = string.format('\\fs%.1f\\clip(%.1f,%.1f,%.1f,%.1f)', size, edge[1] * width, edge[2] * height, edge[3] * width, edge[4] * height)
    end
    local message = string.format("{\\fn%s\\an%d\\pos(%d,%d)%s}%s", options.fontname, options.message_anlignment, x, y, style, text)
    message_overlay.res_x = width
    message_overlay.res_y = height
    message_overlay.data = message
    message_overlay:update()
end

function show_message(text, time)
    message_timer.timeout = time or 3
    message_timer:kill()
    message_overlay:remove()
    message_text = text
    put_message()
    message_timer:resume()
end

mp.observe_property('user-data/tigerest/stage/rect', 'native', function(_, rect)
    if type(rect) ~= 'table' or type(rect.s) ~= 'number' or rect.s <= 0 then rect = {l = 0, t = 0, s = 1} end
    if rect.s == stage.s and rect.l == stage.l and rect.t == stage.t then return end
    stage.l, stage.t, stage.s, stage.edge = tonumber(rect.l) or 0, tonumber(rect.t) or 0, rect.s, rect.clip
    if ENABLED and COMMENTS ~= nil and shown and osd_height > 0 then render() end
    if message_text then put_message() end
end)
mp.observe_property('osd-width', 'number', function(_, value) osd_width = value or osd_width end)
mp.observe_property('osd-height', 'number', function(_, value) osd_height = value or osd_height end)
mp.observe_property('pause', 'bool', function(_, value)
    if value ~= nil then
        pause = value
    end
    update_animation()
    if shown and COMMENTS ~= nil then render() end
end)

mp.observe_property('display-fps', 'number', update_display_fps)
local function update_presentation_clock()
    update_presentation()
    update_display_fps()
    update_frame_lock()
end
mp.observe_property('video-sync', 'string', update_presentation_clock)
mp.observe_property('user-data/tigerest/rife-clock-owned', 'bool', update_presentation_clock)
mp.observe_property('user-data/tigerest/display-sync-fallback', 'bool', update_presentation_clock)
mp.observe_property('estimated-vf-fps', 'number', update_display_fps)
mp.observe_property('speed', 'number', function(_, value)
    speed = value or 1
    update_animation()
end)
mp.observe_property('video-speed-correction', 'number', function(_, value)
    speed_correction = value or 1
end)
mp.observe_property('paused-for-cache', 'bool', function(_, value)
    buffering = value or false
    update_animation()
end)
mp.observe_property('seeking', 'bool', function(_, value)
    seeking = value or false
    update_animation()
end)

mp.register_event('playback-restart', function(event)
    if event.error then
        return msg.error(event.error)
    end
    if shown and ENABLED and COMMENTS ~= nil then
        update_animation()
        render()
    end
end)

mp.add_hook("on_unload", 50, function()
    shown = false
    update_presentation()
    render_timer:kill()
    frame_timer:kill()
    anchor_pos = nil
    mp.set_property_bool(HAS_DANMAKU, false)
    COMMENTS, DELAY = nil, 0
    stop_time_observer()
    clear()
    mp.set_property_native(DELAY_PROPERTY, 0)
    if filter_state("danmaku") then
        mp.commandv("vf", "remove", "@danmaku")
    end

    local files_to_remove = {
        file1 = utils.join_path(DANMAKU_PATH, "temp-" .. PID .. ".mp4"),
    }

    if options.save_danmaku then
        save_danmaku(true)
    end

    for _, file in pairs(files_to_remove) do
        if file_exists(file) then
            os.remove(file)
        end
    end

    DANMAKU = {sources = {}, count = 1}
    mp.set_property_native(DANMAKU_COUNT, 0)
end)

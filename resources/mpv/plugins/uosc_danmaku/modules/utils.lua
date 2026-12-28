local utils = require("mp.utils")
local unpack = unpack or table.unpack

-- from http://lua-users.org/wiki/LuaUnicode
local UTF8_PATTERN = '[%z\1-\127\194-\244][\128-\191]*'

-- return a substring based on utf8 characters
-- like string.sub, but negative index is not supported
function utf8_sub(s, i, j)
    if i > j then
        return s
    end
    local t, idx = {}, 1
    for char in s:gmatch(UTF8_PATTERN) do
        if idx >= i and idx <= j then
            t[#t + 1] = char
        end
        idx = idx + 1
    end
    return table.concat(t)
end

function utf8_len(s)
    local count = 0
    for _ in s:gmatch(UTF8_PATTERN) do
        count = count + 1
    end
    return count
end

function utf8_iter(s)
    local iter = s:gmatch(UTF8_PATTERN)
    return function()
        return iter()
    end
end

function utf8_to_table(s)
    local t = {}
    for ch in utf8_iter(s) do
        t[#t + 1] = ch
    end
    return t
end

-- abbreviate string if it's too long
function abbr_str(str, length)
    if not str or str == '' then return '' end
    local str_clip = utf8_sub(str, 1, length)
    if str ~= str_clip then
        return str_clip .. '...'
    end
    return str
end

function get_str_width(text, font_size)
    local width = 0
    for i = 1, #text do
        local byte = string.byte(text, i)
        if byte > 127 then
            width = width + 2
        else
            width = width + 1
        end
    end

    local unicode_width = 0
    local i = 1
    while i <= #text do
        local byte = string.byte(text, i)
        local char_len
        if byte < 128 then char_len = 1; unicode_width = unicode_width + 1
        elseif byte >= 192 and byte < 224 then char_len = 2; unicode_width = unicode_width + 2
        elseif byte >= 224 and byte < 240 then char_len = 3; unicode_width = unicode_width + 2
        elseif byte >= 240 and byte < 248 then char_len = 4; unicode_width = unicode_width + 2
        else char_len = 1; unicode_width = unicode_width + 1
        end
        i = i + char_len
    end
    return unicode_width * (font_size / 2)
end

function unicode_to_utf8(unicode)
    if unicode < 0x80 then
        return string.char(unicode)
    else
        local byte_count
        if unicode < 0x800 then
            byte_count = 2
        elseif unicode < 0x10000 then
            byte_count = 3
        elseif unicode < 0x110000 then
            byte_count = 4
        else
            return
        end

        local res = {}
        local shift = 2 ^ 6
        local after_shift = unicode
        for _ = byte_count, 2, -1 do
            local before_shift = after_shift
            after_shift = math.floor(before_shift / shift)
            table.insert(res, 1, before_shift - after_shift * shift + 0x80)
        end
        shift = 2 ^ (8 - byte_count)
        table.insert(res, 1, after_shift + math.floor(0xFF / shift) * shift)
        ---@diagnostic disable-next-line: deprecated
        return string.char(unpack(res))
    end
end

function jaro(s1, s2)
    local match_window = math.floor(math.max(#s1, #s2) / 2.0) - 1
    local matches1 = {}
    local matches2 = {}

    local m = 0;
    local t = 0;

    for i = 0, #s1, 1 do
        local start = math.max(0, i - match_window)
        local final = math.min(i + match_window + 1, #s2)

        for k = start, final, 1 do
            if not (matches2[k] or s1[i] ~= s2[k]) then
                matches1[i] = true
                matches2[k] = true
                m = m + 1
                break
            end
        end
    end

    if m == 0 then
        return 0.0
    end

    local k = 0
    for i = 0, #s1, 1 do
        if matches1[i] then
            while not matches2[k] do
                k = k + 1
            end

            if s1[i] ~= s2[k] then
                t = t + 1
            end

            k = k + 1
        end
    end

    t = t / 2.0

    return (m / #s1 + m / #s2 + (m - t) / m) / 3.0
end

function jaro_winkler(s1, s2)
    if #s1 + #s2 == 0 then
        return 0.0
    end

    if s1 == s2 then
        return 1.0
    end

    s1 = utf8_to_table(s1)
    s2 = utf8_to_table(s2)

    local d = jaro(s1, s2)
    local p = 0.1
    local l = 0;
    while (s1[l] == s2[l] and l < 4) do
        l = l + 1
    end

    return d + l * p * (1 - d)
end

-- 从时间字符串转换为秒数
function time_to_seconds(time_str)
    local h, m, s = time_str:match("(%d+):(%d+):([%d%.]+)")
    return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
end

-- 从秒数转换为时间字符串
function seconds_to_time(seconds)
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = math.floor(seconds % 60)
    local centiseconds = math.floor((seconds - math.floor(seconds)) * 100)
    return string.format("%d:%02d:%02d.%02d", hours, minutes, secs, centiseconds)
end

function is_chinese(str)
    return string.match(str, "[\228-\233][\128-\191]") ~= nil
end

function is_protocol(path)
    return type(path) == 'string' and (path:find('^%a[%w.+-]-://') ~= nil or path:find('^%a[%w.+-]-:%?') ~= nil)
end

-- 用户输入、粘贴或拖进来的来源。资源管理器的「复制文件地址」带引号；浏览器地址栏里的本地文件是 file:// 网址，
-- 换成路径，不能当成网址发给弹幕服务。
function source_address(text)
    local function trim(value) return (value:gsub("^%s*(.-)%s*$", "%1")) end
    text = trim(text or "")
    text = trim(text:match('^"(.*)"$') or text:match("^'(.*)'$") or text:match("^“(.*)”$") or text)
    local file = text:match("^[Ff][Ii][Ll][Ee]:(//.*)$")
    if file then
        file = file:gsub("%%(%x%x)", hex_to_char)
        -- file:///C:/a.xml、file:///home/a.xml、file://server/share/a.xml
        text = file:match("^///(%a:.*)$") or file:match("^//(/.*)$") or file
    end
    return text
end

-- 来源在列表和历史里的名字：网址照原样，文件用完整路径，同一个文件的两种写法（C:/ 和 C:\）才不会算成两个。
function source_key(text)
    text = source_address(text)
    if text == "" or is_protocol(text) then return text end
    -- mpv 会把 //server/share 收成一个斜杠开头，反斜杠的写法不会。
    if PLATFORM == "windows" and text:find("^//") then text = text:gsub("/", "\\") end
    return normalize(text)
end

function sanitize_filename(name)
    if not name or name == "" then
        return "danmaku"
    end
    name = name:gsub('[/\\:*?"<>|]', "_")
               :gsub('^%s*(.-)%s*$', '%1')
    if name == "" then
        return "danmaku"
    end
    return name
end

function hex_to_bin(hexstr)
    return (hexstr:gsub('..', function (cc)
        return string.char(tonumber(cc, 16))
    end))
end

function hex_to_char(x)
    return string.char(tonumber(x, 16))
end

function hex_to_int_color(hex_color)
    -- 移除颜色代码中的'#'字符
    hex_color = hex_color:sub(2)  -- 只保留颜色代码部分
    if not hex_color:match("^%x%x%x%x%x%x$") then
        return 16777215
    end

    -- 提取R, G, B的十六进制值并转为整数
    local r = tonumber(hex_color:sub(1, 2), 16)
    local g = tonumber(hex_color:sub(3, 4), 16)
    local b = tonumber(hex_color:sub(5, 6), 16)

    -- 计算32位整数值
    local color_int = (r * 256 * 256) + (g * 256) + b

    return color_int
end

function color_dist(c1, c2)
    local r1 = math.floor(c1 / 65536) % 256
    local g1 = math.floor(c1 / 256) % 256
    local b1 = c1 % 256
    local r2 = math.floor(c2 / 65536) % 256
    local g2 = math.floor(c2 / 256) % 256
    local b2 = c2 % 256
    return math.sqrt((r1-r2)^2 + (g1-g2)^2 + (b1-b2)^2)
end

-- url编码转换
function url_encode(str)
    -- 将非安全字符转换为百分号编码
    if str then
        str = str:gsub("([^%w%-%.%_%~])", function(c)
            return string.format("%%%02X", string.byte(c))
        end)
    end
    return str
end

-- url解码转换
function url_decode(str)
    if str ~= nil then
        str = str:gsub('^%a[%a%d-_]+://', '')
              :gsub('^%a[%a%d-_]+:\\?', '')
              :gsub('%%(%x%x)', hex_to_char)
        if str:find('://localhost:?') then
            str = str:gsub('^.*/', '')
        end
        str = str:gsub('%?.+', '')
              :gsub('%+', ' ')
        return str
    end
end

-- Utility function to split a string by a delimiter
function split(str, delim)
    local result = {}
    for match in (str .. delim):gmatch("(.-)" .. delim) do
        table.insert(result, match)
    end
    return result
end

function table_to_zero_indexed(tbl)
    for i = #tbl, 1, -1 do
        tbl[i - 1] = tbl[i]
    end
    tbl[#tbl] = nil
    return tbl
end

function itable_index_of(itable, value)
    for index = 1, #itable do
        if itable[index] == value then
            return index
        end
    end
end

function is_nested_table(t)
    if type(t) ~= "table" then
        return false
    end
    for _, v in pairs(t) do
        if type(v) == "table" then
            return true
        end
    end
    return false
end

function shallow_copy(original)
    if type(original) ~= "table" then
        return original
    end
    local copy = {}
    for k, v in pairs(original) do
        copy[k] = v
    end
    return copy
end

function deep_copy(obj, seen)
    if type(obj) ~= "table" then
        return obj
    end
    if seen and seen[obj] then
        return seen[obj]
    end
    local s = seen or {}
    local copy = {}
    s[obj] = copy
    for k, v in pairs(obj) do
        copy[deep_copy(k, s)] = deep_copy(v, s)
    end
    setmetatable(copy, getmetatable(obj))
    return copy
end

function remove_query(url)
    local qpos = string.find(url, "?", 1, true)
    if qpos then
        return string.sub(url, 1, qpos - 1)
    else
        return url
    end
end

function file_exists(path)
    if path then
        local meta = utils.file_info(path)
        return meta and meta.is_file
    end
    return false
end

function binary_search(tbl, target, key)
    if not tbl or #tbl == 0 then return 1 end
    key = key or function(x) return x end
    local lo, hi = 1, #tbl
    local res = #tbl + 1
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local v = tbl[mid]
        local val = key(v)
        if val >= target then
            res = mid
            hi = mid - 1
        else
            lo = mid + 1
        end
    end
    return res
end

function new_min_heap()
    local h = {}
    local function swap(i, j)
        h[i], h[j] = h[j], h[i]
    end
    local function up(i)
        while i > 1 do
            local p = math.floor(i/2)
            if h[p].time <= h[i].time then break end
            swap(p, i)
            i = p
        end
    end
    local function down(i)
        local n = #h
        while true do
            local l = i * 2
            local r = l + 1
            local smallest = i
            if l <= n and h[l].time < h[smallest].time then smallest = l end
            if r <= n and h[r].time < h[smallest].time then smallest = r end
            if smallest == i then break end
            swap(i, smallest)
            i = smallest
        end
    end
    local function push(node)
        h[#h + 1] = node
        up(#h)
    end
    local function pop()
        if #h == 0 then return nil end
        local root = h[1]
        if #h == 1 then h[1] = nil; return root end
        h[1] = h[#h]
        h[#h] = nil
        down(1)
        return root
    end
    return { push = push, pop = pop, size = function() return #h end }
end

function is_writable(path)
    local file = io.open(path, "w")
    if file then
        file:close()
        os.remove(path)
        return true
    end
    return false
end

function contains_any(tab, val)
    for _, element in pairs(tab) do
        if string.find(val, element) then
            return true
        end
    end
    return false
end

-- Our service: plain HTTP inside the NAS network, HTTPS from anywhere else.
TIGEREST_LOCAL_API = 'http://192.168.5.150:18443'
TIGEREST_REMOTE_API = 'https://nas.tigerest.top:18446'

-- Follow the initial Emby connection for managed endpoints. Old configuration
-- and history name retired addresses (the public service was HTTP 18443);
-- they are rewritten, never contacted. Explicit third-party providers remain untouched.
function resolve_api_server(server)
    if not server then return nil end
    local normalized = server:gsub('/+$', '')
    if normalized == 'https://danmaku-api.152468.xyz' or normalized == 'http://nas.tigerest.top:18443'
        or normalized == TIGEREST_LOCAL_API or normalized == TIGEREST_REMOTE_API then
        local active = mp.get_property_native('user-data/tigerest/danmaku/api-server', TIGEREST_REMOTE_API)
        return active == TIGEREST_LOCAL_API and TIGEREST_LOCAL_API or TIGEREST_REMOTE_API
    end
    return server
end

function resolve_managed_api_url(url)
    if not url then return nil end
    local origin, path = url:match('^(https?://[^/]+)(/.*)$')
    if origin then return resolve_api_server(origin) .. path end
    return resolve_api_server(url)
end

-- Our own service records which client asked (the player publishes the
-- headers); other providers receive nothing.
function managed_client_headers(url)
    local origin = url and url:match('^(https?://[^/]+)')
    if origin ~= TIGEREST_REMOTE_API and origin ~= TIGEREST_LOCAL_API then return {} end
    local headers, result = mp.get_property_native('user-data/tigerest/danmaku/client-headers'), {}
    if type(headers) ~= 'table' then return result end
    for name, value in pairs(headers) do
        if type(name) == 'string' and name:match('^X%-Tigerest%-Client%-%a+$')
            and type(value) == 'string' and value:match('^[ -~]+$') then
            result[#result + 1] = name .. ': ' .. value
        end
    end
    table.sort(result)
    return result
end

-- Who has signed in to the comments goes with the requests to our own service, whose call records name the user; other
-- providers never hear of it. The player keeps the token in a private file and publishes that file's path alone, so no
-- property, command line or log ever holds it. A token that the service refused is not shown to it again.
local USER_FILE = '^@.*danmaku%-user%-%w+%.headers$'
local refused_user, user_rests_until = nil, 0
function managed_user_header(url)
    local origin = url and url:match('^(https?://[^/]+)')
    if origin ~= TIGEREST_REMOTE_API and origin ~= TIGEREST_LOCAL_API then return nil end
    local path = mp.get_property_native('user-data/tigerest/danmaku/user-auth-file')
    if type(path) ~= 'string' or path == refused_user or user_rests_until > mp.get_time() then return nil end
    local header = '@' .. path
    if not header:match(USER_FILE) then return nil end
    local file = io.open(path, 'rb')
    if not file then return nil end
    local contents = file:read(4200) or ''; file:close()
    if #contents >= 4200 or not contents:match('^X%-Tigerest%-User%-Token: [%w%-%._~%+/=]+\r?\n$') then return nil end
    return header
end

-- The same command for nobody in particular. Nil when it names no user.
function anonymous_command(args)
    local command, user = {}, nil
    for _, value in ipairs(args) do
        if type(value) == 'string' and value:match(USER_FILE) then
            user = value:sub(2)
            command[#command] = nil                -- its --header
        else command[#command + 1] = value end
    end
    if user then return command, user end
end

-- Danmaku are there for everybody: whatever is wrong with the user's session, the request is made once more without it.
-- code: of curl; 26: the file is gone, somebody has just signed out.
function user_was_refused(status, body, code)
    if code == 26 then return 'gone' end
    if type(body) ~= 'string' or #body > 65536 or (status and status ~= 401 and status ~= 503) then return nil end
    local name = body:match('"errorCode"%s*:%s*"(AUTH_%u+)"')
    if name == 'AUTH_INVALID' then return 'invalid' end
    if name == 'AUTH_UNAVAILABLE' then return 'unavailable' end
    return status == 401 and 'invalid' or nil
end

-- answered: the request without the user got something else than the refusal, so it was the user and not another credential.
function remember_refusal(reason, path, answered)
    if not answered then return end
    if reason == 'invalid' or reason == 'gone' then refused_user = path      -- a file that is gone does not come back under its name
    elseif reason == 'unavailable' then user_rests_until = mp.get_time() + 60 end
    mp.msg.warn('Danmaku: the comment session was not accepted (' .. reason .. '), asked again without it')
end

-- 将一个逗号分隔的 api_server 字符串解析为有序列表
function get_api_server_list(api_server_str, meta)
    local want_meta = meta or false
    local metas = {}
    if not api_server_str or api_server_str == "" then
        if want_meta then return metas end
        return {}
    end

    for part in string.gmatch(api_server_str, "[^,]+") do
        local s = part:gsub('^%s*(.-)%s*$', '%1')
        if s ~= '' then
            local u, n = s:match('^(.-)[|#](.*)$')
            local url = nil
            local note = nil
            if u then
                url = u:gsub('^%s*(.-)%s*$', '%1')
                note = n and n:gsub('^%s*(.-)%s*$', '%1') or nil
            else
                url = s:gsub('^%s*(.-)%s*$', '%1')
                note = nil
            end
            table.insert(metas, { url = resolve_api_server(url), note = note })
        end
    end

    if #metas == 0 and api_server_str ~= '' then
        table.insert(metas, { url = resolve_api_server(api_server_str), note = nil })
    end

    if want_meta then return metas end
    local urls = {}
    for _, m in ipairs(metas) do table.insert(urls, m.url) end
    return urls
end

-- 一项第三方弹幕接口：完整的 HTTP(S) 地址，可以带路径（部署时设的令牌），
-- 不能带账号、查询参数或空白。返回去掉末尾斜杠的地址，不合格时返回 nil。
local function third_party_api_url(text)
    local scheme, authority, path = text:match('^(%a+)://([^/?#%s\\]+)([^?#%s\\]*)$')
    if not scheme then return nil end
    scheme = scheme:lower()
    if scheme ~= 'http' and scheme ~= 'https' then return nil end
    local port = authority:match('^[%w%.%-_]+:?(%d*)$') or authority:match('^%[[%x:%.]+%]:?(%d*)$')
    if not port or (port ~= '' and (tonumber(port) < 1 or tonumber(port) > 65535)) then return nil end
    if authority:sub(-1) == ':' then return nil end
    return ((scheme .. '://' .. authority .. path):gsub('/+$', ''))
end

-- 「设置 → 弹幕样式 → 弹幕服务地址」：播放器每次开播发布用户填写的接口列表
-- （与 iPad 相同：逗号分隔、按顺序，地址后可用 | 或 # 加备注）。留空时用
-- 打包的默认值，也就是我们的服务；不合格的项不会被请求。
function api_server_setting()
    local custom = mp.get_property_native('user-data/tigerest/danmaku/custom-api-servers')
    if type(custom) ~= 'string' then return options.api_server end
    local entries = {}
    for part in custom:gmatch('[^,]+') do
        local address, note = part:match('^%s*([^|#]-)%s*([|#].-)%s*$')
        address = address or part:match('^%s*(.-)%s*$')
        local url = third_party_api_url(address)
        if url then entries[#entries + 1] = url .. (note or '') end
    end
    if #entries == 0 then return options.api_server end
    return table.concat(entries, ',')
end

--读history 和 写history
function read_file(file_path)
    local file = io.open(file_path, "r") -- 打开文件，"r"表示只读模式
    if not file then
        return nil
    end
    local content = file:read("*all") -- 读取文件所有内容
    file:close()                      -- 关闭文件
    return content
end

-- 应用额外的自定义标题替换规则
function title_replace(title)
    local title_replace = utils.parse_json(options.title_replace)
    if not title_replace then
        return title
    end
    for _, v in pairs(title_replace) do
        for _, indexrules in pairs(v['rules']) do
            for rule, override in pairs(indexrules) do
                title = title:gsub(rule, override)
                        :gsub("[_%.]", " ")
                        :gsub("^%s*(.-)%s*$", "%1")
                        :gsub("[@#%.%+%-%%&*_=,/~`]+$", "")
            end
        end
    end
    return title
end

function write_json_file(file_path, data)
    local file = io.open(file_path, "w")
    if not file then
        return
    end
    file:write(utils.format_json(data)) -- 将 Lua 表转换为 JSON 并写入
    file:close()
end

-- 拆分字符串中的字符和数字
local function split_by_numbers(filename)
    local parts = {}
    local pattern = "([^%d]*)(%d+)([^%d]*)"
    for pre, num, post in string.gmatch(filename, pattern) do
        table.insert(parts, {pre = pre, num = tonumber(num), post = post})
    end
    return parts
end

-- 识别匹配前后剧集并提取集数
local function get_series_episodes(fname1, fname2)
    local parts1 = split_by_numbers(fname1)
    local parts2 = split_by_numbers(fname2)
    local title1 = format_filename(fname1)
    local title2 = format_filename(fname2)
    if title1 and title2 then
        local media_title1, season1, episode1 = title1:match("^(.-)%s*[sS](%d+)[eE](%d+)")
        local media_title2, season2, episode2 = title2:match("^(.-)%s*[sS](%d+)[eE](%d+)")
        if season1 and season2 and season1 ~= season2 then
            return nil, nil
        end
    end

    local min_len = math.min(#parts1, #parts2)

    -- 逐个部分进行比较
    for i = 1, min_len do
        local part1 = parts1[i]
        local part2 = parts2[i]

        -- 比较数字前的字符是否相同
        if part1.pre ~= part2.pre then
            return nil, nil
        end

        -- 比较数字部分
        if part1.num ~= part2.num then
            return part1.num, part2.num
        end

        -- 比较数字后的字符是否相同
        if part1.post ~= part2.post then
            return nil, nil
        end
    end

    return nil, nil
end

-- 获取当前文件名所包含的集数
function get_episode_number(filename, fname)
    -- 尝试对比记录文件名来获取当前集数
    if fname then
        return get_series_episodes(fname, filename)
    end

    local thin_space = string.char(0xE2, 0x80, 0x89)
    filename = filename:gsub(thin_space, " ")

    local title = format_filename(filename)
    if title then
        local media_title, season, episode = title:match("^(.-)%s*[sS](%d+)[eE](%d+)")
        if season then
            return tonumber(episode)
        else
            local media_title, episode = title:match("^(.-)%s*[eE](%d+)")
            if episode then
                return tonumber(episode)
            end
        end
    end
    return nil
end

-- 规范化路径
function normalize(path)
    if normalize_path ~= nil then
        if normalize_path then
            path = mp.command_native({"normalize-path", path})
        else
            local directory = mp.get_property("working-directory", "")
            path = utils.join_path(directory, path:gsub('^%.[\\/]',''))
            if PLATFORM == "windows" then path = path:gsub("\\", "/") end
        end
        return path
    end

    normalize_path = false

    local commands = mp.get_property_native("command-list", {})
    for _, command in ipairs(commands) do
        if command.name == "normalize-path" then
            normalize_path = true
            break
        end
    end
    return normalize(path)
end

-- 获取父目录路径
function get_parent_directory(path)
    local dir = nil
    if path and not is_protocol(path) then
        path = normalize(path)
        dir = utils.split_path(path)
    end
    return dir
end

-- 获取播放文件标题信息
function parse_title()
    if mp.get_property_bool("user-data/tigerest/emby/valid", false) then
        local series_name = mp.get_property_native("user-data/tigerest/emby/series-name")
        local season_number = tonumber(mp.get_property_native("user-data/tigerest/emby/season-number"))
        local episode_number = tonumber(mp.get_property_native("user-data/tigerest/emby/episode-number"))
        if series_name and series_name ~= "" and episode_number and episode_number >= 0 then
            local season = season_number and season_number >= 0 and tostring(math.floor(season_number)) or nil
            return title_replace(series_name), season, tostring(math.floor(episode_number))
        end
    end

    local path = mp.get_property("path")
    local filename = mp.get_property("filename/no-ext")

    if not filename then
        return
    end
    local thin_space = string.char(0xE2, 0x80, 0x89)
    filename = filename:gsub(thin_space, " ")
    local media_title, season, episode = nil, nil, nil
    if path and not is_protocol(path) then
        local title = format_filename(filename)
        if title then
            media_title, season, episode = title:match("^(.-)%s*[sS](%d+)[eE](%d+)")
            if season then
                return title_replace(media_title), season, episode
            else
                media_title, episode = title:match("^(.-)%s*[eE](%d+)")
                if episode then
                    return title_replace(media_title), season, episode
                end
            end
            return title_replace(title)
        end

        local directory = get_parent_directory(path)
        local dir, title = utils.split_path(directory:sub(1, -2))
        if title:lower():match("^%s*seasons?%s*%d+%s*$") or title:lower():match("^%s*specials?%s*$") or title:match("^%s*SPs?%s*$")
        or title:match("^%s*O[VAD]+s?%s*$") or title:match("^%s*第.-[季部]+%s*$") then
            directory, title = utils.split_path(dir:sub(1, -2))
        end
        title = title
                :gsub(thin_space, " ")
                :gsub("%[.-%]", "")
                :gsub("^%s*%(%d+.?%d*.?%d*%)", "")
                :gsub("%(%d+.?%d*.?%d*%)%s*$", "")
                :gsub("[%._]", " ")
                :gsub("^%s*(.-)%s*$", "%1")
        return title_replace(title)
    end

    local title = mp.get_property("media-title")
    if title then
        title = title:gsub(thin_space, " ")
        local ftitle = url_decode(title)
        local name, class = ftitle:match("^(.-)%s*|%s*(.-)%s*$")
        if name then ftitle = name end
        local format_title = format_filename(ftitle)
        if format_title then
            media_title, season, episode = format_title:match("^(.-)%s*[sS](%d+)[eE](%d+)")
            if season then
                title = media_title
            else
                media_title, episode = format_title:match("^(.-)%s*[eE](%d+)")
                if episode then
                    season = 1
                    title = media_title
                else
                    title = format_title
                end
            end
        end
    end

    return title_replace(title), season, episode
end

local CHINESE_NUM_MAP = {
    ["零"] = 0, ["一"] = 1, ["二"] = 2, ["三"] = 3, ["四"] = 4,
    ["五"] = 5, ["六"] = 6, ["七"] = 7, ["八"] = 8, ["九"] = 9,
    ["十"] = 10, ["百"] = 100, ["千"] = 1000, ["万"] = 10000,
}

function chinese_to_number(cn)
    local total = 0
    local num = 0
    local unit = 1

    local chars = {}
    for uchar in cn:gmatch(UTF8_PATTERN) do
        table.insert(chars, 1, uchar)
    end

    for _, char in ipairs(chars) do
        local val = CHINESE_NUM_MAP[char]
        if val then
            if val >= 10 then
                if num == 0 then
                    num = 1
                end
                unit = val
            else
                total = total + val * unit
                unit = 1
                num = 0
            end
        end
    end

    if unit > 1 then
        total = total + num * unit
    end

    if total > 0 then
        return total
    else
        return num
    end
end

local CHINESE_NUM = {"零", "一", "二", "三", "四", "五", "六", "七", "八", "九"}
local CHINESE_UNIT = {"", "十", "百", "千"}
local CHINESE_BIG_UNIT = {"", "万", "亿"}

function number_to_chinese(num)
    if num == 0 then return "零" end

    local str = tostring(num)
    local len = #str
    local result = ""
    local zero_flag = false

    for i = 1, len do
        local digit = tonumber(str:sub(i, i))
        local pos = len - i + 1
        local small_unit_index = (pos - 1) % 4 + 1
        local small_unit = CHINESE_UNIT[small_unit_index]

        if digit == 0 then
            zero_flag = true
        else
            if zero_flag then
                result = result .. "零"
                zero_flag = false
            end
            if digit == 1 and small_unit_index == 2 and i == 1 then
                result = result .. small_unit
            else
                result = result .. CHINESE_NUM[digit + 1] .. small_unit
            end
        end

        if pos % 4 == 1 and pos > 1 then
            local big_unit_index = math.floor((pos - 1) / 4)
            result = result .. CHINESE_BIG_UNIT[big_unit_index + 1]
        end
    end

    result = result:gsub("零+$", "")

    return result
end

-- 内部的异步运行计数
local async_running_count = 0
local async_generation = 0
local async_commands = {}

function cancel_danmaku_async_requests()
    if cancel_danmaku_http_requests then cancel_danmaku_http_requests() end
    async_generation = async_generation + 1
    async_running_count = 0
    local previous = async_commands
    async_commands = {}
    for id in pairs(previous) do mp.abort_async_command(id) end
end
mp.add_hook("on_unload", 40, cancel_danmaku_async_requests)

function mark_async_start()
    async_running_count = async_running_count + 1
end

function mark_async_end()
    if async_running_count > 0 then
        async_running_count = async_running_count - 1
    end
end

function is_async_running()
    return async_running_count > 0
end

function should_initialize_enabled_stream(enabled, path, comments, async_running)
    return enabled
        and comments == nil
        and not async_running
        and is_protocol(path)
end

-- --compressed needs a decoder listed on the `curl -V` Features line. Returns
-- nil when there is no such line.
function curl_version_decodes(text)
    local features = type(text) == 'string' and text:match('\nFeatures:([^\r\n]*)')
    if not features then return nil end
    for name in features:gmatch('%S+') do
        name = name:lower()
        if name == 'libz' or name == 'brotli' or name == 'zstd' then return true end
    end
    return false
end

local curl_decodes
-- Some Windows inbox curl builds have no zlib and exit 2 on --compressed
-- before sending anything (issue #32). Ask such a curl for plain responses.
function curl_command(args)
    if type(args) ~= 'table' or args[1] ~= 'curl' then return args end
    if curl_decodes == nil then
        local result = mp.command_native({name = 'subprocess', args = {'curl', '-V'}, playback_only = false,
            capture_stdout = true, capture_stderr = true})
        -- Keep the flag when the features are unreadable; drop it only for a curl that lists none.
        curl_decodes = curl_version_decodes(result and result.stdout) ~= false
        if not curl_decodes then
            mp.msg.warn('curl cannot decode compressed responses; danmaku requests ask for plain ones')
        end
    end
    if curl_decodes then return args end
    local command = {}
    for _, value in ipairs(args) do
        if value ~= '--compressed' then command[#command + 1] = value end
    end
    return command
end

-- 异步执行命令
-- 同时返回 abort 函数，用于取消异步命令
function call_cmd_async(args, callback)
    local generation = async_generation
    args = curl_command(args)
    -- 标记异步开始
    mark_async_start()

    local abort_signal, start
    local refused, user
    start = function()
        abort_signal = mp.command_native_async({
            name = 'subprocess',
            capture_stderr = true,
            capture_stdout = true,
            playback_only = true,
            args = args,
        }, function(success, result, error)
            if generation ~= async_generation then return end
            async_commands[abort_signal] = nil
            if success and result and not refused then
                local anonymous, path = anonymous_command(args)
                local reason = anonymous and user_was_refused(nil, result.stdout, result.status)
                if reason then
                    refused, user, args = reason, path, anonymous
                    start()
                    return
                end
            elseif refused then
                remember_refusal(refused, user, success and result and result.status == 0 and not user_was_refused(nil, result.stdout))
            end
            -- 标记异步结束
            mark_async_end()

            if not success or not result or result.status ~= 0 then
                local exit_code = (result and result.status or 'unknown')
                local message = error or (
                    result and ((result.stdout or '') .. (result.stderr or ''))
                ) or ''
                callback('Calling failed. Exit code: ' .. exit_code .. ' Error: ' .. message, {})
                return
            end

            local json = result and type(result.stdout) == 'string' and result.stdout or ''
            -- Searches run without --include, so only the body shows an exhausted budget.
            if mapping_observe_response then mapping_observe_response(args[#args], json) end
            return callback(nil, json)
        end)
        async_commands[abort_signal] = true
    end
    start()

    return function()
        mp.abort_async_command(abort_signal)
    end
end

local function yield_once()
    local co = coroutine.running()
    local generation = async_generation
    mp.add_timeout(0, function()
        if generation == async_generation then coroutine.resume(co) end
    end)
    coroutine.yield()
end

local function make_safe_resume(co, timer_ref)
    local resumed = false
    local generation = async_generation

    return function(...)
        if resumed or generation ~= async_generation then return end
        resumed = true

        if timer_ref.timer then
            timer_ref.timer:kill()
            timer_ref.timer = nil
        end

        local ok, err = coroutine.resume(co, ...)
        if not ok then
            mp.msg.warn("resume failed: " .. tostring(err))
        end
    end
end

function await_call_cmd(args, timeout, on_start)
    local co = coroutine.running()

    local timer_ref = { timer = nil }
    local safe_resume = make_safe_resume(co, timer_ref)

    local abort_fn = call_cmd_async(args, function(err, out)
        safe_resume(err, out)
    end)

    if on_start and type(on_start) == 'function' then
        pcall(on_start, abort_fn)
    end

    if timeout and type(timeout) == 'number' and timeout > 0 then
        timer_ref.timer = mp.add_timeout(timeout, function()
            if abort_fn then pcall(abort_fn) end
            safe_resume("timeout", nil)
        end)
    end

    return coroutine.yield()
end

-- 并行请求调度器
-- servers: { "url1", "url2", ... }
-- build_args_fn(server) -> args
-- per_response_cb(server, err, stdout)
-- final_cb() 可选
-- opts: { concurrency=3, per_request_timeout=10 }
function parallel_requests(servers, build_args_fn, per_response_cb, final_cb, opts)
    local generation = async_generation
    if type(final_cb) == 'table' and opts == nil then
        opts = final_cb
        final_cb = nil
    end

    opts = opts or {}
    local concurrency = opts.concurrency or 3
    local timeout = opts.per_request_timeout or 10

    local in_flight_abort = {}
    local in_flight_count = 0
    local aborted = false
    local idx = 1
    local monitor = nil

    -- worker 协程
    local function worker()
        while true do
            if aborted then return end

            local i = idx
            if i > #servers then return end
            idx = idx + 1

            local server = servers[i]
            local args = build_args_fn(server)

            if not args then
                if not aborted then
                    pcall(per_response_cb, server, "no_args", nil)
                end

                yield_once()
            else
                local ok, err, out = pcall(function()
                    return await_call_cmd(args, timeout, function(ab)
                        in_flight_abort[i] = ab
                        in_flight_count = in_flight_count + 1
                    end)
                end)

                -- 请求结束
                if in_flight_abort[i] then
                    in_flight_abort[i] = nil
                    in_flight_count = in_flight_count - 1
                end

                if aborted then return end

                if not ok then
                    pcall(per_response_cb, server, tostring(err), nil)
                else
                    pcall(per_response_cb, server, err, out)
                end
            end
        end
    end

    -- 启动 worker
    local workers = {}
    for i = 1, math.min(concurrency, #servers) do
        local co = coroutine.create(worker)
        local ok, res = coroutine.resume(co)
        if not ok then
            mp.msg.warn("worker start failed: " .. tostring(res))
        end
        workers[#workers + 1] = co
    end

    -- monitor（完成检测）
    monitor = mp.add_periodic_timer(0.05, function()
        if aborted or generation ~= async_generation then
            monitor:kill()
            return
        end

        local all_assigned = (idx > #servers)
        local any_inflight = (in_flight_count > 0)

        if all_assigned and not any_inflight then
            monitor:kill()
            if final_cb then pcall(final_cb) end
        end
    end)

    -- 返回取消函数
    return function()
        if aborted then return end
        aborted = true

        for i, abort_fn in pairs(in_flight_abort) do
            if abort_fn then pcall(abort_fn) end
            in_flight_abort[i] = nil
        end

        in_flight_count = 0

        if monitor then
            monitor:kill()
            monitor = nil
        end
    end
end

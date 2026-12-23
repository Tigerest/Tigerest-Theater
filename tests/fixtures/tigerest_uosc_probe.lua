-- The shipped uosc inside libmpv without a window; only the size of the window is made up.
local source = debug.getinfo(1, 'S').source:gsub('^@', '')
local directory = source:match('^(.*)[/\\]') or '.'
local observe_property = mp.observe_property
mp.observe_property = function(name, kind, handler)
	if name ~= 'osd-dimensions' then return observe_property(name, kind, handler) end
	mp.add_timeout(0, function() handler(name, {w = 1920, h = 1080, aspect = 16 / 9, ml = 0, mr = 0, mt = 0, mb = 0}) end)
end
mp.get_osd_size = function() return 1920, 1080, 16 / 9 end
dofile(directory .. '/../../resources/mpv/plugins/uosc.lua')
-- Opens a page for which the test has no key. Without a name: closes it.
mp.register_script_message('tigerest-test-page', function(page)
	if page == '' then Elements.tigerest_stage:leave() else Elements.tigerest_stage:enter(page) end
end)

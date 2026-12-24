-- Opens a search box like the danmaku search's and keeps what was typed into it.
local utils = require('mp.utils')
mp.register_script_message('tigerest-test-search', function()
	mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json({
		type = 'tigerest-test-search', title = '搜索弹幕', search_style = 'palette', search_debounce = 0,
		items = {{title = 'one', value = 'one'}, {title = 'two', value = 'two'}},
		on_search = {'script-message-to', mp.get_script_name(), 'tigerest-test-query'},
	}))
end)
mp.register_script_message('tigerest-test-query', function(query)
	mp.set_property('user-data/test/query', query)
end)
-- uosc says so when it starts; messages to it wait until it has loaded.
mp.register_script_message('uosc-version', function() mp.set_property_bool('user-data/test/ready', true) end)

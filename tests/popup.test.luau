local T = require("vise_test")
local Popup = require("partner_popup")

T.test("popup: uses VISE toast, then stock hint, then VISE subtitle", function()
	local kind, title, body, seconds
	local ui = { notice = function(k: string, h: string, b: string, _, s: number)
		kind, title, body, seconds = k, h, b, s; return 42
	end }
	T.equal(Popup.show(ui, nil, nil), true)
	T.equal(kind, "toast")
	T.equal(title, "Better Partner")
	T.equal(body, Popup.body)
	T.equal(seconds, 8)
	local native = function(name: string, sig: string, h: buffer, b: buffer)
		T.equal(name, "VISE::_SHOW_HINT")
		T.equal(sig, "buf,buf,f32,u32,u32,u32,u32->i32")
		T.equal(buffer.readstring(h, 0, #Popup.title), Popup.title)
		T.equal(buffer.readstring(b, 0, #Popup.body), Popup.body)
		return 1
	end
	T.equal(Popup.show({ notice = function() return false end }, native, nil), true)
	local subtitle = false
	T.equal(Popup.show(nil, nil, { show = function(value: string, ms: number)
		T.equal(value, Popup.body); T.equal(ms, 8000); subtitle = true
	end }), true)
	T.equal(subtitle, true)
	T.equal(Popup.show(nil, nil, nil), false)
end)

T.test("popup: retries, acknowledges once, and survives a mod reload", function()
	local stored, logs, attempts = {}, {}, 0
	local storage = { get = function(key: string) return stored[key] end,
		set = function(key: string, value: string) stored[key] = value; return true end }
	local p = Popup.new(storage, function() return true end, function()
		attempts += 1; return attempts >= 2
	end, function(message: string) table.insert(logs, message) end)
	p.changed("123:456"); p.changed("123:456")
	p.tick(0); p.tick(2); T.equal(attempts, 1)
	p.tick(1); T.equal(attempts, 2)
	T.equal(stored["popup:vise_ini_changed"], "123:456")
	local p2 = Popup.new(storage, function() return true end, function() attempts += 1; return true end, function() end)
	p2.changed("123:456"); p2.tick(0)
	T.equal(attempts, 2)
	p2.changed("123:789"); p2.tick(0)
	T.equal(attempts, 3)
end)

T.test("popup: disabled prompts suppress it and failures log once", function()
	local stored, logs, attempts = {}, {}, 0
	local storage = { get = function(key: string) return stored[key] end,
		set = function(key: string, value: string) stored[key] = value; return true end }
	local p = Popup.new(storage, function() return false end, function() attempts += 1; return true end,
		function(message: string) table.insert(logs, message) end)
	p.changed("disabled"); p.tick(0)
	T.equal(attempts, 0)
	T.equal(stored["popup:vise_ini_changed"], "disabled")
	p = Popup.new(storage, function() return true end, function() attempts += 1; return false, "unavailable" end,
		function(message: string) table.insert(logs, message) end)
	p.changed("failed")
	for _ = 1, 10 do p.tick(3) end
	T.equal(attempts, 10)
	T.equal(logs[1], "restart notice: could not show: unavailable")
end)

T.test("popup: preview respects prompts, can repeat, and never acknowledges a change", function()
	local enabled, attempts, logs, stored = false, 0, {}, {}
	local storage = { get = function(key: string) return stored[key] end,
		set = function(key: string, value: string) stored[key] = value; return true end }
	local p = Popup.new(storage, function() return enabled end, function() attempts += 1; return true end,
		function(message: string) table.insert(logs, message) end)
	T.equal(p.preview(), false)
	T.equal(attempts, 0)
	enabled = true
	T.equal(p.preview(), true)
	T.equal(p.preview(), true)
	T.equal(attempts, 2)
	T.equal(stored["popup:vise_ini_changed"], nil)
	p = Popup.new(storage, function() return true end, function() return false, "unavailable" end,
		function(message: string) table.insert(logs, message) end)
	T.equal(p.preview(), false)
	T.equal(logs[1], "restart notice preview: could not show: unavailable")
end)

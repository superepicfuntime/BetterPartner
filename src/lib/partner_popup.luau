-- Better Partner: the VISE restart popup, using existing VISE in-game UI.
-- SPDX-License-Identifier: GPL-3.0-or-later
local Popup = {}
Popup.title = "Better Partner"
Popup.body = "VISE's script limit was raised to 1 MiB. Restart VISE to apply it."
local KEY = "popup:vise_ini_changed"

local function text(value: string): buffer
	local b = buffer.create(#value + 1)
	buffer.writestring(b, 0, value)
	return b
end

function Popup.show(ui: any, native: any, subtitle: any): (boolean, string?)
	local err = "VISE popup unavailable"
	if type(ui) == "table" and type(ui.notice) == "function" then
		local ok, id, why = pcall(ui.notice, "toast", Popup.title, Popup.body, nil, 8)
		if ok and id ~= nil and id ~= false and id ~= 0 then return true end
		if ok and type(why) == "string" then err = why elseif not ok then err = tostring(id) end
	end
	if type(native) == "function" then
		local ok, id = pcall(native, "VISE::_SHOW_HINT", "buf,buf,f32,u32,u32,u32,u32->i32",
			text(Popup.title), text(Popup.body), 8, 0, 0, 0, 0)
		if ok and type(id) == "number" and id ~= 0 then return true end
		if not ok then err = tostring(id) end
	end
	if type(subtitle) == "table" and type(subtitle.show) == "function" then
		local ok, result = pcall(subtitle.show, Popup.body, 8000)
		if ok and result ~= false and result ~= 0 then return true end
		if not ok then err = tostring(result) end
	end
	return false, err
end

function Popup.new(storage: any, enabled: () -> boolean, show: () -> (boolean, string?), log: (string) -> ()): any
	local pending: string? = nil
	local last: string? = nil
	local wait, attempts = 0.0, 0
	local out = {}
	local function remember(id: string)
		local ok, saved = pcall(storage.set, KEY, id)
		if not ok or saved ~= true then log("restart notice: could not save acknowledgement") end
	end
	function out.changed(id: string?)
		if type(id) ~= "string" or id == "" or id == last then return end
		last = id
		local ok, saved = pcall(storage.get, KEY)
		if not ok then log("restart notice: could not read acknowledgement") end
		if ok and saved == id then return end
		if not enabled() then
			remember(id)
			return
		end
		pending, wait, attempts = id, 0.0, 0
	end
	function out.preview(): boolean
		if not enabled() then return false end
		local ok, shown, err = pcall(show)
		if ok and shown == true then return true end
		log("restart notice preview: could not show: " .. tostring(if ok then err or "VISE popup unavailable" else shown))
		return false
	end
	function out.tick(dt: number)
		if pending == nil then return end
		wait -= dt
		if wait > 0 then return end
		attempts += 1
		local ok, shown, err = pcall(show)
		if ok and shown == true then
			remember(pending)
			pending = nil
			return
		end
		if attempts >= 10 then
			log("restart notice: could not show: " .. tostring(if ok then err or "VISE popup unavailable" else shown))
			remember(pending)
			pending = nil
			return
		end
		wait = 3.0
	end
	return out
end

return Popup

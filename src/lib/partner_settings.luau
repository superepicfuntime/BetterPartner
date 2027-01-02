-- Better Partner settings: generated file defaults plus VISE menu overrides.
-- SPDX-License-Identifier: GPL-3.0-or-later
local defaults = require("partner_config")
local Config = {}

function Config.level(value: any): string?
	if type(value) == "number" then
		return if value == 0 then "off" elseif value == 1 then "errors" elseif value == 2 then "verbose" else nil
	end
	if type(value) ~= "string" then return nil end
	value = string.lower(value)
	return if value == "off" or value == "0" then "off" elseif value == "errors" or value == "1" then "errors"
		elseif value == "verbose" or value == "2" then "verbose" else nil
end

function Config.wheel_style(value: any): string?
	if type(value) ~= "string" then return nil end
	value = string.lower(value)
	return if value == "default" or value == "native-muted" or value == "native-neutral"
		or value == "upstream-original" then value else nil
end

function Config.new(storage: any, events: any?, logger: any?): any
	local settings = {}
	local live: { [string]: any } = {}
	local seen, wait, last_error = false, 0.0, nil
	local invalid_debug_stored, invalid_style_stored = false, false
	local change: string? = nil
	local function key(name: string): string
		return "config:" .. name
	end
	local function valid(name: string, value: any): boolean
		if name == "debug_level" then return Config.level(value) ~= nil end
		if name == "wheel_icon_style" then return Config.wheel_style(value) ~= nil end
		return type(defaults[name]) == "boolean" and type(value) == "boolean"
	end
	if events ~= nil then
		events.on("better_partner:config", function(payload: any)
			if type(payload) ~= "table" then
				return
			end
			seen = true
			if type(payload.vise_ini_changed) == "string" and payload.vise_ini_changed ~= "" then
				change = payload.vise_ini_changed
			end
			if type(payload.settings) == "table" then
				for name, value in payload.settings do
					if valid(name, value) then
						live[name] = if name == "debug_level" then Config.level(value)
							elseif name == "wheel_icon_style" then Config.wheel_style(value) else value
					elseif name == "debug_level" and logger ~= nil then
						logger("config adapter: invalid debug level")
					elseif name == "wheel_icon_style" and logger ~= nil then
						logger("config adapter: invalid wheel icon style")
					end
				end
			end
			if type(payload.error) == "string" and payload.error ~= last_error and logger ~= nil then
				logger("config adapter: " .. payload.error)
			end
			last_error = payload.error
		end)
	end
	function settings.poll(dt: number)
		if events == nil or seen then
			return
		end
		wait -= dt
		if wait <= 0 then
			wait = 5.0
			events.emit("better_partner:config_request", {})
		end
	end
	function settings.get(name: string): any
		local value = defaults[name]
		if type(value) ~= "boolean" and name ~= "debug_level" and name ~= "wheel_icon_style" then
			error("unknown Better Partner setting: " .. name)
		end
		local stored = storage.get(key(name))
		if valid(name, stored) then
			return if name == "debug_level" then Config.level(stored)
				elseif name == "wheel_icon_style" then Config.wheel_style(stored) else stored
		elseif name == "debug_level" and stored ~= nil and not invalid_debug_stored then
			invalid_debug_stored = true
			if logger ~= nil then logger("invalid stored debug level; using the file default") end
		elseif name == "wheel_icon_style" and stored ~= nil and not invalid_style_stored then
			invalid_style_stored = true
			if logger ~= nil then logger("invalid stored wheel icon style; using the file default") end
		end
		return if valid(name, live[name]) then live[name] else value
	end
	function settings.set(name: string, value: any): boolean
		if type(defaults[name]) ~= "boolean" and name ~= "debug_level" and name ~= "wheel_icon_style" then
			error("unknown Better Partner setting: " .. name)
		end
		if not valid(name, value) then error("invalid Better Partner setting: " .. name) end
		if name == "debug_level" then
			value = Config.level(value)
			invalid_debug_stored = false
		elseif name == "wheel_icon_style" then
			value = Config.wheel_style(value)
			invalid_style_stored = false
		end
		return storage.set(key(name), value) == true
	end
	function settings.level(): number
		local value = settings.get("debug_level")
		return if value == "errors" then 1 elseif value == "verbose" then 2 else 0
	end
	function settings.vise_ini_change(): string?
		local id = change
		change = nil
		return id
	end
	function settings.reset(): boolean
		local ok = true
		for name in defaults do
			if storage.get(key(name)) ~= nil and storage.remove(key(name)) ~= true then
				ok = false
			end
		end
		seen, wait, invalid_debug_stored, invalid_style_stored = false, 0.0, false, false
		return ok
	end
	return settings
end

return Config

-- Better Partner settings: generated file defaults plus VISE menu overrides.
-- SPDX-License-Identifier: GPL-3.0-or-later
local defaults = require("partner_config")
local Config = {}

function Config.new(storage: any, events: any?, logger: any?): any
	local settings = {}
	local live: { [string]: boolean } = {}
	local seen, wait, last_error = false, 0.0, nil
	local function key(name: string): string
		return "config:" .. name
	end
	if events ~= nil then
		events.on("better_partner:config", function(payload: any)
			if type(payload) ~= "table" then
				return
			end
			seen = true
			if type(payload.settings) == "table" then
				for name, value in payload.settings do
					if type(defaults[name]) == "boolean" and type(value) == "boolean" then
						live[name] = value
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
	function settings.get(name: string): boolean
		local value = defaults[name]
		if type(value) ~= "boolean" then
			error("unknown Better Partner setting: " .. name)
		end
		local stored = storage.get(key(name))
		if type(stored) == "boolean" then
			return stored
		end
		return if type(live[name]) == "boolean" then live[name] else value
	end
	function settings.set(name: string, value: boolean): boolean
		if type(defaults[name]) ~= "boolean" then
			error("unknown Better Partner setting: " .. name)
		end
		return storage.set(key(name), value) == true
	end
	function settings.reset(): boolean
		local ok = true
		for name in defaults do
			if type(storage.get(key(name))) == "boolean" and storage.remove(key(name)) ~= true then
				ok = false
			end
		end
		seen, wait = false, 0.0
		return ok
	end
	return settings
end

return Config

-- Better Partner diagnostics: opt-in failures and order traces, never on-screen prompts.
-- SPDX-License-Identifier: GPL-3.0-or-later
local Debug = {}
local QUIET = { going = true, following = true, done = true, order_car = true, bring_ready = true, bring_seat = true,
	ready_sell = true, steal_parked = true, boot_done = true, boot_part = true, press_game = true, looted = true }

local function safe(value: any): string
	return (string.gsub(tostring(value), "%c", " "))
end

function Debug.new(level: () -> number, log: (string) -> (), clock: (() -> number)?): any
	local now = clock or function() return 0 end
	local seen: { [string]: number } = {}
	local out = {}
	local function once(key: string, gap: number): boolean
		local t = now()
		local last = seen[key]
		if last ~= nil and t - last < gap then return false end
		seen[key] = t
		return true
	end
	local function context(data: any): string
		local text = ""
		for _, key in { "stage", "age", "signature", "refused", "reason", "error" } do
			local value = if type(data) == "table" then data[key] else nil
			if value ~= nil then
				text ..= " " .. key .. "=" .. safe(value)
			end
		end
		return text
	end
	function out.reset(order: string)
		local failure, trace = "failure:" .. order .. ":", "trace:" .. order .. ":"
		for key in seen do
			if string.sub(key, 1, #failure) == failure or string.sub(key, 1, #trace) == trace then
				seen[key] = nil
			end
		end
	end
	function out.failure(order: string?, reason: string?, data: any?): boolean
		if level() < 1 or reason == nil or QUIET[reason] then return false end
		local who = order or "other"
		if once("failure:" .. who .. ":" .. reason, 10) then
			log("debug: [errors] order=" .. safe(who) .. " reason=" .. safe(reason) .. context(data))
		end
		return true
	end
	function out.trace(order: string, stage: string?, event: string, data: any?)
		if level() < 2 then return end
		local where = if stage == nil or stage == "" then "-" else stage
		if once("trace:" .. order .. ":" .. where .. ":" .. event, 5) then
			log("debug: [verbose] order=" .. safe(order) .. " stage=" .. safe(where) .. " event=" .. safe(event) .. context(data))
		end
	end
	function out.native(name: string, signature: string, err: any): boolean
		if level() < 1 then return false end
		local key = "native:" .. name .. ":" .. signature
		if once(key, 10) then
			log("debug: [errors] native=" .. safe(name) .. " signature=" .. safe(signature) .. " error=" .. safe(err))
		end
		return true
	end
	return out
end

return Debug

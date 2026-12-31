local T = require("vise_test")
local Config = require("partner_settings")
local saved: { [string]: boolean } = {}
local storage = {
	get = function(key: string) return saved[key] end,
	set = function(key: string, value: boolean) saved[key] = value; return true end,
	remove = function(key: string) saved[key] = nil; return true end,
}

T.test("config: file defaults and stored overrides are distinct", function()
	local s = Config.new(storage)
	T.equal(s.get("prompts"), true)
	T.equal(s.get("loot_notice"), true)
	T.equal(s.get("loot_diagnostic"), false)
	T.equal(s.get("sale_contact"), false)
	T.equal(s.get("raise_vise_source_limit"), true)
	T.equal(s.set("prompts", false), true)
	T.equal(s.get("prompts"), false)
	T.equal(s.reset(), true)
	T.equal(s.get("prompts"), true)
end)

T.test("config: failed persistence is reported and unknown keys are rejected", function()
	local s = Config.new({ get = function() return nil end, set = function() return false end, remove = function() return false end })
	T.equal(s.set("sale_contact", true), false)
	T.equal(s.get("sale_contact"), false)
	local ok = pcall(function() s.get("missing") end)
	T.equal(ok, false)
end)

T.test("notices: master prompts off suppresses queued text without invoking game calls", function()
	local N = require("partner_notices")
	local calls = 0
	N.setup({ call = function() calls += 1; return nil end, log = function() end, story = function() return false end,
		voices = {}, enabled = function() return false end })
	N.why("loot_display", "loot")
	N.tick(1.0, nil, true)
	T.equal(calls, 0)
end)

T.test("config adapter: live event values override defaults, not stored menu values", function()
	local callback: any
	local requests = 0
	local events = {
		on = function(name: string, fn: any) T.equal(name, "better_partner:config"); callback = fn end,
		emit = function(name: string) T.equal(name, "better_partner:config_request"); requests += 1 end,
	}
	local s = Config.new(storage, events)
	s.poll(0.1); T.equal(requests, 1)
	callback({ settings = { prompts = false, sale_contact = true, raise_vise_source_limit = false } })
	T.equal(s.get("prompts"), false)
	T.equal(s.get("sale_contact"), true)
	T.equal(s.get("raise_vise_source_limit"), false)
	T.equal(s.set("prompts", true), true)
	T.equal(s.get("prompts"), true)
	T.equal(s.reset(), true)
	T.equal(s.get("prompts"), false)
	s.poll(0.1); T.equal(requests, 2)
end)

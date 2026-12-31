local T = require("vise_test")
local Debug = require("partner_debug")

T.test("debug: off is silent; errors log failures once, not successes or traces", function()
	local level, time, lines = 0, 0, {}
	local d = Debug.new(function() return level end, function(text: string) table.insert(lines, text) end,
		function() return time end)
	T.equal(d.failure("sell", "failed"), false)
	T.equal(d.native("NATIVE::TEST", "h->b", "bad"), false)
	d.trace("sell", "enter", "started")
	T.equal(#lines, 0)
	level = 1
	T.equal(d.failure("sell", "done"), false)
	T.equal(d.failure("sell", "failed", { stage = "enter", age = 12 }), true)
	d.failure("sell", "failed", { stage = "enter", age = 12 })
	d.trace("sell", "enter", "started")
	T.equal(#lines, 1)
	T.equal(lines[1], "debug: [errors] order=sell reason=failed stage=enter age=12")
	time = 10
	d.failure("sell", "failed")
	T.equal(#lines, 2)
	T.equal(d.native("NATIVE::TEST", "h->b", "bad\nline"), true)
	T.equal(lines[3], "debug: [errors] native=NATIVE::TEST signature=h->b error=bad line")
	d.reset("sell")
	d.failure("sell", "failed")
	T.equal(#lines, 4)
end)

T.test("debug: verbose traces stages and retries without flooding", function()
	local time, lines = 0, {}
	local d = Debug.new(function() return 2 end, function(text: string) table.insert(lines, text) end,
		function() return time end)
	d.trace("loot", "scan", "started")
	d.trace("loot", "scan", "task issued")
	d.trace("loot", "scan", "task issued")
	d.trace("loot", "fetch", "task issued")
	T.equal(#lines, 3)
	T.equal(lines[1], "debug: [verbose] order=loot stage=scan event=started")
	time = 5
	d.trace("loot", "scan", "task issued")
	T.equal(#lines, 4)
end)

T.test("notices: diagnostics still see failures when prompts are disabled", function()
	local N = require("partner_notices")
	local seen = {}
	N.setup({ call = function() end, log = function() end, story = function() return false end,
		voices = {}, enabled = function() return false end,
		diagnostic = function(key: string, order: string) table.insert(seen, key .. ":" .. order) end })
	N.why("no_car", "drive")
	T.equal(seen[1], "no_car:drive")
end)

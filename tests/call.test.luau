local T = require("vise_test")
local NOW, LOG, HOW = 0.0, {}, nil
local vise = { time = { clock = function() return NOW end }, native = { call = function(...) return HOW(...) end } }
local function log(t: string) table.insert(LOG, t) end
local failed: { [string]: any } = {}
local function call(name: string, sig: string, ...: any): (any, any, any)
	local f = failed[name]
	if f ~= nil and f[sig] ~= nil and vise.time.clock() < f[sig].till then
		return nil, nil, nil
	end
	local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
	if not ok then
		f = f or {}
		failed[name], f[sig] = f, f[sig] or { rest = 1 }
		if f[sig].rest == 1 then
			log(name .. " failed: " .. tostring(a))
		end
		f[sig].rest = math.min(f[sig].rest * 2, 60)
		f[sig].till = vise.time.clock() + f[sig].rest
		return nil, nil, nil
	end
	return a, b, c
end
T.test("a refused call rests, comes back, and is told once", function()
	local n, bad = 0, true
	HOW = function() n += 1; if bad then error("no") end; return 7, 8, 9 end
	T.equal(call("A", "->i32"), nil); T.equal(call("A", "->i32"), nil); T.equal(n, 1)
	NOW = 2.1; call("A", "->i32"); T.equal(n, 2); NOW = 4.5; call("A", "->i32"); T.equal(n, 2) -- twice as long
	bad = false; NOW = 6.3; local a, b, c = call("A", "->i32"); T.equal(a, 7); T.equal(b, 8); T.equal(c, 9); T.equal(#LOG, 1)
end)
T.test("another way of calling it is not held back", function()
	HOW = function(_, sig) if sig == "i64,u32->i64" then error("arguments") end; return 5 end
	T.equal(call("B", "i64,u32->i64", 1, 2), nil); T.equal(call("B", "i64->i64", 1), 5)
end)
T.test("a call that never works is tried once a minute at most", function()
	local n = 0; HOW = function() n += 1; error("no") end
	NOW = 1000; for i = 1, 7200 do NOW += 0.5; call("C", "->b"); if i % 200 == 0 then T.wait(20) end end
	T.truthy(n >= 55 and n <= 70, tostring(n))
end)

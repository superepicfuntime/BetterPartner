-- The way round a shop: a room of 8 m by 8 m with a counter across it, open only at the far end (y = 3.2 and beyond).
local T = require("vise_test")
local R = require("partner_route")
local WALL = 2.0
local function room(done: boolean?): any
	local been = {}
	for i = -10, 10 do for k = -10, 10 do been[i * 1000 + k] = true end end
	return { me = { x = 0.0, y = 0.0, z = 3.0 }, walk = { free = 1, been = been, open = if done == false then { { 0, 0 } } else {}, next = 1 } }
end
local rays = 0
local function meets(a: any, b: any): any
	rays += 1
	return if (a.x < WALL) ~= (b.x < WALL) and math.min(a.y, b.y) < 3.1 then { x = WALL, y = a.y, z = a.z } else nil
end
local function item(x: number, y: number, name: string): any return { at = { x = x, y = y, z = 3.0 }, name = name } end
local function learn(scan: any, queue: any): number
	for n = 1, 200 do
		local before = rays
		R.map(scan, "", queue, meets)
		T.truthy(rays - before <= R.SETTINGS.rays + 4)
		if R.ready(scan) then return n end
	end
	error("never learnt")
end

T.test("learns the room bit by bit, waiting for the loot's own map", function()
	local s = room(false); R.map(s, "", {}, meets); T.equal(s.route, nil)
	s = room(); T.truthy(learn(s, {}) > 5)
end)
T.test("the way goes round the counter, not through it", function()
	local s = room(); learn(s, {})
	local near = R.walk(s, { x = 1.6, y = 0.0 }, 0.4, 0.0) :: number
	local far = R.walk(s, { x = 1.6, y = 0.0 }, 2.4, 0.0) :: number
	T.truthy(near < 1.7); T.truthy(far > 6.0)
end)
T.test("a piece on this side goes before a nearer one behind the counter", function()
	local s, q = room(), { item(3.4, 0.0, "behind"), item(-1.6, 0.0, "here") }
	learn(s, q); T.equal(q[R.pick(s, q, { x = 1.2, y = 0.0, z = 3.0 }, nil, nil) :: number].name, "here")
end)
T.test("one alone goes before many together at the same distance", function()
	local s, q = room(), { item(0.0, 2.0, "a"), item(0.3, 2.2, "b"), item(-0.3, 2.2, "c"), item(0.0, -2.0, "alone") }
	learn(s, q); T.equal(q[R.pick(s, q, { x = 0.0, y = 0.0, z = 3.0 }, nil, nil) :: number].name, "alone")
end)
T.test("your side is last, and only once nothing else is left", function()
	local s, q = room(), { item(0.4, 1.0, "yours"), item(-3.6, -3.6, "theirs") }
	learn(s, q); local side = function(i: any) return i.name == "yours" end
	T.equal(q[R.pick(s, q, { x = 0.0, y = 0.0, z = 3.0 }, nil, side) :: number].name, "theirs")
	T.equal(R.pick(s, { q[1] }, { x = 0.0, y = 0.0, z = 3.0 }, nil, side), 1)
end)
T.test("without a map: straight on, along the counter", function()
	local q = { item(0.5, 0.0, "nearer"), item(3.0, 0.5, "next to the last") }
	T.equal(q[R.pick(nil, q, { x = 0.0, y = 0.0, z = 3.0 }, { x = 3.0, y = 0.0, z = 3.0 }, nil) :: number].name, "next to the last")
	T.equal(R.pick(nil, {}, { x = 0.0, y = 0.0, z = 3.0 }, nil, nil), nil)
end)
T.test("all pieces are taken once, whatever the place", function()
	local s, q = room(), {}
	for i = 1, 60 do table.insert(q, item(-3.8 + (i * 37 % 77) / 10, -3.8 + (i * 53 % 77) / 10, tostring(i))) end
	learn(s, q); local at, n, seen = { x = 0.0, y = 0.0, z = 3.0 }, 0, {}
	while #q > 0 do
		local it = table.remove(q, R.pick(s, q, at, at, nil) :: number); T.equal(seen[it.name], nil); seen[it.name] = true
		at = it.at; n += 1; if n % 5 == 0 then T.wait(0.02) end
	end
	T.equal(n, 60)
end)
-- A big shop (seen in play: 161 pieces, 24 m across): a tick has 120000 steps, and the loot has other things to do in it.
local function big(): (any, any)
	local s, q = room(), {}
	s.walk.been = {}
	for i = -30, 30 do for k = -30, 30 do s.walk.been[i * 1000 + k] = true end end
	for n = 1, 160 do table.insert(q, item(-11.0 + (n % 8) * 3.0 + (n % 5) * 0.2, -11.0 + (n // 8 % 5) * 5.0 + (n % 3) * 0.3, tostring(n))) end
	for _ = 1, 400 do R.map(s, "", q, function() return nil end); T.wait(0.02); if R.ready(s) then break end end
	T.truthy(R.ready(s)); return s, q
end
T.test("a big shop: two new places in one tick stay within the steps of a tick", function()
	local s, q = big(); T.wait(0.1)
	T.truthy(R.pick(s, q, { x = 0.0, y = 0.0, z = 3.0 }, nil, nil)); T.truthy(R.pick(s, q, { x = 4.0, y = 4.0, z = 3.0 }, nil, nil)); T.wait(0.1)
end)
T.test("a big shop: what the loot may ask in one tick (three choices), three times over", function()
	local s, q = big(); T.wait(0.1)
	for _ = 1, 9 do table.remove(q, R.pick(s, q, { x = 0.0, y = 0.0, z = 3.0 }, { x = 1.0, y = 1.0, z = 3.0 }, nil) :: number) end; T.wait(0.1)
end)

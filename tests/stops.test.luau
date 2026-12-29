-- "Car to sell", on the way: a car that stops often but gets closer is not given up; one that stays put is.
local T = require("vise_test")
local make = require("partner_sale")
local CAR, PAL, ME = T.handle(1), T.handle(2), T.handle(3)
-- Stands `wait` seconds, then rolls `roll` metres, over and over, from `left` metres of the shop. How it ended, and when.
local function trip(left: number, wait: number, roll: number): (string?, number)
	local w = { x = left, v = 0.0, t = 0.0 }
	local function call(name: string, _s: string, ...): any
		if name == "ENTITY::GET_ENTITY_SPEED" then return w.v
		elseif name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return false end
		return nil
	end
	local Sale = make({ call = call, log = function() end, steal = { stay = function() end, to = function() end, out = function() end },
		position = function() return { x = w.x, y = 0.0, z = 0.0 } end, apart = function() return 300.0 end })
	local s: any = { car = CAR, sale = { 0.0, 0.0, 0.0, "Shop" }, price = 100, retries = 0, told = 0.0, you = 300.0, left = left, still = 0.0, since = 0.0, age = 0.0, apart = true, led = true }
	local cycle, dt = 0.0, 0.25
	for i = 1, 5000 do
		if i % 40 == 0 then T.wait(0.02) end
		cycle += dt; w.t += dt; s.age += dt; s.since += dt
		w.v = if cycle > wait then 8.0 else 0.0
		w.x -= w.v * dt
		if cycle > wait + roll / 8.0 then cycle = 0.0 end
		local on, key = Sale.step({ steal = s, partner = PAL }, ME, dt, nil)
		if not on then return key, w.t end
		if s.parking then return "parked", w.t end
	end
	return nil, w.t
end
T.test("sale: stops at every crossing but gets closer: not given up", function() T.equal((trip(1000.0, 9.0, 40.0)), "parked") end)
T.test("sale: does not move at all: given up after about four minutes, not before (a queue at a red light lasted more than two)", function()
	local how, t = trip(500.0, 1e9, 0.0); T.equal(how, "bring_stuck"); T.truthy(t > 220.0 and t < 270.0)
end)
T.test("sale: inches forward: given up after twenty minutes", function() T.equal((trip(500.0, 9.0, 1.0)), "bring_stuck") end)

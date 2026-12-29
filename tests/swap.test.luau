-- "You drive" from your own seat: your partner gets out, you slide over, they come round and take the wheel.
local T = require("vise_test")
local X = require("partner_swap")
local ME, PAL, CAR, OTHER = T.handle(1), T.handle(2), T.handle(3), T.handle(4)
local W: any
local N: { [string]: any } = {}
local function where(h: any): number? for i, who in W.seat do if who == h then return i - 2 end end; return nil end
local function put(h: any, seat: number?)
	for i, who in W.seat do if who == h then W.seat[i] = false end end
	if seat ~= nil then W.seat[seat + 2] = h end
end
N["PLAYER::_IS_SWITCH_PARTNER_ACTIVE"] = function() return W.together end
N["PED::IS_PED_IN_ANY_VEHICLE"] = function(h) return where(h) ~= nil end
N["PED::GET_VEHICLE_PED_IS_USING"] = function(h) return if h == PAL and W.apart then OTHER elseif where(h) then CAR else nil end
N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(c, i) T.equal(c, CAR); return W.seat[i + 2] or nil end
N["VEHICLE::IS_VEHICLE_SEAT_FREE"] = function(_, i) return not W.seat[i + 2] end
N["ENTITY::GET_ENTITY_SPEED"] = function() return W.speed end
N["ENTITY::GET_ENTITY_MODEL"] = function() return "0x01" end
N["ENTITY::DOES_ENTITY_EXIST"] = function() return not W.lost end
N["VEHICLE::IS_VEHICLE_DRIVEABLE"] = function() return not W.wreck end
N["VEHICLE::IS_THIS_MODEL_A_CAR"] = function() return not W.bike end
N["TASK::TASK_LEAVE_VEHICLE"] = function(h) T.equal(h, PAL); W.outs += 1; if not W.jammed then put(PAL, nil) end end
N["TASK::TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT"] = function(h, c, seat) T.equal(h, ME); T.equal(c, CAR); T.equal(seat, 0); T.equal(where(PAL), nil, "they are out"); T.truthy(not W.seat[2], "the seat beside is free"); W.slides += 1; if W.slides >= W.from then put(ME, 0) end end
N["TASK::TASK_ENTER_VEHICLE"] = function(h, c, _, seat) T.equal(h, PAL); T.equal(c, CAR); table.insert(W.ins, seat); T.truthy(not W.seat[seat + 2], "that seat is free"); if #W.ins >= W.climbs then put(PAL, seat) end end
local function call(name: string, sig: string, ...): (any, any, any) -- three values, and as many arguments as named: like the mod's own
	local _, commas = string.gsub(string.match(sig, "^(.-)%->") :: string, ",", "")
	T.equal(select("#", ...), if string.sub(sig, 1, 2) == "->" then 0 else commas + 1, name)
	return (N[name] or error("another native: " .. name))(...), nil, nil
end
local function new(o: any?)
	W = { together = true, seat = { ME, PAL, false, false }, speed = 0.0, outs = 0, slides = 0, ins = {}, logs = {}, why = {}, from = 1, climbs = 1 }
	for key, v in o or {} do W[key] = v end
	X.stop("new")
end
local function ready(): boolean return X.ready(ME, PAL, call, function(t) table.insert(W.logs, t) end) end
local function begin() T.equal(ready(), true); X.begin({ why = function(k) table.insert(W.why, k) end }) end
local function run(s: number, busy: boolean?, me: any)
	for i = 1, math.floor(s * 20 + 0.5) do
		if i % 20 == 0 then T.wait(20) end
		X.step(0.05, me or ME, PAL, busy == true)
	end
end

T.test("swap: they get out, you slide over, they take the wheel; you never leave the car", function()
	new(); begin(); run(5); T.equal(W.outs, 1); T.equal(W.slides, 1); T.equal(#W.ins, 1); T.equal(W.ins[1], -1)
	T.equal(W.seat[1], PAL); T.equal(W.seat[2], ME); T.equal(X.on(), false); T.equal(#W.why, 0)
end)
T.test("swap: only from a car standing still that you drive with them in it", function()
	new(); T.equal(ready(), true)
	new({ seat = { ME, false, PAL } }); T.equal(ready(), true)
	new({ speed = 9.0 }); T.equal(ready(), false)
	new({ bike = true }); T.equal(ready(), false)
	new({ wreck = true }); T.equal(ready(), false)
	new({ together = false }); T.equal(ready(), false)
	new({ apart = true }); T.equal(ready(), false)
	new({ seat = { ME } }); T.equal(ready(), false)
	new({ seat = { PAL, ME } }); T.equal(ready(), false)
	new({ seat = { false, PAL } }); T.equal(ready(), false)
	new({ seat = { ME, OTHER, PAL } }); T.equal(ready(), false)
	T.equal(X.ready(nil, PAL, call, print), false); T.equal(X.ready(ME, nil, call, print), false)
end)
T.test("swap: they sat in the back: the same", function() new({ seat = { ME, false, PAL, false } }); begin(); run(5); T.equal(W.seat[1], PAL); T.equal(W.seat[2], ME) end)
T.test("swap: you do not slide over at once: told again, not every frame", function() new({ from = 3 }); begin(); run(12); T.equal(W.slides, 3); T.equal(W.seat[1], PAL); T.equal(W.seat[2], ME) end)
T.test("swap: you never slide over: said, you keep the wheel and they sit down beside you again", function()
	new({ from = 99 }); begin(); run(30); T.truthy(W.slides <= 4); T.equal(X.on(), false); T.equal(W.why[1], "drive_failed"); T.equal(#W.why, 1); T.equal(W.seat[1], ME); T.equal(W.seat[2], PAL)
end)
T.test("swap: they need time to climb in: told again, not every frame", function() new({ climbs = 2 }); begin(); run(20); T.equal(#W.ins, 2); T.equal(W.seat[1], PAL); T.equal(X.on(), false) end)
T.test("swap: they never climb in: it ends, said", function() new({ climbs = 99 }); begin(); run(60); T.equal(X.on(), false); T.equal(W.why[1], "drive_failed"); T.equal(#W.why, 1); T.truthy(#W.ins <= 4) end)
T.test("swap: their door is stuck: nothing moves, a few tries only", function() new({ jammed = true }); begin(); run(30); T.truthy(W.outs >= 1 and W.outs <= 4); T.equal(W.slides, 0); T.equal(X.on(), false); T.equal(W.seat[1], ME) end)
T.test("swap: you drive off, or get out: you are left alone", function()
	new({ from = 99 }); begin(); run(1); W.speed = 6.0; run(1); T.equal(X.on(), false); T.equal(#W.why, 0); T.equal(#W.ins, 0)
	new({ from = 99 }); begin(); run(1); put(ME, nil); run(1); T.equal(X.on(), false); T.equal(#W.why, 0); T.equal(#W.ins, 0)
end)
T.test("swap: another order, another player, or the car gone: it stops", function()
	new({ from = 99 }); begin(); run(1); run(1, true); T.equal(X.on(), false); T.equal(#W.ins, 0)
	new({ from = 99 }); begin(); run(1); run(1, false, OTHER); T.equal(X.on(), false); T.equal(#W.ins, 0)
	new({ from = 99 }); begin(); run(1); W.lost = true; run(1); T.equal(X.on(), false); T.equal(#W.ins, 0)
	new({ from = 99 }); begin(); run(1); W.together = false; run(1); T.equal(X.on(), false); T.equal(#W.ins, 0)
end)
T.test("swap: the game sits them beside you again before you moved: they get out once more", function()
	new({ from = 2 }); begin(); run(0.5); T.equal(W.slides, 1); put(PAL, 0); run(8); T.equal(W.outs, 2); T.equal(W.seat[1], PAL); T.equal(W.seat[2], ME)
end)

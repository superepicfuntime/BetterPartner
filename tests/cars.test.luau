--!nonstrict
-- The car your partner takes to follow you when none is aimed at. The game's calls are made up here, but strict like the
-- real ones: as many values as the signature names, and three values back (seen in play: a call inside a call gave three).
local T = require("vise_test")
local ME, PAL, MINE, SHUT, FREE, BIKE = "me", "pal", "mine", "shut", "free", "bike"
local AT = { [ME] = 0, [PAL] = 1, [MINE] = 0, [BIKE] = 5, [SHUT] = 8, [FREE] = 12 }
local wrong: { string } = {}
local function call(name: string, sig: string, ...: any): (any, any, any)
	local want = string.match(sig, "^(.-)%->") :: string
	local n = if want == "" then 0 else select(2, string.gsub(want, ",", "")) + 1
	if select("#", ...) ~= n then
		table.insert(wrong, string.format("%s: %d for %d", name, select("#", ...), n))
		return nil, nil, nil
	end
	local a: any = ...
	local out: any = nil
	if name == "PLAYER::GET_PLAYERS_LAST_VEHICLE" then out = MINE
	elseif name == "ENTITY::IS_ENTITY_A_VEHICLE" or name == "VEHICLE::IS_VEHICLE_DRIVEABLE" or name == "VEHICLE::IS_VEHICLE_STOPPED" then out = true
	elseif name == "ENTITY::GET_ENTITY_MODEL" then out = a
	elseif name == "VEHICLE::IS_THIS_MODEL_A_CAR" then out = a ~= BIKE
	elseif name == "VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS" then out = if a == SHUT then 2 else 1
	elseif name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then out = 0 end
	return out, nil, nil
end
local function none() return nil end
local function yes() return true end
local near = { MINE, BIKE, SHUT, FREE }
local Steal = require("partner_cars")({ CONFIG = { known_car_m = 60, car_scan_m = 40 }, words = tostring, log = none, call = call, say = none,
	valid = yes, alive = function(h) return h ~= nil end, position = none, distance = none, apart = function(a, b) return math.abs(AT[a] - AT[b]) end, player = function() return ME end,
	partner_ped = function() return PAL end, car_of = function(p) return if p == ME then MINE else nil end, wheel_free = yes, drives = function() return false end,
	aimed = none, cars_near = function() return near end, usable = yes, Boot = {}, set_armed = none, set_deaf = none })

T.test("no car aimed at: the nearest open one, not yours, not a bike, not a locked one", function()
	T.equal((Steal.choose(nil, ME, PAL)), FREE)
	T.equal(table.concat(wrong, "; "), "")
end)
T.test("only a locked one: that is the reason given", function()
	near = { MINE, BIKE, SHUT }
	local car, why = Steal.choose(nil, ME, PAL)
	T.equal(car, nil); T.equal(why, "steal_shut")
end)

local T = require("vise_test")
local G = require("partner_guard")
local ME, PAL, HOSTAGE = T.handle(1), T.handle(2), T.handle(3)

T.test("hostages: stock natives detect a fleeing hostage and send them back", function()
	local held, fleeing, calls = true, false, {}
	G.setup({ log = function() end, call = function(name: string, _sig: string, h: any, x: any): any
		if name == "PLAYER::PLAYER_PED_ID" then return ME end
		if name == "PLAYER::_GET_PARTNER_PED" then return PAL end
		if name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return true end
		if name == "PED::IS_PED_DEFENSIVE_AREA_ACTIVE" then return true end
		if name == "PED::_IS_PED_INTIMIDATED" then return held end
		if name == "PED::IS_PED_FLEEING" then return fleeing end
		if name == "INTERIOR::GET_INTERIOR_FROM_COLLISION" then return 1 end
		if name == "ENTITY::GET_ENTITY_COORDS" then return 0.0, 0.0, 0.0 end
		if name == "TASK::TASK_GO_TO_COORD_ANY_MEANS" then
			table.insert(calls, name); T.equal(h, HOSTAGE); return nil
		end
		return nil
	end })
	G.around = function() return { HOSTAGE } end
	for _ = 1, 10 do G.tick(0.2, true) end
	held, fleeing = false, true
	for _ = 1, 3 do G.tick(0.2, true) end
	T.equal(#calls, 1)
	T.equal(G.state().people[HOSTAGE].back ~= nil, true)
	G.stop(false)
	T.equal(G.state().on, false)
end)

local T = require("vise_test")
local make = require("partner_pick")

T.test("picker: disabled prompts leave car selection and highlighting active", function()
	local draws = 0
	local draw = {
		begin_frame = function() draws += 1 end, end_frame = function() end, set_alpha = function() end,
		width = function() return 100 end, height = function() return 100 end, shape = function() end,
		measure = function() return 1 end,
	}
	local P = make({ call = function() return nil end, log = function() end, words = tostring,
		valid = function() return true end, aimed = function() return nil end,
		player = function() return T.handle(1) end, partner = function() return T.handle(2) end,
		car_of = function() return nil end, drives = function() return false end,
		steal = { looked_at = function() return nil end }, draw = draw, title = function() end,
		settings = function(key: string) return if key == "picker_prompts" then false else true end })
	P.size = function() return 1, 1 end
	P.icon = function() end
	P.tick(0.2, "sell", {})
	P.tick(0.2, nil, {})
	T.equal(P.order, "sell")
	T.equal(draws, 0)
end)

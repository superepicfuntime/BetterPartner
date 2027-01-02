local T = require("vise_test")
local Font = require("partner_wheel_font")

local function fixture()
	local draw = {
		state = { backend = "game" }, source = "kit", frames = {}, ends = 0,
	}
	draw.font_source = function() return draw.source end
	draw.begin_frame = function(dt: number) table.insert(draw.frames, dt) end
	draw.end_frame = function() draw.ends += 1 end
	local f = Font.new(draw, { game_atlas = function() end }, 3)
	return f, draw
end

T.test("wheel font: polls while idle, passing elapsed time to VISE's once-per-second throttle", function()
	local f, draw = fixture()
	T.equal(f.ready(), false)
	f.tick(0.25, false); f.tick(0.25, false); f.tick(0.25, false)
	T.equal(#draw.frames, 0)
	f.tick(0.25, false)
	T.equal(#draw.frames, 1)
	T.equal(draw.frames[1], 1)
	T.equal(draw.ends, 1)
	f.tick(0.5, false); f.tick(0.5, false)
	T.equal(#draw.frames, 2)
	T.equal(draw.ends, 2)
	draw.source = "game"
	T.equal(f.ready(), true)
	f.tick(1, false)
	T.equal(#draw.frames, 2)
end)

T.test("wheel font: active wheel draws its own frame and does not duplicate it", function()
	local f, draw = fixture()
	f.tick(0.5, true); f.tick(0.5, true)
	T.equal(#draw.frames, 0)
	T.equal(f.ready(), false)
	f.tick(0.25, false); f.tick(0.25, false); f.tick(0.25, false); f.tick(0.25, false)
	T.equal(#draw.frames, 1)
	T.equal(draw.frames[1], 1)
end)

T.test("wheel font: stock fallback is immediate when unsupported and timed when game atlas is missing", function()
	local f, draw = fixture()
	f.tick(3, true)
	T.equal(f.ready(), true)
	f.tick(1, false)
	T.equal(#draw.frames, 0)
	draw.state.backend = "overlay"
	local overlay = Font.new(draw, { game_atlas = function() end })
	T.equal(overlay.ready(), true)
	overlay.tick(1, false)
	T.equal(#draw.frames, 0)
	local stock = Font.new(draw, {})
	T.equal(stock.ready(), true)
	local older = Font.new({ state = { backend = "game" } }, { game_atlas = function() end })
	T.equal(older.ready(), true)
	local reset, state = fixture()
	reset.tick(2, true)
	state.source = "game"; reset.tick(0.1, false)
	state.source = "kit"; reset.tick(0.1, false)
	T.equal(reset.ready(), false)
end)

-- Better Partner: wait for VISE's game font without hiding the wheel itself.
-- SPDX-License-Identifier: GPL-3.0-or-later
local Font = {}

function Font.new(draw: any, gameui: any, grace: number?): any
	local out = {}
	local age, since = 0.0, 0.0
	local limit = grace or 5.0
	local function native(): boolean
		local ui = if type(gameui) == "function" then gameui() else gameui
		return type(ui) == "table" and type(ui.game_atlas) == "function"
			and type(draw.state) == "table" and draw.state.backend == "game"
	end
	local function source(): string?
		return if type(draw.font_source) == "function" then draw.font_source() else nil
	end
	function out.ready(): boolean
		return source() ~= "kit" or not native() or age >= limit
	end
	function out.tick(dt: number, active: boolean)
		local current = source()
		if current == "game" then
			age, since = 0.0, 0.0
			return
		end
		if current ~= "kit" or not native() or age >= limit then
			return
		end
		age += dt
		if active then
			since = 0.0
			return
		end
		since += dt
		if since >= 1.0 then
			local elapsed = since
			since = 0.0
			-- The kit throttles by frame time, not wall time; pass the idle interval.
			draw.begin_frame(elapsed)
			draw.end_frame()
		end
	end
	return out
end

return Font

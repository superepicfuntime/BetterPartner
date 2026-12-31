-- Better Partner: an order about a car is chosen in the wheel first, the car after. The wheel closes, the car you look at
-- lights up (gold: your partner can take it, red: no, and why), D-pad right takes it, B calls it off.
-- SPDX-License-Identifier: GPL-3.0-or-later
return function(d: any): any
	local call, log, words, Steal = d.call, d.log, d.words, d.steal
	local Draw, title = d.draw or require("ui_kit_draw"), d.title or require("partner_title")
	-- at the wheel the view stays on your own car: one beside it counts
	local P: any = { last_s = 30.0, look_s = 0.1, again_s = 3.0, rest_s = 0.3, wide = 2.2,
		 gold = { 80, 58, 8 }, red = { 80, 5, 4 } }
	-- What B does in the game: ducking in a car, the choices at hand on foot (measured). Not while a car is being chosen.
	-- The last one is crouching: on foot, a short press of B.
	local OURS = { 0xDB096B85, 0x5B3690F2, 0x3B24C470, 0xB28318C0, 0xD10A3A36, 0x0522B243 }
	-- And what D-pad right does: the indicator first of all, the lights, the roof, the firing mode...
	for _, control in { 0xC870B7ED, 0xF1301666, 0x3E7CF9A4, 0xB985AA5E, 0xB73BCA77, 0xC1989F95, 0x73846677, 0xEED15F18 } do
		table.insert(OURS, control)
	end
	local WHY: { [string]: string } = { steal_tracker = "w_tracker", sell_own = "w_own", sell_limit = "w_limit",
		sell_story = "w_unsold",
		sell_bags = "w_loaded", steal_far = "w_far", steal_cloner = "pick_cloner", steal_shut = "pick_shut",
		haul_empty = "w_haul_empty", boot_far = "w_boot_far", boot_locked = "w_boot_locked" }
	-- not lit at all: the traffic
	local TAKEN: { [string]: boolean } = { steal_taken = true, no_car = true, steal_wreck = true, steal_yours = true }

	local function light(car: any, on: boolean, c: { number })
		if d.valid(car) then
			call("GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY", "h,b,v3->", car, on, c[1], c[2], c[3])
		end
	end

	local function hush()
		for _, control in OURS do
			call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
		end
	end

	-- The choice is over on a press: that same press must not reach the game.
	local function keep()
		P.held, P.rest = true, P.rest_s
	end

	function P.stop()
		if P.lit ~= nil then
			light(P.lit, false, P.gold)
		end
		P.order, P.car, P.lit, P.no = nil, nil, nil, nil
	end

	-- The wheel on a keyboard: a runner's mouse turns the camera itself, whatever the look controls say. What it turned since
	-- the last tick moves the pointer, and the camera is put back. m: the wheel's own table. As the right stick: right, down.
	P.backend = vise.input.pad_backend
	-- Which device is in use, for the marks shown. The runner's own controller passes through the title's input too, for a
	-- frame or so: the keyboard is only believed when it stays.
	P.kb, P.kb_s = false, 0.0
	function P.device(dt: number)
		if P.backend() == "gameinput" then
			P.kb_s += dt
			P.kb = P.kb or P.kb_s > 0.12
			local me = d.player()
			P.seated = me ~= nil and d.car_of(me) ~= nil
		else
			P.kb_s = 0.0
			if P.kb and (vise.input.pad_is_down("DPAD_RIGHT") or vise.input.pad_is_down("B")) then
				P.kb = false
			end
		end
	end
	-- vodka's own keys (bindings.ini), as it hands them out: it follows the game's layout, so B and X move with the seat
	-- (measured on foot and at the wheel). Arrows stay arrows.
	P.foot = { btn_b = "CTRL", btn_x = "R" } :: { [string]: string }
	P.keys = { btn_a = "SPACE", btn_b = "R", btn_x = "X", btn_y = "F", btn_lb = "TAB", btn_rb = "Q", btn_lt = "RMB",
		btn_rt = "LMB", btn_r3 = "C",
		btn_rs = "MOUSE", btn_dpad_right = "E" } :: { [string]: string }
	local function letters(name: string): string?
		return if not P.kb then nil elseif name == "btn_rs" and words("pick_ok") == "VALIDER" then "SOURIS" elseif name == "btn_a"
			and words("pick_ok") == "VALIDER" then "ESPACE"
			else if P.seated then P.keys[name] else P.foot[name] or P.keys[name]
	end
	-- A PlayStation controller: its own marks, drawn here (the atlas only has the Xbox ones).
	local INK, SAY = { 28, 28, 33 }, { btn_lb = "L1", btn_rb = "R1", btn_lt = "L2", btn_rt = "R2" } :: { [string]: string }
	function P.station(): boolean
		local kind = if vise.input.pad_type ~= nil then vise.input.pad_type() else nil
		return kind == "dualsense" or kind == "dualshock"
	end
	local function shape(name: string, x: number, y: number, w: number, h: number, c: { number }): boolean
		local a = c[4] or 1
		local ink, white = { INK[1], INK[2], INK[3], a }, { 249, 249, 249, a }
		if SAY[name] ~= nil then
			Draw.round_rect(x, y, w, h, h * 0.3, ink)
			Draw.round_rect(x + h / 15, y + h / 15, w - h / 7.5, h - h / 7.5, h * 0.25, white)
			Draw.text(SAY[name], x + w / 2, y + h * 0.2, { size = h * 0.62, face = "heavy", color = ink, align = "center" })
			return true
		elseif name ~= "btn_a" and name ~= "btn_b" and name ~= "btn_x" and name ~= "btn_y" then
			return false
		end
		local cx, cy, r, t = x + w / 2, y + h / 2, h * 0.24, h * 0.08
		Draw.shape("circle", x, y, w, h, ink)
		Draw.shape("circle", x + h / 15, y + h / 15, w - h / 7.5, h - h / 7.5, white)
		if name == "btn_a" then
			Draw.line(cx - r, cy - r, cx + r, cy + r, t, ink)
			Draw.line(cx - r, cy + r, cx + r, cy - r, t, ink)
		elseif name == "btn_b" then
			Draw.shape("circle", cx - r * 1.1, cy - r * 1.1, r * 2.2, r * 2.2, ink)
			Draw.shape("circle", cx - r * 1.1 + t, cy - r * 1.1 + t, r * 2.2 - t * 2, r * 2.2 - t * 2, white)
		elseif name == "btn_x" then
			Draw.frame(cx - r, cy - r, r * 2, r * 2, t, ink)
		else
			Draw.line(cx, cy - r * 1.1, cx + r * 1.1, cy + r * 0.8, t, ink)
			Draw.line(cx + r * 1.1, cy + r * 0.8, cx - r * 1.1, cy + r * 0.8, t, ink)
			Draw.line(cx - r * 1.1, cy + r * 0.8, cx, cy - r * 1.1, t, ink)
		end
		return true
	end
	-- As Draw.button_size and Draw.icon, with the key's letters on a keyboard.
	function P.size(name: string, h: number): (number, number)
		local key = letters(name)
		if key == nil then
			return Draw.button_size(name, h)
		end
		return math.max(h, Draw.measure(key, h * 0.72, "heavy") + h * 0.5), h
	end
	function P.icon(name: string, x: number, y: number, w: number, h: number, c: { number })
		local key = letters(name)
		if key == nil then
			if not (P.station() and shape(name, x, y, w, h, c)) then
				Draw.icon(name, x, y, w, h, c)
			end
			return
		end
		local a = c[4]
		Draw.round_rect(x, y, w, h, h * 0.2, { 249, 249, 249, a })
		Draw.text(key, x + w / 2, y + h * 0.5 - h * 0.72 * 0.55,
			{ size = h * 0.72, face = "heavy", color = { 28, 28, 33, a }, align = "center" })
	end
	-- One mark of the wheel, its middle at cx, cy; a long key grows to the left, inside its tile.
	function P.mark(name: string, cx: number, cy: number, h: number, a: number)
		local w, t = P.size(name, h)
		if w > h and P.kb and name ~= "btn_rs" then
			cx -= (w - h) / 2
		end
		P.icon(name, cx - w / 2, cy - t / 2, w, t, { 255, 255, 255, a })
	end
	P.turn = 0.06      -- radians for a pointer at the rim
	P.creep = 0.0004   -- less in one tick is the camera's own motion
	function P.mouse(m: any): (number, number)
		if P.backend() ~= "gameinput" then
			m.mouse = nil
			return 0, 0
		end
		local yaw, pitch = call("CAMERA::GET_GAMEPLAY_CAM_RELATIVE_HEADING", "->f32"),
			call("CAMERA::GET_GAMEPLAY_CAM_RELATIVE_PITCH", "->f32")
		if type(yaw) ~= "number" or type(pitch) ~= "number" then
			return 0, 0
		end
		local at = m.mouse
		if at == nil then
			m.mouse = { yaw = yaw, pitch = pitch, x = 0, y = 0 }
			return 0, 0
		end
		local right, down = -((yaw - at.yaw + math.pi) % (2 * math.pi) - math.pi), at.pitch - pitch
		if math.abs(right) + math.abs(down) > P.creep then
			at.x += right / P.turn
			at.y += down / P.turn
			local far = math.sqrt(at.x * at.x + at.y * at.y)
			if far > 1 then
				at.x, at.y = at.x / far, at.y / far
			end
			call("CAMERA::_CAM_SET_GAMEPLAY_RELATIVE_HEADING_AND_PITCH", "f32,f32,f32->", at.yaw, at.pitch, 0.0) -- 0: at once
		end
		return at.x, at.y
	end

	-- To the fence: a car your partner may use without breaking in, with bags in its boot or on them.
	local function no_haul(car: string, me: string, pal: string): string?
		if table.find(d.boot.cars(pal), car) == nil then
			return if call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car) ~= 1 then "boot_locked" else "haul_empty"
		elseif not d.usable(car, pal, math.huge) then
			return "steal_taken"
		elseif d.apart(pal, car) > d.near_m() then
			return "boot_far"
		end
		local store = if d.boot.holds(pal) then nil else d.boot.look(car)
		return if d.boot.holds(pal) or store ~= nil and store.bags > 0 then nil else "haul_empty"
	end

	-- Whether the car is still to be chosen for that order. Not when your partner is at the wheel of a good one already.
	function P.wants(order: string?, me: string?, pal: string?): boolean
		if order ~= "follow" and order ~= "sell" and order ~= "haul" or me == nil or pal == nil then
			return false
		end
		local seat = d.car_of(pal)
		if seat == nil or seat == d.car_of(me) or not d.drives(pal, seat) then
			return true
		end
		return order == "haul" and no_haul(seat, me, pal) ~= nil
	end

	-- "Car to sell" in the wheel: a car that cannot be sold does not grey it, another one can still be chosen. What stops any sale does.
	function P.other(no: string?, me: string?, pal: string?): boolean
		return no ~= "sell_later" and no ~= "sell_busy" and no ~= "sell_limit" and no ~= "failed" and P.wants("sell", me, pal)
	end

	-- Why your partner cannot take that car, or nil.
	local function refusal(car: string, me: string, pal: string): string?
		if P.order == "sell" then
			local _, _, no = Steal.sale.choose(car, me, pal)
			return no
		elseif P.order == "haul" then
			return no_haul(car, me, pal)
		end
		local _, no = Steal.choose(car, me, pal)
		return no
	end

	local function look(me: string, pal: string)
		local car = d.aimed()
		if car ~= nil and call("ENTITY::IS_ENTITY_A_PED", "h->b", car) == true then
			car = d.car_of(car)
		end
		if car == nil or car == d.car_of(me) or call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", car) ~= true then
			car = Steal.looked_at(me, nil, if d.car_of(me) ~= nil then P.wide else 1.0)
		end
		if car ~= P.car or P.checked >= P.again_s then
			P.checked = 0.0
			P.car, P.no = car, if car ~= nil then refusal(car, me, pal) else nil
			if P.no ~= nil and TAKEN[P.no] then
				P.car = nil
			end
		end
		if P.lit ~= P.car then
			if P.lit ~= nil then
				light(P.lit, false, P.gold)
			end
			P.lit = P.car
		end
	end

	local function show(dt: number)
		Draw.begin_frame(dt)
		Draw.set_alpha(math.min(1, P.age / 0.15))
		local x, y = Draw.width() / 2, Draw.height() * 0.80
		local text = words(if P.car == nil then "pick_none" elseif P.no ~= nil then WHY[P.no] or "pick_no"
			else "pick_" .. P.order)
		Draw.shape("soft", x - 260, y - 40, 520, 120, { 8, 7, 12, 0.55 })
		title(text, x, y, 32, 420, if P.car == nil then { 190, 190, 196, 1 } elseif P.no ~= nil then { 240, 92, 84, 1 }
			else { 255, 255, 255, 1 })
		local hints: { any } = { { "btn_b", words("pick_off") } }
		if P.car ~= nil and P.no == nil then
			table.insert(hints, 1, { "btn_dpad_right", words("pick_ok") })
		end
		local all = -34
		for _, hint in hints do
			hint.w, hint.h = P.size(hint[1], 28)
			hint.wide = Draw.measure(hint[2], 23, "condensed")
			all += hint.w + 10 + hint.wide + 34
		end
		local left = x - all / 2
		for _, hint in hints do
			P.icon(hint[1], left, y + 49 - hint.h / 2, hint.w, hint.h, { 255, 255, 255, 1 })
			title(hint[2], left + hint.w + 10 + hint.wide / 2, y + 40, 23, 380, { 220, 220, 226, 1 })
			left += hint.w + 10 + hint.wide + 34
		end
		Draw.set_alpha(1)
		Draw.end_frame()
	end

	-- Every tick, after the wheel: what the wheel gave, if anything. Gives the order to start now; its car is in P.target.
	function P.tick(dt: number, picked: string?, now: any): string?
		P.target = nil
		P.device(dt)
		if picked == nil and P.order == nil and not P.held then
			return nil -- nothing to choose: next to no cost
		end
		local me, pal = d.player(), d.partner()
		if picked ~= nil then
			P.stop()
			if not P.wants(picked, me, pal) then
				return picked
			end
			P.order, P.age, P.checked, P.looked, P.up = picked, 0.0, 0.0, P.look_s, false
			P.b_up = false
			log("pick: which car, for " .. picked)
			return nil
		elseif P.order == nil then
			if P.held then
				local down = vise.input.pad_is_down("B") or vise.input.pad_is_down("DPAD_RIGHT")
				P.rest = if down then P.rest_s else P.rest - dt -- some, crouching for one, come when the button is let go
				P.held = P.rest > 0
				hush()
			end
			return nil
		end
		P.age += dt
		hush()
		local b = vise.input.pad_is_down("B")
		if b and P.b_up then
			log("pick: called off")
			P.stop()
			now.quiet = true
			keep()
			return nil
		end
		P.b_up = not b
		P.checked += dt
		P.looked += dt
		local down = vise.input.pad_is_down("DPAD_RIGHT")
		local pressed = down and P.up
		P.up = not down
		now.quiet = true -- the button is ours for now: no wheel, nor the game's own lines
		if me == nil or pal == nil or P.age > P.last_s then
			log("pick: over, " .. (if P.age > P.last_s then "nothing chosen" else "you or your partner are gone"))
			P.stop()
			return nil
		end
		if P.looked >= P.look_s or pressed then
			P.looked = 0.0
			if pressed then
				P.checked = P.again_s -- things may have changed since
			end
			look(me, pal)
		end
		if pressed then
			local order, car, no = P.order, P.car, P.no
			if car ~= nil and no == nil then -- else the screen says why already
				log("pick: this car, for " .. order)
				P.stop()
				keep()
				P.target = car
				return order
			end
		end
		if P.lit ~= nil then
			light(P.lit, true, if P.no ~= nil then P.red else P.gold)
		end
		if d.settings == nil or d.settings("prompts") ~= false and d.settings("picker_prompts") ~= false then
			show(dt)
		end
		return nil
	end

	return P
end

-- Better Partner: while your partner holds the door, a hostage who makes a run for it is threatened and sent back.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Only people already held up count, so never a passer-by or an officer. Your partner aims and speaks, and never fires.
-- An order is only ever given to someone who is up and running, never to someone still on the floor.
local G: any = {}

G.SETTINGS = {
	poll_s = 0.1,
	reach = 14.0,    -- from your partner, in metres
	settled_s = 1.0, -- held up that long: this is their place
	home = 0.9,      -- back at their place
	least_s = 1.2,   -- shortest threat: caught one step away, they still have to turn round
	back_s = 12.0,   -- longest walk back
	rest_s = 6.0,    -- then left alone that long, if it did not work
	line_s = 3.5,    -- between two threats
	aim_s = 1.5,     -- still aimed at, once the last one is back
	walk = 1.4,
	sit_s = 6.0,     -- at their place but still on their feet: aimed at that long
	blink_s = 1.0,   -- your partner may look busy for a moment while aiming
	step = 2.2,      -- steps towards them, then back to the door, still aiming
	gap = 2.0,       -- never nearer to them than that
	leg_s = 4.0,     -- longest time for either way
}
-- The game's own words for it.
G.LINES = {
	[0x072B3FF4] = { 0x1BDDF5A8, 0x3CDF2343, 0x9A2060E4, 0xF8A83A2E, 0xED220F7B },
	[0xD058819F] = { 0x58AF2652, 0x78FC4C52, 0x89DBECB5 },
}
G.random = math.random

local NONE = string.rep("\0", 16)
local FULL_AUTO, BARE = 0xD6FF6D61, 0x5595784F
local call: any, log: any = nil, nil
local S: any

local function fresh()
	S = { t = 0.0, wait = 0.0, people = {}, aim = nil, said = -99.0, last = 0, on = false }
end
fresh()

function G.setup(o: any)
	call, log = o.call, o.log
	fresh()
end

function G.state(): any
	return S
end

local function at(ped: string): (number, number, number)
	local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	return x or 0.0, y or 0.0, z or 0.0
end

local function far(ax: number, ay: number, bx: number, by: number): number
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- Everybody around you. The game's list is only good during this tick, so it is copied at once.
function G.around(me: string): { string }
	local out, cell = {}, buffer.create(16)
	call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, cell, -1)
	local a = buffer.readu32(cell, 4) * 4294967296 + buffer.readu32(cell, 0)
	local head = if a ~= 0 then vise.memory.read(a, 0x28) else nil
	local n = if head ~= nil then math.min(buffer.readu32(head, 8), 32) else 0
	local raw = if n > 0 then vise.memory.read(a + 0x28, 16 * n) else nil
	if raw ~= nil then
		for i = 0, n - 1 do
			local h = buffer.readstring(raw, 16 * i, 16)
			if h ~= NONE then
				table.insert(out, h)
			end
		end
	end
	return out
end

local function let_go(p: any)
	if p.back ~= nil then
		p.back = nil
		if call("ENTITY::DOES_ENTITY_EXIST", "h->b", p.ped) == true then
			call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", p.ped, false)
		end
	end
end

-- `mine`: your partner's hands are still ours (no order has taken over).
function G.stop(mine: boolean?)
	for _, p in S.people do
		let_go(p)
	end
	if S.aim ~= nil and mine and call("ENTITY::DOES_ENTITY_EXIST", "h->b", S.aim.pal) == true then
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", S.aim.pal, false, false)
	end
	S.people, S.aim, S.on, S.busy = {}, nil, false, nil
end

local function on_post(pal: string): boolean
	return call("PED::IS_PED_DEFENSIVE_AREA_ACTIVE", "h,b->b", pal, false) == true
		or call("PED::IS_PED_DEFENSIVE_AREA_ACTIVE", "h,b->b", pal, true) == true
end

local function speak(pal: string)
	if S.t - S.said < G.SETTINGS.line_s or (call("AUDIO::_GET_PLAYING_SPEECH_CONTEXT", "h->u32", pal) or 0) ~= 0 then
		return
	end
	local who = call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")
	local lines = G.LINES[if type(who) == "number" then who % 4294967296 else 0]
	if lines == nil then
		return
	end
	local i = math.clamp(math.floor(G.random() * #lines) + 1, 1, #lines)
	if lines[i] == S.last then
		i = i % #lines + 1
	end
	S.said, S.last = S.t, lines[i]
	local b = buffer.create(0x60)
	buffer.writeu32(b, 0x10, lines[i])
	buffer.writei32(b, 0x18, -1)
	buffer.writeu32(b, 0x1C, 0xA7D938A5)
	buffer.writeu32(b, 0x24, 4)
	buffer.writeu32(b, 0x28, 2)
	buffer.writeu32(b, 0x40, 2)
	buffer.writeu32(b, 0x44, 0x00010101)
	log(string.format("door: threat %08X %s", lines[i], tostring(call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", pal,
		b) == true)))
end

local function walk_aiming(a: any, x: number, y: number)
	-- No flag: aims, does not fire. The aim only lasts as long as the walk, so there is always one going on.
	call("TASK::TASK_GO_TO_COORD_WHILE_AIMING_AT_ENTITY", "h,v3,h,f32,f32,i32,i32,u32,h->", a.pal, x, y, a.z, a.at, 1.0, 0.5, 0,
		0, FULL_AUTO, NONE)
	a.tx, a.ty, a.leg = x, y, S.t
end

local function forward(a: any)
	local hx, hy = at(a.at)
	local d = far(a.x, a.y, hx, hy)
	local go = math.clamp(d - G.SETTINGS.gap, 0.7, G.SETTINGS.step)
	a.out = true
	walk_aiming(a, a.x + (hx - a.x) / math.max(d, 0.1) * go, a.y + (hy - a.y) / math.max(d, 0.1) * go)
end

local function aim(pal: string, ped: string)
	local a = S.aim
	if a ~= nil and a.at == ped then
		local x, y = at(pal)
		if far(x, y, a.tx, a.ty) < 0.7 or S.t - a.leg > G.SETTINGS.leg_s then
			if a.out then
				a.out = false
				walk_aiming(a, a.x, a.y)
			else
				forward(a)
			end
		end
		return
	end
	local b = buffer.create(16)
	call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", pal, b, 0, true)
	local w = buffer.readu32(b, 0)
	if w == 0 or w == BARE then
		return
	end
	local x, y, z = at(pal)
	if a ~= nil then
		a.at = ped -- another one: the door stays where it was
	else
		a = { pal = pal, at = ped, t = S.t, x = x, y = y, z = z }
		S.aim = a
	end
	forward(a)
end

local function send_back(p: any)
	call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", p.ped, true)
	call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", p.ped, p.x, p.y, p.z, G.SETTINGS.walk, NONE, false, 0, 0.0)
end

local function look(me: string, pal: string)
	local C = G.SETTINGS
	local jx, jy, jz = at(pal)
	local seen, near, best = {}, nil, 999.0
	for _, ped in G.around(me) do
		if ped ~= me and ped ~= pal then
			seen[ped] = true
			local p = S.people[ped]
			local held = call("PED::_IS_PED_INTIMIDATED", "h->b", ped) == true
			if p == nil and held then
				p = { ped = ped, since = S.t, n = 0, rest = 0.0 }
				S.people[ped] = p
			end
			if p ~= nil then
				local x, y, z = at(ped)
				local d = far(x, y, jx, jy)
				local inside = call("INTERIOR::GET_INTERIOR_FROM_COLLISION", "v3->i32", x, y, z)
				if call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true then
					let_go(p)
					S.people[ped] = nil
				elseif held then
					p.up, p.sit = nil, nil
					if p.back ~= nil then
						log(string.format("door: down again, %.1f m from their place", far(x, y, p.x, p.y)))
						let_go(p)
					elseif p.x == nil and S.t - p.since >= C.settled_s and inside ~= 0 then
						p.x, p.y, p.z, p.room = x, y, z, inside
					end
				elseif p.x == nil then
					p.since = S.t
				elseif inside == 0 then -- out already: not worth leaving the door
					if p.back ~= nil then
						log("door: got away")
					end
					let_go(p)
					S.people[ped] = nil
				elseif p.back ~= nil then
					local left = far(x, y, p.x, p.y)
					if left <= C.home and S.t - p.back >= C.least_s or S.t - p.back > C.back_s then
						log(string.format("door: %s, %.1f m from their place, %.1f s", if left <= C.home then "back"
							else "would not go back", left, S.t - p.back))
						if left > C.home then
							p.rest = S.t + C.rest_s
						else
							p.sit = S.t + C.sit_s
						end
						let_go(p)
					end
				elseif S.t >= p.rest and d <= C.reach and math.abs(z - jz) < 2.5 then
					-- A cashier sent to a till walks too: only a flight counts, or a run at the door.
					local runs = call("PED::IS_PED_FLEEING", "h->b", ped) == true
					if not runs and p.d ~= nil and p.at ~= nil and S.t > p.at then
						runs = (p.d - d) / (S.t - p.at) > 1.8 and far(x, y, p.x, p.y) > 1.5
					end
					if runs then
						p.up = p.up or S.t
						if S.t - p.up >= 0.15 then
							p.n += 1
							p.back, p.up, p.sit = S.t, nil, nil
							log(string.format("door: one runs, %.1f m from the partner, %.1f m from their place, time %d", d,
								far(x, y, p.x, p.y), p.n))
							send_back(p)
						end
					else
						p.up = nil
					end
				end
				p.d, p.at = d, S.t
				if p.sit ~= nil and S.t > p.sit then
					p.sit = nil
				end
				if (p.back ~= nil or p.sit ~= nil) and d < best then
					near, best = ped, d
				end
			end
		end
	end
	for ped, p in S.people do
		if seen[ped] then
			p.lost = nil
		elseif p.back ~= nil and S.t - (p.lost or S.t) < C.blink_s then -- the list holds 32 people and may miss one for a moment
			p.lost = p.lost or S.t
		else
			if p.back ~= nil then
				log("door: lost sight of one")
			end
			let_go(p)
			S.people[ped] = nil
		end
	end
	if near ~= nil then
		aim(pal, near)
		speak(pal)
		if S.aim ~= nil then
			S.aim.t = S.t
		end
	elseif S.aim ~= nil then
		local a = S.aim
		local x, y = at(pal)
		local home = far(x, y, a.x, a.y) < 0.8
		if a.out and S.t - a.t > 0.5 and call("ENTITY::DOES_ENTITY_EXIST", "h->b", a.at) == true then
			a.out = false
			walk_aiming(a, a.x, a.y)
		end
		if S.t - a.t > C.aim_s and home or S.t - a.t > C.aim_s + C.leg_s then
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", pal, false, false)
			S.aim = nil
			log("door: at the door again, post kept: " .. tostring(on_post(pal)))
		end
	end
end

-- Aiming at someone already counts as combat for the game: then only somebody fighting your partner is a fight.
local function fights(pal: string): boolean
	if call("PED::IS_PED_IN_COMBAT", "h,h->b", pal, NONE) ~= true then
		return false
	elseif S.aim == nil then
		return true
	end
	local x, y, z = at(pal)
	local n = call("PED::COUNT_PEDS_IN_COMBAT_WITH_TARGET_WITHIN_RADIUS", "h,v3,f32,i32->i32", pal, x, y, z, 40.0, 0)
	return type(n) == "number" and n > 0
end

-- `free`: the mod is on and no order of ours is running.
function G.tick(dt: number, free: boolean)
	S.t += dt
	S.wait += dt
	if not free then
		if S.on then
			G.stop(false)
		end
		return
	end
	if S.wait < G.SETTINGS.poll_s then
		return
	end
	S.wait = 0.0
	local me, pal = call("PLAYER::PLAYER_PED_ID", "->h"), call("PLAYER::_GET_PARTNER_PED", "->h")
	local why: string? = nil
	if me == nil or me == NONE or pal == nil or pal == NONE or call("ENTITY::IS_ENTITY_DEAD", "h->b", pal) == true then
		why = "nobody"
	elseif call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") ~= true then
		why = "apart"
	elseif not on_post(pal) then
		why = "no post"
	elseif fights(pal) then
		why = "a fight"
	end
	if why ~= nil then
		S.busy = S.busy or S.t
		if S.on and (S.aim == nil or why == "nobody" or S.t - S.busy >= G.SETTINGS.blink_s) then
			if S.aim ~= nil then
				log("door: stops, " .. why)
			end
			G.stop(false)
		end
		return
	end
	S.busy = nil
	S.on = true
	look(me, pal)
end

return G

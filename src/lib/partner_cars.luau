-- Better Partner: the cars (follow me in a car, the car to sell).
-- SPDX-License-Identifier: GPL-3.0-or-later
return function(env: any): any
local CONFIG = env.CONFIG
local words = env.words
local log = env.log
local call = env.call
local say = env.say
local valid = env.valid
local alive = env.alive
local position = env.position
local distance = env.distance
local apart = env.apart
local player = env.player
local partner_ped = env.partner_ped
local car_of = env.car_of
local wheel_free = env.wheel_free
local drives = env.drives
local aimed = env.aimed
local cars_near = env.cars_near
local usable = env.usable
local Boot = env.Boot
local set_armed = env.set_armed
local set_deaf = env.set_deaf

local Steal: any = {
	TRACKER_SLOT = 0x8C570222,
	TRACKERS = { [0x8BC8BE8D] = "basic", [0x3A402C7E] = "tier 2", [0xBCD8A25F] = "advanced", [0x2147F71C] = "tier 4",
		[0x6CFDDD3E] = "military" },
	walk_s = 90.0,          -- to the car at most
	still_s = 4.0,          -- standing about, not at work on the door: ask again
	tries = 3,
	shut_s = 6.0,           -- pulling at a door that does not open
	blow_s = 4.0, blows = 2, -- a blow that does not land is tried once more
	reach_s = 0.7,          -- from the broken window to the lock inside
	gaze_m = 60.0,
	work_s = 40.0,          -- at the door at most
	start_s = 12.0,         -- for the hotwiring, before the first driving task
	dead_s = 30.0,          -- engine still off after this: it will not start
	gap_m = 8.0, park_m = 25.0,
	top = 70.0,             -- m/s: never faster than this to catch up
	gentle = 1 + 2 + 8 + 16 + 32 + 64 + 256 + 512, -- no blocking, ramming, spinning you out, overtaking
	near_m = 20.0, far_m = 100.0, -- help for their car: none up to the first, all of it from the second
	power = 1.5, faster = 50.0,   -- at most this much more power (1 = twice), and % of top speed
	lost_m = 110.0, last_m = 160.0, -- too far: put back on your tracks, out of your sight; at the second distance in any case
	halt_s = 3.0, halt_m = 65.0,    -- crashed or stuck this long while you drive on: sooner, from this distance
	back_m = 60.0, back_s = 2.0,    -- that far behind you, and not again before this long
	other_s = 10.0,         -- blocked while chasing: follows by the streets this long
	NO_PICK = 8,            -- the mark of a person who has no lock pick
	pick_s = 5.0, open_s = 0.3, let_go_s = 5.0, -- at the lock; then at rest before opening the door; longest wait for that
	permit_s = 0.5,         -- before the game counts the permission
	out_s = 1.0,            -- you have been out of your car this long
	park_s = 12.0, brake_s = 6.0,
}

do
local NOBODY = string.rep("\0", 16)

local function ask(name: string, car: string): boolean
	return call("VEHICLE::" .. name, "h->b", car) == true
end

local function speed(h: string): number
	return tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", h)) or 0.0
end

local function occupied(car: string, but: string): boolean
	for seat = -1, 2 do
		local who = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, seat)
		if who ~= but and alive(who) then
			return true
		end
	end
	return false
end

-- Why your partner cannot take this car, or nil. `mine`: one of you has used it, so it is no theft.
function Steal.refusal(car: any, me: string, partner: string, mine: boolean, reach: number): string?
	if not alive(car) or call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", car) ~= true then
		return "no_car"
	elseif drives(partner, car) then
		return nil
	elseif car == car_of(me) then
		return "steal_yours"
	elseif occupied(car, partner) or not wheel_free(car) then
		return "steal_taken"
	elseif call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false) ~= true then
		return "steal_wreck"
	elseif apart(partner, car) > reach then
		return "steal_far"
	elseif mine then
		return nil
	end
	local item = tonumber(call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->i32", car, Steal.TRACKER_SLOT))
	local lock = tonumber(call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car))
	if item == nil or lock == nil then
		return "steal_unsure" -- not readable: never a tracked car by mistake
	end
	item %= 4294967296
	local keyless, shut = ask("_SUPPORTS_VEHICLE_KEYS", car), ask("_VEHICLE_IS_KEY_LOCKED", car)
	log(string.format("car: tracker %s, lock %d, keyless %s, needs a key %s, alarm on %s",
		Steal.TRACKERS[item] or string.format("%08X", item), lock, tostring(keyless), tostring(shut),
			tostring(ask("IS_VEHICLE_ALARM_ACTIVATED", car))))
	if Steal.TRACKERS[item] ~= nil then
		return "steal_tracker"
	elseif lock == 2 or lock == 8
		or lock == 3 and call("VEHICLE::_GET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h->b", car, partner) == true then
		return "steal_shut"
	elseif item ~= 0 and item ~= 4294967295 then
		return "steal_unsure" -- something is fitted there that is not known
	elseif keyless and shut then
		return "steal_cloner" -- the game does not let anyone hotwire these
	end
	return nil
end

-- The car nearest the middle of your view, or nil.
function Steal.looked_at(me: string, but: any, wide: number?): string?
	local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
	local pitch, _, yaw = call( -- in radians, seen in play
		"CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
	if type(x) ~= "number" or type(pitch) ~= "number" then
		return nil
	end
	local fx, fy, fz = -math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch)
	local best, least = nil :: string?, wide or 1.0
	for i, car in cars_near(me) do
		local at = if i <= 24 and car ~= but and car ~= car_of(me) then position(car) else nil
		if at ~= nil then
			local dx, dy, dz = at.x - x, at.y - y, at.z - z
			local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.1)
			local off = math.acos(math.clamp((dx * fx + dy * fy + dz * fz) / d, -1, 1)) / (math.atan(2.2 / d) + 0.05)
			-- choosing a car: the traffic in between is looked through
			if d <= Steal.gaze_m and off < least and (wide == nil or wheel_free(car)) then
				best, least = car, off
			end
		end
	end
	return best
end

-- The car, or nothing and why not.
function Steal.choose(target: string?, me: string, partner: string): (string?, string?)
	local last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
	local own = call("PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", partner)
	if target ~= nil and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", target) == true then
		local no = Steal.refusal(target, me, partner, target == last or target == own, CONFIG.known_car_m)
		return if no == nil then target else nil, no
	end
	local seen = Steal.looked_at(me, last)
	if seen ~= nil then
		local no = Steal.refusal(seen, me, partner, seen == own, CONFIG.known_car_m)
		log("car: the one you look at" .. (if no ~= nil then ", " .. no else ""))
		return if no == nil then seen else nil, no
	end
	if own ~= last and own ~= car_of(me) and Steal.refusal(own, me, partner, true, CONFIG.car_scan_m) == nil then
		return own, nil
	end
	local why: string? = nil
	for i, car in cars_near(me) do
		if i > 24 then
			break
		end
		if car ~= last and car ~= car_of(me)
			and call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", (call("ENTITY::GET_ENTITY_MODEL", "h->u64", car))) == true
			and ask("IS_VEHICLE_STOPPED", car) then
			local no = Steal.refusal(car, me, partner, false, CONFIG.car_scan_m)
			if no == nil then
				return car, nil
			elseif no ~= "steal_taken" and no ~= "steal_far" and no ~= "steal_wreck" then
				why = why or no -- the closest one that was only out of reach for lack of a tool
			end
		end
	end
	return nil, why or "no_car"
end

local function enter(j: any)
	local s = j.steal
	s.since, s.still, s.tried = 0.0, 0.0, s.tried + 1
	call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", j.partner, s.car, -1, -1, 2.0, 0)
end

local function follow(j: any)
	local s = j.steal
	s.since, s.still = 0.0, 0.0
	s.pace = nil
	call("PED::SET_DRIVER_ABILITY", "h,f32->", j.partner, 1.0)
	call("PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", j.partner, 1.0)
	-- Following and escorting plan a way round by the streets, away from you; chasing stays on your car.
	if s.other then
		call("TASK::TASK_VEHICLE_FOLLOW", "h,h,h,f32,u32,i32,b->", j.partner, s.car, s.lead,
			Steal.top, CONFIG.drive_flags, math.floor(Steal.gap_m), false)
	else
		call("TASK::TASK_VEHICLE_CHASE", "h,h,i32->", j.partner, call("PLAYER::PLAYER_PED_ID", "->h"), Steal.gentle)
		call("TASK::SET_TASK_VEHICLE_CHASE_IDEAL_PURSUIT_DISTANCE", "h,f32->", j.partner, Steal.gap_m)
	end
end

-- The game removes parked cars it thinks nobody needs, even with your partner in them.
local function keep(s: any)
	if s.kept == nil and call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", s.car) == false then
		call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", s.car, true, true)
		s.kept = true
	end
	call("ENTITY::SET_ENTITY_LOAD_COLLISION_FLAG", "h,b->", s.car, true)
end

-- An ordinary car cannot keep up with a fast one, however well it is driven. The further behind, the more it can do;
-- close to you it is its own self again. The power has to be given in every frame.
local function help(s: any, d: number)
	local much = if d < math.huge then math.clamp((d - Steal.near_m) / (Steal.far_m - Steal.near_m), 0.0, 1.0) else 0.0
	if much > 0 or s.helped then
		call("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", "h,f32->", s.car, 1.0 + Steal.power * much)
		s.helped = much > 0
	end
	local top = math.ceil(much * 5) / 5 * Steal.faster
	if top ~= (s.top or 0.0) then
		s.top = top
		call("VEHICLE::MODIFY_VEHICLE_TOP_SPEED", "h,f32->", s.car, top)
	end
end

-- Your tracks: a road for sure, the right way round. Not in the air nor on the water.
local function remember(s: any)
	local at = position(s.lead)
	local last = s.tracks[#s.tracks]
	if at == nil or (last ~= nil and distance(at, last.at) < 8.0) or speed(s.lead) < 4.0
		or call("ENTITY::IS_ENTITY_IN_AIR", "h->b", s.lead) ~= false
			or call("ENTITY::IS_ENTITY_IN_WATER", "h->b", s.lead) ~= false then
		return
	end
	local pitch, roll, yaw = call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", s.lead, 2) -- radians
	if type(yaw) ~= "number" or math.abs(pitch) > 0.4 or math.abs(roll) > 0.3 then
		return
	end
	table.insert(s.tracks, { at = at, pitch = pitch, roll = roll, yaw = yaw })
	if #s.tracks > 40 then
		table.remove(s.tracks, 1)
	end
end

local function seen(at: any, wide: number): boolean
	return call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", at.x, at.y, at.z, wide) ~= false
end

-- Around 200 m the game takes you for separated and puts your partner away, far from here. So before that they are
-- set down again behind you, where you just drove, never in your sight.
local function bring_back(j: any, me: string, d: number, dt: number)
	local s = j.steal
	local here, you = position(s.car), position(s.lead)
	s.halt = if speed(s.car) < 2.0 and speed(s.lead) > 4.0 then (s.halt or 0.0) + dt else 0.0
	local halted = s.halt >= Steal.halt_s and d >= Steal.halt_m
	if (d < Steal.lost_m and not halted) or (s.back or math.huge) < Steal.back_s or here == nil or you == nil
		or (d < Steal.last_m and seen(here, 3.0)) then
		return
	end
	local others = cars_near(me)
	for i = #s.tracks, 1, -1 do
		local t = s.tracks[i]
		local far = distance(t.at, you)
		if far >= Steal.back_m and far < Steal.lost_m - 10.0 and not seen(t.at, 4.0) then
			local free = true
			for _, car in others do
				local at = if car ~= s.car then position(car) else nil
				if at ~= nil and distance(at, t.at) < 7.0 then
					free = false
					break
				end
			end
			if free then
				s.back, s.halt = 0.0, 0.0
				call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", s.car, t.at.x, t.at.y, t.at.z + 0.3, false, false,
					false, 0.0)
				call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", s.car, t.pitch, t.roll, t.yaw, 2, false)
				call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", s.car, false, 0, false)
				-- after the rotation, which stops it
				call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", s.car, math.clamp(speed(s.lead), 8.0, 45.0), false)
				log(string.format("car: %.0f m behind%s, back on your tracks at %.0f m", d, if halted then " and stopped" else "",
					far))
				follow(j)
				return
			end
		end
	end
end

local function release(s: any)
	if alive(s.car) then
		help(s, 0.0)
	end
	if s.kept and valid(s.car) then
		s.kept = nil
		call("ENTITY::SET_ENTITY_LOAD_COLLISION_FLAG", "h,b->", s.car, false)
		local b = buffer.create(16)
		buffer.writestring(b, 0, s.car)
		call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b)
	end
end

-- Stays at the wheel. With no task at all, the game has a partner get out again at once.
local function stay(j: any)
	j.steal.since = 0.0
	call("TASK::TASK_STAND_STILL", "h,i32->", j.partner, 12000)
end

local function strike(j: any)
	local s = j.steal
	local b = buffer.create(0x80)
	buffer.writestring(b, 0, j.partner)
	buffer.writestring(b, 0x10, s.car)
	s.blows, s.since = (s.blows or 0) + 1, 0.0
	call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", s.car)
	call("TASK::TASK_MELEE", "buf->i32", b)
end

-- Brakes.
local function hold(j: any)
	j.steal.since = 0.0
	call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", j.partner, j.steal.car, 27, 6000)
end

local function to(j: any, stage: string)
	local s = j.steal
	log(string.format("car: %s after %.1f s of %s", stage, s.age, s.stage))
	s.stage, s.age, s.since, s.still = stage, 0.0, 0.0, 0.0
end

local function out(j: any)
	call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", j.partner, j.steal.car, 0, NOBODY, 0, 0)
end

-- In line with your car, a length behind it.
local function park(j: any)
	local s = j.steal
	local at = position(s.lead)
	local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", s.lead) -- radians, as the parking task wants it
	if at == nil or type(heading) ~= "number" then
		hold(j)
		return
	end
	call("TASK::TASK_VEHICLE_PARK", "h,h,v3,f32,i32,f32,b->", j.partner, s.car,
		at.x + math.sin(heading) * Steal.gap_m, at.y - math.cos(heading) * Steal.gap_m, at.z, heading, 0, 60.0, false)
end

Steal.to, Steal.out, Steal.stay = to, out, stay
local has_sale, make_sale = pcall(require, "partner_sale") -- a car taken to a buyer; without that file, no such order
local Sale: any = if has_sale then make_sale({ valid = valid, call = call, log = log, steal = Steal, position = position,
	apart = apart, alive = alive, car_of = car_of, drives = drives, resolve = env.resolve, settings = env.settings,
	contact = env.contact, remove_contact = env.remove_contact }) else nil
Steal.sale = Sale
local has_pick, make_pick = pcall(require, "partner_pick") -- the car is chosen after the order
Steal.pick = if has_pick then make_pick({ call = call, log = log, words = words, valid = valid, aimed = aimed, player = player,
	partner = partner_ped, car_of = car_of, drives = drives, steal = Steal, boot = Boot, usable = usable,
	near_m = function() return CONFIG.known_car_m end, apart = apart, settings = env.settings }) else nil

function Steal.begin(j: any, me: string, target: string?): string?
	local now = car_of(j.partner)
	if target ~= nil and call("ENTITY::IS_ENTITY_A_PED", "h->b", target) == true then
		target = car_of(target) -- aiming at a car can find the driver
	end
	if now ~= nil and not drives(j.partner, now) and speed(now) > 1.0 then
		return "steal_stop"
	end
	if j.order == "sell" then
		if Sale == nil then
			return "failed"
		end
		local car, buyer, no = Sale.choose(target, me, j.partner)
		if car == nil then
			return no
		end
		j.steal = { car = car, stage = "enter", age = 0.0, sale = buyer }
	elseif now ~= nil and now ~= car_of(me) and drives(j.partner, now) and target == nil then
		j.steal = { car = now, stage = "enter", age = 0.0 }
	else
		local car, no = Steal.choose(target, me, j.partner)
		if car == nil then
			return no
		end
		j.steal = { car = car, stage = "enter", age = 0.0 }
	end
	local s = j.steal
	s.tracks = {}
	s.since, s.still, s.tried, s.away, s.shut, s.work = 0.0, 0.0, 0, 0.0, 0.0, 0.0
	j.stage = "steal"
	return nil
end

-- As the game offers it to you: a lock pick that works, and no emergency.
local function can_pick(j: any, me: string): boolean
	local wanted = tonumber(call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)) or 0
	return call("PED::_GET_PED_FLAG", "h,i32->b", me, Steal.NO_PICK) == false and wanted == 0
		and call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", j.steal.car) ~= 1
end

local function permit(j: any)
	local s, p = j.steal, j.partner
	s.pick, s.marked = 0.0, {}
	for _, slot in { false, true } do
		if call("PED::_GET_PED_FLAG", "h,i32->b", p, Steal.NO_PICK) == true then
			call("PED::_SET_PED_GAMEPLAY_FLAG", "h,i32,b,b->", p, Steal.NO_PICK, false, slot)
			table.insert(s.marked, slot)
		end
	end
	if call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", s.car) ~= true then
		call("VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", s.car, true)
		s.claimed = true
	end
end

-- Your partner is as before; the car too when nobody took it.
local function forbid(j: any, taken: boolean)
	local s = j.steal
	if s.marked ~= nil and alive(j.partner) then
		for _, slot in s.marked do
			call("PED::_SET_PED_GAMEPLAY_FLAG", "h,i32,b,b->", j.partner, Steal.NO_PICK, true, slot)
		end
	end
	if s.claimed and not taken and alive(s.car) then
		call("VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", s.car, false)
	end
	s.marked, s.claimed, s.pick = nil, nil, nil
end

function Steal.go(j: any, me: string)
	local s = j.steal
	set_deaf(j.partner)
	if drives(j.partner, s.car) then
		return
	end
	set_armed(j.partner, false)
	call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
	if can_pick(j, me) then
		if car_of(j.partner) == nil then
			stay(j) -- with nothing to do they would get into your car
		end
		permit(j)
	else
		enter(j)
	end
end

function Steal.cancel(j: any)
	if j.steal.marked ~= nil and alive(j.partner) and not drives(j.partner, j.steal.car) then
		call(if j.steal.picked ~= nil and j.steal.opened == nil then "TASK::CLEAR_PED_TASKS_IMMEDIATELY"
			else "TASK::CLEAR_PED_TASKS",
			"h,b,b->", j.partner, false, false) -- losing the permission at the lock, they would break the window
	end
	forbid(j, drives(j.partner, j.steal.car))
	release(j.steal)
	j.steal = nil
end

local STAGES: { [string]: (any, string, number, string?) -> (boolean, string?, boolean?) } = {}

function STAGES.enter(j, me, dt, mine)
	local s, p = j.steal, j.partner
	if drives(p, s.car) then
		stay(j) -- in this very frame
		keep(s)
		s.way = if s.blows ~= nil then "window broken" elseif s.opened ~= nil then "lock picked" else "no glass broken"
		forbid(j, true)
		log(string.format("car: in. %.1f s at the door, %s, alarm %s, engine %s", s.work,
			s.way .. (if ask("_ARE_ALL_VEHICLE_WINDOWS_UNBROKEN", s.car) then ", glass whole" else ", glass broken"),
			tostring(ask("IS_VEHICLE_ALARM_ACTIVATED", s.car)), tostring(ask("GET_IS_VEHICLE_ENGINE_RUNNING", s.car))))
		to(j, "start")
		return true
	elseif mine == s.car then
		return false, "steal_yours", true
	elseif not wheel_free(s.car) and car_of(p) ~= s.car and not s.busy then
		return false, "steal_taken", true
	end
	if s.pick ~= nil then
		s.pick += dt
		if s.pick >= Steal.permit_s then
			s.pick = nil
			enter(j)
		end
		return true
	end
	-- You at the wheel: the game may call them back to your car (after the window, seen in play). Out once, they go to the right one.
	if mine ~= nil then
		local goes = call("PED::GET_VEHICLE_PED_IS_ENTERING", "h,b->h", p, true)
		local seat = car_of(p)
		s.strayed = (s.strayed or 1.0) + dt
		if seat == nil and goes ~= mine then
			s.out = true
		elseif s.out and s.strayed >= 1.0 and not (s.opened ~= nil and not s.asked) and (goes == mine or seat == mine) then
			s.strayed = 0.0
			log("car: on the way back to yours, sent to the right one")
			enter(j)
			s.tried -= 1
			return true
		end
	end
	local tugs = call("PED::IS_PED_TRYING_TO_ENTER_A_LOCKED_VEHICLE", "h->b", p) == true
	s.busy = tugs or car_of(p) == s.car or call("PED::IS_PED_GETTING_INTO_A_VEHICLE", "h->b", p) == true
		or call("PED::_IS_PED_STEALING_VEHICLE", "h,h->b", p, s.car) == true
	-- For a partner the game never ends the work on the lock: it ends here, after the time it takes you.
	if s.marked ~= nil and call("PED::_IS_PED_STEALING_VEHICLE", "h,h->b", p, s.car) == true then
		if tugs then
			s.tugged = true
		elseif s.tugged then
			if s.picked == nil then
				log("car: at work on the lock")
			end
			s.picked = (s.picked or 0.0) + dt
		end
	end
	if s.picked ~= nil and s.picked >= Steal.pick_s and s.opened == nil then
		-- Unlocked, or without the tool, before the gesture is quite over, they go on to the window. So the gesture
		-- is ended first, at once: asked gently they work on (5 s later still, seen in play). They keep the tool until they sit.
		s.opened, s.quiet, s.busy = 0.0, 0.0, true
		call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p, false, false)
		stay(j) -- with nothing to do while you sit in your car, the game sends them back into it (5 s lost, seen in play)
		return true
	elseif s.opened ~= nil and not s.asked then
		s.opened += dt
		s.quiet = if tugs or call("PED::_IS_PED_STEALING_VEHICLE", "h,h->b", p, s.car) == true then 0.0 else s.quiet + dt
		if s.quiet >= Steal.open_s or s.opened >= Steal.let_go_s then
			s.asked = true
			call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, 1)
			call("VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", s.car, false)
			call("VEHICLE::SET_VEHICLE_NEEDS_TO_BE_HOTWIRED", "h,b->", s.car, true)
			log(string.format("car: the lock is open, %.1f s after the gesture, still at it %s, glass %s", s.opened,
				tostring(s.busy),
				if ask("_ARE_ALL_VEHICLE_WINDOWS_UNBROKEN", s.car) then "whole" else "broken"))
			enter(j)
		end
		return true
	end
	local at = position(p)
	if s.busy then
		s.work += dt
		s.shut = if tugs then s.shut + dt else 0.0
		s.pulled = s.pulled or tugs
		s.still = 0.0
		if s.shut > Steal.shut_s or s.work > Steal.work_s then
			return false, "steal_shut", true
		end
	elseif s.pulled and s.opened == nil then -- the handle gave nothing and the game lets it go
		s.pulled = false
		if s.blows ~= nil then
			return false, "steal_shut", true
		end
		if s.marked ~= nil then
			log("car: the lock pick was refused")
			forbid(j, false)
		end
		to(j, "break")
		strike(j)
	elseif at ~= nil and (s.at == nil or distance(at, s.at) > 0.5) then
		s.at, s.still = at, 0.0
	else
		s.still += dt
		if s.still > Steal.still_s then
			if s.tried >= Steal.tries then
				return false, if s.work > 0 then "steal_shut" else "steal_path", true
			end
			enter(j) -- never while at work on the door: that would start it over
		end
	end
	if s.age - s.work > Steal.walk_s then
		return false, "steal_path", true
	end
	return true
end

function STAGES.break_(j, me, dt, mine)
	local s, p = j.steal, j.partner
	if s.hit ~= nil then
		s.hit += dt
		if s.hit >= Steal.reach_s then
			call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, 1)
			call("VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", s.car, false)
			call("VEHICLE::SET_VEHICLE_NEEDS_TO_BE_HOTWIRED", "h,b->", s.car, true)
			to(j, "enter")
			s.tried = 0
			enter(j)
		end
	elseif call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", s.car, p, true, true) == true then
		local a, b = position(p), position(s.car)
		local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.car)
		local right = a ~= nil and b ~= nil and type(fx) == "number" and (a.x - b.x) * fy - (a.y - b.y) * fx > 0
		call("VEHICLE::SMASH_VEHICLE_WINDOW", "h,i32->", s.car, if right then 1 else 0)
		s.hit = 0.0
		log(string.format("car: window struck after %.1f s", s.age))
	elseif s.since > Steal.blow_s then
		if s.blows >= Steal.blows then
			return false, "steal_shut", true
		end
		strike(j)
	end
	return true
end
STAGES["break"] = STAGES.break_

-- The game hotwires the car now. A driving task too early would cut it short.
function STAGES.start(j, me, dt, mine)
	local s = j.steal
	if ask("GET_IS_VEHICLE_ENGINE_RUNNING", s.car) or s.age > Steal.start_s then
		if s.age > Steal.start_s then
			log("car: the engine is still off")
		end
		s.lead = nil
		to(j, if s.sale ~= nil then "deliver" else "wait")
		if s.sale ~= nil then
			Sale.go(j)
		end
	elseif s.since > 9.0 then
		stay(j)
	end
	return true
end

function STAGES.deliver(j, me, dt, mine)
	return Sale.step(j, me, dt, mine)
end

function STAGES.wait(j, me, dt, mine)
	local s = j.steal
	if mine ~= nil then
		s.lead = mine
		to(j, "convoy")
		follow(j)
		say("following")
	elseif s.since > 4.0 then
		stay(j)
	end
	return true
end

function STAGES.convoy(j, me, dt, mine)
	local s = j.steal
	if mine == nil then
		s.away += dt
		if s.away > Steal.out_s and (not alive(s.lead) or apart(s.lead, s.car) <= Steal.park_m or s.still > 8.0) then
			to(j, "park")
			help(s, 0.0)
			if alive(s.lead) and apart(s.lead, s.car) <= Steal.park_m then
				park(j)
			else
				hold(j)
			end
		end
	else
		s.away = 0.0
		if mine ~= s.lead then
			s.lead, s.tracks = mine, {}
			follow(j)
		end
	end
	if s.stage ~= "convoy" then
		return true
	end
	local d, v = if alive(s.lead) then apart(s.lead, s.car) else math.huge, speed(s.car)
	help(s, d)
	s.back = (s.back or math.huge) + dt
	if d < math.huge and mine ~= nil then
		remember(s)
		bring_back(j, me, d, dt)
	end
	s.still = if v < 0.5 and d > Steal.gap_m + 12.0 then s.still + dt else 0.0
	s.moved = s.moved or v > 2.0
	if not s.moved and s.still > Steal.dead_s - Steal.start_s and not ask("GET_IS_VEHICLE_ENGINE_RUNNING", s.car) then
		return false, "steal_start", true
	elseif s.still > 8.0 and s.since > 8.0 and alive(s.lead) then
		local kept = s.still
		s.other, s.aside = not s.other, 0.0
		follow(j)
		s.still = kept
		log(string.format("car: stopped %.0f m behind, asked again", d))
	end
	if d < math.huge then
		s.tune = (s.tune or 0.0) + dt
		s.told = (s.told or 0.0) + dt
		local yours = speed(s.lead)
		if s.tune >= 0.5 then -- when following: your speed, and more the further behind they are
			local pace = math.clamp(yours + (d - Steal.gap_m) * 0.5, 5.0, Steal.top)
			if s.other and (s.pace == nil or math.abs(pace - s.pace) > 1.0) then
				s.pace = pace
				call("TASK::SET_DRIVE_TASK_CRUISE_SPEED", "h,f32->", j.partner, pace)
			end
			s.aside = if s.other then (s.aside or 0.0) + s.tune else 0.0
			s.tune = 0.0
			if s.aside > Steal.other_s and v > 2.0 then -- on the road again
				s.other = false
				follow(j)
			end
		end
		if s.told >= 4.0 then
			s.told = 0.0
			log(string.format("car: %.0f m behind, you %.0f km/h, they %.0f km/h, %s, top speed +%.0f %%", d, yours * 3.6,
				v * 3.6,
				if s.other then "follow" else "chase", s.top or 0))
		end
	end
	if d > 400.0 and d < math.huge and not s.lost then
		s.lost = true
		say("steal_lost")
	elseif d < 100.0 then
		s.lost = false
	end
	return true
end

function STAGES.park(j, me, dt, mine)
	local s = j.steal
	if mine ~= nil then -- you were only out for a moment
		s.lead, s.away, s.braked = mine, 0.0, nil
		to(j, "convoy")
		follow(j)
		return true
	end
	s.still = if speed(s.car) < 0.3 then s.still + dt else 0.0
	if s.still >= 1.0 and s.age > 1.5 then
		to(j, "leave")
		s.tried = 1
		out(j)
	elseif s.age > Steal.park_s and s.braked == nil then
		s.braked = true
		hold(j)
	end
	return true
end

function STAGES.leave(j, me, dt, mine)
	local s = j.steal
	if s.since > 6.0 then
		if s.tried >= 3 then
			return false, "failed", true
		end
		s.tried += 1
		s.since = 0.0
		out(j)
	end
	return true
end

-- False when the order is over, with what to say and whether their task is dropped.
function Steal.step(j: any, me: string, dt: number): (boolean, string?, boolean?)
	local s = j.steal
	s.age += dt
	s.since += dt
	if not alive(s.car) or call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", s.car, false, false) ~= true then
		log("car: gone or wrecked")
		if s.sale ~= nil and call("ENTITY::DOES_ENTITY_EXIST", "h->b", s.car) ~= true and Sale.away(j) then
			return false, nil, false
		end
		return false, "steal_wreck", true
	end
	local mine = car_of(me)
	if s.stage ~= "enter" and s.stage ~= "break" then
		if car_of(j.partner) == nil then
			log("car: your partner is out")
			if s.sale ~= nil and (s.stage == "deliver" or s.stage == "leave") then
				local on = Sale.away(j)
				if on or s.stage == "leave" or not s.apart or not alive(j.partner) then
					return false, if on and s.stage == "leave" then "ready_sell" else nil, false
				elseif (s.back_in or 0) >= 2 then
					return false, "bring_stuck", false
				end
			end
			-- seen in play: out by themselves
			if (s.stage == "start" or s.stage == "wait" or s.stage == "deliver") and (s.back_in or 0) < 2 then
				s.back_in = (s.back_in or 0) + 1
				s.work, s.shut, s.pulled, s.tried = 0.0, 0.0, false, 0
				to(j, "enter")
				enter(j)
				return true
			end
			return false, if s.stage == "leave" then "steal_parked" else nil, false
		elseif mine == s.car and s.sale == nil then -- on the way to a buyer you may ride along
			log("car: you got in with your partner")
			return false, "done", false
		end
	end
	return STAGES[s.stage](j, me, dt, mine)
end
Steal.keep, Steal.release = keep, release
end


return Steal
end

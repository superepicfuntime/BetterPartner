-- Partner Orders: "You drive" while you sit at the wheel yourself: the two of you change places.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Your partner gets out, you slide over to the seat beside you, they come round and take the wheel. The game has them drive as soon
-- as you sit there (seen in play, 2026-12-28), as when you get in on that side yourself.
local X: any = {}

X.SETTINGS = {
	still = 1.5,   -- m/s
	off = 2.5,     -- m/s: you drive away
	out_s = 3.0, outs = 3,     -- your partner is told to get out: again after that long, that many times
	slide_s = 2.5, slides = 4, -- you slide over
	in_s = 7.0, ins = 3,       -- your partner takes the wheel
	pause_s = 3.0, -- not stepped for that long (the mod was turned off, a save was loaded): forgotten
}

local call: any, log: any = nil, nil
local S: any = nil
local found: any = nil

local function car_of(ped: string): string?
	return if call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
		then call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil
end
local function sits(ped: string, car: string, seat: number): boolean
	return call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, seat) == ped
end
local function free(car: string, seat: number): boolean
	return call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, seat) == true
end

-- May you change places now? Looked at when the wheel opens.
function X.ready(me: string?, pal: string?, c: any, l: any): boolean
	call, log = c, l
	found = nil
	if S ~= nil or me == nil or pal == nil or call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == false then
		return false
	end
	local car = car_of(me :: string)
	if car == nil or car_of(pal :: string) ~= car or not sits(me :: string, car :: string, -1)
		or not (sits(pal :: string, car :: string, 0) or free(car :: string, 0))
		or (tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", car)) or 99.0) > X.SETTINGS.still
		or call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false) ~= true
		or call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", (call("ENTITY::GET_ENTITY_MODEL", "h->u64", car))) ~= true then
		return false
	end
	found = { me = me, pal = pal, car = car }
	return true
end

function X.on(): boolean
	return S ~= nil
end

function X.stop(why: string)
	if S ~= nil then
		log(string.format("swap: %s after %.1f s", why, S.t))
		S = nil
	end
end

function X.begin(notes: any)
	if found == nil then
		return
	end
	S = { me = found.me, pal = found.pal, car = found.car, notes = notes, t = 0.0, tries = {}, since = {},
		at = vise.time.clock() }
	found = nil
	log("swap: your partner gets out to take the wheel")
end

-- True when it is time to tell them `what` (again); nil when that has been done often enough.
local function again(s: any, what: string, wait: number, most: number): boolean?
	if s.t - (s.since[what] or -math.huge) < wait then
		return false
	elseif (s.tries[what] or 0) >= most then
		return nil
	end
	s.tries[what], s.since[what] = (s.tries[what] or 0) + 1, s.t
	log("swap: " .. what)
	return true
end

local function sit(s: any, seat: number)
	call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", s.pal, s.car, -1, seat, 2.0, 0)
end

local function failed(s: any, why: string)
	X.stop(why)
	if car_of(s.pal) == nil and sits(s.me, s.car, -1) and free(s.car, 0) then -- beside you, as before
		sit(s, 0)
	end
	s.notes.why("drive_failed", "drive", true)
end

function X.step(dt: number, me: string?, pal: string?, busy: boolean)
	local s = S
	if s == nil then
		return
	end
	local set, clock = X.SETTINGS, vise.time.clock()
	s.t += dt
	if clock - s.at > set.pause_s then
		return X.stop("left aside")
	end
	s.at = clock
	if busy or me ~= s.me or pal ~= s.pal then
		return X.stop(if busy then "another order" else "someone changed")
	elseif call("ENTITY::DOES_ENTITY_EXIST", "h->b", s.car) ~= true
		or call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == false then
		return X.stop("the car or your partner is gone")
	elseif car_of(s.me) ~= s.car then
		return X.stop("you got out")
	end
	local out = car_of(s.pal) == nil
	if sits(s.me, s.car, 0) then
		if sits(s.pal, s.car, -1) then
			return X.stop("done")
		elseif free(s.car, -1) then
			local go = again(s, "they take the wheel", set.in_s, set.ins)
			if go == nil then
				return failed(s, "your partner does not get in")
			elseif go then
				sit(s, -1)
			end
		elseif s.t > set.in_s * set.ins then
			return failed(s, "your partner is not at the wheel")
		end
	elseif (tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", s.car)) or 0.0) > set.off then
		return X.stop("you drive off")
	elseif not out then
		local go = again(s, "they get out", set.out_s, set.outs)
		if go == nil then
			return failed(s, "your partner does not get out")
		elseif go then
			call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", s.pal, s.car, 0, string.rep("\0", 16), 0, 0)
		end
	elseif free(s.car, 0) then
		local go = again(s, "you slide over", set.slide_s, set.slides)
		if go == nil then
			return failed(s, "you do not slide over")
		elseif go then
			call("TASK::TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT", "h,h,i32->", s.me, s.car, 0)
		end
	end
end

return X

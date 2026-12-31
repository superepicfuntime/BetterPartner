-- Better Partner: "Come back to me" after you have parted, while your partner is still around.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Right after "Part ways" the game still counts you as together: they walk off some thirty metres and only then are you parted, and
-- they are taken away at once. Nothing calls that off, so it is left to end and "Meet up" is given for you, unseen, straight after.
-- Parted with them still around (in their car): they are called back on foot and "Meet up" is given as soon as the game allows it.
local R: any = {}

R.SETTINGS = {
	poll_s = 0.5,
	near = 4.0,     -- beside you
	run = 12.0,
	gone = 250.0,   -- the game lets go of them there
	again_s = 3.0,  -- told again when they are not coming nearer
	out_s = 4.0,    -- time to get out of a car
	ask_s = 10.0,   -- between two tries of the game's "Meet up"
	slow_s = 30.0,  -- the same, after the first minute
	leave_s = 90.0, -- "Part ways" was chosen less than this ago: they are walking off
	last_s = 900.0,
	away_s = 3.0,   -- during the loot: that long on foot, outside and further than away_m from where it began
	away_m = 60.0,  -- the boot of a car parked close by is nearer than that
	recall_s = 5.0,
}

local NONE = string.rep("\0", 16)
local call: any, log: any, steal: any = require("ui_kit_draw").native_call, nil, nil
local S: any = nil
local now, split = 0.0, -math.huge

function R.together(): boolean
	return call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") ~= false
end

local function gap(a: string, b: string): number
	local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", a, true)
	local u, v, w = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", b, true)
	if x == nil or u == nil then
		return math.huge
	end
	return math.sqrt((x - u) ^ 2 + (y - v) ^ 2 + (z - w) ^ 2)
end

function R.outside(ped: string, native: any): boolean
	return (tonumber(native("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)) or 0) == 0
end

-- Sitting in a car that is not yours. With `leave` they are told to get out: a walk is not taken from a seat (seen in play).
-- Without it the question is "not with you yet?": one of you indoors and the other out is a wall between, however close.
function R.seated(me: string, pal: string, leave: boolean?): boolean
	if call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", pal, false, false, false) ~= true then
		if leave then -- you sit in a car: the game brings them in by itself, an order to walk to you only holds them back
			return R.together() and call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false) == true
		end
		return R.outside(me, call) ~= R.outside(pal, call)
	end
	local car = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", pal, false)
	if car == nil or call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false) == true
		and car == call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false) then
		return false
	end
	if leave then
		call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", pal, car, 0, NONE, 0, 0)
	end
	return true
end

function R.gone(me: string?, pal: string?): boolean
	return me == nil or pal == nil or not R.together() and gap(me, pal) > R.SETTINGS.gone
end

function R.on(): boolean
	return S ~= nil
end

function R.stop(why: string)
	if S ~= nil then
		log(string.format("return: %s after %.0f s", why, S.t))
		S = nil
	end
end

-- One of the game's own choices was made in the wheel.
function R.chose(kind: string?)
	if kind == "split" then
		split = now
		if S ~= nil then
			R.stop("you part again")
		end
	end
end

-- "You drive" from your own seat: partner_swap.luau. Without that file the choice stays grey there.
local swaps, Swap = pcall(require, "partner_swap")
R.swap = if swaps then Swap else { step = function() end, ready = function() return false end }

-- "Come back to me" was given. True when you had parted and they can still be called.
function R.begin(me: string?, pal: string?, c: any, l: any, st: any): boolean
	call, log, steal = c, l, st
	if R.swap.stop ~= nil then
		R.swap.stop("called back")
	end
	local leaving = R.together()
	if me == nil or pal == nil or R.gone(me, pal) or leaving and now - split > R.SETTINGS.leave_s then
		return false
	end
	S = { leaving = leaving, t = 0.0, look = 99.0, told = 99.0, ask = 0.0, last = math.huge }
	log("return: " .. (if leaving then "they are walking off, asked back after that" else "you had parted, called back"))
	return true
end

-- The car they drive to the fence. The game removes a car of the street once it is far from you: your partner then stood
-- nowhere, no money, no way to meet again (seen live). Yours it keeps itself. Kept until you are together again.
local kept: any = nil
local function let_car()
	local k = kept
	kept = nil
	if k ~= nil and k.native("ENTITY::DOES_ENTITY_EXIST", "h->b", k.car) == true then
		k.native("ENTITY::SET_ENTITY_LOAD_COLLISION_FLAG", "h,b->", k.car, false)
		local b = buffer.create(16)
		buffer.writestring(b, 0, k.car)
		k.native("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b)
	end
end

function R.keep(car: string, native: any)
	let_car()
	if native("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", car) == false then
		native("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
		native("ENTITY::SET_ENTITY_LOAD_COLLISION_FLAG", "h,b->", car, true)
		kept = { car = car, native = native, t = 0.0, look = 0.0, apart = false }
	end
end

local function watch_car(dt: number)
	local k = kept
	if k == nil then
		return
	end
	k.t += dt
	k.look += dt
	if k.look < 1.0 then
		return
	end
	k.look = 0.0
	local with = k.native("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") ~= false
	k.apart = k.apart or not with
	if with and (k.apart or k.t > 120.0) then
		let_car()
	end
end

function R.step(dt: number, me: string?, pal: string?, busy: boolean)
	now += dt
	watch_car(dt)
	R.swap.step(dt, me, pal, busy)
	local s = S
	if s == nil then
		return
	end
	s.t += dt
	s.look += dt
	s.told += dt
	s.ask += dt
	if s.look < R.SETTINGS.poll_s then
		return
	end
	s.look = 0.0
	if s.leaving then
		if not R.together() then
			s.leaving, s.t, s.ask = false, 0.0, R.SETTINGS.ask_s - 2.0
		elseif now - split > R.SETTINGS.leave_s then
			R.stop("they never left")
		end
		return
	elseif R.together() then
		return R.stop("together again")
	elseif s.t > R.SETTINGS.last_s then
		return R.stop("the game did not take it")
	end
	if s.ask >= (if s.t < 60.0 then R.SETTINGS.ask_s else R.SETTINGS.slow_s) then
		s.ask = 0.0
		if steal.sale ~= nil and steal.sale.chat == nil then -- else the answer to the text after a sale sees to it
			steal.sale.want = true
		end
	end
	if me == nil or pal == nil or R.gone(me, pal) then -- taken away: only the game can bring them
		s.told, s.last = 99.0, math.huge
		return
	end
	local d = gap(me :: string, pal :: string)
	if busy then -- another order: they are at work, not walking off
		s.told, s.last = 99.0, math.huge
		return
	end
	local mine = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
	local car = if call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", pal, false, false,
		false) == true then call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", pal, false) else nil
	if car ~= nil and car ~= mine then
		if s.told >= R.SETTINGS.out_s then
			s.told, s.last = 0.0, math.huge
			call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", pal, car, 0, NONE, 0, 0)
		end
	elseif car == nil and d > R.SETTINGS.near and s.told >= R.SETTINGS.again_s then
		if d > s.last - 1.0 then
			call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", pal, me, -1, 2.0, if d > R.SETTINGS.run then 2.0 else 1.0)
		end
		s.told, s.last = 0.0, d
	end
end

-- A stand your partner has emptied: marked as after your own hand, and taken off the game's loot list. Only ever
-- for a stand with nothing left on it. The shop keeps a list of its own as well, which only your own hand ticks and
-- which lights the stand up in the scan mode: that takes our addition to the VISE core. Without it the light stays.
-- That list knows the place the shop gave the stand: a blow on the glass moves it, so `first`, seen before the
-- blow, is asked for before the place it has now.
local diagnosed: { [string]: boolean }, diagnosed_count = {}, 0
function R.emptied(native: any, stand: string, first: any?, resolve: ((string) -> string?)?, diagnostic: boolean?, logger: any?)
	native("ENTITY::_SET_ENTITY_FULLY_LOOTED", "h,b->", stand, true)
	native("TASK::MAKE_OBJECT_NOT_CARRIABLE", "h->", stand)
	native("ENTITY::_SET_CARRIABLE_PICKUP_LIGHT", "h,b->", stand, false) -- else it keeps pulsing, as a thing to pick up
	local optional = if resolve ~= nil then resolve("VISE::_LOOT_DISPLAY_TAKEN") ~= nil else nil
	if diagnostic and not diagnosed[stand] then
		if diagnosed_count >= 256 then
			diagnosed, diagnosed_count = {}, 0
		end
		diagnosed[stand] = true
		diagnosed_count += 1
		local fully = native("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", stand)
		if logger ~= nil then
			logger(string.format("loot display: stock fully_looted=%s, optional native=%s", tostring(fully), tostring(optional)))
		end
	end
	if optional == false then
		return
	end
	local x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", stand, true, false)
	for _, at in { first or false, if type(x) == "number" then { x = x, y = y, z = z } else false } :: { any } do
		if at then
			local ok, found = pcall(native, "VISE::_LOOT_DISPLAY_TAKEN", "f32,f32,f32->u32", at.x, at.y, at.z)
			if ok and found == 1 then
				return
			end
		end
	end
end

-- Both of your partner's bags are full and there is more to take: one of them goes to you when you have room and are
-- close by, else on the floor, and your partner takes a new bag. Seen in play (2026-12-27): 0.3 s after the game's
-- "put down" the bag has left the pocket with all that is in it, and whoever carries it next has it in theirs. Given
-- before that moment, it stays written down as your partner's: hence the wait.
local PASS = { near = 2.2, far = 15.0, floor = 1.5, walk_s = 8.0, off_s = 6.0, busy_s = 5.0, yours_s = 1.5, most = 8 }
function R.may(j: any): boolean
	return not j.stuck and (j.passed or 0) < PASS.most
end
-- No room: is there another bag to be had? `more`: a place for one is free. `held`: what the hand has taken already.
function R.another(j: any, more: boolean?, held: any?): boolean
	if more and j.back ~= nil then
		j.pass = { stage = "back", since = 0.0, bag = j.back.bag }
		j.back, j.stage, j.age = nil, "pass", 0.0
	elseif more then
		j.bag, j.stage, j.age = { stage = "make", age = 0.0 }, "bag", 0.0
	elseif R.may(j) then
		j.stage, j.age = "pass", 0.0
	else
		return false
	end
	j.restow = held
	return true
end
function R.held(j: any): any
	local held = j.restow
	j.restow = nil
	return held
end
local function let_go(native: any, pal: string, bag: string)
	local r = buffer.create(128)
	buffer.writeu32(r, 0, 4)
	buffer.writestring(r, 4, bag)
	native("TASK::CLEAR_PED_TASKS", "h,b,b->", pal, false, false)
	native("TASK::_TASK_DROP_ENTITY", "h,buf->", pal, r)
end

-- Taking a bag back from your partner when the game played its gesture and left the bag on their shoulder (seen in play).
-- Moving the row by hand would leave the bag tied to the old row, and the next exchange would take one without the other:
-- it is set down and taken up instead, and the game moves the row itself. r = { giver, taker, pal, object, gave, t }.
local function there(native: any, r: any, who: string): boolean
	return native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", r.object, who) == true
end
function R.put_down(r: any, native: any): boolean
	if type(r.object) ~= "string" or native("ENTITY::DOES_ENTITY_EXIST", "h->b", r.object) ~= true then
		return false
	end
	let_go(native, r.giver, r.object)
	r.down = { from = r.t, asked = r.t }
	return true
end
-- held = how many bags the giver still has. False: it did not work.
function R.passing(r: any, native: any, held: number, say: any): boolean
	local d = r.down
	d.from, d.asked = math.min(d.from, r.t), math.min(d.asked, r.t) -- the clock starts again with the next stage
	if d.up ~= nil and there(native, r, r.taker) then
		return true
	elseif r.t - d.from > 9.0 or native("ENTITY::DOES_ENTITY_EXIST", "h->b", r.object) ~= true then
		return false
	elseif d.up == nil and (there(native, r, r.giver) or held >= r.gave) then
		if r.t - d.asked >= 1.0 then
			d.asked = r.t
			let_go(native, r.giver, r.object)
		end
	elseif d.up == nil or r.t - d.up >= 3.0 then
		if r.giver == r.pal then -- with nothing to do they take it up again within a second
			native("TASK::TASK_STAND_STILL", "h,i32->", r.pal, 4000)
		end
		say(if d.up == nil then "hand: set down, now taken up" else "hand: taken up once more")
		d.up = r.t
		native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", r.object, 0, r.taker, 0, 512)
	end
	return true
end
-- The new bag did not come, because your partner took the full one up again in the same moment (seen in play): they
-- keep it, and the loot goes on from there. Not one that you hold.
function R.retake(j: any, me: string, native: any, say: any): boolean
	local h = j.laid
	if h == nil or (j.retakes or 0) >= 3 or native("ENTITY::DOES_ENTITY_EXIST", "h->b", h) ~= true
		or native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, me) == true then
		return false
	end
	j.retakes = (j.retakes or 0) + 1
	if native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, j.partner) ~= true then
		native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, 0, j.partner, 0, 512)
	end
	j.pass, j.stage, j.age = { stage = "back", since = 0.0, bag = h }, "pass", 0.0
	say("bags: the full one was taken up again, once more")
	return true
end
function R.pass(j: any, me: string, native: any, rows: () -> { any }, say: any, make: any): string
	local pal = j.partner
	local p = j.pass
	if p == nil then
		p = { stage = "walk", since = j.age, told = -math.huge, gives = true }
		j.pass = p
	end
	local function over(how: string, text: string): string
		j.pass = nil
		j.passed = (j.passed or 0) + 1
		j.stuck = how == "stuck"
		j.laid = if how == "free" then p.bag else nil
		say("bags: " .. text)
		if how == "free" and j.bag ~= nil and j.bag.stage == "find" then
			j.bag.age, j.bag.had = 1.0, native("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", pal)
			j.stage, j.age = "bag", 0.0
		elseif how == "free" then
			R.another(j, true, j.restow)
		else
			j.bag = nil
			j.restow, j.stage, j.age = nil, "next", 0.0
		end
		return how
	end
	local function away(): (number, number)
		local x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", me, true, false)
		local a, b, c = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", pal, true, false)
		if type(x) ~= "number" or type(a) ~= "number" then
			return math.huge, math.huge
		end
		return math.sqrt((a - x) ^ 2 + (b - y) ^ 2), math.abs(c - z)
	end
	local function room(): boolean
		local n = native("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", me)
		return type(n) == "number" and n < 2 and native("PED::_CAN_PED_CARRY_ANOTHER_ENTITY", "h->b", me) == true
			and native("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) ~= true
	end
	local function on(who: string): boolean
		return native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", p.bag, who) == true
	end
	local function ask()
		if not p.made then -- the new one lies ready first: with a hand free your partner picks the full one up again
			p.made, j.bag = true, { stage = "make", age = 0.0 }
			make()
		end
		let_go(native, pal, p.bag)
		p.asked = j.age
	end
	if p.stage == "back" then
		local inv, id = buffer.create(8), buffer.create(16)
		native("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", p.bag, inv, id)
		for _, row in rows() do
			if on(pal) and buffer.tostring(row.id) == buffer.tostring(id) then
				j.pass, j.stage, j.age = nil, "bag", 0.0
				j.bag = { stage = "link", age = 0.5, object = p.bag, row = row }
				return "free"
			end
		end
		return if j.age > 2.0 then over("free", "it did not come back, a new one") else "wait"
	elseif p.stage == "walk" then
		-- The game refuses while the hand still takes something, or while your partner walks (seen in play).
		if not p.idle and native("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", pal, 330) == true then
			return if j.age - p.since > PASS.busy_s then over("stuck", "full, and the hand does not stop") else "wait"
		elseif not p.idle then
			p.idle, p.since = true, j.age
		end
		local d, up = away()
		p.gives = p.gives and d <= PASS.far and up <= PASS.floor and j.age - p.since <= PASS.walk_s and room()
		if p.gives and d > PASS.near then
			if j.age - p.told >= 3.0 then
				p.told = j.age
				native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", pal, me, -1, 1.2, if d > 5.0 then 2.0 else 1.0)
			end
			return "wait"
		end
		local h = native("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", pal)
		if type(h) ~= "string" or h == "" or h == string.rep("\0", 16) then
			return over("stuck", "full, and none to be found on them")
		end
		local inv, id = buffer.create(8), buffer.create(16)
		native("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", h, inv, id)
		p.bag, p.id = h, buffer.tostring(id)
		local known = false
		for _, row in rows() do
			known = known or buffer.tostring(row.id) == p.id
		end
		if not known then
			return over("stuck", "full, but what they carry is not one of them")
		end
		ask()
		p.stage, p.since = "off", j.age
	elseif p.stage == "off" then
		local held = on(pal)
		for _, row in rows() do
			held = held or buffer.tostring(row.id) == p.id
		end
		if held then
			if j.age - p.asked >= 1.0 then
				ask()
			end
			return if j.age - p.since > PASS.off_s then over("stuck", "full, and it does not come off") else "wait"
		end
		-- With nothing to do they take it up again within a second (seen in play); told to stand, they do not.
		native("TASK::TASK_STAND_STILL", "h,i32->", pal, 8000)
		if not (p.gives and away() <= PASS.near + 1.5 and room()) then
			return over("free", "a full one on the floor")
		end
		native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", p.bag, 0, me, 0, 512)
		p.stage, p.since = "yours", j.age
	elseif on(me) then
		return over("free", "a full one to you")
	elseif j.age - p.since > PASS.yours_s then
		return over("free", "a full one on the floor, it did not reach you")
	end
	return "wait"
end

-- Your partner stands where the game finds no way out (a corner behind a case, seen in play): every walk fails there.
-- Left alone they come out by themself; if they did not, the next time they are sent to you. Once for one piece.
local OUT = { m = 0.8, wait_s = 2.5, most = 6 }
function R.loose(j: any, item: any, me: string, native: any, say: any): boolean
	if j.loosed == item or (j.held_fast or 0) >= OUT.most then
		return false
	end
	local x, y = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", j.partner, true, false)
	if type(x) ~= "number" then
		return false
	end
	native("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
	if (j.held_fast or 0) % 2 == 1 then
		native("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", j.partner, me, -1, 1.2, 1.0)
	end
	j.loosed, j.out = item, { x = x, y = y }
	j.stage, j.age = "out", 0.0
	say(string.format("loot: no way out of %.1f %.1f, left alone for a moment", x, y))
	return true
end
function R.out(j: any, native: any): boolean
	local x, y = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", j.partner, true, false)
	if type(x) == "number" and (x - j.out.x) ^ 2 + (y - j.out.y) ^ 2 >= OUT.m ^ 2 then
		j.held_fast = 0
		return true
	elseif j.age >= OUT.wait_s then
		j.held_fast = (j.held_fast or 0) + 1
		return true
	end
	return false
end

-- Read only. During the loot, once a second: how many bags your partner carries and how many their pocket knows.
-- A bag too many, or one that fell, was seen once (2026-12-26) and not again: this line says when it happens.
-- Between the blow on a glass and the hand that takes, nothing holds your partner and the game walks them back to you.
local BLOW = 139 -- the game's task while a blow is given
function R.steady(j: any, native: any)
	if j.stage == "turn" and j.was == "strike" then
		j.loose = true
	elseif j.stage ~= "turn" then
		j.loose = false
	end
	j.was = j.stage
	if j.loose and native("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", j.partner, BLOW) ~= true then
		j.loose = false
		native("TASK::TASK_STAND_STILL", "h,i32->", j.partner, 3000)
	end
end

-- Now and then the game lets a bag of your partner's fall in the middle of a gesture (seen in play, why is not known).
-- They pick it up again; not one that you hold, nor one just handed over.
local function slipped(j: any, me: string, native: any, say: any)
	local on = native("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", j.partner)
	if j.stage == "pass" or j.stage == "bag" or type(on) ~= "number" then
		j.had, j.seen = nil, nil
		return
	end
	j.seen = j.seen or {}
	if on < (j.had or 0) and (j.slips or 0) < 4 then
		local x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", j.partner, true, false)
		for h in j.seen do
			if native("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
				and native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, j.partner) ~= true
				and native("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, me) ~= true then
				local a, b, c = native("ENTITY::GET_ENTITY_COORDS", "h,b,b->v3", h, true, false)
				if type(a) == "number" and type(x) == "number" and (a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2 < 36.0 then
					j.slips, j.back = (j.slips or 0) + 1, { bag = h, at = vise.time.clock() }
					say("bags: one slipped off while " .. tostring(j.stage) .. ", picked up again")
					native("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, 0, j.partner, 0, 512)
					break
				end
			end
		end
		j.seen = {}
	end
	j.had = on
	if on > 0 then
		local h = native("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", j.partner)
		if type(h) == "string" and h ~= "" then
			j.seen[h] = true
		end
	end
	if j.back ~= nil and vise.time.clock() - j.back.at > 2.0 then
		j.back = nil
	end
end

-- You leave while your partner empties the place (seen in play, 2026-12-27: left behind in a bank under three stars).
-- The same as choosing "Come back to me" in the wheel.
-- Getting in a car always calls them back, at once. Told to loot from your car: only once you drive off.
function R.left(j: any, me: string, native: any, say: any)
	local t = 0.0 -- the time spent on this loot, as the order itself counts it
	for _, spent in j.spent or {} do
		t += spent
	end
	if t < (j.left_look or 0.0) then
		return
	end
	j.left_look = t + 0.5
	local seated = native("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false) == true
	if j.left_sat == nil or not seated then
		j.left_sat = seated -- in the car since the order was given
	end
	if j.scan == nil or j.scan.me == nil then
		return
	end
	local off = seated and not j.left_sat
	if not off and (seated or R.outside(me, native)) then
		local x, y = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
		off = x ~= nil and math.sqrt((x - j.scan.me.x) ^ 2 + (y - j.scan.me.y) ^ 2) > R.SETTINGS.away_m
	end
	if not off then
		j.left_since = nil
		return
	end
	j.left_since = j.left_since or t
	if t - j.left_since < (if seated then 0.0 else R.SETTINGS.away_s) or t < (j.recall or 0.0) then
		return
	end
	if j.recall == nil then
		say("loot: you are leaving " .. (if seated then "in a car" else "on foot") .. ", your partner is called back")
	end
	j.recall = t + R.SETTINGS.recall_s
	vise.events.emit("better_partner:order", { order = "back" })
end

-- To the fence: the game only drives off with a bag in the boot; with one on the shoulder alone its choice stays grey
-- (seen live, six times out of six). So the bag goes in the boot first, and the trip is asked for after that.
function R.bare(boot: any, pal: string, car: string): boolean
	local store = if boot.holds(pal) == true then boot.look(car) else nil
	return store ~= nil and store.bags == 0 and store.room > 0
end

function R.stow(order: string, target: string?, me: string?, pal: string?, boot: any): (string, string?)
	local before = R.trip
	R.trip = nil
	if order ~= "haul" or before == "go" or me == nil or pal == nil then
		return order, target
	end
	local car = boot.loaded(me, pal, target)
	if car == nil or not R.bare(boot, pal, car) then
		return order, target
	end
	R.trip = car
	return "boot", car
end

-- The boot order is over: with a bag in it, the trip.
function R.stowed(j: any)
	if R.trip == nil or j.boot == nil or j.boot.car ~= R.trip then
		return
	end
	R.trip = nil
	if j.boot.stored > 0 then
		R.trip = "go"
		vise.events.emit("better_partner:order", { order = "haul" })
	end
end

function R.bags(j: any, me: string, rows: () -> { any }, native: any, say: any)
	R.left(j, me, native, say)
	R.steady(j, native)
	slipped(j, me, native, say)
	local now = vise.time.clock()
	if j.bags_at ~= nil and now - j.bags_at < 1.0 then
		return
	end
	j.bags_at = now
	local on = native("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", j.partner)
	local yours = native("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", me)
	local text = string.format("bags: %s on them, %d in the pocket, %s on you", tostring(on), #rows(), tostring(yours))
	if text ~= j.bags_said then
		j.bags_said = text
		say(text .. ", while " .. tostring(j.stage))
	end
end

-- How many of an item one bag holds. Read in the game's own scripts (08D17348:63C17A and E4D49): every item has a
-- class, every class a weight, and a bag holds 100000; from 98800 on it counts as full. The database's own limit
-- (2500 jewels) is only for the items without a class. Seen in play: your bag was full at 59 jewels of 1900 each.
local HOLDS = 100000
local WEIGHTS = {
	{ 0x3F31C960, 1900 }, { 0x57ADE6F1, 5000 }, { 0xE8B60903, 8000 }, { 0x907E0278, 10000 }, { 0x341B1FCC, 3000 },
	{ 0x58229D71, 100 }, { 0xC4836E43, 130 }, { 0xA26A31FF, 200 }, { 0x3ECCEAC2, 400 }, { 0x8D2B51EB, 1000 },
	{ 0xA2497C27, 2000 }, { 0x645834EA, 6250 }, { 0x3EB51C2C, 8333 }, { 0x244693E3, 8500 }, { 0x69C14280, 12500 },
	{ 0x1CCC1B16, 15000 }, { 0x598C1565, 20000 }, { 0xC53769A2, 30000 }, { 0xC656D24C, 100000 },
}
function R.holds(native: any, item: number, most: any): number
	if type(most) ~= "number" or most <= 1 then
		return 0
	end
	for _, class in WEIGHTS do
		if native("ITEMDATABASE::_ITEMDATABASE_DOES_ITEM_HAVE_TAG", "u32,u32,u32->b", item, class[1], 0) == true then
			return HOLDS / class[2]
		end
	end
	return most
end

-- The way round a shop: partner_route.luau. Without that file your partner goes for the first piece of the list.
local mapped, Route = pcall(require, "partner_route")
local room: any = nil
function R.map(scan: any, partner: string, queue: any, meets: any)
	room = scan
	if mapped then
		Route.map(scan, partner, queue, meets)
	end
end
function R.mapped(): boolean
	return mapped and Route.ready(room)
end
function R.walk(from: any, x: number, y: number): number?
	return if mapped then Route.walk(room, from, x, y) else nil
end
function R.next(queue: any, from: any, last: any, side: any): number?
	return if mapped then Route.pick(room, queue, from, last, side) else nil
end

-- The car they bring you drives, and comes no nearer: round and round in a closed yard whose way out the shortest way
-- does not know (seen in play for two minutes). True: change between the shortest way and the road. s = j.bring, d in m.
-- The road leads out, and then on the way the car faces, until the game takes your partner back to you (240 m, seen in
-- play): once it is well outside, the shortest way again.
function R.circling(s: any, d: number): boolean
	local road = s.tried % 2 == 1
	if s.best == nil or d < s.best - 8.0 or s.best_at > s.age then
		s.best, s.best_at = d, s.age
	elseif s.age - s.best_at >= (if road then 45.0 else 15.0) or road and d > s.best + 40.0 then
		s.best, s.best_at = d, s.age
		return true
	end
	return false
end

return R

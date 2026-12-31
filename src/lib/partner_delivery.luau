-- Your partner orders your car on Scooter Bros: the game's own order, sent the way its phone app sends it, so the game
-- delivers the car and takes the credit itself. Reads memory, writes none. GTA VI 1.0.2.1.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- The game does not check the subscription or the credits once the order is sent: this does it first, and at the least
-- doubt it refuses. An order is sent once, never again by itself.
local Delivery: any = { ready = false }
local call: any, log: any = nil, nil
local base: number?, heap: number? = nil, nil
local types: any, found: any = nil, { ctl = {}, car = {} }
local page, state = 0, "start"

local WANT = {
	ctl = { 0x375, 0x2051F5E3, 0xC2E1B958, 0x310 }, -- the delivery and the credits
	car = { 0x071, 0x046656F7, 0xE9E93489, 0x1F0 }, -- one of your cars, not impounded
}
local EVENT = "0x9777103E0D8B32B2"
local PEOPLE = { 0x072B3FF4, 0xD058819F }
local MAX_AGE = 86400

local function u32(b: buffer, o: number): number return buffer.readu32(b, o) end
local function mem(a: number?, n: number): buffer?
	if a == nil then
		return nil
	end
	local ok, b = pcall(vise.memory.read, a, n)
	return if ok then b else nil
end
local function ptr(b: buffer, o: number): number?
	local n = u32(b, o + 4) * 4294967296 + u32(b, o)
	return if n >= 0x10000 and n < 0x800000000000 then n else nil
end
local function at(a: number?): number?
	local b = mem(a, 8)
	return if b ~= nil then ptr(b, 0) else nil
end

local function start(): boolean
	base = tonumber(call("VISE::_GAME_IMAGE_BASE", "->u64"))
	local list = if base ~= nil then at(base + 0x9DD7C00) else nil
	if list == nil then
		return false
	end
	local prog = nil
	for i = 0, 0x44B do
		local p = at(list + i * 0x38)
		local h = if p ~= nil and p % 8 == 0 then mem(p + 0x10, 4) else nil
		if h ~= nil and u32(h, 0) == 0x0E8E47D1 then
			prog = p
			break
		end
	end
	local rows = if prog ~= nil then at(prog + 0x30) else nil
	heap = at((base :: number) + 0xABCE178)
	if rows == nil or heap == nil then
		return false
	end
	types = {}
	for k, w in WANT do
		local rec = rows + w[1] * 0x88
		local b = mem(rec, 0x88)
		if b == nil or u32(b, 0x14) ~= w[2] or u32(b, 0x10) ~= w[3] or buffer.readu16(b, 0x70) ~= w[4] then
			return false
		end
		local h = buffer.create(8)
		buffer.writeu32(h, 0, rec % 4294967296)
		buffer.writeu32(h, 4, rec // 4294967296)
		types[k] = buffer.tostring(h)
	end
	return true
end

-- 32 KB of the 16 MB each tick: about 9 s at 60 frames a second.
local function scan(): boolean
	for _ = 1, 8 do
		local from = (heap :: number) + page * 4096
		local b = mem(from, 4096)
		if b ~= nil then
			local s = buffer.tostring(b)
			for k, h in types do
				local i = string.find(s, h, 1, true)
				while i ~= nil do
					if (i - 1) % 8 == 0 then
						table.insert(found[k], from + i - 1)
					end
					i = string.find(s, h, i + 8, true)
				end
			end
		end
		page += 1
	end
	return page >= 4096
end

function Delivery.setup(env: any)
	call, log = env.call, env.log
end

-- Looks for the game's two records again. The game may move them, so an old answer is only a hint.
function Delivery.look()
	if state == "failed" then
		return
	end
	if state ~= "scan" then
		page, found, Delivery.ready = 0, { ctl = {}, car = {} }, false
		state = if types ~= nil then "scan" else "start"
	end
end

function Delivery.tick()
	if state == "start" then
		local ok, good = pcall(start)
		state = if ok and good then "scan" else "failed"
		if state == "failed" then
			log("delivery: this version of the game is not the one known, no order")
		end
	elseif state == "scan" and scan() then
		state, Delivery.ready = "done", true
	end
end

function Delivery.failed(): boolean
	return state == "failed"
end

local function record(a: number, key: string, size: number): buffer?
	local b = mem(a, size)
	return if b ~= nil and string.sub(buffer.tostring(b), 1, 8) == types[key] then b else nil
end

-- The one live controller, read now: { sub, left, busy, service }.
function Delivery.account(): any
	local out = nil
	for _, a in found.ctl do
		local b = record(a, "ctl", 0x318)
		local s = if b ~= nil then ptr(b, 0x28) else nil
		local save = if s ~= nil then mem(s, 0x20) else nil
		if b ~= nil and save ~= nil and ptr(save, 0x18) == a then
			if out ~= nil then
				return nil
			end
			local last, used = u32(b, 0x10C), u32(b, 0x110)
			local now = tonumber(call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->u32"))
			if now == nil or used > 5 then
				return nil
			end
			local more = call("UNLOCK::UNLOCK_IS_UNLOCKED", "u32,i32->b", 0x01BAD7D5, 0) == true
				and call("UNLOCK::UNLOCK_IS_UNLOCKED", "u32,i32->b", 0x4746FC61, 0) == true
			local max = if more then 5 else 3
			out = { sub = u32(b, 0x108) ~= 0, left = if last > 0 and now - last >= MAX_AGE then max else max - used, max = max,
				busy = bit32.band(u32(b, 0x68), 2) ~= 0, service = ptr(b, 0x08) }
		end
	end
	return out
end

-- Your current car's record: its place, its owner and its model come from the same one.
function Delivery.car(service: number?, owner: number): any
	local out = nil
	for _, a in found.car do
		local b = record(a, "car", 0x1F8)
		if b ~= nil and service ~= nil and ptr(b, 0x18) == service and u32(b, 0x128) == owner
			and buffer.readu8(b, 0x10C) + buffer.readu8(b, 0x10D) > 0 then
			if out ~= nil then
				return nil
			end
			out = { slot = buffer.readi32(b, 0x134), owner = owner, lo = u32(b, 0x140), hi = u32(b, 0x144),
				broken = buffer.readu8(b, 0x98) + buffer.readu8(b, 0x99) > 0, busy = buffer.readu8(b, 0x114) ~= 0,
				entity = buffer.readstring(b, 0xF8, 16) }
		end
	end
	return out
end

local function type_object(): (number?, string?)
	local text = call("SCRIPT::_GET_SCRIPT_TYPE_FROM_ID", "u64->u64", EVENT)
	local p = tonumber(text)
	local b = if p ~= nil and p >= 0x10000 then mem(p, 24) else nil
	if b == nil or ptr(b, 0) ~= (base :: number) + 0xABC3F58 or ptr(b, 8) ~= (base :: number) + 0x6554990 then
		return nil, nil
	end
	local r = mem(ptr(b, 16), 0x88)
	if r == nil or u32(r, 0x10) ~= 0x0D8B32B2 or u32(r, 0x14) ~= 0x9777103E or u32(r, 0x18) ~= 0x8AE82C70
		or buffer.readu16(r, 0x70) ~= 0x20 then
		return nil, nil
	end
	return p, text
end

local function inside(x: number, y: number, z: number): boolean
	local area = call("MISC::_GET_SCRIPT_AREA_FROM_NAME_HASH", "u32->i32", 0xCCF31A70)
	return type(area) == "number" and area > 0 and call("MISC::_IS_POINT_IN_SCRIPT_AREA", "i32,v3->b", area, x, y, z) == true
end

-- Your car itself, wherever it stands now, or nil.
function Delivery.entity(): string?
	local who = call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")
	who = if type(who) == "number" then who % 4294967296 else 0
	local owner = if who == PEOPLE[1] then PEOPLE[2] elseif who == PEOPLE[2] then PEOPLE[1] else nil
	local a = Delivery.account()
	local car = if owner ~= nil and a ~= nil then Delivery.car(a.service, owner) else nil
	local e = if car ~= nil then car.entity else nil
	return if e ~= nil and e ~= string.rep("\0", 16) and vise.native.handle_valid(e)
		and call("ENTITY::DOES_ENTITY_EXIST", "h->b", e) == true then e else nil
end

-- Everything the app checks before it sends, and nothing sent here: (why not, the order).
function Delivery.check(me: string, pal: string): (string?, any)
	if not Delivery.ready then
		return "not looked up", nil
	end
	local who = call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")
	who = if type(who) == "number" then who % 4294967296 else 0
	local owner = if who == PEOPLE[1] then PEOPLE[2] elseif who == PEOPLE[2] then PEOPLE[1] else nil
	local a = Delivery.account()
	if owner == nil or a == nil then
		return "account not read", nil
	elseif not a.sub then
		return "no premium", nil
	elseif a.left < 1 then
		return "no credit", nil
	elseif a.busy then
		return "a delivery is under way", nil
	end
	local car = Delivery.car(a.service, owner)
	if car == nil then
		return "no record of your car, or impounded", nil
	elseif car.slot == -1 or car.busy then
		return "your car is busy", nil
	elseif car.broken then
		return "your car is damaged", nil
	end
	-- For now only a car that is somewhere in the world: that is the order seen working.
	local e = car.entity
	if e == string.rep("\0", 16) or not vise.native.handle_valid(e) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", e) ~= true then
		return "your car is not in the world", nil
	elseif call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", e, -1) ~= true then
		return "someone drives your car", nil
	end
	if call("VISE::_IS_MISSION_ACTIVE", "->b") ~= false then
		return "a mission", nil
	elseif call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me) ~= 0 then
		return "wanted", nil
	elseif call("ENTITY::IS_ENTITY_DEAD", "h->b", me) ~= false or call("PED::IS_PED_FALLING", "h->b", me) ~= false then
		return "you are down", nil
	elseif (tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", me)) or 99) > 5.0 then
		return "you move too fast", nil
	end
	local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
	local cx, cy = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
	if type(z) ~= "number" or type(cy) ~= "number" or not inside(x, y, z) then
		return "not a place for deliveries", nil
	elseif math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2) < 150 then
		Delivery.near = e -- it stands close by: your partner can walk to it
		return "your car is near", nil
	end
	local p, text = type_object()
	if p == nil then
		return "the order cannot be named", nil
	end
	local b = buffer.create(32)
	buffer.writei32(b, 0, car.slot)
	buffer.writeu32(b, 4, car.owner)
	buffer.writeu32(b, 8, car.lo)
	buffer.writeu32(b, 12, car.hi)
	return nil, { event = b, kind = text, left = a.left, max = a.max, slot = car.slot }
end

-- Checks and sends in the same tick. Returns why it did not, or nil when the order has gone.
function Delivery.send(me: string, pal: string): string?
	local why, o = Delivery.check(me, pal)
	if why ~= nil then
		log("delivery: no order, " .. why)
		return why
	end
	log(string.format("delivery: ordered, %d of %d credits before", o.left, o.max))
	call("SCRIPT::_SUBMIT_SCRIPT_EVENT", "buf,u64->", o.event, o.kind)
	return nil
end

return Delivery

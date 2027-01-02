-- Better Partner 1.0.1 - GTA VI 1.0.2.1, offline story mode, VISE (Luau).
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Original author: silvereyes. Maintainer: SuperEpicFuntime.
--
-- Orders for the second protagonist, in the game's own places. Hold D-pad right as usual: a wheel
-- like the weapon wheel opens, with the game's own choices and these orders. Point with the right
-- stick and let go, or press the button shown.
--
-- Other mods can give an order too: vise.events.emit("better_partner:order", { order = "follow" })
--
-- The loot order follows Partner Interactions (viper-mods/mod-partner-loot, GPL-3.0): its scan of
-- the object list, its loot tiers and its timings; the loot itself goes in real bags. Object fields: viper-community/viper
-- (GPL-3.0). Call layouts for driving tasks were checked against SorryOfficer
-- (keiranross, GPL-3.0).

local Draw = require("ui_kit_draw")
local wheel_font = require("partner_wheel_font").new(Draw, function() return (vise :: any).gameui end)
local MenuBridge = require("menu_bridge")
local Settings = require("partner_settings").new(vise.storage, vise.events, function(message: string)
	vise.log("better partner: " .. message)
end)
local found, Talk = pcall(require, "partner_talk") -- the voices; without that file the mod only stays quiet
if not found or type(Talk) ~= "table" then
	Talk = setmetatable({}, { __index = function()
		return function()
			return false
		end
	end })
end
Talk.notes = select(2, pcall(require, "partner_notices")) -- the short texts: why an order is refused or stops
if type(Talk.notes) ~= "table" then
	Talk.notes = setmetatable({}, { __index = function()
		return tostring
	end })
end
Talk.home = select(2, pcall(require, "partner_return")) -- called back after you have parted
if type(Talk.home) ~= "table" then
	Talk.home = setmetatable({}, { __index = function()
		return function() end
	end })
end
Talk.door = select(2, pcall(require, "partner_guard")) -- hostages who run while your partner holds the door
if type(Talk.door) ~= "table" then
	Talk.door = setmetatable({}, { __index = function()
		return tostring
	end })
end
local has_order, Order = pcall(require, "partner_delivery") -- the order on Scooter Bros; without that file, only you can order
if not has_order or type(Order) ~= "table" then
	Order = { ready = false, setup = function() end, look = function() end, tick = function() end,
		account = function() return nil end,
		failed = function() return true end, send = function() return "no file" end }
end

local CONFIG = {
	tick_s = 0.25,
	reissue_s = 4.0,            -- walking tasks are given again this often
	enter_reissue_s = 12.0,
	car_scan_m = 60.0,          -- how far to look for a free car
	known_car_m = 200.0,        -- your last car or your partner's counts within this range
	walk_timeout_s = 120.0,
	enter_timeout_s = 60.0,
	kill_timeout_s = 90.0,
	delivery_timeout_s = 900.0, -- how long to wait for the car you order
	delivery_scan_s = 2.0,
	drive_speed = 40.0,         -- m/s, as an upper limit while following
	drive_gap_m = 8.0,
	drive_flags = 0xC0036,
	loot_m = 35.0,              -- inside: loot within this range of you, in the same building
	outside_m = 8.0,            -- outside: only what lies around you
	floor_m = 4.5,
	grab_m = 1.8,
	counter_m = 2.2,            -- close enough when a counter is in the way
	stuck_s = 6.0,
	still_s = 3.0,              -- not a step in this time: try the next one
	loot_reissue_s = 2.0,
	grab_s = 0.6,
	panes = 5,                  -- glass broken at most for one thing
	sweep_m = 14.0,             -- inside: how far around you the room is looked over
	sweep_rays = 220,           -- sight lines per tick
	scan_ms = 5,                -- time per tick for reading the object list
}

-- From the top, clockwise. "drive", "split" and "bag" are the game's own choices (A, Y, B).
local WHEEL = { "split", "loot", "bag", "boot", "drive", "back", "extra", "mycar" }
-- one place, LT and RT between them
local SIDES: { [string]: { string } } = { back = { "back", "follow" }, mycar = { "mycar", "callcar" } }
local ORDERS = { "drive", "sell", "follow", "mycar", "callcar", "loot", "back", "boot", "kill", "haul" }

local TEXT = require("partner_texts")

type Point = { x: number, y: number, z: number }
type Loot = { slot: number, flags: number, index: number, at: Point, model: string, d: number,
	item: number?,      -- the inventory item a pickup stands for
	panes: number?,     -- glass broken for it
	struck: boolean?,   -- its glass was struck
	case: string?,      -- the case that glass belongs to
	h: string?,         -- its handle, when a sight line found it
	stand: Point?,      -- where to stand for it
	what: string?,
	shown: boolean? }   -- it lies in a wall showcase
type Job = {
	order: string,
	partner: string,
	age: number,
	since: number,      -- since the task was last given
	stage: string,
	car: string?,
	lead: string?,      -- the car being followed
	target: string?,
	weapon: number?,    -- what your partner held when told to attack
	scan: any,          -- the object scan in progress
	queue: { Loot }?,
	loot: Loot?,
	took: number,
	cash_before: number,
	from: any,          -- where your partner was when last sent
	moved: boolean?,    -- they have moved since this piece of loot was chosen
	asked: boolean?,    -- the game was asked a second time to remove the pickup
	pieces: number,     -- put in the bags
	smashed: number,    -- panes broken
	locked: number,     -- things behind something closed
	value: number?, doors: number?, along: { Loot }?, own: boolean?, gestures: number?, plain: number?,
	picked: number?,    -- when the game's own gesture reached the thing
	away: boolean?,     -- the thing was moved out of sight
	swing: number?,     -- when the blow began
	full: boolean?,     -- something was left for lack of room
	bag: any,           -- the bag being taken
	steal: any,         -- the car your partner takes to follow you
	boot: any,          -- the bags being put in the car
	bring: any,         -- your car being brought to you
	had: number?,       -- pieces of the item before the last one
}

-- Settings ------------------------------------------------------------------------------

local function words(key: string): string
	local t: { [string]: string } = TEXT.en
	return t[key] or key
end

-- Game calls ----------------------------------------------------------------------------

local failed: { [string]: any } = {}

local function log(text: string)
	vise.log("better partner: " .. text)
end
local Debug = require("partner_debug").new(Settings.level, log, function() return vise.time.clock() end)
local Popup = require("partner_popup")
local RestartNotice = Popup.new(vise.storage, function()
	return Settings.get("prompts") == true and Settings.get("vise_ini_notice") == true
end, function()
	return Popup.show((vise :: any).gameui, vise.native.call, (vise :: any).subtitle)
end, log)

-- One native call. One that raises answers nil, is logged once, and rests before it is tried again: 2 s, then twice as long
-- each time, a minute at most. Each way of calling it (its signature) counts for itself.
local function call(name: string, sig: string, ...: any): (any, any, any)
	local f = failed[name]
	if f ~= nil and f[sig] ~= nil and vise.time.clock() < f[sig].till then
		return nil, nil, nil
	end
	local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
	if not ok then
		f = f or {}
		failed[name], f[sig] = f, f[sig] or { rest = 1 }
		if f[sig].rest == 1 then
			if not Debug.native(name, sig, a) then
				log(name .. " failed: " .. tostring(a))
			end
		end
		f[sig].rest = math.min(f[sig].rest * 2, 60)
		f[sig].till = vise.time.clock() + f[sig].rest
		return nil, nil, nil
	end
	return a, b, c
end

local function say(key: string, order: string?) -- written on screen only when it tells what is in the way
	log("unsaid: " .. key)
	Debug.failure(order, key)
	Talk.notes.why(key, order)
end

local function tell(order: string, key: string?, good: boolean?, refused: boolean?, detail: any?)
	if good ~= true then
		Debug.failure(order, key, detail or if refused then { refused = true } else nil)
	end
	if not Talk.over(order, key, good, refused) and key ~= nil then
		log("unsaid: " .. key)
	end
	Talk.notes.why(key, order, not refused)
end

local function valid(h: any): boolean
	return type(h) == "string" and vise.native.handle_valid(h)
end

local function alive(h: any): boolean
	return valid(h)
		and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
		and call("ENTITY::IS_ENTITY_DEAD", "h->b", h) == false
end

local function point(x: any, y: any, z: any): Point?
	if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
		return nil
	end
	return { x = x, y = y, z = z }
end

local function position(h: string): Point?
	return point(call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true))
end

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function apart(a: string, b: string): number
	local pa, pb = position(a), position(b)
	if pa == nil or pb == nil then
		return math.huge
	end
	return distance(pa, pb)
end

local function player(): string?
	local me = call("PLAYER::PLAYER_PED_ID", "->h")
	return if alive(me) then me else nil
end

local function partner_ped(): string?
	local p = call("PLAYER::_GET_PARTNER_PED", "->h")
	return if alive(p) then p else nil
end

local function car_of(ped: string): string?
	if call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) ~= true then
		return nil
	end
	local car = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
	return if valid(car) then car else nil
end

local function wheel_free(car: string): boolean
	return call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, -1) == true
end

local function drives(ped: string, car: string): boolean
	return car_of(ped) == car and not wheel_free(car)
end

-- What you aim at right now.
local function aimed(): string?
	local id = call("PLAYER::GET_PLAYER_INDEX", "->i32")
	if type(id) ~= "number" then
		return nil
	end
	local out = buffer.create(16)
	if call("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "i32,buf->b", id, out) ~= true then
		return nil
	end
	local h = buffer.tostring(out)
	return if alive(h) then h else nil
end

-- Cars near `ped`, nearest first. The native writes the address of a script array: the count
-- at +0x10, 16-byte handles from +0x28.
local function cars_near(ped: string): { string }
	local cell = buffer.create(64)
	call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", ped, cell)
	local addr = buffer.readu32(cell, 4) * 4294967296 + buffer.readu32(cell, 0)
	if addr < 0x10000 then
		return {}
	end
	local head = vise.memory.read(addr, 0x30)
	if head == nil or buffer.readu32(head, 0x14) ~= 0 then
		return {}
	end
	local count = math.min(buffer.readu32(head, 0x10), 64)
	local items = if count > 0 then vise.memory.read(addr + 0x28, count * 16) else nil
	if items == nil then
		return {}
	end
	local found: { { h: string, d: number } } = {}
	for i = 0, count - 1 do
		local h = buffer.readstring(items, i * 16, 16)
		if alive(h) then
			table.insert(found, { h = h, d = apart(ped, h) })
		end
	end
	table.sort(found, function(a, b)
		return a.d < b.d
	end)
	local out = {}
	for _, f in found do
		table.insert(out, f.h)
	end
	return out
end

local function usable(car: any, partner: string, reach: number): boolean
	return alive(car)
		and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", car) == true
		and call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false) == true
		and (wheel_free(car) or drives(partner, car))
		and apart(partner, car) <= reach
end

-- The car an order is about. `keep` is a car that must stay yours.
local function pick_car(target: string?, me: string, partner: string, order: string, keep: string?): string?
	local reach = CONFIG.known_car_m
	if target ~= nil and target ~= keep and usable(target, partner, reach) then
		return target
	end
	local own = call("PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", partner)
	if order == "sell" or order == "drive" then
		local current = car_of(partner)
		if current ~= nil and drives(partner, current) then
			return current
		end
		local mine = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
		if usable(mine, partner, reach) then
			return mine
		end
		return if usable(own, partner, reach) then own else nil
	end
	if own ~= keep and usable(own, partner, reach) then
		return own
	end
	for _, car in cars_near(me) do
		if car ~= keep and usable(car, partner, CONFIG.car_scan_m) then
			return car
		end
	end
	return nil
end

-- Loot ----------------------------------------------------------------------------------
--
-- The game's object list is read directly: asking the game about hundreds of props gives each a
-- script handle, those are never freed, and running out of them stops the game. Only the one
-- pickup being taken gets a handle. Nothing here writes to memory.

local OBJECT_POOL = 0xABBE2E8       -- -> items, u32 size, u32 capacity, +0x28 flags, +0x30 live mask
local PICKUP_STRIDE = 0xABBE024
local PICKUP_INDEX = 0xABBE030
local NO_COMPONENT = 0xFFFF
local WALLET = 0x96F2DE61           -- PATHSET_PLAYER_CURRENCY

-- The bundles a clerk puts on the counter are plain props, not pickups.
local CASH: { [string]: boolean } = {}
for _, name in { "prop_am_com_cash_pile_used_02a", "prop_am_com_cash_pile_used_03a", "prop_am_com_cash_pile_used_04a" } do
	CASH[string.upper(string.sub(vise.mm3_64(name), 3))] = true
end

local looted: { [string]: boolean } = {} -- "slot:generation" of what has been taken

local function loot_key(slot: number, flags: number): string
	return slot .. ":" .. bit32.band(flags, 0x7FE0000)
end

local started = 0.0 -- this tick's reading

local function mark_looted(item: Loot)
	looted[item.h or loot_key(item.slot, item.flags)] = true
end

local function in_time(): boolean
	return (vise.time.clock() - started) * 1000 < CONFIG.scan_ms
end

local function mem(address: number, size: number): buffer?
	return vise.memory.read(address, size)
end

-- During a scan the tables are read a page at a time and each page once: a read can be slow.
local function table_mem(pool: any, address: number, size: number): (buffer?, number)
	local at = address % 4096
	if pool.pages == nil or at + size > 4096 then
		return mem(address, size), 0
	end
	local page = pool.pages[address - at]
	if page == nil then
		page = mem(address - at, 4096) or false
		pool.pages[address - at] = page
	end
	return page or nil, at
end

local function u32_at(address: number): number?
	local b = mem(address, 4)
	return if b ~= nil then buffer.readu32(b, 0) else nil
end

local function u64_at(address: number): number?
	local b = mem(address, 8)
	if b == nil then
		return nil
	end
	local n = buffer.readu32(b, 4) * 4294967296 + buffer.readu32(b, 0)
	return if n >= 0x10000 and n < 0x800000000000 then n else nil
end

local function image_base(): number?
	local at = call("VISE::_GAME_IMAGE_BASE", "->u64")
	local n = if type(at) == "string" then tonumber(at) else at
	return if type(n) == "number" and n > 0 then n else nil
end

-- The object list and the two tables that say what an object is, read once per order.
local function object_pool(): any
	local base = image_base()
	local at = if base ~= nil then u64_at(base + OBJECT_POOL) else nil
	local head = if at ~= nil then mem(at, 0x38) else nil
	if base == nil or at == nil or head == nil then
		return nil
	end
	local items, flags = u64_at(at), u64_at(at + 0x28)
	local size, count = buffer.readu32(head, 8), buffer.readu32(head, 12)
	if items == nil or flags == nil or size ~= 0x110 or count == 0 or count > 65536 then
		return nil -- not the layout this was written for
	end
	local pool: any = { items = items, flags = flags, size = size, count = count, mask = buffer.readu32(head, 0x30) }
	pool.pickup_stride, pool.pickup_words = u32_at(base + PICKUP_STRIDE), u64_at(base + PICKUP_INDEX)
	return pool
end

local function is_pickup(pool: any, index: number): boolean
	if pool.pickup_stride == nil or pool.pickup_words == nil then
		return false
	end
	local b, at = table_mem(pool, pool.pickup_words + (index * pool.pickup_stride + 0x0B) * 2, 2)
	return b ~= nil and buffer.readu16(b, at) ~= NO_COMPONENT
end

local function same_object(pool: any, item: Loot): boolean
	if item.h ~= nil then
		local now = if call("ENTITY::DOES_ENTITY_EXIST", "h->b", item.h) == true then position(item.h) else nil
		return now ~= nil and distance(now, item.at) < 1.0
	end
	local flags = u32_at(pool.flags + item.slot * 4)
	return flags ~= nil and bit32.band(pool.mask, bit32.bnot(flags)) == 0
		and loot_key(item.slot, flags) == loot_key(item.slot, item.flags)
end

local function new_scan(me: string): any
	local pool, at = object_pool(), position(me)
	if pool == nil or at == nil then
		return nil
	end
	pool.pages = {}
	local inside = call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", me)
	local here = call("INTERIOR::GET_INTERIOR_FROM_COLLISION", "v3->i32", at.x, at.y, at.z)
	local ours, more = {}, {}
	if type(inside) == "number" and inside ~= 0 then
		ours[inside] = true
		if type(here) == "number" and here ~= 0 and here ~= inside then
			ours[here], more[inside] = true, true -- the game still has you in the room you just left
			inside = here
		end
	else
		ours[0] = true -- the street
	end
	return { pool = pool, me = at, inside = true, joined = ours, more = more, first = table.clone(ours),
		interior = if type(inside) == "number" then inside else 0,
		outdoors = type(inside) ~= "number" or inside == 0,
		reach = if type(inside) == "number" and inside ~= 0 then 22.0 else CONFIG.outside_m, -- sight lines stop at sweep_m
		next = 0, live = 0, near = {}, models = {}, found = {} }
end

local function live_flags(scan: any, slot: number): number?
	local pool = scan.pool
	local from = slot - slot % 1024
	if scan.flags_from ~= from then
		scan.flags_from = from
		scan.flags_part = mem(pool.flags + from * 4, math.min(1024, pool.count - from) * 4)
	end
	if scan.flags_part == nil then
		return nil
	end
	local f = buffer.readu32(scan.flags_part, (slot - from) * 4)
	return if bit32.band(pool.mask, bit32.bnot(f)) == 0 then f else nil
end

-- Notes the object if it is in range; `b` holds it from `from` on.
local function note_near(scan: any, slot: number, flags: number, b: buffer, from: number)
	local me = scan.me
	-- A position is an offset in a 32 m cell.
	local at = {
		x = buffer.readf32(b, from + 0x70) + 32 * buffer.readi16(b, from + 0x7C),
		y = buffer.readf32(b, from + 0x74) + 32 * buffer.readi16(b, from + 0x7E),
		z = buffer.readf32(b, from + 0x78),
	}
	if scan.spots ~= nil and math.abs(at.z - me.z) < 2.5 then
		local x, y = math.floor(at.x * 2), math.floor(at.y * 2) -- half a metre
		for i = x - 1, x + 1 do
			for k = y - 1, y + 1 do
				scan.spots[i * 100000 + k] = true
			end
		end
	end
	if not (distance(at, me) <= (if scan.outdoors then CONFIG.outside_m else CONFIG.loot_m)) or looted[loot_key(slot, flags)] then
		return
	end
	local id = buffer.readu32(b, from + 0x9C)
	if bit32.band(id, 0x3E0000) == 0x80000 then
		local archetype = buffer.readu32(b, from + 0x24) * 4294967296 + buffer.readu32(b, from + 0x20)
		table.insert(scan.near, { slot = slot, flags = flags, at = at, index = bit32.band(id, 0x1FFFF), archetype = archetype })
	end
end

local function model_of(scan: any, archetype: number): string
	local model = scan.models[archetype]
	if model == nil then
		local hash, at = nil, 0
		if archetype >= 0x10000 then
			hash, at = table_mem(scan.pool, archetype + 0x60, 8)
		end
		model = if hash ~= nil
			then string.format("%08X%08X", buffer.readu32(hash, at + 4), buffer.readu32(hash, at))
			else ""
		scan.models[archetype] = model
	end
	return model
end

local BAG_MODEL = "CC8B2EC5037E818D"

local function classify(scan: any, item: any)
	local at = item.at
	if math.abs(at.z - scan.me.z) > CONFIG.floor_m
		or not scan.outdoors and not scan.joined[call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", at.x, at.y, at.z) or 0] then
		return -- another floor, or the shop next door
	end
	local model = model_of(scan, item.archetype)
	if model == "" or model == BAG_MODEL then
		return
	elseif not CASH[model] and not (scan.stands or {})[model] and not is_pickup(scan.pool, item.index) then
		return
	end
	table.insert(scan.found, { slot = item.slot, flags = item.flags, index = item.index, at = at, model = model, d = 0 })
end

-- Goes on with the scan within this tick's budget. True once everything has been looked at.
local function scan_some(scan: any): boolean
	local pool = scan.pool
	local per_read = 4096 // pool.size
	local steps = 0
	started = vise.time.clock() - (scan.spared or 0) / 1000
	while (steps == 0 or in_time()) and steps < 3000 do
		steps += 1
		local slot = scan.next
		if slot < pool.count then
			if live_flags(scan, slot) == nil then
				scan.next += 1
			else
				local n = math.min(per_read, pool.count - slot)
				local b = mem(pool.items + slot * pool.size, n * pool.size)
				for i = 0, n - 1 do
					local flags = live_flags(scan, slot + i)
					if flags ~= nil then
						scan.live += 1
						if b ~= nil then
							note_near(scan, slot + i, flags, b, i * pool.size)
						end
					end
				end
				scan.next += n
			end
		else
			local item = table.remove(scan.near)
			if item == nil then
				pool.pages = nil -- from here on, what is read must be current
				return true
			end
			classify(scan, item)
		end
	end
	return false
end

-- The closest to your partner; they go from one thing to the next without crossing the shop.
local function take_closest(queue: { Loot }, partner: string, last: Point?, side: ((Loot) -> boolean)?): Loot?
	return table.remove(queue, Talk.home.next(queue, position(partner), last, side) or #queue)
end

local function wallet(delta: number): number?
	local n = call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, delta)
	return if type(n) == "number" and n >= 0 then n else nil
end

-- Bags --------------------------------------------------------------------------------
--
-- Loot goes where the player's own loot goes. A carried bag is an object in the world and a row in
-- its carrier's inventory; the loot is rows under that row. The game is asked for every change; its
-- memory is only read, to find the rows. An item fits a bag as often as the game says.

local LOOT_CASH = 0x7C407083        -- plain money, never bagged
local Bag: any = { pocket = nil }
do
	local MODEL = "0xCC8B2EC5037E818D" -- prop_am_con_bag_player_duffle_01a
	local ROW, POCKET = 0x0F8B3AA4, 0xADD53A2D
	function Bag.is(item: number): boolean
		return string.find("0F8B3AA4 8C703474 970D49AE 8F43B903 AE2777E2 BD1414A3 CAF9B06E DFFCDA74 EAC6F008 FAE51158 1D37D4E9 352A05E1 48AF2CEB 5E735873 7B719277", string.format("%08X", item), 1, true) ~= nil
	end
	local LOOT_SLOT = 0xE2F17C38
	local ROW_SLOTS = { 0x2A0DE6F6, 0x42ED18B0 } -- the game keeps one bag in each, and refuses another there
	local MANAGER = 0xA922BD8
	local REQUEST = 0x3EAE9DD       -- the type an add request starts with

	local function at(b: buffer, from: number): number?
		local n = buffer.readu32(b, from + 4) * 4294967296 + buffer.readu32(b, from)
		return if n >= 0x10000 and n < 0x800000000000 and n % 4 == 0 then n else nil
	end

	local function mul(a: number, k: number): number
		local lo, hi = a % 65536, a // 65536
		return (lo * k % 4294967296 + (hi * k % 65536) * 65536) % 4294967296
	end

	local function inventory(id: number): number?
		local base = image_base()
		local manager = if base ~= nil then u64_at(base + MANAGER) else nil
		local head = if manager ~= nil then mem(manager + 0x77C8, 16) else nil
		local first = if head ~= nil then at(head, 8) else nil
		if head == nil or first == nil then
			return nil
		end
		local groups = buffer.readu32(head, 0)
		id %= 4294967296
		local x = mul(bit32.bxor(id, bit32.rshift(id, 16)), 0x85EBCA6B)
		x = mul(bit32.bxor(x, bit32.rshift(x, 13)), 0xC2B2AE35)
		x = bit32.bxor(x, bit32.rshift(x, 16))
		local g = bit32.band(bit32.rshift(x, 7), groups - 1)
		for _ = 1, math.min(3, groups) do
			local b = mem(first + g * 0x110, 0x110)
			if b == nil then
				return nil
			end
			for i = 0, 15 do
				if buffer.readi8(b, i) >= 0 and buffer.readu32(b, 16 + i * 16) == id then
					return at(b, 24 + i * 16)
				end
			end
			g = bit32.band(g + 1, groups - 1)
		end
		return nil
	end

	-- An id as the game's scripts hold it: each half with its two words swapped.
	local function id_of(raw: buffer): buffer
		local id = buffer.create(16)
		for to, from in { [0] = 4, [4] = 0, [8] = 12, [12] = 8 } do
			buffer.writeu32(id, to, buffer.readu32(raw, 0x20 + from))
		end
		return id
	end

	local function read_row(address: number): any
		local raw = mem(address, 0x48)
		local def = if raw ~= nil then at(raw, 0x38) else nil
		local head = if def ~= nil then mem(def, 16) else nil
		if raw == nil or head == nil then
			return nil
		end
		return { at = address, item = buffer.readu32(head, 8), n = buffer.readu32(raw, 0x18), id = id_of(raw),
			count = buffer.readu16(raw, 0x10), list = at(raw, 8), parent = at(raw, 0x30) }
	end

	local function children(row: any): { any }
		local out: { any } = {}
		local n = math.min(row.count, 64)
		local list = if n > 0 and row.list ~= nil then mem(row.list, n * 8) else nil
		if list ~= nil then
			for i = 0, n - 1 do
				local child = at(list, i * 8)
				local r = if child ~= nil then read_row(child) else nil
				if r ~= nil then
					table.insert(out, r)
				end
			end
		end
		return out
	end

	local search: any = nil

	local function is_pocket(row: any): boolean
		if row == nil or row.item ~= POCKET or row.parent == nil then
			return false
		end
		local up = read_row(row.parent)
		return up ~= nil and buffer.tostring(up.id) == buffer.tostring(Bag.root)
	end

	-- Starts looking for the place in your partner's inventory that holds their bags.
	function Bag.begin(partner: string)
		Bag.inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", partner)
		Bag.root = buffer.create(16)
		local going = search
		search = nil
		if type(Bag.inv) ~= "number" or Bag.inv == -1 or Bag.inv == 0 then
			Bag.pocket = nil
			return
		end
		call("INVENTORY::_INVENTORY_GET_CHARACTER_ROOT_GUID", "i32,buf->", Bag.inv, Bag.root)
		if going ~= nil and going.root == buffer.tostring(Bag.root) then
			search = going -- already on it
			return
		end
		if Bag.pocket ~= nil and is_pocket(read_row(Bag.pocket)) then
			return -- where it was last time
		end
		Bag.pocket = nil
		local inv = inventory(Bag.inv)
		local head = if inv ~= nil then mem(inv, 0x18) else nil
		local own = if head ~= nil then at(head, 0x10) else nil
		local map = if own ~= nil then mem(own + 0x60, 16) else nil
		local first = if map ~= nil then at(map, 8) else nil
		if map ~= nil and first ~= nil and buffer.readu32(map, 0) <= 4096 then
			search = { groups = buffer.readu32(map, 0), first = first, next = 0, rows = {}, root = buffer.tostring(Bag.root),
				time = 0.0 }
		end
	end

	-- Goes on with it within this tick's budget. True when it is over.
	-- Ahead of the first order, a little at a time: it takes seconds.
	function Bag.early(dt: number, partner: string?)
		Bag.wait = (Bag.wait or 3.0) - dt
		if search ~= nil then
			search.time += dt
			local since = search.time
			started = vise.time.clock() - (CONFIG.scan_ms - 2) / 1000
			if Bag.search(true) then
				log(string.format("the bags are %s after %.1f s", if Bag.pocket ~= nil then "known" else "not found", since))
			end
		elseif Bag.wait <= 0.0 and not Bag.tried and partner ~= nil then
			Bag.tried = true
			Bag.begin(partner)
		end
	end

	function Bag.met(dt: number)
		Bag.look = (Bag.look or 0.0) + dt
		if Bag.look < 2.0 or search ~= nil or not Bag.tried then
			return
		end
		Bag.look = 0.0
		local pal = partner_ped()
		if pal ~= nil and pal ~= Bag.who then
			Bag.who, Bag.tried, Bag.wait = pal, false, 2.0
		end
	end

	function Bag.search(set: boolean?): boolean
		if not set then
			started = vise.time.clock()
		end
		while search ~= nil and in_time() do
			local address = table.remove(search.rows)
			if address ~= nil then
				local row = read_row(address)
				if row ~= nil and row.item == POCKET and is_pocket(row) then
					Bag.pocket, search = address, nil
				end
			elseif search.next < search.groups then
				local b = mem(search.first + search.next * 0x190, 0x190)
				search.next += 1
				if b ~= nil then
					for i = 0, 15 do
						local row = if buffer.readi8(b, i) >= 0 then at(b, 16 + i * 24 + 16) else nil
						if row ~= nil then
							table.insert(search.rows, row)
						end
					end
				end
			else
				search = nil
			end
		end
		return search == nil
	end

	-- The bags your partner has on them.
	function Bag.rows(): { any }
		local pocket = if Bag.pocket ~= nil then read_row(Bag.pocket) else nil
		local out: { any } = {}
		if pocket ~= nil and pocket.item == POCKET then
			for _, row in children(pocket) do
				if Bag.is(row.item) then
					table.insert(out, row)
				end
			end
		end
		return out
	end

	-- How many of an item one bag takes; 0 for what is not loot. (1 is a bag, or a one-off.)
	local most: { [number]: number } = {}
	function Bag.most(item: number): number
		if most[item] == nil then
			local n = call("ITEMDATABASE::_ITEMDATABASE_GET_ITEM_MAX_COUNT_IN_SLOT", "u32,u32,i32->i32", item, LOOT_SLOT, 0)
			most[item] = Talk.home.holds(call, item, n)
		end
		return most[item]
	end

	local function carried(ped: string): number
		local n = call("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", ped)
		return if type(n) == "number" then n else 0
	end

	-- The bag that has room, or whether your partner can take one more.
	function Bag.room(partner: string, item: number, n: number, share: number?): (any, boolean)
		local each = Bag.most(item)
		if each == 0 or Bag.pocket == nil then
			return nil, false
		end
		for _, row in Bag.rows() do
			local used = 0
			for _, piece in children(row) do
				used += piece.n / math.max(Bag.most(piece.item), 1)
			end
			if used < 0.9879 then
				return row, false
			end
		end
		return nil, carried(partner) < 2 and call("PED::_CAN_PED_CARRY_ANOTHER_ENTITY", "h->b", partner) == true
	end

	function Bag.count(item: number): number
		local n = 0 -- the game's own count stops at the first bag that has some
		for _, row in Bag.rows() do
			for _, piece in children(row) do
				n += if piece.item == item then piece.n else 0
			end
		end
		return n
	end

	local function add(item: number, n: number, into: buffer, slot: number): boolean
		local base = image_base()
		local mark = if base ~= nil then mem(base + REQUEST + 0x10, 8) else nil
		if base == nil or mark == nil or buffer.readu32(mark, 0) ~= 0xDF027728 or buffer.readu32(mark, 4) ~= 0xD21B3990 then
			log("bag: not the game build this was written for")
			return false
		end
		local r = buffer.create(0x60)
		buffer.writeu32(r, 0x00, (base + REQUEST) % 4294967296)
		buffer.writeu32(r, 0x04, (base + REQUEST) // 4294967296)
		buffer.writeu32(r, 0x08, 0xBC9403C8) -- the reason
		buffer.writeu32(r, 0x24, item)
		buffer.writei32(r, 0x28, n)
		buffer.copy(r, 0x2C, into, 0, 16)
		buffer.writeu32(r, 0x3C, slot)
		return call("INVENTORY::_INVENTORY_ADD_ITEM_BY_GUID", "i32,buf->i32", Bag.inv, r) ~= nil
	end

	function Bag.put(row: any, item: number, n: number): boolean
		return add(item, n, row.id, LOOT_SLOT)
	end

	local function link_of(object: string): (number, buffer)
		local inv, id = buffer.create(8), buffer.create(16)
		call("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", object, inv, id)
		return buffer.readi32(inv, 0), id
	end

	-- Takes one more bag, a step at a time: "wait", "done" or "failed".
	function Bag.take(j: any, me: string): string
		local b = j.bag
		b.age += CONFIG.tick_s
		if b.stage == "make" then
			local p, m = position(j.partner), position(me)
			if p == nil or m == nil then
				return "failed"
			end
			local d = math.sqrt((m.x - p.x) ^ 2 + (m.y - p.y) ^ 2) -- towards you, where there is no wall
			local k = if d > 1.6 then 0.9 / d else -0.9 / math.max(d, 0.1)
			b.at = { x = p.x + (m.x - p.x) * k, y = p.y + (m.y - p.y) * k, z = p.z }
			b.had = carried(j.partner)
			if call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", MODEL, b.at.x, b.at.y, b.at.z, true) ~= 1 then
				return "failed"
			end
			b.stage, b.age = "find", 0.0
		elseif b.stage == "find" and b.age >= 0.5 then
			local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", b.at.x, b.at.y, b.at.z, 2.0,
				MODEL, false, false, false)
			local inv = if valid(h) then link_of(h) else 0
			if valid(h) and (inv == -1 or inv == 0) and h ~= call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", me)
				and h ~= call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", j.partner) then
				b.object = h
				call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
				call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", h, 0, j.partner, 0, 512)
				b.stage, b.age = "carry", 0.0
			end
		elseif b.stage == "carry" and b.age >= 0.5 and carried(j.partner) > b.had then
			b.old = {}
			for _, row in Bag.rows() do
				b.old[buffer.tostring(row.id)] = true
			end
			local pocket = read_row(Bag.pocket)
			local free: number? = nil
			for _, slot in ROW_SLOTS do
				local n = if pocket ~= nil then call("INVENTORY::INVENTORY_GET_CHILDREN_IN_SLOT_COUNT", "i32,buf,u32->i32",
					Bag.inv, pocket.id, slot) else nil
				if free == nil and n == 0 then
					free = slot
				end
			end
			if pocket == nil or free == nil or not add(ROW, 1, pocket.id, free) then
				log(string.format("bag: %s", if free == nil then "both places are taken" else "not added"))
				return "failed"
			end
			b.stage, b.age = "row", 0.0
		elseif b.stage == "row" then
			for _, row in Bag.rows() do
				if not b.old[buffer.tostring(row.id)] then
					b.row = row
					call("INVENTORY::_SET_ITEM_FOR_ENTITY", "i32,h,buf->", Bag.inv, b.object, row.id)
					b.stage, b.age = "link", 0.0
					return "wait"
				end
			end
		elseif b.stage == "link" and b.age >= 0.5 then
			local inv, id = link_of(b.object)
			if inv == Bag.inv and buffer.tostring(id) == buffer.tostring(b.row.id) then
				return "done"
			end
		end
		return if b.age > 5.0 then "failed" else "wait"
	end

	-- A bag that could not be taken does not stay in the world.
	function Bag.drop(j: any)
		local b = j.bag
		j.bag = nil
		if b ~= nil and b.stage == "find" then
			local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", b.at.x, b.at.y, b.at.z, 1.0, MODEL, false,
				false, false)
			b.object = if valid(h) and link_of(h) == 0 then h else nil
		end
		if b ~= nil and b.object ~= nil and b.row == nil and valid(b.object) then
			call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(b.object))
		end
	end
end

-- Boot --------------------------------------------------------------------------------
--
-- Your partner puts the bags they carry in the car's boot and comes back. The game's own storage
-- task does the walk to the boot, the lid or door and the gesture. It moves no row by itself, and hands
-- the bag back to your partner at its end while the row is still theirs: so the row is moved here, at
-- the instant the bag is laid down, which is watched every tick. No memory is read. A bag counts as
-- stored only once its row, with all its loot, is seen in the car.
--
-- Uses from the mod: CONFIG.reissue_s, log, call, valid, alive, position, distance, apart, car_of, cars_near.

local Boot: any = {
	reach_m = 80.0,         -- partner to car, at most
	used = {} :: { string }, -- cars one of you two sat in, the latest first
	foot_m = 15.0,          -- beyond this, only a task that never takes a vehicle
	near_m = 2.5,           -- from here the game's task does the rest
	walk_s = 60.0, still_s = 5.0,
	put_s = 25.0,           -- one bag, lid included
	settle_s = 3.0,         -- for a moved row to show in the car
	lay_s = 1.5,            -- gestures with the boot open, at least, before a task that ended counts as done
	by_hand = false,        -- without the game's gesture when its task will not start; not tried in the game
}
do
	local BAG_ITEM, POCKET_ITEM = 0x0F8B3AA4, 0xADD53A2D
	local POCKET_SLOT, BAG_SLOTS, LOOT_SLOT = 0x5E21B84F, { 0x2A0DE6F6, 0x42ED18B0 }, 0xE2F17C38
	local STORAGE_SLOT = 0x23C538BE -- the boot, under a vehicle's root
	local HELD_SLOT = 0x1D2757A5    -- what is in hand; the game leaves it out of its count
	local LID = 5                   -- the boot's door number, wherever the boot is
	local TASKS = { 13, 330, 349 }  -- what the game runs during such an interaction

	local function i32(n: number): number
		return if n >= 2147483648 then n - 4294967296 else n
	end

	local function hex(id: buffer): string
		return string.format("%08X%08X", buffer.readu32(id, 0), buffer.readu32(id, 4))
	end

	local function same(a: buffer, b: buffer): boolean
		return buffer.tostring(a) == buffer.tostring(b)
	end

	-- Rows -------------------------------------------------------------------------------

	local function root(inv: number): buffer
		local id = buffer.create(16)
		call("INVENTORY::_INVENTORY_GET_CHARACTER_ROOT_GUID", "i32,buf->", inv, id)
		return id
	end

	local function count(inv: number, parent: buffer, slot: number): number
		local n = call("INVENTORY::INVENTORY_GET_CHILDREN_IN_SLOT_COUNT", "i32,buf,u32->i32", inv, parent, slot)
		return if type(n) == "number" then n else 0
	end

	local function child(inv: number, parent: buffer, slot: number, i: number): any
		local b = buffer.create(0x40)
		if call("INVENTORY::_INVENTORY_GET_CHILDREN_IN_SLOT_ITEM", "i32,buf,u32,i32,buf->b", inv, parent, slot, i, b) ~= true then
			return nil
		end
		local id = buffer.create(16)
		buffer.copy(id, 0, b, 0, 16)
		return { id = id, item = buffer.readu32(b, 0x10), slot = buffer.readu32(b, 0x24), n = buffer.readu32(b, 0x30) }
	end

	-- What a bag holds, as text to compare.
	local function loot(inv: number, bag: buffer): string
		local held: { [number]: number } = {}
		for i = 0, math.min(count(inv, bag, LOOT_SLOT), 64) - 1 do
			local row = child(inv, bag, LOOT_SLOT, i)
			if row ~= nil then
				held[row.item] = (held[row.item] or 0) + row.n
			end
		end
		local out: { string } = {}
		for item, n in held do
			table.insert(out, string.format("%08X x%d", item, n))
		end
		table.sort(out)
		return table.concat(out, ", ")
	end

	local function bags_of(ped: string): (number?, { any })
		local out: { any } = {}
		local inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
		if type(inv) ~= "number" or inv == -1 or inv == 0 then
			return nil, out
		end
		local pocket = child(inv, root(inv), POCKET_SLOT, 0)
		if pocket ~= nil and pocket.item == POCKET_ITEM then
			for _, slot in BAG_SLOTS do
				local row = if count(inv, pocket.id, slot) > 0 then child(inv, pocket.id, slot, 0) else nil
				if row ~= nil and Bag.is(row.item) then
					table.insert(out, row)
				end
			end
		end
		return inv, out
	end

	local function link_of(entity: string): (number, buffer)
		local inv, id = buffer.create(8), buffer.create(16)
		call("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", entity, inv, id)
		return buffer.readi32(inv, 0), id
	end

	-- The storage row: under the row the car itself stands for, else in the car's own inventory. That is
	-- the order in which the game looks.
	Boot.bags, Boot.link_of = bags_of, link_of
	-- From one character to the other: both inventories, the taker's pocket, a free place in it.
	function Boot.way(giver: string, taker: string): (number?, number?, any, number?)
		local from, to = (bags_of(giver)), (bags_of(taker))
		local pocket = if to ~= nil then child(to, root(to), POCKET_SLOT, 0) else nil
		if pocket ~= nil and pocket.item == POCKET_ITEM then
			for _, slot in BAG_SLOTS do
				if count(to :: number, pocket.id, slot) == 0 then
					return from, to, pocket, i32(slot)
				end
			end
		end
		return nil, nil, nil, nil
	end

	local function store_of(car: string): (number, any)
		local owner, own = link_of(car)
		if owner ~= -1 and owner ~= 0 then
			local row = child(owner, own, STORAGE_SLOT, 0)
			if row ~= nil then
				return owner, row
			end
		end
		local inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car)
		if type(inv) ~= "number" or inv == -1 or inv == 0 then
			return 0, nil
		end
		return inv, child(inv, root(inv), STORAGE_SLOT, 0)
	end

	-- The boot's storage as the game counts it: slots less one, less what is in it. `free` lists the
	-- slots that take a bag, `rows` the bags already there.
	function Boot.look(car: string, item: number?): (any, string?) -- free: the places for this kind of bag
		if call("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY", "h->b", car) ~= true then
			return nil, "boot_none"
		end
		local inv, store = store_of(car)
		if store == nil then
			log("boot: the car has no storage row yet")
			return nil, "boot_unknown"
		end
		-- The slots are listed under a key of the item's, not under the item.
		local about = buffer.create(0x100)
		if call("ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_INFO", "u32,buf,i32->b", store.item, about, 0) ~= true then
			log(string.format("boot: nothing known of storage %08X", store.item))
			return nil, "boot_unknown"
		end
		local kind = buffer.readu32(about, 4)
		local slots = call("ITEMDATABASE::_ITEMDATABASE_GET_HAS_SLOT_COUNT", "i32,u32->u32", i32(kind), 0)
		slots = if type(slots) == "number" then math.min(slots, 64) else 0
		local s: any = { inv = inv, id = store.id, item = store.item, slots = slots, used = 0, bags = 0, free = {}, rows = {} }
		local info = buffer.create(16)
		for i = 0, slots - 1 do
			if call("ITEMDATABASE::_ITEMDATABASE_GET_HAS_SLOT_INFO", "u32,i32,buf,i32->b", kind, i, info, 0) == true then
				local slot = buffer.readu32(info, 0)
				local n = if slot == HELD_SLOT then 0 else count(inv, store.id, slot)
				s.used += n
				for k = 0, math.min(n, 16) - 1 do
					local row = child(inv, store.id, slot, k)
					if row ~= nil and Bag.is(row.item) then
						table.insert(s.rows, row)
					end
					s.bags += if row ~= nil and Bag.is(row.item) then 1 else 0
				end
				local most = call("ITEMDATABASE::_ITEMDATABASE_GET_ITEM_MAX_COUNT_IN_SLOT", "u32,u32,i32->i32", item or BAG_ITEM,
					slot, 0)
				if n == 0 and slot ~= HELD_SLOT and type(most) == "number" and most >= 1 then
					table.insert(s.free, slot)
				end
			end
		end
		s.room = math.max(math.min(#s.free, slots - 1 - s.used), 0)
		return s, nil
	end

	-- Where the boot is -------------------------------------------------------------------

	local function lid(car: string): number
		local r = call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", car, LID)
		return if type(r) == "number" then r else 0
	end

	-- 1 when the boot is at the front, -1 at the rear, and whether that was seen or only supposed.
	function Boot.side(car: string): (number, boolean)
		for _, name in { "boot", "boot_dummy", "door_boot" } do
			for _, hash in { vise.joaat(name), tonumber(string.sub(vise.mm3_64(name), -8), 16) :: number } do
				local bone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", car, i32(hash))
				if type(bone) == "number" and bone >= 0 then
					local x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, bone)
					if type(x) == "number" and (x ~= 0 or y ~= 0) then
						local _, along = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, x, y, z)
						if type(along) == "number" and math.abs(along) > 0.2 then
							return if along > 0 then 1 else -1, true
						end
					end
				end
			end
		end
		return -1, false
	end

	-- Just beyond the bumper on the boot's side.
	local function stand(car: string): (any, string)
		local side, seen = Boot.side(car)
		local low, high = buffer.create(16), buffer.create(16)
		call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", call("ENTITY::GET_ENTITY_MODEL", "h->u64", car), low, high)
		local edge = if side > 0 then buffer.readf32(high, 4) else -buffer.readf32(low, 4)
		if not (edge > 1.0 and edge < 12.0) then
			edge = 2.5
		end
		local x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car, 0.0, side * (edge + 0.7), 0.0)
		if type(x) ~= "number" then
			return nil, "?"
		end
		return { x = x, y = y, z = z }, (if side > 0 then "front" else "rear") .. (if seen then "" else " (supposed)")
	end

	-- An open boot is never locked. Your partner opens nothing that is.
	local function locked(car: string): boolean
		if lid(car) > 0.1 then
			return false
		end
		local whole = call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", car)
		local own = call("VEHICLE::GET_VEHICLE_INDIVIDUAL_DOOR_LOCK_STATUS", "h,i32->i32", car, LID)
		if type(whole) == "number" and whole >= 2 or type(own) == "number" and own >= 2 then
			log(string.format("boot: locked (car %s, boot %s)", tostring(whole), tostring(own)))
			return true
		end
		return false
	end

	-- Bags in the world -------------------------------------------------------------------

	local function in_hand(ped: string): string?
		local h = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
		return if valid(h) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true then h else nil
	end

	local function attached(entity: string, to: string): boolean
		return call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", entity, to) == true
	end

	-- Within the car's own box, and not on the ground.
	local function inside(car: string, entity: string): boolean
		local p = position(entity)
		if p == nil then
			return false
		end
		local low, high = buffer.create(16), buffer.create(16)
		call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", call("ENTITY::GET_ENTITY_MODEL", "h->u64", car), low, high)
		local x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, p.x, p.y, p.z)
		return type(x) == "number"
			and x > buffer.readf32(low, 0) - 0.2 and x < buffer.readf32(high, 0) + 0.2
			and y > buffer.readf32(low, 4) - 0.3 and y < buffer.readf32(high, 4) + 0.3
			and z > buffer.readf32(low, 8) + 0.15
	end

	local function link(entity: string, inv: number, id: buffer)
		call("INVENTORY::_SET_ITEM_FOR_ENTITY", "i32,h,buf->", inv, entity, id)
	end

	-- The item the ped was marked with for the task goes back to what it was: the game may remove
	-- the row an entity is marked with when that entity goes.
	local function unmark(j: any)
		local b = j.boot
		if b.marked ~= nil then
			if alive(j.partner) then
				link(j.partner, b.marked.inv, b.marked.id)
			end
			b.marked = nil
		end
	end

	-- The object of a bag whose row is safe in the car. It is untied first: the game may take the row along.
	local function remove(bag: string)
		link(bag, 0, buffer.create(16))
		call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", bag, true, true)
		call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(bag))
	end

	local function busy(ped: string): boolean
		for _, id in TASKS do
			if call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", ped, id) == true then
				return true
			end
		end
		return false
	end

	local watched: any = nil    -- the job whose bag is being stored
	local stray: any = nil      -- a stored bag whose object must not stay on your partner

	-- Where the row of the bag being stored is now: "car", "partner", "both", "none" or "changed".
	local function whereabouts(j: any): (string, any, any)
		local b = j.boot
		local _, mine = bags_of(j.partner)
		local still = false
		for _, row in mine do
			still = still or same(row.id, b.row.id)
		end
		local store = Boot.look(b.car, b.row.item)
		if store == nil then
			return if still then "partner" else "none", nil, nil
		end
		local new: any = nil
		for _, row in store.rows do
			-- In a car that is not yours the game adds an empty bag of its own (seen live): that is not this one.
			if not b.before[buffer.tostring(row.id)] and (b.loot == "" or loot(store.inv, row.id) ~= "") then
				new = row
			end
		end
		if new == nil then
			return if still then "partner" else "none", store, nil
		elseif still then
			return "both", store, new
		end
		return if loot(store.inv, new.id) == b.loot then "car" else "changed", store, new
	end

	-- Moves the row, with what is under it, as the game's own code does.
	local function move_row(j: any, store: any): boolean
		local b = j.boot
		if store == nil or store.room < 1 then
			log("boot: no slot for the row")
			return false
		end
		local got = buffer.create(16)
		local ok = call("INVENTORY::_INVENTORY_TRANSFER_ITEM", "i32,i32,buf,u64,buf,i32,buf->b", b.inv, store.inv, b.row.id,
			math.max(b.row.n, 1), store.id, i32(store.free[1]), got)
		log(string.format("boot: row %s moved by the mod: %s", hex(b.row.id), tostring(ok)))
		return ok == true
	end

	-- The order ---------------------------------------------------------------------------

	-- The cars that are yours to use: your last one, then by distance your partner's, any other you two sat
	-- in, and those nearby whose last driver was one of you. A wreck is none of them.
	local function no(name: string, h: string): boolean
		return call("VEHICLE::" .. name, "h->b", h) == false
	end

	function Boot.cars(partner: string): { string }
		local out: { string } = {}
		local function add(h: any)
			if valid(h) and alive(h) and not table.find(out, h) then
				table.insert(out, h)
			end
		end
		add(call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h"))
		add(call("PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", partner))
		for _, h in Boot.used do
			add(h)
		end
		local me = call("PLAYER::PLAYER_PED_ID", "->h")
		for _, h in cars_near(partner) do
			local driver = call("VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT", "h,i32->h", h, -1)
			-- After a load the game no longer knows who drove what; a parked car of the street needs a key, yours does not.
			-- Nor does the traffic, part of which drives with nobody inside (seen live): its engine tells it.
			if driver == partner or valid(driver) and driver == me
				or not valid(driver) and no("GET_IS_VEHICLE_ENGINE_RUNNING", h) and no("IS_VEHICLE_STOLEN", h)
					and no("_VEHICLE_IS_KEY_LOCKED", h) then
				add(h)
			end
		end
		-- Yours stays first, the others by how near they are.
		local mine = if out[1] == call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h") then out[1] else nil
		table.sort(out, function(a, b)
			if a == mine or b == mine then
				return a == mine and b ~= mine
			end
			return apart(partner, a) < apart(partner, b)
		end)
		return out
	end

	-- Remembers the cars you two sit in: the game only tells the last one of each.
	function Boot.notice()
		for _, ped in { call("PLAYER::PLAYER_PED_ID", "->h") or false, call("PLAYER::_GET_PARTNER_PED", "->h") or false } do
			local car = if valid(ped) then car_of(ped :: string) else nil
			if car ~= nil and Boot.used[1] ~= car then
				local at = table.find(Boot.used, car)
				if at ~= nil then
					table.remove(Boot.used, at)
				end
				table.insert(Boot.used, 1, car)
				Boot.used[9] = nil
			end
		end
	end

	-- Chooses the car. Nil when the order can go ahead, or what to say.
	-- The car the bags can go to, with its inventory and how many bags; else why not.
	local function choice(partner: string, target: string?): (string?, number, number, string?)
		if car_of(partner) ~= nil then
			return nil, 0, 0, "in_car"
		end
		local inv, rows = bags_of(partner)
		local bag = in_hand(partner)
		if inv == nil or #rows == 0 or bag == nil then
			log(string.format("boot: %d bag rows, %s", #rows, if bag ~= nil then "a bag in the world" else "none in the world"))
			return nil, 0, 0, "boot_no_bag"
		end
		local cars: { any } = { target }
		if target == nil or call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", target) ~= true then
			cars = Boot.cars(partner)
		end
		local why: string? = nil
		for _, car in cars do
			local d = if alive(car) then apart(partner, car) else math.huge
			local store, no = nil, "boot_far"
			if d <= Boot.reach_m then
				if locked(car) then
					no = "boot_locked"
				else
					store, no = Boot.look(car, rows[1].item)
					if store ~= nil and store.room < 1 then
						no = "boot_full"
					end
				end
			end
			log(string.format("boot: car %.0f m away, %s", d, if store ~= nil
				then string.format("storage %08X, %d slots, %d used, room for %d", store.item, store.slots, store.used,
					store.room)
				else tostring(no)))
			if store ~= nil and store.room >= 1 then
				return car, inv, #rows, nil
			end
			if why == nil or why == "boot_far" then
				why = no
			end
		end
		return nil, 0, 0, why or "no_car"
	end

	function Boot.begin(j: any, _me: string, target: string?): string?
		local car, inv, total, why = choice(j.partner, target)
		if car == nil then
			return why
		end
		j.boot = { car = car, inv = inv, stored = 0, total = total, tries = 0 }
		j.stage = "boot_walk"
		return nil
	end

	local function walk(j: any)
		local b = j.boot
		local at, side = stand(b.car)
		b.at = at
		j.since = 0.0
		if at == nil then
			return
		end
		if b.side ~= side then
			b.side = side
			log("boot: at the " .. side)
		end
		-- By any means is by car too: over 65 m they took one off a stranger. So on foot to the car first.
		b.far = apart(j.partner, b.car) > Boot.foot_m
		if b.far then
			call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", j.partner, b.car, -1, Boot.foot_m - 6.0, 2.0)
			return
		end
		call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", j.partner, at.x, at.y, at.z,
			if apart(j.partner, b.car) > 10.0 then 2.0 else 1.0, string.rep("\0", 16), false, 0, 0.0)
	end

	-- Called once the job is in place and the partner is deaf and unarmed.
	function Boot.go(j: any)
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
		j.age, j.boot.from, j.boot.still = 0.0, position(j.partner), 0.0
		walk(j)
	end

	local function leave(j: any, key: string)
		unmark(j)
		j.boot.say = key
		j.stage, j.age = "boot_shut", 0.0
	end

	local function put(j: any)
		local b = j.boot
		local _, rows = bags_of(j.partner)
		local store, no = Boot.look(b.car, if #rows > 0 then rows[1].item else nil)
		local bag = in_hand(j.partner)
		if store == nil then
			leave(j, no or "failed")
			return
		elseif bag == nil or #rows == 0 then
			leave(j, if b.stored > 0 then "boot_done" else "boot_no_bag")
			return
		elseif store.room < 1 then
			leave(j, if b.stored > 0 then "boot_part" else "boot_full")
			return
		elseif locked(b.car) then
			leave(j, "boot_locked")
			return
		end
		-- The row this very bag stands for.
		local inv, id = link_of(bag)
		b.row = nil
		for _, row in rows do
			if inv == b.inv and same(row.id, id) then
				b.row = row
			end
		end
		if b.row == nil and #rows == 1 and (inv == -1 or inv == 0) then
			b.row = rows[1]
			link(bag, b.inv, b.row.id)
			log("boot: the bag was not tied to its row; tied now")
		end
		if b.row == nil then
			log(string.format("boot: the bag in hand belongs to inventory %d, not to one of %d rows", inv, #rows))
			leave(j, "failed")
			return
		end
		b.bag, b.loot, b.before, b.sent, b.busy, b.open = bag, loot(b.inv, b.row.id), {}, false, false, lid(b.car)
		b.t, b.gesture, b.laying, b.loose, b.idle, b.new, b.back = 0.0, 0.0, 0.0, 0.0, 0.0, nil, false
		local owner = link_of(b.car)
		b.street = owner == -1 or owner == 0
		b.rest, b.early, b.quick, b.down, b.far, b.spot, b.still_s = 0.0, false, false, false, nil, nil, 0.0
		for _, row in store.rows do
			b.before[buffer.tostring(row.id)] = true
		end
		log(string.format("boot: storing %s with [%s]", hex(b.row.id), b.loot))
		j.age = 0.0
		if b.hand then
			j.stage = "boot_hand"
			call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", b.car, LID, false, false)
			return
		end
		local was, held = link_of(j.partner)
		b.marked = { inv = was, id = held }
		link(j.partner, b.inv, b.row.id) -- as the game does just before
		local r = buffer.create(0x60)
		buffer.writei32(r, 0x04, 3)         -- put away
		buffer.writestring(r, 0x10, b.car)
		buffer.writei32(r, 0x34, 2)         -- the target is an entity
		buffer.writestring(r, 0x44, bag)    -- what is put away
		b.tries += 1
		local ok = call("TASK::_TASK_VEHICLE_STORAGE_INTERACTION", "h,buf->b", j.partner, r)
		log("boot: the game's storage task answers " .. tostring(ok))
		j.stage = "boot_put"
		b.refused = ok ~= true
		watched = j
	end

	local function no_start(j: any, why: string)
		local b = j.boot
		log("boot: " .. why)
		unmark(j)
		if b.tries < 2 then
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
			put(j)
		elseif Boot.by_hand then
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
			b.hand = true
			put(j)
		else
			leave(j, "failed")
		end
	end

	local function stored(j: any, new: any)
		local b = j.boot
		b.stored += 1
		b.tries = 0
		log(string.format("boot: %d of %d stored, row %s in slot %08X", b.stored, b.total, hex(new.id), new.slot))
		put(j)
	end

	-- The row is in the car: the object stands for it there, and your partner for nothing any more.
	local function confirm(j: any): string
		local b = j.boot
		local where, store, new = whereabouts(j)
		if where == "car" then
			b.new = new
			unmark(j)
			if valid(b.bag) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", b.bag) == true then
				link(b.bag, store.inv, new.id)
				stray = { bag = b.bag, ped = j.partner, inv = store.inv, t = 0.0 }
				if b.early and attached(b.bag, j.partner) then
					-- The rest of the task shows nothing but the bag hanging there: it is cut short.
					call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
					remove(b.bag)
					stray.asked, b.quick = true, true
				end
			end
		end
		return where
	end

	-- The bag has just been laid down, or the task has just ended after it: once per bag.
	local function laid(j: any, how: string)
		local b = j.boot
		log(string.format("boot: %s after %.2f s, lid at %.2f", how, b.t, lid(b.car)))
		j.stage, b.t = "boot_check", 0.0
		local where, store = whereabouts(j)
		if where == "partner" then
			b.sent = true
			b.back = not move_row(j, store)
		end
		if not b.back then
			confirm(j)
		end
	end

	local function watch_put(j: any, dt: number)
		local b = j.boot
		local ratio = lid(b.car)
		if ratio > b.open + 0.1 then
			b.open, b.opened = ratio, true
		end
		local running = busy(j.partner)
		b.busy = b.busy or running
		if call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", j.partner, 330) == true then
			b.gesture += dt
			b.laying += if ratio > 0.1 then dt else 0.0
			b.rest = 0.0
			-- The hand lets go well before the gesture ends: the bag, brought half a metre closer to the
			-- car since the boot opened, no longer moves.
			local p = if ratio > 0.1 then position(b.bag) else nil
			if p ~= nil then
				local d = apart(b.bag, b.car)
				b.far = math.max(b.far or d, d)
				if b.spot == nil or distance(p, b.spot) > 0.03 then
					b.spot, b.still_s = p, 0.0
				else
					b.still_s += dt
				end
				-- In a car that is not yours the game takes the bag away as the hand lets go, about a metre further in,
				-- and puts an empty one of its own there: it is stored just before that.
				b.down = b.laying >= 1.0 and (b.still_s >= 0.12 and b.far - d >= 0.5 or b.street and b.far - d >= 0.6)
			end
		else
			b.rest += dt
		end
		if call("ENTITY::DOES_ENTITY_EXIST", "h->b", b.bag) ~= true then
			laid(j, "the bag is gone from the world")
		elseif attached(b.bag, b.car) then
			laid(j, "the bag is on the car")
		elseif not attached(b.bag, j.partner) then
			b.loose += dt
			if b.gesture > 0 and inside(b.car, b.bag) then
				laid(j, "the bag was laid down")
			elseif b.loose >= 1.0 then
				log("boot: the bag is neither carried nor in the car")
				leave(j, "failed")
			end
		elseif b.refused then
			no_start(j, "the task was refused")
		elseif running and (b.down or b.laying >= Boot.lay_s and b.rest >= 0.1) and inside(b.car, b.bag) then
			-- Seen live: the hand is done, the bag hangs in the boot for three seconds more, still tied
			-- to them, then jumps back. It is stored now and not shown any more.
			b.early = true
			laid(j, if b.down then "the bag lies still in the boot," else "the gesture is over, the bag is in the boot,")
		elseif b.busy and not running and b.laying >= Boot.lay_s then
			laid(j, "the gesture is over, the bag never seen to leave them,")
		elseif b.t >= 4.0 and not running then
			no_start(j, if b.busy then "the task ended with the bag still carried" else "the task never began")
		elseif b.t >= Boot.put_s then
			b.tries = 2
			no_start(j, "the task did not end")
		end
	end

	local function watch_check(j: any, dt: number)
		local b = j.boot
		b.idle = if busy(j.partner) then 0.0 else b.idle + dt
		-- the gesture is left to end, and the object to come back
		local waits = b.idle < (if b.quick then 0.05 else 0.5) and b.t < 8.0
		if b.back then
			if not waits then
				if call("ENTITY::DOES_ENTITY_EXIST", "h->b", b.bag) == true and not attached(b.bag, j.partner) then
					log("boot: the bag is given back")
					call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", b.bag, 0, j.partner, 0, 512)
				end
				leave(j, "failed")
			end
		elseif b.new ~= nil then
			if waits or (stray ~= nil and stray.asked and stray.t < 1.0) then
				return
			elseif call("ENTITY::DOES_ENTITY_EXIST", "h->b", b.bag) == true and attached(b.bag, j.partner) then
				if stray ~= nil and stray.t < 8.0 then
					return
				end
				log("boot: STOP, the row is in the car but the object stays on them")
				leave(j, "failed")
			else
				stored(j, b.new)
			end
		elseif confirm(j) ~= "car" and b.t >= Boot.settle_s then
			-- "none", "both" and "changed" are left as they are: a second write could only make it worse.
			log(string.format("boot: STOP, the row is: %s; it held [%s]", (whereabouts(j)), b.loot))
			leave(j, "failed")
		end
	end

	-- Every tick, on its own: the order's own steps are too far apart to see the bag being laid down.
	function Boot.watch(dt: number)
		if stray ~= nil then
			stray.t += dt
			if not alive(stray.ped) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", stray.bag) ~= true or stray.t >= 10.0 then
				stray = nil
			elseif stray.asked == nil and attached(stray.bag, stray.ped) and not busy(stray.ped) then
				local inv = link_of(stray.bag)
				if inv == stray.inv or inv == 0 or inv == -1 then -- else it was taken out again since
					log("boot: the object came back to them; removed")
					remove(stray.bag)
					stray.asked, stray.t = true, 0.0
				end
			end
		end
		local j = watched
		if j == nil then
			return
		elseif j.boot == nil or (j.stage ~= "boot_put" and j.stage ~= "boot_check") then
			watched = nil
			return
		elseif not alive(j.boot.car) or not alive(j.partner) then
			return -- Boot.step ends it
		end
		j.boot.t += dt
		if j.stage == "boot_put" then
			watch_put(j, dt)
		else
			watch_check(j, dt)
		end
	end
	local since = 0.0
	vise.on_tick(function(dt: number)
		Boot.watch(dt)
		since += dt
		if since >= 1.0 and vise.native.available() then
			since = 0.0
			Boot.notice()
		end
	end)

	-- True while the order goes on; false when your partner should come back, with what to say.
	function Boot.step(j: any, _me: string, dt: number): (boolean, string?)
		local b = j.boot
		if not alive(b.car) then
			log("boot: the car is gone")
			unmark(j)
			return false, "failed"
		end
		if j.stage == "boot_walk" then
			local at = position(j.partner)
			if car_of(j.partner) ~= nil or at == nil then
				return false, nil
			end
			if apart(j.partner, b.car) > Boot.reach_m + 15.0 then
				log("boot: the car drove away")
				return false, "boot_far"
			end
			if b.at ~= nil and distance(at, b.at) <= Boot.near_m then
				put(j)
				return true, nil
			end
			if b.from ~= nil and distance(at, b.from) > 0.6 then
				b.from, b.still = at, 0.0
			else
				b.from = b.from or at
				b.still += dt
			end
			if b.still >= Boot.still_s or j.age >= Boot.walk_s then
				log(string.format("boot: not reached, %.1f m from the car after %.0f s", apart(j.partner, b.car), j.age))
				return false, "boot_path"
			elseif j.since >= CONFIG.reissue_s or b.far and apart(j.partner, b.car) <= Boot.foot_m then
				walk(j)
			end
		elseif j.stage == "boot_hand" then
			if j.age >= 1.2 and not b.sent then
				local _, store = whereabouts(j)
				b.sent = true
				if not move_row(j, store) then
					leave(j, "failed")
				end
			elseif b.sent then
				local where, _, new = whereabouts(j)
				if where == "car" then
					remove(b.bag)
					stored(j, new)
				elseif j.age >= 1.2 + Boot.settle_s then
					log("boot: after the move the row is: " .. where)
					leave(j, "failed")
				end
			end
		elseif j.stage == "boot_shut" then
			if b.shut == nil then
				if not (b.opened or b.hand) or lid(b.car) <= 0.05 then
					b.shut = "done"
				elseif not busy(j.partner) or j.age >= 3.0 then
					-- The game's own gesture: false shuts, true opens.
					local r = buffer.create(0x60)
					buffer.writestring(r, 0x10, b.car)
					buffer.writei32(r, 0x34, 2)
					local ok = call("TASK::_TASK_VEHICLE_DOOR_INTERACT", "h,buf,i32,b->b", j.partner, r, LID, false)
					b.shut, j.age = if ok == true then "asked" else "late", 0.0
				end
			elseif b.shut == "asked" then
				if lid(b.car) <= 0.05 then
					b.shut, j.age = "done", 0.0
				elseif j.age >= 7.0 then
					b.shut = "late"
				end
			elseif b.shut == "late" then
				log("boot: the lid stayed open; shut without them")
				call("VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", b.car, LID, false)
				b.shut, j.age = "done", 0.0
			elseif j.age >= 0.8 then -- the hand comes back
				log(string.format("boot: over, %d of %d stored", b.stored, b.total))
				return false, b.say
			end
		end
		return true, nil
	end

	-- Another order, a mission or a reload came in between: a bag already in the boot keeps its loot.
	function Boot.cancel(j: any)
		local b = j.boot
		if b == nil then
			return
		end
		if j.stage == "boot_check" and b.new == nil and not b.back and alive(b.car) then
			local now = confirm(j) -- `stray` then looks after the object, without the job
			if now ~= "car" then
				log("boot: stopped, the row is: " .. now)
			end
		end
		unmark(j)
		j.boot, watched = nil, nil
	end

	-- Why the wheel cannot offer the order now, nil when it can: the same answer as the order itself.
	function Boot.holds(ped: string): boolean
		local h = in_hand(ped)
		local model = if h ~= nil then call("ENTITY::GET_ENTITY_MODEL", "h->u64", h) else nil
		if type(model) == "string" and string.sub(string.upper(model), 3) == "CC8B2EC5037E818D" then
			return true
		end
		local _, rows = bags_of(ped)
		return #rows > 0
	end

	function Boot.at_wheel(ped: string, car: string): boolean
		return car_of(ped) == car and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1) == ped
	end

	-- The car with a bag in its boot, or any when the partner carries one: yours, theirs or one you both used; never one somebody else is driving.
	function Boot.loaded(me: string, partner: string, target: string?): (string?, string)
		local cars = Boot.cars(partner)
		local first: { any } = { car_of(me) or false, car_of(partner) or false, if target ~= nil
			and table.find(cars, target) ~= nil then target else false }
		for _, car in first do
			if car then
				local i = table.find(cars, car)
				if i ~= nil then
					table.remove(cars, i)
				end
				table.insert(cars, 1, car)
			end
		end
		local why, has = "no_car", Boot.holds(partner)
		for i = 1, math.min(#cars, 8) do
			local car = cars[i]
			if (usable(car, partner, math.huge) or Boot.at_wheel(me, car))
				and call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false) == true then
				if apart(partner, car) <= CONFIG.known_car_m then
					local store = Boot.look(car)
					if has or store ~= nil and store.bags > 0 then
						return car, ""
					end
					why = "haul_empty"
				elseif why == "no_car" then
					why = "boot_far"
				end
			end
		end
		return nil, why
	end

	function Boot.refusal(partner: string, target: string?): string?
		local _, _, _, why = choice(partner, target)
		return why
	end
end

-- Sight lines: 17 is walls and objects, 64 is glass.
local SOLID, GLASS, ANYTHING = 17, 64, 511

-- What a line meets first: its object, if it is one, and where. Nil when nothing is in the way.
local function meets(a: Point, b: Point, flags: number, ignore: string): (Point?, string?)
	local id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
		a.x, a.y, a.z, b.x, b.y, b.z, flags, ignore, 4)
	local hit, at, normal, object = buffer.create(8), buffer.create(32), buffer.create(32), buffer.create(16)
	call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, hit, at, normal, object, false)
	if buffer.readu8(hit, 0) == 0 then
		return nil, nil
	end
	local h = buffer.tostring(object)
	return { x = buffer.readf32(at, 0), y = buffer.readf32(at, 4), z = buffer.readf32(at, 8) }, if valid(h) then h else nil
end

-- Looks the room over from above: first a coarse grid, to leave out the bare floor, then a finer one
-- on the furniture, from several heights because of the shelves. True once done.
local THROUGH_GLASS = 447
local WALL_CASE = "A011D32F7160515E"
local cases: { Point } = {} -- the wall showcases seen in this room
local LEVELS = { 1.0, 0.65, 0.35, 0.05, -0.25, -0.55 }

-- Where one can walk from where you stand without opening anything: closed doors and walls stop it.
-- What lies beyond is left alone, opening is up to you. True once done.
local Walk: any = {}
do
local STEP = 0.4
-- How much more cash you can carry. The game's name for this read is wrong: it gives the limit.
function Walk.purse(): number
	local most = call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_IN_PATHSET", "i32,u32,u32->i64", -1073741822, LOOT_CASH, WALLET)
	local now = wallet(0)
	if type(most) ~= "number" or most <= 0 or now == nil then
		return math.huge
	end
	return math.max(most - now, 0)
end

-- Your partner stands and waits. With no task at all, the game has them hold up the room again.
function Walk.hold(partner: string, seconds: number)
	call("TASK::TASK_STAND_STILL", "h,i32->", partner, math.floor(seconds * 1000))
end

-- Takes your partner off the door they guard. True when they had such a post.
function Walk.unpost(partner: string): boolean
	local posted = false
	for _, kind in { true, false } do
		if call("PED::IS_PED_DEFENSIVE_AREA_ACTIVE", "h,b->b", partner, kind) == true then
			call("PED::REMOVE_PED_DEFENSIVE_AREA", "h,b->", partner, kind)
			posted = true
		end
	end
	return posted
end

-- Inside for good: the pavement before the window still belongs to the shop for the game's other answer.
function Walk.indoors(scan: any, x: number, y: number, z: number): boolean
	if scan.strict == nil then
		scan.strict = call("INTERIOR::GET_INTERIOR_FROM_COLLISION", "v3->i32", scan.me.x, scan.me.y, scan.me.z) == scan.interior
	end
	return scan.joined[call(if scan.strict then "INTERIOR::GET_INTERIOR_FROM_COLLISION" else "INTERIOR::GET_INTERIOR_AT_COORDS",
		"v3->i32", x, y, z) or 0] == true
		or scan.strict and next(scan.more) ~= nil and scan.more[call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
			or 0] == true
end

-- Walking from here to there leads into a room next to this one: it belongs to the place too. Not the one after.
function Walk.next_room(scan: any, a: Point, b: Point): boolean
	local id = call("INTERIOR::GET_INTERIOR_FROM_COLLISION", "v3->i32", b.x, b.y, scan.me.z)
	if id == 0 then -- the seam between two rooms belongs to neither
		id = call("INTERIOR::GET_INTERIOR_FROM_COLLISION", "v3->i32", 2 * b.x - a.x, 2 * b.y - a.y, scan.me.z)
		if id ~= 0 and scan.joined[id or 0] then
			return true
		end
	end
	if type(id) ~= "number" or id == 0 or scan.joined[id] or not scan.first[call("INTERIOR::GET_INTERIOR_FROM_COLLISION",
		"v3->i32", a.x, a.y, scan.me.z) or 0] then
		return false
	end
	scan.joined[id], scan.more[id] = true, true
	log(string.format("loot: one more room, through %.1f %.1f", b.x, b.y))
	return true
end

-- On this floor, and not out in the street.
function Walk.here(scan: any, at: Point): boolean
	return scan.outdoors or math.abs(at.z - scan.me.z) <= 1.6 and Walk.indoors(scan, at.x, at.y, at.z)
end

-- The doors nearby that are not locked: scan.doors, from the game's own list of them. Only read, never asked
-- for: the door commands are not safe in numbers. A locked one is yours to open. True once done.
local DOORS = 0x7C22880 -- u32 groups, u32 doors, -> groups of 16 marks and 16 (id, record)
function Walk.doors(scan: any): boolean
	local r = scan.registry
	if r == nil then
		local base = image_base()
		local head = if base ~= nil then mem(base + DOORS, 8) else nil
		local first = if base ~= nil then u64_at(base + DOORS + 8) else nil
		local groups = if head ~= nil and first ~= nil then buffer.readu32(head, 0) else 0
		r = { first = first, groups = if groups <= 1024 then groups else 0, next = 0, row = 1, rows = {}, near = {} }
		scan.registry, scan.doors = r, {}
	end
	while in_time() do
		if r.next < r.groups then
			local n = math.min(15, r.groups - r.next) -- a read is slow: as much at once as it can give
			local b = mem(r.first + r.next * 0x110, n * 0x110)
			r.next += n
			for i = 0, if b ~= nil then n * 16 - 1 else -1 do
				local from = i // 16 * 0x110
				if buffer.readu8(b, from + i % 16) < 128 then
					local at = buffer.readu32(b, from + 28 + i % 16 * 16) * 4294967296 + buffer.readu32(b,
						from + 24 + i % 16 * 16)
					if at >= 0x10000 and at < 0x800000000000 then
						table.insert(r.rows, at)
					end
				end
			end
			if r.next >= r.groups then
				table.sort(r.rows)
			end
		elseif #r.near > 0 then
			local o = mem(scan.pool.items + table.remove(r.near) * scan.pool.size + 0x70, 16)
			if o ~= nil then
				local at = { x = buffer.readf32(o, 0) + 32 * buffer.readi16(o, 12),
					y = buffer.readf32(o, 4) + 32 * buffer.readi16(o, 14), z = buffer.readf32(o, 8) }
				if distance(at, scan.me) < scan.reach + 3.0 then
					table.insert(scan.doors, at)
				end
			end
		elseif r.row <= #r.rows then
			local first, last = r.rows[r.row], r.row
			while last < #r.rows and r.rows[last + 1] - first <= 4000 and r.rows[last + 1] - r.rows[last] <= 0x400 do
				last += 1
			end
			local b = mem(first + 0x2C, r.rows[last] - first + 12)
			for k = r.row, if b ~= nil then last else 0 do
				local from = r.rows[k] - first
				local slot = bit32.band(buffer.readu32(b, from), 0x1FFFF)
				if slot < scan.pool.count and bit32.band(buffer.readu32(b, from + 8), 1) == 0 then
					table.insert(r.near, slot)
				end
			end
			r.row = last + 1
		else
			return true
		end
	end
	return false
end

-- Whether this object is a door nearby that is not locked.
function Walk.unlocked(scan: any, h: string): boolean
	local free = scan.walk.free
	if free[h] == nil then
		free[h] = false
		local p = position(h)
		for _, d in if p ~= nil then scan.doors else {} do
			if distance(p, d) < 0.3 then
				free[h] = true
				log(string.format("loot: the door at %.1f %.1f is not locked", d.x, d.y))
				break
			end
		end
	end
	return free[h]
end

function Walk.explore(scan: any, me: string): boolean
	local at = scan.me
	local w = scan.walk
	if w == nil then
		w = { open = { { 0, 0 } }, next = 1, been = { [0] = true }, shut = {} }
		scan.walk = w
	end
	local rays = 0
	started = vise.time.clock()
	local z = at.z + 0.35
	while w.open[w.next] ~= nil and rays < CONFIG.sweep_rays and (rays == 0 or in_time()) do
		local c = w.open[w.next]
		w.next += 1
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local i, j = c[1] + d[1], c[2] + d[2]
			local key = i * 1000 + j
			if not w.been[key] and (i * i + j * j) * STEP * STEP < scan.reach ^ 2 then
				rays += 1
				local a = { x = at.x + c[1] * STEP, y = at.y + c[2] * STEP, z = z }
				local b = { x = at.x + i * STEP, y = at.y + j * STEP, z = z }
				local hit, what = meets(a, b, 81, me)
				if hit ~= nil and what ~= nil then
					if w.free ~= nil and Walk.unlocked(scan, what) then
						hit = meets(a, b, 81, what) -- on through the doorway
					elseif w.free == nil then
						w.shut[what] = w.shut[what] or {}
						table.insert(w.shut[what], c)
					end
				end
				if hit == nil and (Walk.indoors(scan, b.x, b.y, at.z) or Walk.next_room(scan, a, b)) then
					w.been[key] = true
					table.insert(w.open, { i, j })
				end
			end
		end
	end
	if w.open[w.next] ~= nil then
		return false
	elseif w.free ~= nil then
		return true
	elseif not Walk.doors(scan) then
		return false
	end
	w.free = {}
	for h, cells in w.shut do
		for _, c in if Walk.unlocked(scan, h) then cells else {} do
			table.insert(w.open, c) -- from here on once more, through the door this time
		end
	end
	return w.open[w.next] == nil
end

function Walk.open_to_you(scan: any, p: Point, me: string, slack: number): boolean
	local w, at = scan.walk, scan.me
	if w == nil then
		return true -- outside, or found without looking the room over
	end
	local ci, cj = math.floor((p.x - at.x) / STEP + 0.5), math.floor((p.y - at.y) / STEP + 0.5)
	for ring = 0, 3 do
		for i = ci - ring, ci + ring do
			for j = cj - ring, cj + ring do
				if math.max(math.abs(i - ci), math.abs(j - cj)) == ring and w.been[i * 1000 + j] then
					local hit = meets({ x = at.x + i * STEP, y = at.y + j * STEP, z = at.z + 0.35 },
						{ x = p.x, y = p.y, z = p.z + 0.15 }, 17, me)
					if hit == nil or (hit.x - p.x) ^ 2 + (hit.y - p.y) ^ 2 < slack ^ 2 then
						return true
					end
				end
			end
		end
	end
	return false
end

end

Walk.cell = require("partner_grid")(CONFIG.sweep_m)
Walk.quick = { pass = true, grab = true, drawer = true, turn = true, strike = true, check = true, stowed = true, next = true,
	climb = true, hop = true }
Walk.bundles = { "835467D409DEC45F", "A696888355E27D7A", "A58F01EEDEA115E1", "12607DC663ABA62B", "7B6FEE9FCA26241B",
	"4AC0C875D0CA22B7" }

Walk.money = {}
for _, model in Walk.bundles do
	Walk.money[model] = true
end

-- Money that no ray can reach, such as what lies in an open till. One of each kind at most, so this
-- is asked again whenever nothing is left to grab.
function Walk.near_cash(scan: any): number
	local at, n = scan.me, 0
	for _, model in Walk.bundles do
		local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", at.x, at.y, at.z, scan.reach, "0x" .. model,
			false, false, false)
		if type(h) == "string" and vise.native.handle_valid(h) and not scan.seen[h] and not looted[h]
			and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
			local where = position(h)
			local item = call("ENTITY::_GET_OBJECT_ITEM_HASH", "h->i32", h)
			if where ~= nil and math.abs(where.z - at.z) <= CONFIG.floor_m and type(item) == "number"
				and item % 4294967296 == LOOT_CASH
				and scan.joined[call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", where.x, where.y, at.z) or 0] then
				scan.seen[h] = true
				scan.live += 1
				scan.total += 1
				n += 1
				table.insert(scan.found, { slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h,
					item = LOOT_CASH })
			end
		end
	end
	if n > 0 then
		log(string.format("loot: %d bundles out of sight, after %.1f s", n, scan.time or 0))
	end
	return n
end

-- Has the room scan go over the places where something was just taken. False when there are none.
function Walk.look_again(j: any): boolean
	local spots = j.spots
	if spots == nil or #spots == 0 or j.scan.fine == nil or (j.scan.total or 0) == 0 or (j.again or 0) >= 12 then
		return false
	end
	j.spots, j.again = {}, (j.again or 0) + 1
	Walk.near_cash(j.scan)
	local over: { Point } = {}
	for _, s in spots do
		local new = true
		for _, o in over do
			new = new and (o.x - s.x) ^ 2 + (o.y - s.y) ^ 2 > 0.2 ^ 2
		end
		if new then
			table.insert(over, s)
			for i = -5, 5 do
				for k = -5, 5 do
					table.insert(j.scan.fine, { x = s.x + i * 0.06, y = s.y + k * 0.06 })
				end
			end
		end
	end
	return true
end

-- Displays of the game that hold a jewel. Half of them are not marked as something to pick up.
Walk.stands = {}
for model in string.gmatch("01562FD6ACE829C9 01D9EE0A43F25CA1 084A601BAD8B21BA 0A72316A154ED3DC 0BFF230EA48D183A 0F9AD4AE26839A80 19B6868FF30B2A5C 1BA065CABD498193"
	.. " 2035B2DB76704308 2D1AFEA141BA7EF0 2ED3EE33ED341BB8 360397FB34859800 38D594D67231B5E3 3C1D9EA137D0961E 3C9505901757566A 3CE38E8B9614E598"
	.. " 43B79C4FE23EC459 4F90BA394C93F049 58165B4BF000F935 5F99F9E7ED86C391 65DD0D4A9217254B 66F7326C4DA64C21 684E9E02C2D3DADF 69C287D1C3AEC28E"
	.. " 6BC3A79733DE9934 72FA5A3B650A9704 75E5091F00937DAB 88D08EC933D1A04C 892FA7F8E9AF9CA9 9B3B085FA81A1E2C 9D2F2608BEE30465 9E5735A4A44EB498"
	.. " A12732217A00F6AB A1D4316986F67948 A3C3545CDECDAA3C AF86E0A79BD1E643 B12FCACCC09EA165 B3B1FAB85112DC5E B505089B940112BD B776CE8FBE0D1197"
	.. " B994432F55F122A2 BE5DF6901672317A BEE66D3D1E04FBD2 D2CC05B1FD0C4990 D755E80D8584DA4C D7A291FA6F10405B DA6B193D18B5CEDB DB074155EC59BB12"
	.. " DC7CE92A3A44B3DE E2DE160ED8CD10C7 EF0E41BF77FF0880 F39C66B122D440B1 FAD3AA4D58CAA593", "%x+") do
	Walk.stands[model] = true
end
Walk.safes = { ["5D0FC75B2979B549"] = true, ["DE55F231AC12BD35"] = true }
Walk.stands["5D0FC75B2979B549"], Walk.stands["DE55F231AC12BD35"] = true, true -- safes: they tell how much a hand takes
Walk.stands["929462B02E2B6545"], Walk.stands["E9599BADF4685266"] = true, true -- drawers of a bank
for model in string.gmatch("700A7B9C80F38305 4353FAB406B0E1D1 8C79B0B35F15E532 D9FEE302A39AB326 0261DA415F196F70 56BABFAB013EDA9E E9B93D92C153ECB5 3599C138B724163D 53F5C08B01E85891 9DD354F039C69EC7 DDDCF9C971EFC8D6 43D7F2A355812703 33812FEADA58AB2F CBB396010E97BBD7 C02B1330023C3C80 2164FA1CD1A7F89E C53D71FB61815181 99B4D5245434442A 4622341466E1FC28 FD9524DB2F9E8205 4BE895B7477AA36D 016D1AEB8A3E48D9 D272163847A7E566 B70B0947AD626E7B 6617D8869E9FB710 DB571EC1D236377B 984F3DE9F93EE2CD 71074E6A719CBE05", "%x+") do
	Walk.stands[model] = true
end
Walk.drugs = {}
for item in string.gmatch("E60D02F5 ED5FEE9F D298FD10 446B2FFD 8F9D8CFA B86E6A13 C4068DE5 1447376B 849EFA14 BEFB879F B09043FB 2344AD8C F7E34C21", "%x+") do
	Walk.drugs[tonumber(item, 16) :: number] = true
end
Walk.stands["6E0051F4509277B7"] = true -- the roll of money people drop, flat on the floor

function Walk.whole(scan: any, me: string)
	if not scan.explored then
		return -- which rooms belong here is not known yet
	end
	local w = scan.whole
	if w == nil then
		local pool = table.clone(scan.pool)
		pool.pages = {}
		w = { pool = pool, me = scan.me, interior = scan.interior, joined = scan.joined, outdoors = false, next = 0, live = 0,
			near = {}, models = {}, found = {},
			spared = CONFIG.scan_ms - 3.0, spots = {}, ticks = 0, new = 0, known = 0, lost = 0 }
		scan.whole = w
	end
	if w.done then
		return
	end
	w.ticks += 1
	if not w.read then
		w.stands = Walk.stands
		w.read = scan_some(w)
		return
	elseif scan.seen == nil then
		return -- the room itself first
	end
	for _ = 1, 12 do
		local item = table.remove(w.found)
		if item == nil then
			w.done = true
			log(string.format("loot: the game's list gave %d more things, %d known already, %d out of touch, in %d ticks", w.new,
				w.known, w.lost, w.ticks))
			return
		end
		local at, h = item.at, nil
		if Walk.safes[item.model] then
			scan.safes = scan.safes or {}
			table.insert(scan.safes, at)
			continue
		end
		if (CASH[item.model] or Walk.stands[item.model]) and math.abs(at.z - scan.me.z) > 1.6
			and distance({ x = at.x, y = at.y, z = scan.me.z }, scan.me) <= scan.reach
			and Walk.indoors(scan, at.x, at.y, at.z) then
			local taken = mem(w.pool.items + item.slot * w.pool.size + 0xEE, 1)
			if taken ~= nil and buffer.readu8(taken, 0) % 2 == 0 then
				scan.upper = scan.upper or {}
				table.insert(scan.upper, at)
			end
			return -- one of these at a time, reading takes a while
		end
		if Walk.desks[item.model] and Walk.here(scan, at) then
			for turn = 0, 11 do
				local a = turn * math.pi / 6
				local _, found = meets({ x = at.x + 0.9 * math.cos(a), y = at.y + 0.9 * math.sin(a), z = at.z + 0.6 },
					{ x = at.x, y = at.y, z = at.z + 0.6 }, SOLID, me)
				if found ~= nil and call("ENTITY::GET_ENTITY_MODEL", "h->u64", found) == "0x" .. item.model then
					Walk.spot_till(scan, found :: string, item.model, position(found :: string) or at)
					break
				end
			end
			return
		end
		if not CASH[item.model] and distance(at, scan.me) <= scan.reach and at.z < scan.me.z + 1.0
			and at.z > scan.me.z - 1.15 then
			for _, off in { { 0.0, 0.0 }, { 0.03, 0.03 }, { -0.03, -0.03 }, { 0.03, -0.03 }, { -0.03, 0.03 }, { 0.07, 0.0 },
				{ -0.07, 0.0 }, { 0.0, 0.07 }, { 0.0, -0.07 } } do
				local _, found = meets({ x = at.x + off[1], y = at.y + off[2], z = at.z + 0.15 },
					{ x = at.x + off[1], y = at.y + off[2], z = at.z - 0.01 }, ANYTHING, me)
				local there = if found ~= nil and call("ENTITY::GET_ENTITY_MODEL", "h->u64",
					found) == "0x" .. item.model then position(found) else nil
				if there ~= nil and distance(there, at) < 0.05 then
					h = found
					break
				end
			end
			local n = if h ~= nil then call("ENTITY::_GET_OBJECT_ITEM_HASH", "h->i32", h) else nil
			local what = if type(n) == "number" then n % 4294967296 else 0
			if h == nil then
				w.lost += 1
			elseif scan.seen[h] then
				local other = (scan.by or {})[h] -- also the one your partner is busy with
				if other ~= nil then
					other.slot, other.flags, other.index, other.known = item.slot, item.flags, item.index, true
					w.known += 1
				end
			elseif what == 0x961EDE90 or what == 0xF0C21B48 or what == 0xC7E59BAC or what == 0x8F07F1C7 or what == 0xC79E8AFA
				or what == LOOT_CASH or Walk.drugs[what] then
				scan.seen[h] = true
				scan.live += 1
				if not looted[h] and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
					scan.total += 1
					w.new += 1
					table.insert(scan.found, { slot = item.slot, flags = item.flags, index = item.index, at = at,
						model = item.model, d = 0, h = h,
						item = what, what = if what ~= LOOT_CASH and not Walk.drugs[what] then "jewels" else nil, known = true })
				end
			end
		end
	end
end

local function sweep(scan: any, me: string): boolean
	if not scan.explored then
		Walk.now = scan
		Walk.whole(scan, me)
		scan.explored = Walk.explore(scan, me)
		if scan.explored then
			log(string.format("loot: the room is known after %.1f s", scan.time or 0))
		end
		return false
	end
	local at = scan.me
	if scan.cell == nil then
		cases = {}
		scan.cell, scan.fine, scan.room, scan.seen, scan.rays, scan.total = 0, {}, {}, {}, 0, 0
		if Walk.near_cash(scan) > 0 then
			return false
		end
	end
	Walk.whole(scan, me)
	local rays = 0
	started = vise.time.clock()
	while rays < CONFIG.sweep_rays and (rays == 0 or in_time()) do
		local c = table.remove(scan.fine)
		if c == nil then
			scan.cell += 1
			local cell = Walk.cell(scan.cell)
			if cell == nil or cell.x ^ 2 + cell.y ^ 2 > (scan.reach * 1.42) ^ 2 then
				scan.rays += math.floor(rays)
				return scan.whole.done == true
			end
			local x, y = at.x + cell.x, at.y + cell.y
			rays += 0.1
			local block = math.floor(x) .. ":" .. math.floor(y)
			if scan.room[block] == nil then
				rays += 1
				scan.room[block] = scan.joined[call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", math.floor(x) + 0.5,
					math.floor(y) + 0.5, at.z) or 0] == true
			end
			if scan.room[block] then
				rays += 1
				local hit = meets({ x = x, y = y, z = at.z + 1.0 }, { x = x, y = y, z = at.z - 0.85 }, THROUGH_GLASS, me)
				if hit ~= nil and (not scan.whole.read or scan.whole.live < 1000
					or scan.whole.spots[math.floor(x * 2) * 100000 + math.floor(y * 2)]) then
					for i = 0, 3 do
						table.insert(scan.fine, { x = x + (i % 2) * 0.1, y = y + (i // 2) * 0.1 })
					end
				end
			end
		else
			for _, top in LEVELS do
				rays += 1
				local _, h = meets({ x = c.x, y = c.y, z = at.z + top }, { x = c.x, y = c.y, z = at.z + top - 0.36 },
					THROUGH_GLASS, me)
				if h ~= nil and not scan.seen[h] then
					scan.seen[h] = true
					scan.live += 1
					local item = call("ENTITY::_GET_OBJECT_ITEM_HASH", "h->i32", h)
					local what = if type(item) == "number" then item % 4294967296 else 0
					local model = string.sub(tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)), 3)
					local where = position(h)
					if where ~= nil and (Walk.tills[model] or Walk.desks[model]) and Walk.here(scan, where) then
						Walk.spot_till(scan, h, model, where)
					end
					if where ~= nil and model == WALL_CASE then
						table.insert(cases, where)
					end
					if where ~= nil and not looted[h] and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true
						and model ~= "CC8B2EC5037E818D"
						and (CASH[model] or what == LOOT_CASH or (what ~= 0 and Bag.most(what) > 0)) then
						scan.total += 1
						if scan.total == 1 then
							log(string.format("loot: the first thing is seen after %.1f s", scan.time or 0))
						end
						table.insert(scan.found, { slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h,
							item = if what ~= 0 then what else nil,
							what = if what == 0x961EDE90 or what == 0xF0C21B48 or what == 0xC7E59BAC or what == 0x8F07F1C7
								or what == 0xC79E8AFA then "jewels" else nil })
						scan.by = scan.by or {}
						scan.by[h] = scan.found[#scan.found]
					end
				end
			end
		end
	end
	scan.rays += math.floor(rays)
	return false
end

local function is_model(h: string?, model: string): boolean
	return h ~= nil and call("ENTITY::GET_ENTITY_MODEL", "h->u64", h) == "0x" .. model
end

local function object_of(item: Loot): string?
	if item.h ~= nil then
		return if call("ENTITY::DOES_ENTITY_EXIST", "h->b", item.h) == true then item.h else nil
	end
	local at = item.at
	local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h",
		at.x, at.y, at.z, 0.3, "0x" .. item.model, false, false, false)
	if valid(h) then
		return h
	end
	-- What lies in a case is not in that search, but a short line down to it finds it.
	local me = player()
	if me ~= nil then
		local _, found = meets({ x = at.x, y = at.y, z = at.z + 0.15 }, { x = at.x, y = at.y, z = at.z - 0.01 }, ANYTHING, me)
		if is_model(found, item.model) then
			return found
		end
	end
	return nil
end

-- Where your partner looks from: their eyes, then a little to each side, then the chest.
local function looks(partner: string, item: Loot): { Point }
	local p = position(partner)
	if p == nil then
		return {}
	end
	local dx, dy = item.at.x - p.x, item.at.y - p.y
	local d = math.max(math.sqrt(dx * dx + dy * dy), 0.1)
	local sx, sy = -dy / d * 0.35, dx / d * 0.35
	return {
		{ x = p.x, y = p.y, z = p.z + 0.65 },
		{ x = p.x + sx, y = p.y + sy, z = p.z + 0.65 },
		{ x = p.x - sx, y = p.y - sy, z = p.z + 0.65 },
		{ x = p.x, y = p.y, z = p.z + 0.3 },
		{ x = p.x, y = p.y, z = math.max(p.z - 0.8, math.min(item.at.z + 0.12, p.z + 0.65)) }, -- bent down to it
	}
end

local function above(at: Point): Point
	return { x = at.x, y = at.y, z = at.z + 0.03 }
end

-- A wall showcase has an unseen wall just behind its glass, there even once the glass is broken. What
-- lies in one is told by the showcase around it.
local function displayed(partner: string, item: Loot): boolean
	if (item :: any).niche then
		return true
	end
	for _, c in cases do
		if (c.x - item.at.x) ^ 2 + (c.y - item.at.y) ^ 2 < 1.2 ^ 2 then
			return true
		end
	end
	if item.shown == nil then
		item.shown = false
		for turn = 0, 11 do
			local a = turn * math.pi / 6
			local _, object = meets({ x = item.at.x + 0.8 * math.cos(a), y = item.at.y + 0.8 * math.sin(a),
				z = item.at.z + 0.08 },
				above(item.at), 80, partner)
			if is_model(object, WALL_CASE) then
				item.shown = true
				break
			end
		end
	end
	return item.shown == true
end

-- The same unseen wall, told by the shelf: jewels with room above them and in front of them, and the wall
-- is part of the building. In a drawer there is no room above; the door of a safe is an object.
function Walk.by_case(item: Loot): boolean
	for _, c in cases do
		if item.what == "jewels" and (c.x - item.at.x) ^ 2 + (c.y - item.at.y) ^ 2 < 2.7 ^ 2 then
			return true
		end
	end
	return false
end

function Walk.on_shelf(partner: string, item: Loot): boolean
	local p = position(partner)
	if p == nil or not Walk.by_case(item) then
		return false
	end
	local to = { x = item.at.x, y = item.at.y, z = item.at.z + 0.1 }
	local wall, object = meets({ x = p.x, y = p.y, z = math.max(p.z - 0.3, math.min(to.z + 0.05, p.z + 0.65)) }, to, SOLID,
		partner)
	if wall == nil or object ~= nil then
		return false
	end
	local d = distance(wall, to)
	if d < 0.15 or d > 0.7 then
		return false
	end
	local top = meets({ x = to.x, y = to.y, z = to.z + 0.02 }, { x = to.x, y = to.y, z = to.z + 0.12 }, SOLID, partner)
	return top == nil
end

-- From where it can be seen with nothing solid in the way. A case has a wooden side: what your partner
-- cannot see from where they stand may show from another side they can see. A closed safe or till
-- hides it from everywhere.
local function opening(partner: string, item: Loot): Point?
	local to = above(item.at)
	local eyes = looks(partner, item)
	for _, from in eyes do
		local hit, object = meets(from, to, SOLID, partner)
		if hit == nil or distance(hit, item.at) <= 0.06 or is_model(object, item.model)
			or (item.case ~= nil and object ~= nil and call("ENTITY::GET_ENTITY_MODEL", "h->u64", object) == item.case) then
			return from
		end
	end
	for _, up in { 0.6, 0.25, 0.05 } do
		for turn = 0, 11 do
			local a = turn * math.pi / 6
			local from = { x = to.x + 0.7 * math.cos(a), y = to.y + 0.7 * math.sin(a), z = to.z + up }
			local hit, object = meets(from, to, SOLID, partner)
			if (hit == nil or distance(hit, item.at) <= 0.06 or is_model(object, item.model))
				and meets(eyes[1], from, SOLID, partner) == nil then
				return from
			end
		end
	end
	return if displayed(partner, item) or Walk.on_shelf(partner, item) then eyes[1] else nil
end

-- Shut in on every side, whoever looks: a drawer, a safe, a till. Asked before walking there.

-- Where to stand for it: on the floor one can walk to, closest to your partner, with a clear view of it
-- standing or bent down.
function Walk.beside(partner: string, item: Loot): Point?
	local p, w, me = position(partner), Walk.now and Walk.now.walk, Walk.now and Walk.now.me
	if p == nil or w == nil then
		return nil
	end
	local spots = {}
	local you = if player() ~= nil then position(player() :: string) else nil
	-- Behind a counter the floor is not known: what lies straight ahead, close by, can be walked to all the same.
	local function straight(x: number, y: number): boolean
		if (x - p.x) ^ 2 + (y - p.y) ^ 2 > 2.5 ^ 2 then
			return false
		end
		for _, up in { -0.35, 0.3 } do
			if meets({ x = p.x, y = p.y, z = p.z + up }, { x = x, y = y, z = p.z + up }, SOLID, partner) ~= nil then
				return false
			end
		end
		return true
	end
	for turn = 0, 15 do
		local a = turn * math.pi / 8
		for _, far in { 0.8, 1.1, 1.4 } do
			local x, y = item.at.x + far * math.cos(a), item.at.y + far * math.sin(a)
			local clear = you == nil or (you.x - x) ^ 2 + (you.y - y) ^ 2 > 0.6 ^ 2 or math.abs(you.z - p.z) > 1.5
			if clear and (w.been[math.floor((x - me.x) / 0.4 + 0.5) * 1000 + math.floor((y - me.y) / 0.4 + 0.5)]
				or straight(x, y)) then
				table.insert(spots, { x = x, y = y, z = p.z,
					d = (Talk.home.walk(p, x, y) or math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2)) + 2.0 * (far - 0.8) })
			end
		end
	end
	table.sort(spots, function(one, two) return one.d < two.d end)
	local to = above(item.at)
	local function sees(x: number, y: number, z: number, onto: Point): boolean
		local hit, object = meets({ x = x, y = y, z = z }, onto, SOLID, partner)
		return hit == nil or distance(hit, item.at) <= 0.1 or is_model(object, item.model)
			or (object ~= nil and object == (item :: any).lid)
	end
	local over = { x = to.x, y = to.y, z = to.z + 0.5 }
	local open_above = sees(over.x, over.y, over.z, to);
	(item :: any).across = false
	-- Going round a counter takes longer than leaning over it: first the spots with nothing between them and your partner.
	local this, other = {}, {}
	for _, s in spots do
		table.insert(if meets({ x = p.x, y = p.y, z = p.z - 0.35 }, { x = s.x, y = s.y, z = p.z - 0.35 }, SOLID,
			partner) == nil then this else other, s)
	end
	-- One can see under a counter on legs, and its floor counts as floor: nobody stands there.
	local function stands(s: Point): boolean
		if Walk.known(Walk.noway, s, 0.5) then
			return false
		end
		for i = 0, 4 do -- as wide as they are, or the gap between two showcases would do
			local x = s.x + (if i == 0 then 0.0 else 0.25 * math.cos(i * math.pi / 2))
			local y = s.y + (if i == 0 then 0.0 else 0.25 * math.sin(i * math.pi / 2))
			if meets({ x = x, y = y, z = p.z + 0.6 }, { x = x, y = y, z = p.z - 0.6 }, SOLID, partner) ~= nil then
				return false
			end
		end
		return true
	end
	for _, side in { this, other } do
		for _, s in side do
			if not stands(s) then
				continue
			end
			if sees(s.x, s.y, p.z + 0.65, to) or sees(s.x, s.y, math.max(p.z - 0.8, math.min(item.at.z + 0.12, p.z + 0.65)), to)
				or side == this and open_above and meets({ x = s.x, y = s.y, z = p.z + 0.65 }, over, SOLID, partner) == nil then
				(item :: any).across = side == other
				return s
			end
		end
	end
	(item :: any).across = true -- no spot known: the game would pick the side by itself, so it comes last
	return nil
end

-- A niche in a wall is closed on every side by the building, with an unseen wall behind its glass. Glass right
-- in front of the jewel, and no object between the two: that is a showcase. A safe has a door, a drawer a front.
Walk.noway, Walk.nohop = {}, {} -- places the game had no way to, counters your partner did not get over: this order's
function Walk.known(list: any, at: Point, within: number): boolean
	for _, b in list do
		if (b.x - at.x) ^ 2 + (b.y - at.y) ^ 2 < within ^ 2 and math.abs(b.z - at.z) < 1.5 then
			return true
		end
	end
	return false
end
Walk.niches = {}
function Walk.behind_glass(partner: string, item: any): boolean
	if item.what ~= "jewels" then
		return false
	elseif item.niche ~= nil then
		return item.niche
	end
	item.niche = false
	for _, c in Walk.niches do
		if (c.x - item.at.x) ^ 2 + (c.y - item.at.y) ^ 2 < 0.4 ^ 2 and math.abs(c.z - item.at.z) < 0.3 then
			item.niche, item.front = true, c.front -- its glass may be gone by now
			return true
		end
	end
	local to = above(item.at)
	for turn = 0, 11 do
		local a = turn * math.pi / 6
		for _, up in { 0.05, 0.35 } do
			local from = { x = to.x + 0.75 * math.cos(a), y = to.y + 0.75 * math.sin(a), z = to.z + up }
			local hit, glass = meets(from, to, GLASS, partner)
			local far = if hit ~= nil then distance(hit, to) else 0.0
			if glass ~= nil and far > 0.1 and far < 0.7 and not is_model(glass, item.model) then
				local _, first = meets(from, to, 81, partner)
				local k = (far - 0.04) / distance(from, to)
				local wall, what = meets({ x = to.x + (from.x - to.x) * k, y = to.y + (from.y - to.y) * k,
					z = to.z + (from.z - to.z) * k }, to, SOLID, partner)
				if first == glass and (wall == nil or what == nil or what == glass or is_model(what, item.model)
					or distance(wall, to) <= 0.1) then
					item.niche, item.front = true, { x = math.cos(a), y = math.sin(a) }
					table.insert(Walk.niches, { x = item.at.x, y = item.at.y, z = item.at.z, front = item.front })
					return true
				end
			end
		end
	end
	return false
end

-- Before the glass, on the floor one can walk to.
function Walk.before(item: any): Point?
	local w, me = Walk.now and Walk.now.walk, Walk.now and Walk.now.me
	if w == nil or item.front == nil then
		return nil
	end
	local x, y = item.at.x + item.front.x * 0.9, item.at.y + item.front.y * 0.9
	local ci, cj = math.floor((x - me.x) / 0.4 + 0.5), math.floor((y - me.y) / 0.4 + 0.5)
	local best, near = nil, 0.8
	for i = ci - 2, ci + 2 do
		for k = cj - 2, cj + 2 do
			local at = { x = me.x + i * 0.4, y = me.y + k * 0.4, z = me.z }
			local d = math.sqrt((at.x - x) ^ 2 + (at.y - y) ^ 2)
			if w.been[i * 1000 + k] and d < near then
				best, near = at, d
			end
		end
	end
	return best
end

local function shut_in(partner: string, item: Loot, there: boolean?): boolean
	if (item :: any).desk ~= nil then
		return false -- its drawer is open, and they stand before it
	end
	(item :: any).lid = nil
	if displayed(partner, item) then
		return false
	end
	local to = above(item.at)
	local close = if Walk.money[item.model] then 0.0 else 0.06
	for _, up in { 0.6, 0.25, 0.05 } do
		local free: { [number]: boolean }, found = {}, false
		for turn = 0, 11 do
			local a = turn * math.pi / 6
			local from = { x = to.x + 0.7 * math.cos(a), y = to.y + 0.7 * math.sin(a), z = to.z + up }
			local hit, object = meets(from, to, SOLID, partner)
			free[turn] = hit == nil or distance(hit, item.at) <= close or is_model(object, item.model)
				or close == 0.0 and is_model(object, "266FDB192C01251E") -- a machine that counts money is open in front
			found = found or free[turn]
		end
		if found then
			item.stand = if there then nil else Walk.beside(partner, item) -- already at the case: no spot to choose
			return false
		end
	end
	local hit, object = meets({ x = to.x, y = to.y, z = to.z + 0.7 }, to, SOLID, partner)
	if hit ~= nil and object ~= nil and item.what == "jewels" and not is_model(object, item.model) then
		local top, glass = meets({ x = to.x, y = to.y, z = to.z + 0.7 }, to, GLASS, partner)
		if top ~= nil and glass == object and distance(top, hit) < 0.05 then
			(item :: any).lid = object
			item.stand = Walk.beside(partner, item)
			return false
		end
	end
	if hit == nil or distance(hit, item.at) <= 0.06 or is_model(object, item.model) then
		-- open from above only: without a spot the game went round the counter
		item.stand = if there then nil else Walk.beside(partner, item)
		return false
	elseif Walk.behind_glass(partner, item) then
		item.stand = Walk.before(item)
		return false
	end
	return true
end

Walk.broken, Walk.stubborn = {}, {}

-- The glass in the way, if any.
local function pane(partner: string, item: Loot): (Point?, string?)
	for _, from in looks(partner, item) do
		local hit, glass = meets(from, above(item.at), GLASS, partner)
		if hit ~= nil and glass ~= nil and distance(hit, item.at) < 0.9 then
			return hit, glass
		end
	end
	if item.what == "jewels" and (item.panes or 0) < 1 then
		local top = above(item.at)
		local hit, glass = meets({ x = top.x, y = top.y, z = top.z + 0.5 }, top, GLASS, partner)
		for _, b in Walk.broken do
			if hit ~= nil and (b.x - hit.x) ^ 2 + (b.y - hit.y) ^ 2 < 0.35 ^ 2 and math.abs(b.z - hit.z) < 0.3 then
				return nil, nil -- what is left of a pane already broken
			end
		end
		if hit ~= nil and glass ~= nil then
			return hit, glass
		end
	end
	return nil, nil
end

function Walk.counted(partner: string, item: Loot): boolean
	local p = position(partner)
	if p == nil then
		return false
	end
	local _, object = meets({ x = p.x, y = p.y, z = p.z + 0.65 }, above(item.at), SOLID, partner)
	return is_model(object, "266FDB192C01251E")
end

local function in_reach(partner: string, item: Loot): boolean
	if (item :: any).desk ~= nil or Walk.money[item.model] and Walk.counted(partner, item) then
		return true
	end
	return opening(partner, item) ~= nil
end

-- What a pickup is, once: asking gives it a handle.
-- A place can give a display something else than its model usually holds: one jewel tray in thirty is worth more.
-- Seen in play: a tray gives you one thing, that one when there is one. Tables of the game with one thing in them.
Walk.special = {}

-- What this place gives it, or nothing; and whether the game has yet to draw it.
function Walk.held_here(item: Loot): (number?, boolean?)
	local base = image_base()
	if base == nil or (item.h ~= nil and not (item :: any).known) then
		return nil
	end
	local kind = base + 0xABBF3B0 + 4 * 0x238 -- objects
	local words, column = u32_at(kind + 0x14), mem(kind + 0x59, 1)
	local index, stores = u64_at(kind + 0x20), u64_at(kind + 0x30)
	if words == nil or words == 0 or words > 4096 or column == nil or buffer.readu8(column, 0) == 0xFF or index == nil
		or stores == nil then
		return nil
	end
	local row = mem(index + (words * item.index + buffer.readu8(column, 0)) * 2, 2)
	local store = stores + buffer.readu8(column, 0) * 16
	local first, size = u64_at(store), u32_at(store + 8)
	if row == nil or buffer.readu16(row, 0) == NO_COMPONENT or first == nil or size == nil or size < 0xAF4 then
		return nil
	end
	local own = mem(first + buffer.readu16(row, 0) * size + 0xAEC, 8)
	if own == nil then
		return nil
	end
	local first_one, second = buffer.readu32(own, 0), buffer.readu32(own, 4)
	return Walk.special[first_one] or Walk.special[second], first_one == 0 and second == 0
end

local function item_of(item: Loot): number
	if item.item == nil then
		item.item = Walk.held_here(item)
		if item.item ~= nil then
			log(string.format("loot: %s holds %08X here", item.model, item.item :: number))
			return item.item :: number
		end
		local h = object_of(item)
		local n = if h ~= nil then call("ENTITY::_GET_OBJECT_ITEM_HASH", "h->i32", h) else nil
		item.item = if type(n) == "number" then n % 4294967296 else 0
	end
	return item.item :: number
end

-- Asks the game to remove a pickup from the world; whether it did is checked a moment later.
local function remove_pickup(item: Loot, native: string)
	local h = object_of(item)
	if h == nil then
		log("loot: no handle for " .. item.model)
		return
	end
	call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	call(native, "buf->", buffer.fromstring(h))
end

-- Voices --------------------------------------------------------------------------------
--
-- Your partner answers an order with one of the game's general lines. The lines have no list of
-- names, so each answer tries a few likely ones: the game says no, silently, to what a voice does
-- not have. The last ones of ANSWER are known to work. Dialogue written for a scene is refused.

-- Orders --------------------------------------------------------------------------------

local job: Job? = nil
local display_noticed: { [string]: boolean } = {}

-- Leaves the partner to the game again.
-- While looting, your partner does not react to what happens around: in a robbery the game keeps
-- them pointing a gun at people, and that comes before a walk.
local deaf: string? = nil

-- The weapon is put away to take things, and comes back for a blow and at the end.
local weapon: number? = nil
local function held(ped: string): number
	local b = buffer.create(16)
	call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, b, 0, true)
	return buffer.readu32(b, 0)
end

local function set_armed(ped: string, armed: boolean)
	local none = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped)
	local now = held(ped)
	if not armed and now ~= 0 and now ~= none then
		weapon = now
	end
	local want = if armed then weapon else none
	if type(want) == "number" and want ~= 0 and want ~= now then
		call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, want, true, 0, false, false, 0)
	end
end

-- As the game does for you: a gun held in one hand stays there while the other takes; a bigger one is put away.
local function free_hand(ped: string)
	local now = held(ped)
	local gun = if now ~= 0 and now ~= call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped) then now else weapon
	set_armed(ped, type(gun) == "number" and gun ~= 0 and call("WEAPON::_IS_WEAPON_ONE_HANDED", "u32->b", gun) == true)
end

local function set_deaf(ped: string?)
	if deaf ~= nil and deaf ~= ped and alive(deaf) then
		set_armed(deaf, true)
		weapon = nil
	end
	if deaf ~= nil and deaf ~= ped and alive(deaf) then
		call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", deaf, false)
	end
	if ped ~= nil and deaf ~= ped then
		call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
	end
	deaf = ped
end

-- A second car ------------------------------------------------------------------------------
--
-- "Take a car, follow me": the car you aim at or look at, or else a parked, empty one near you.
-- The game only lets YOU force a car: a partner pulls the handle once and gives up. With the lock pick in your
-- hands and no police on you, they get your permission for that one door and pick it. Otherwise, or if that is
-- refused, they strike the car with the game's own blow, the window breaks, the door opens, and they start it with the wires.
-- What stays out of their reach is refused before the walk, with the reason.

local Steal: any = require("partner_cars")({ CONFIG = CONFIG, words = words, log = log, call = call, say = say, valid = valid,
	alive = alive, position = position, distance = distance, apart = apart, player = player, partner_ped = partner_ped,
	car_of = car_of, wheel_free = wheel_free, drives = drives, aimed = aimed, cars_near = cars_near, usable = usable, Boot = Boot,
	set_armed = set_armed, set_deaf = set_deaf, resolve = vise.native.resolve, settings = Settings.get })

local Bring: any = {
	mine = {}, most = 8, clock = 0.0,
	door_m = 12.0,          -- from here they go for the door
	walk_s = 180.0, start_s = 12.0, drive_s = 300.0,
	speed = 25.0,           -- m/s
	flags = 0x104003,       -- as the game drives by default, without waiting at red lights
	slow_m = 22.0, gap_m = 6.0,
	wait_m = 40.0,          -- stopped this close: the road goes no nearer
	phone_s = 8.0,
	ready_s = 600.0, gone_m = 200.0, -- they wait for you this long, and this near
}

local function finish(message: string?, clear: boolean)
	set_deaf(nil)
	local j = job
	job = nil
	if j == nil then
		return
	end
	if j.order == "loot" and Walk.keep and j.loot and alive(j.partner) then
		Walk.keep(j, same_object(j.scan.pool, j.loot), Bag, LOOT_CASH)
	end
	if j.bag ~= nil then
		Bag.drop(j)
	end
	if j.steal ~= nil then
		Steal.cancel(j)
	end
	if j.boot ~= nil then
		Boot.cancel(j)
	end
	if j.bring ~= nil then
		Bring.cancel(j)
	end
	if alive(j.partner) then
		if clear then
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
		end
	end
	if j.order == "loot" and j.queue ~= nil then
		log(string.format("loot: stopped with %d still to take, %d pieces and $%d so far, room %s",
			#j.queue + (if j.loot ~= nil and j.stage == "fetch" then 1 else 0),
			j.pieces, j.took, if j.scan ~= nil and j.scan.swept then "looked over" else "not yet looked over"))
	end
	log(string.format("%s ended after %.0f s (%s)", j.order, j.age, message or "replaced"))
	Debug.trace(j.order, j.stage, "ended", { reason = message, age = math.floor(j.age) })
	if message ~= nil then
		tell(j.order, message, nil, nil, { stage = j.stage, age = math.floor(j.age) })
	end
end

local function give(j: Job, me: string)
	j.since = 0.0
	Debug.trace(j.order, j.stage, "task issued")
	if j.stage == "enter" then
		call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", j.partner, j.car, -1, -1, 2.0, 0)
	elseif j.stage == "convoy" then
		call("TASK::TASK_VEHICLE_FOLLOW", "h,h,h,f32,i32,i32,b->", j.partner, j.car, j.lead,
			CONFIG.drive_speed, CONFIG.drive_flags, CONFIG.drive_gap_m, false)
	elseif j.stage == "fetch" then
		local at = (j.loot :: Loot).stand or (j.loot :: Loot).at
		local p = position(j.partner)
		call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", j.partner, at.x, at.y, at.z,
			if p ~= nil and distance(p, at) > 1.5 or ((j.loot :: any).across and not (j.loot :: any).hopped) then 2.0 else 1.0,
				string.rep("\0", 16), false, 0, 0.0)
	elseif j.stage == "attack" then
		call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", j.partner, j.target, 0, 16, 0, 0)
	elseif j.stage == "return" and not Talk.home.seated(me, j.partner, true) then
		call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", j.partner, me, -1, 2.0,
			if apart(me, j.partner) > 12.0 then 2.0 else 1.0)
	end
end

local function in_story(): boolean
	return call("VISE::_IS_MISSION_ACTIVE", "->b") ~= false
		or call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true
end

-- The weapon in your partner's hand.
local function weapon_of(ped: string): number?
	local out = buffer.create(16)
	if call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, out, 0, false) == nil then
		return nil
	end
	local w = buffer.readu32(out, 0)
	return if w ~= 0 then w else nil
end

-- Scooter Bros drivers (the game's two models).
local COURIERS: { [string]: boolean } = {
	[string.upper(string.sub(vise.mm3_64("s_f_x_aa_scooterbros_00"), 3))] = true,
	[string.upper(string.sub(vise.mm3_64("s_m_x_aa_scooterbros_00"), 3))] = true,
}
local couriers: { [string]: boolean } = {} -- cars a courier has driven, for this order
local models_logged = 0

local function is_courier(ped: any): boolean
	if not valid(ped) then
		return false
	end
	local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
	if type(model) ~= "string" then
		return false
	end
	local hex = string.upper(string.sub(model, 3))
	return COURIERS[hex] == true
end

-- A car a courier brought and left. You order, choose and pay in the game's own app.
local function delivered(me: string, partner: string): string?
	local mine = car_of(me)
	for _, car in cars_near(me) do
		if car ~= mine then
			if not couriers[car] and (is_courier(call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1))
				or is_courier(call("VEHICLE::GET_LAST_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1))) then
				couriers[car] = true
				log("delivery: a courier's car is here")
			end
			if couriers[car] and usable(car, partner, CONFIG.known_car_m) then
				return car
			end
		end
	end
	return nil
end

Bring.delivered = delivered

-- Your car, brought to you ------------------------------------------------------------------
--
-- "Bring my car": your partner goes to a car of yours, parks it by you, leaves the engine running and moves over to the
-- passenger's seat, so you take the wheel. With no car of yours around, it has to come from Scooter Bros: your partner
-- takes out the phone and orders it with one of your credits (partner_delivery.luau). Without Premium or a credit left
-- nothing is ordered: order it yourself in the app, and your partner fetches it all the same.

do
Order.setup({ call = call, log = log })
local function ask(name: string, car: string): boolean
	return call("VEHICLE::" .. name, "h->b", car) == true
end

local function seat(car: string, i: number): any
	return call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, i)
end

local function to(j: any, stage: string)
	local s = j.bring
	log(string.format("my car: %s after %.1f s of %s", stage, s.age, s.stage))
	s.stage, s.age, s.since, s.still, s.tried = stage, 0.0, 0.0, 0.0, 0
end

-- The cars you have driven, the latest first. The game tells of the last one only, and counts your taxis too.
function Bring.note(dt: number)
	Bring.clock += dt
	local me = if Bring.clock >= 0.5 then player() else nil
	if me == nil then
		return
	end
	Bring.clock = 0.0
	local car = car_of(me)
	if car == nil or car == Bring.mine[1] then
		return
	elseif seat(car, -1) == me then
		Bring.keep(car)
	elseif table.find(Bring.mine, car) == nil then
		Bring.ride = car
	end
end

function Bring.keep(car: string)
	local i = table.find(Bring.mine, car)
	if i ~= nil then
		table.remove(Bring.mine, i)
	end
	table.insert(Bring.mine, 1, car)
	Bring.mine[Bring.most + 1] = nil
end

-- A car of yours within reach: one that is not stolen first.
function Bring.own(me: string, partner: string, yours: boolean?): string?
	local last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
	local all = table.clone(Bring.mine)
	if valid(last) and last ~= Bring.ride and table.find(all, last) == nil then
		table.insert(all, last)
	end
	local now, stolen = car_of(me), nil :: string?
	for _, car in all do
		if car ~= now and usable(car, partner, CONFIG.known_car_m) then
			if not ask("IS_VEHICLE_STOLEN", car) then
				return car
			end
			stolen = stolen or car
		end
	end
	local new = Bring.delivered(me, partner)
	if new ~= nil then
		Bring.keep(new) -- you ordered it
	end
	return new or (if yours then nil else stolen)
end

local function stay(j: any) -- with no task at all, the game has a partner get out at once
	j.bring.since = 0.0
	call("TASK::TASK_STAND_STILL", "h,i32->", j.partner, 12000)
end

local function brake(j: any)
	-- The car is stopped, not its driver: a driver's braking ends by itself, and with no task they got out (seen live).
	call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", j.bring.car, 4.0, 2, false, false)
	stay(j)
end

local function walk(j: any)
	local s, p = j.bring, j.partner
	s.since, s.near = 0.0, car_of(p) ~= nil or apart(p, s.car) <= Bring.door_m
	if not s.near then
		call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p, s.car, -1, 4.0, 3.0)
		return
	end
	if call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", s.car) == 2 then -- your car: you gave them the key
		log("my car: unlocked for your partner")
		call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.car, 1)
		call("VEHICLE::_SET_VEHICLE_NEEDS_KEYS", "h,b->", s.car, false)
	end
	call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p, s.car, -1, -1, 2.0, 0)
end

local function drive(j: any, me: string)
	local s, at = j.bring, position(me)
	if at ~= nil then
		s.since, s.goal, s.slow = 0.0, at, false
		-- By the roads a car facing away never turns round: it left until your partner was gone (seen live). This one turns
		-- on the spot and takes the shortest way. The roads are only for when it is stuck.
		if s.tried % 2 == 0 then
			call("TASK::TASK_VEHICLE_GOTO_NAVMESH", "h,h,v3,f32,u32,f32->", j.partner, s.car, at.x, at.y, at.z, Bring.speed,
				Bring.flags, 5.0)
		else
			log("my car: by the road")
			call("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->", j.partner, s.car, at.x, at.y, at.z,
				Bring.speed, 0, 0, 0x10022F, 5.0, 25.0) -- not held at the street's speed limit (0x4000)
		end
	end
end

local function flat(a: string, b: string): number
	local p, q = position(a), position(b)
	return if p ~= nil and q ~= nil then math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2) else math.huge
end

local function phone_state(p: string): any
	return call("MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED", "h->i32", p)
end

-- As VISE does it for you: only with free hands, and nothing else than the gesture.
local function phone_out(j: any)
	local p = j.partner
	local model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u64", p)
	if car_of(p) == nil and phone_state(p) == -1 and call("MOBILE::_CAN_PED_USE_MOBILE_PHONE", "h->b", p) == true
		and (tonumber(model) or 0) ~= 0 then
		call("MOBILE::_CREATE_MOBILE_PHONE_FOR_PED", "h,b,i32,f32,b,u64,b->", p, false, 4, -1.0, false, model, false)
		j.bring.phone = true
	end
	log("my car: phone " .. (if j.bring.phone then "out" else "not possible now"))
end

local function phone_away(j: any)
	if j.bring.phone and alive(j.partner) then
		local now = phone_state(j.partner)
		if now == 4 or now == 5 or now == 7 then
			call("MOBILE::_SET_MOBILE_PHONE_STATE_FOR_PED", "h,i32->", j.partner, 8)
		end
		call("MOBILE::_DESTROY_MOBILE_PHONE_FOR_PED", "h,b,b->", j.partner, false, false)
	end
	j.bring.phone = nil
end

-- `ring`: ordered on the phone whatever stands around.
function Bring.begin(j: any, me: string, ring: boolean?): string?
	local now, mine = car_of(j.partner), car_of(me)
	if now ~= nil and not drives(j.partner, now) and (tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", now)) or 0.0) > 1.0 then
		return "steal_stop"
	end
	table.clear(couriers)
	models_logged = 0
	local car = if ring then nil else Bring.own(me, j.partner)
	if car == nil and mine ~= nil and mine == Bring.mine[1] and not ask("IS_VEHICLE_STOLEN", mine) then
		return "steal_yours"
	end
	j.stage, j.bring = "bring", { stage = if car ~= nil then "enter" else "phone", car = car, ring = ring, age = 0.0, since = 0.0,
		still = 0.0, tried = 0 }
	return nil
end

function Bring.go(j: any, me: string)
	local s = j.bring
	if s.stage == "phone" then
		if Order.account() == nil then
			Order.look()
		end
		phone_out(j)
		say("order_car")
		return
	end
	log(string.format("my car: %.0f m from your partner, %.0f m from you, stolen %s", apart(j.partner, s.car), apart(me, s.car),
		tostring(ask("IS_VEHICLE_STOLEN", s.car))))
	say("going")
	set_deaf(j.partner)
	if not drives(j.partner, s.car) then
		set_armed(j.partner, false)
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
		walk(j)
	end
end

function Bring.cancel(j: any)
	phone_away(j)
	if alive(j.partner) then
		call("PED::SET_DRIVER_RACING_MODIFIER", "h,f32->", j.partner, 0.0)
	end
	if j.bring.car ~= nil then
		Steal.release(j.bring)
	end
	j.bring = nil
end

-- False when the order is over, with what to say and whether their task is dropped.
function Bring.step(j: any, me: string, dt: number): (boolean, string?, boolean?)
	local s, p = j.bring, j.partner
	s.age += dt
	s.since += dt
	if s.stage == "phone" then
		if s.phone and s.age >= Bring.phone_s and (Order.ready or Order.failed() or s.age > 40.0) then
			local why = Order.send(me, p)
			if why == "no record of your car, or impounded" and not s.again then
				s.again = true -- the game may have moved its records: looked up once more
				Order.look()
				return true
			end
			s.sent = if why == nil then s.age else nil
			s.refused = why
			if why == "your car is near" and Order.near ~= nil then
				Bring.keep(Order.near) -- forgotten since the game was loaded
			end
			phone_away(j)
		end
		local a = if s.sent ~= nil then Order.account() else nil
		if a ~= nil and a.busy then
			return true -- the car is on its way
		elseif s.age > CONFIG.delivery_timeout_s or s.sent ~= nil and s.age > s.sent + 60.0 then
			return false, "no_delivery", false
		elseif s.since >= CONFIG.delivery_scan_s then
			s.since = 0.0
			local come = if s.sent ~= nil and Order.entity ~= nil then Order.entity() else nil
			if come ~= nil and apart(me, come) < 100.0 then
				Bring.keep(come)
			end
			if s.ring and s.sent ~= nil then
				s.car = if come ~= nil and usable(come, p, CONFIG.known_car_m) then come else Bring.delivered(me, p)
			elseif not s.ring or s.refused then
				s.car = Bring.own(me, p, s.ring)
			end
			if s.car ~= nil then
				phone_away(j)
				to(j, "enter")
				Bring.go(j, me)
			end
		end
		return true
	end
	local car = s.car
	if not alive(car) or call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", car, false, false) ~= true then
		return false, "steal_wreck", true
	end
	local inside = car_of(p) == car
	if car_of(me) == car then
		log("my car: you are in, engine " .. (if ask("GET_IS_VEHICLE_ENGINE_RUNNING", car) then "running" else "off"))
		return false, if s.stage == "enter" then "steal_yours" else nil, not inside
	end
	if s.stage == "enter" then
		if drives(p, car) then
			stay(j)
			Steal.keep(s)
			to(j, "start")
		elseif not wheel_free(car) and not inside and s.age > 5.0 then
			return false, "steal_taken", true
		elseif s.age > Bring.walk_s then
			return false, "steal_path", true
		elseif s.since >= (if s.near then CONFIG.enter_reissue_s else CONFIG.reissue_s) or not s.near
			and apart(p, car) <= Bring.door_m then
			walk(j)
		end
		return true
	elseif not inside and not (s.stage == "over" and s.round) then
		if (s.stage == "start" or s.stage == "drive" or s.stage == "park") and (s.again or 0) < 2 and apart(p, car) <= 60.0 then
			s.again = (s.again or 0) + 1
			to(j, "enter")
			walk(j)
			return true
		elseif s.stage == "over" then -- between the two seats, or put out by the move: then round to the other door
			if s.age > 2.5 then
				log("my car: out, round to the other door")
				s.round, s.asked, s.since = true, nil, math.huge
			end
			return true
		elseif s.stage ~= "ready" or s.tried >= 2 then
			log("my car: got out, " .. s.stage)
			return false, nil, false -- you or the game gave another order
		end
		s.tried += 1
		s.round, s.asked = true, nil
		s.stage, s.age, s.since = "over", 0.0, math.huge
	end
	local v = tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", car)) or 0.0
	s.still = if v < 0.5 then s.still + dt else 0.0
	if s.stage == "start" then
		if ask("GET_IS_VEHICLE_ENGINE_RUNNING", car) then
			call("PED::SET_DRIVER_ABILITY", "h,f32->", p, 1.0)
			call("PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", p, 1.0)
			call("PED::SET_DRIVER_RACING_MODIFIER", "h,f32->", p, 1.0)
			to(j, "drive")
			drive(j, me)
		elseif s.age > Bring.start_s then
			return false, "steal_start", true
		elseif s.age > 3.0 and not s.turned then
			s.turned = true
			call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", car, true, false, false)
		end
	elseif s.stage == "drive" then
		local d, at = flat(me, car), position(me)
		s.moved = s.moved or v > 2.0
		if s.age >= (s.tell or 0.0) then
			s.tell = s.age + 5.0
			log(string.format("my car: %.0f m from you, %.0f m/s", d, v))
		end
		if d <= Bring.gap_m + v * 0.5 or d <= Bring.wait_m and s.still >= 3.0 and (s.moved or s.age > 8.0) then
			to(j, "park")
			brake(j)
		elseif s.age > Bring.drive_s or s.still >= 8.0 and s.tried >= 8 then -- a red light takes a minute
			return false, "bring_stuck", true
		elseif s.still >= 8.0 or Talk.home.circling(s, d) then
			s.tried += 1
			s.still = 0.0
			drive(j, me)
		elseif at ~= nil and s.goal ~= nil and s.since >= 3.0 and distance(at, s.goal) > 12.0 then
			drive(j, me)
		elseif d < math.max(Bring.slow_m, 8.0 + v * v / 14.0) and not s.slow then
			s.slow = true
			call("TASK::SET_DRIVE_TASK_CRUISE_SPEED", "h,f32->", p, 9.0)
		end
	elseif s.stage == "park" then
		if s.still >= 0.75 then
			log(string.format("my car: parked %.0f m from you", flat(me, car)))
			call("VEHICLE::_SET_LEAVE_ENGINE_RUNNING", "h,b->", car, true)
			call("VEHICLE::SET_VEHICLE_KEEP_ENGINE_ON_WHEN_ABANDONED", "h,b->", car, true)
			to(j, "over")
			s.since = math.huge
		elseif s.since > 5.0 then
			brake(j)
		end
	elseif s.stage == "over" then
		if seat(car, 0) == p then
			to(j, "ready")
			stay(j)
			if not ask("GET_IS_VEHICLE_ENGINE_RUNNING", car) then
				log("my car: the engine went off, started again")
				call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", car, true, false, false)
			end
			if not s.told then
				s.told = true
				Talk.note("mycar", "bring_ready")
			end
		elseif s.age > 40.0 then
			return false, "bring_seat", true
		elseif not inside then
			if s.since > (if s.asked then 8.0 else 1.5) then
				s.since, s.asked = 0.0, true
				call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p, car, -1, 0, 2.0, 0)
			end
		elseif s.since > 6.0 then
			s.since = 0.0
			s.tried += 1
			if s.tried <= 2 then
				call("TASK::TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT", "h,h,i32->", p, car, 0)
			else -- cannot slide over: round the car
				s.round, s.asked = true, nil
				call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", p, car, 0, string.rep("\0", 16), 0, 0)
			end
		end
	elseif s.stage == "ready" then
		if s.age > Bring.ready_s or apart(me, car) > Bring.gone_m then -- you left without it
			return false, nil, false
		elseif s.since > 9.0 then
			stay(j)
		end
	end
	return true
end
end

-- Give -------------------------------------------------------------------------------
-- Hands a bag or a shoulder weapon to the partner, or takes one back, with the game's own
-- hand-over task. The wheel prefers the game's own choice when there is one.
--   _HANDOVER_ITEM_TO_PED(giver, taker, kind)    1 bag, 2 weapon: gives the giver the task (type 2)
--   _HAS_SOCIAL_INTERACTION_OPTION(giver, taker, kind), _IS_HANDOVER_POSSIBLE(giver, taker): reads
-- The task hands over the shoulder weapon in the giver's hand; so the chosen one is drawn first.
-- The game itself asks for one thing at a time, the weapon before the bag, and never gives YOU a weapon this way.
local Give: any = {
	most = 2,               -- bags, and shoulder weapons, for each of them
	near_m = 30.0,          -- further than this: greyed
	come_s = 10.0, ready_s = 4.0, act_s = 14.0, lost_s = 4.0,
	by_hand = false,        -- without the game's gesture where the game has none (a second bag for you); not tried in the game
	take_weapon = true,     -- probe 7 decides: false hides "take the weapon back" (the game's own choice still shows)
	stopped = false,        -- an item was in neither place once: nothing more until the script restarts
}
do
	local NAMES: { [number]: string } = { [0x072B3FF4] = "JASON", [0xD058819F] = "LUCIA" }
	local POINTS = { 0, 1, 10, 9 } -- hands, then shoulders, in the order the game picks from

	local LONG = 0x92D62A42 -- "longarm": the KIND of a weapon, every shoulder weapon has it; "sidearm" is FE6618C2

	local function weapons_of(ped: string): { any }
		local out: { any }, seen: { [string]: boolean } = {}, {}
		for _, point in POINTS do
			local id = buffer.create(16)
			if call("WEAPON::GET_PED_WEAPON_GUID_AT_ATTACH_POINT", "h,buf,i32,b->b", ped, id, point, false) == true
				and not seen[buffer.tostring(id)] then
				seen[buffer.tostring(id)] = true
				local kind = call("WEAPON::_GET_WEAPONTYPE_OF_PED_WEAPON_GUID", "h,buf->i32", ped, id)
				local hash = buffer.create(16) -- the weapon itself, also the key of its name
				if type(kind) == "number" and kind % 4294967296 == LONG
					and call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, hash, point, false) == true
					and buffer.readu32(hash, 0) ~= 0 then
					table.insert(out, { id = id, item = buffer.readu32(hash, 0), point = point })
				end
			end
		end
		return out
	end

	local function things(ped: string, kind: string): { any }
		if kind == "weapon" then
			return weapons_of(ped)
		end
		local _, rows = Boot.bags(ped)
		return rows
	end

	-- A bag counts whatever its kind: one of two bags handed over may get the other kind on its way (seen live).
	local function amount(rows: { any }, item: number, kind: string): number
		if kind == "bag" then
			return #rows
		end
		local n = 0
		for _, row in rows do
			n += if row.item == item then 1 else 0
		end
		return n
	end

	local function fighting(ped: string): boolean
		return call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, string.rep("\0", 16)) == true
	end

	function Give.words(key: string): string
		local who = call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")
		local name = NAMES[if type(who) == "number" then who % 4294967296 else 0] or words("w_partner")
		return (string.gsub(words(key), "%%s", name))
	end

	local function refusal(me: string, pal: string): string?
		if Give.run ~= nil or job ~= nil then
			return "w_order"
		elseif car_of(me) ~= nil or car_of(pal) ~= nil then
			return "w_in_car"
		elseif fighting(me) or fighting(pal) then
			return "w_combat"
		elseif apart(me, pal) > Give.near_m then
			return "w_far"
		end
		return if Give.stopped then "w_stopped" else nil
	end

	local function offers(giver: string, taker: string, kind: string): boolean
		-- The game says yes to one thing only: kind 3, else a weapon, else the bag. A yes to an earlier one hides
		-- the bag's (seen live: "no" for the bag, and the bag was handed over all the same).
		for _, n in if kind == "bag" then { 1, 2, 3 } else { 2 } do
			if call("TASK::_HAS_SOCIAL_INTERACTION_OPTION", "h,h,i32->b", giver, taker, n) == true then
				return true
			end
		end
		return false
	end

	local function near_free(me: string, pal: string): boolean
		return call("TASK::_IS_HANDOVER_POSSIBLE", "h,h->b", pal, me) == true
			or call("TASK::_IS_HANDOVER_POSSIBLE", "h,h->b", me, pal) == true
	end

	local function long_in_hand(ped: string): boolean
		for _, w in weapons_of(ped) do
			if w.point <= 1 then
				return true
			end
		end
		return false
	end

	-- What the place can show now: each with why it cannot be done, if so.
	function Give.list(me: string, pal: string): { any }
		local out: { any } = {}
		local why = refusal(me, pal)
		for _, back in { false, true } do
			local from, to = if back then pal else me, if back then me else pal
			for _, kind in { "bag", "weapon" } do
				local rows = if back and kind == "weapon" and not Give.take_weapon then {} else things(from, kind)
				if #rows > 0 then
					local held = #things(to, kind)
					local no = if held < Give.most then nil elseif back then "w_no_room" else "w_two_" .. kind
					if no == nil and back and kind == "bag" and held > 0 and not Give.by_hand then
						no = "w_your_bag" -- the game gives you a bag only when you carry none
					elseif no == nil and why == nil and not (back and (kind == "weapon" or held > 0))
						and not offers(from, to, kind) and not (back and near_free(me, pal))
							and not (kind == "bag" and long_in_hand(to)) then
						-- the game refuses; only a shoulder weapon in the taker's hand can be helped: put away first
						no = "w_not_now"
					end
					for i = 1, if kind == "bag" then 1 else #rows do
						table.insert(out, { kind = kind, back = back, name = kind .. (if back then "_back" else ""),
							id = if kind == "weapon" then rows[i].id else nil, item = if kind == "weapon" then rows[i].item
								else nil,
							why = why or no })
					end
				end
			end
		end
		return out
	end

	local function to_stage(r: any, stage: string)
		log(string.format("hand: %s after %.1f s of %s", stage, r.t, r.stage))
		r.stage, r.t, r.since = stage, 0.0, 0.0
	end

	local function holster(r: any)
		local none = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", r.taker)
		for _, w in weapons_of(r.taker) do
			if w.point <= 1 and type(none) == "number" and none ~= 0 then
				r.drawn = r.drawn or w
				call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", r.taker, none, true, 0, false, false, 0)
				return
			end
		end
	end

	-- With a second bag in the right hand and a rifle in the left, the game's gesture plays without the bag and
	-- waits for good. Drawing the rifle puts the bag in the other hand, and it is handed over (seen live, twice).
	local function free_hand(r: any): boolean
		local gun: any = nil
		for _, w in weapons_of(r.giver) do
			gun = if w.point >= 9 or gun == nil then w else gun -- one on the shoulder first
		end
		if gun == nil then
			return false
		end
		log(string.format("hand: he draws %08X to free the hand", gun.item))
		call("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", r.giver, gun.id, true, 0, false, false, 0)
		return true
	end

	local function in_world(h: any): boolean
		return valid(h) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
	end

	local function tied(h: string, ped: string): boolean
		return call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, ped) == true
	end

	-- A bag that lies about goes back on the one who owns its row.
	local function tidy(r: any, owner: string)
		if in_world(r.object) and alive(owner) and not tied(r.object, r.giver) and not tied(r.object, r.taker) then
			log("hand: the bag was loose; back on its owner")
			call("TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", r.object, 0, owner, 0, 512)
		end
	end

	local function over(r: any, key: string?)
		Give.run, r.why = nil, key
		if r.drawn ~= nil and alive(r.taker) then
			call("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", r.taker, r.drawn.id, true, 0, false, false, 0)
		end
		log(string.format("hand: %s over (%s)", r.name, key or "done"))
		if key ~= nil then
			say(key, "hand")
		end
	end

	function Give.begin(e: any, me: string, pal: string): string?
		local now: any = nil
		for _, x in if in_story() then {} else Give.list(me, pal) do
			if x.name == e.name and (e.id == nil or buffer.tostring(x.id) == buffer.tostring(e.id)) then
				now = x
			end
		end
		if now == nil or now.why ~= nil then
			local why = if now ~= nil then now.why else "failed"
			log("hand: " .. e.name .. " refused: " .. why)
			return why
		end
		local r: any = { name = e.name, kind = e.kind, back = e.back, giver = if e.back then pal else me,
			taker = if e.back then me else pal,
			me = me, pal = pal, id = e.id, item = e.item, stage = "come", t = 0.0, since = math.huge, lost = 0.0 }
		Give.run = r
		log(string.format("hand: %s begins, %.1f m apart%s", r.name, apart(me, pal),
			if r.item ~= nil then string.format(", weapon %08X", r.item) else ""))
		return nil
	end

	-- "giver", "taker", "none" or "both": counted by kind of item, a row gets a new id on its way.
	local function place(r: any): string
		local gone = r.gave - amount(things(r.giver, r.kind), r.item, r.kind)
		local come = amount(things(r.taker, r.kind), r.item, r.kind) - r.had
		if gone >= 1 then
			return if come >= 1 then "taker" else "none"
		end
		return if come >= 1 then "both" else "giver"
	end

	local function count_before(r: any)
		local rows = things(r.giver, r.kind)
		if r.kind == "bag" then
			local h = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", r.giver)
			r.object = if valid(h) then h else nil
			r.row = rows[1]
			if r.object ~= nil then
				local _, id = Boot.link_of(r.object)
				for _, row in rows do
					r.row = if buffer.tostring(row.id) == buffer.tostring(id) then row else r.row
				end
			end
			r.item = r.row.item
		end
		r.gave, r.had = amount(rows, r.item, r.kind), amount(things(r.taker, r.kind), r.item, r.kind)
	end

	-- The last resort: the row by the mod, then its object on the other's shoulder.
	local function by_hand(r: any): boolean
		return Talk.home.put_down(r, call)
	end

	local function act(r: any)
		count_before(r)
		if r.gave < 1 then
			over(r, "failed")
			return
		elseif r.kind == "bag" and r.had > 0 and r.back then
			if not by_hand(r) then
				over(r, "failed")
				return
			end
		else
			call("TASK::_HANDOVER_ITEM_TO_PED", "h,h,i32->", r.giver, r.taker, if r.kind == "bag" then 1 else 2)
		end
		to_stage(r, "act")
	end

	-- The game says no for "partner to you" even side by side (seen live): then the other way round tells that both are near and free.
	local function possible(r: any): boolean
		return call("TASK::_IS_HANDOVER_POSSIBLE", "h,h->b", r.giver, r.taker) == true
			or r.back and call("TASK::_IS_HANDOVER_POSSIBLE", "h,h->b", r.taker, r.giver) == true
	end

	local function ready(r: any): boolean
		if r.kind == "weapon" then
			local id = buffer.create(16)
			call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", r.giver, id)
			if buffer.tostring(id) == buffer.tostring(r.id) then
				return true
			end
			if r.since >= 1.5 then
				r.since = 0.0
				call("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", r.giver, r.id, true, 0, false, false, 0)
			end
			return false
		end
		if r.back and #things(r.taker, "bag") > 0 then
			return Give.by_hand
		elseif r.freed ~= nil then
			return r.t >= r.freed + 0.6
		elseif r.back and #things(r.giver, "bag") > 1 and possible(r) and free_hand(r) then
			r.freed = r.t
			return false
		elseif r.back or offers(r.giver, r.taker, "bag") then
			return true
		end
		if r.since >= 1.5 then
			r.since = 0.0
			holster(r) -- a shoulder weapon in the taker's hand is one of the game's refusals
		end
		return false
	end

	function Give.step(dt: number)
		local r = Give.run
		if r == nil then
			return
		end
		r.t += dt
		r.since += dt
		if not alive(r.me) or not alive(r.pal) then
			over(r, "failed")
			return
		end
		if r.stage ~= "act" then
			if player() ~= r.me or partner_ped() ~= r.pal or in_story() then
				over(r, "failed")
				return
			elseif car_of(r.me) ~= nil or car_of(r.pal) ~= nil then
				over(r, "in_car")
				return
			elseif fighting(r.me) or fighting(r.pal) then
				log("hand: a fight, " .. (if fighting(r.me) then "you" else "your partner"))
				over(r, "hand_no")
				return
			end
		end
		if r.stage == "come" then
			if possible(r) then
				if r.walks then
					call("TASK::CLEAR_PED_TASKS", "h,b,b->", r.pal, false, false)
				end
				to_stage(r, "ready")
				r.since = math.huge
			elseif r.t >= Give.come_s then
				over(r, "hand_no")
			elseif r.since >= 3.0 then
				r.since, r.walks = 0.0, true
				call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", r.pal, r.me, -1, 1.2, if apart(r.me, r.pal) > 8.0 then 2.0
					else 1.0)
			end
		elseif r.stage == "ready" then
			-- A partner puts a drawn weapon away again after a second: hand it over the moment it is in hand
			-- (seen live, with two bags too). That both are near and free was asked just before.
			if ready(r) and (r.kind == "weapon" or r.freed ~= nil or possible(r)) then
				act(r)
			elseif r.t >= Give.ready_s then
				log(string.format("hand: not ready: possible %s, %.1f m apart", tostring(possible(r)), apart(r.me, r.pal)))
				over(r, "hand_no")
			end
		elseif r.stage == "act" then
			local at = place(r)
			r.lost = if (at == "none" or at == "both") and r.down == nil then r.lost + dt else 0.0
			if r.down ~= nil and (at ~= "taker" or not tied(r.object, r.taker)) then
				r.kept = 0.0
				if not Talk.home.passing(r, call, #things(r.giver, "bag"), log) then
					log("hand: it did not reach the other one")
					tidy(r, r.giver)
					over(r, "failed")
				end
			elseif at == "taker" then
				r.kept = (r.kept or 0.0) + dt
				if r.kept >= 2.0 then
					tidy(r, r.taker)
					over(r, nil)
				end
			elseif r.lost >= Give.lost_s then
				Give.stopped = true
				log(string.format("hand: STOP, item %08X is with %s", r.item, if at == "none" then "neither of them"
					else "both of them"))
				over(r, "failed")
			elseif at == "giver" and r.back and r.kind == "bag" and not r.again and r.t >= 3.6 then
				r.again = true
				if not free_hand(r) then
					by_hand(r) -- the gesture played and the bag stayed on the shoulder
				end
			elseif at == "giver" and r.t >= (if r.back and r.kind == "bag" then 9.0 else Give.act_s) then
				if not (r.back and r.kind == "bag" and by_hand(r)) then
					tidy(r, r.giver)
					over(r, "failed")
				end
			end
		end
	end

	local wait = 0.0
	vise.on_tick(function(dt: number)
		wait += dt
		if Give.run ~= nil and wait >= 0.1 and vise.native.available() then
			Give.step(math.min(wait, 0.5))
		end
		if wait >= 0.1 then
			wait = 0.0
		end
	end)
end

local function start(order: string, target: string?)
	local ring = order == "callcar"
	order = if ring then "mycar" else order
	order, target = Talk.home.stow(order, target, player(), partner_ped(), Boot)
	if type(order) == "string" then
		Debug.reset(order)
	end
	if Give.run ~= nil then
		say("hand_busy", order)
		return
	end
	if in_story() then
		say("busy", order)
		return
	end
	local me, partner = player(), partner_ped()
	if me == nil or partner == nil then
		say("no_partner", order)
		return
	end
	local j: Job = { order = order, partner = partner, age = 0.0, since = 0.0, stage = "", took = 0, cash_before = 0, pieces = 0,
		smashed = 0, locked = 0 }
	if order == "follow" or order == "sell" then
		local no = Steal.begin(j, me, target)
		if no ~= nil then
			log("car: " .. no)
			tell(order, no, false, true)
			return
		end
	elseif order == "drive" then
		j.lead = car_of(me)
		j.car = pick_car(target, me, partner, order, j.lead)
		if j.car == nil then
			tell(order, "no_car", false, true)
			return
		end
		j.stage = "enter"
	elseif order == "haul" then
		local car, no = Boot.loaded(me, partner, target)
		local game = Boot.by_game
		Boot.by_game = nil
		if car == nil or not game and not Boot.at_wheel(partner, car) and not wheel_free(car) then
			tell(order, if car == nil then no else "haul_wheel", false, true)
			return
		end
		local a: any = j
		j.car, a.tries, a.clock = car, 0, 0.0
		j.stage = if Boot.at_wheel(partner, car) then "ask" elseif game then "seat" else "enter"
	elseif order == "mycar" then
		local no = Bring.begin(j, me, ring)
		if no ~= nil then
			log("my car: " .. no)
			tell(order, no, false, true)
			return
		end
	elseif order == "kill" then
		if target == nil or target == partner or target == me
			or call("ENTITY::IS_ENTITY_A_PED", "h->b", target) ~= true then
			tell(order, "no_target", false, true)
			return
		end
		j.target, j.stage = target, "attack"
		j.weapon = weapon_of(partner)
	elseif order == "loot" then
		if car_of(partner) ~= nil then
			tell(order, "in_car", false, true)
			return
		end
		display_noticed = {}
		j.scan = new_scan(me)
		if j.scan == nil then
			log("the object list could not be read")
			tell(order, "failed", false, true, { stage = "scan", reason = "object list unavailable" })
			return
		end
		for key in Walk.missed do
			looted[key] = nil
		end
		Walk.missed = {}
		Walk.noway, Walk.nohop = {}, {}
		Walk.broken = {} -- what an earlier order broke may be whole again, after another save
		Bag.begin(partner)
		j.stage = "scan"
	elseif order == "back" then
		j.stage = "return"
		Talk.home.begin(me, partner, call, log, Steal)
	elseif order == "boot" then
		local no = Boot.begin(j, me, target)
		if no ~= nil then
			tell(order, no, false, true)
			return
		end
	else
		return
	end
	finish(nil, false)
	job = j
	log("order: " .. order)
	Debug.trace(order, j.stage, "started")
	if Walk.unpost(partner) then
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", partner, false, false)
		log("their post is lifted")
	end
	if order == "loot" then
		set_deaf(partner)
		free_hand(partner)
		Walk.hold(partner, 8.0)
	end
	if order == "back" then
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", partner, false, false)
	end
	if order == "follow" or order == "sell" then
		Steal.go(j, me)
	elseif order == "boot" then
		set_deaf(partner)
		set_armed(partner, false)
		Boot.go(j)
	elseif j.stage ~= "bring" and not (j.stage == "enter" and drives(partner, j.car :: string)) then
		give(j, me)
	end
	if order == "mycar" then
		Bring.go(j, me)
	else
		say("going")
	end
	Talk.order(order, j)
end

-- True when the loot can be taken now. Otherwise it is skipped, or a bag is fetched for it first.
local function ready_for(j: Job, item: Loot): boolean
	local what = item_of(item)
	if what == LOOT_CASH then
		if Walk.purse() > 0 then
			return true
		end
		log("loot: " .. item.model .. " left, you cannot carry more cash")
		j.purse = true
		return false
	elseif Bag.most(what) == 0 then
		if what ~= 0 then
			mark_looted(item)
		end
		log(string.format("loot: %s is not loot (%08X)", item.model, what))
		return false
	end
	local row, more = Bag.room(j.partner, what, 1)
	if row ~= nil then
		return true
	elseif Bag.pocket ~= nil and Talk.home.another(j, more) then
		table.insert(j.queue :: { Loot }, item)
	elseif Bag.pocket ~= nil then
		j.full = true
	end
	return false
end

-- What was taken, on your screen, like your own loot.
local gains: { any } = {}
local NAMES: { [number]: string } = {}
for name, all in { n_cash = "4D394EFD 0E75D177 FAEF2A6A 38AA25DF 20B875FC 700874C8 661B9048 B6FB86ED CD1039BD 0C464432 1E04E7AF",
	n_jewels = "961EDE90 F0C21B48 C7E59BAC 8F07F1C7 C79E8AFA",
	n_drugs = "1447376B 2344AD8C 446B2FFD 849EFA14 8F9D8CFA B09043FB B86E6A13 BEFB879F C4068DE5 D298FD10 E60D02F5 ED5FEE9F F7E34C21" } do
	for one in string.gmatch(all, "%x+") do
		NAMES[tonumber(one, 16) :: number] = name
	end
end

local Gain: any = { taker = 3 } -- whose head is shown: Lucia 2, Jason 3

-- One line for each gesture, as for you, in the same feed; your partner's head tells who took it.
local function gain(key: string, n: number, money: number?)
	table.insert(gains, { key = key, money = money, n = n, age = 0.0 })
end

Gain.icons = { n_jewels = "~BLIP_BAG_JEWELRY~", n_cash = "~BLIP_BAG_CASH~", n_drugs = "~BLIP_BAG_DRUG~",
	["$"] = "~BLIP_STYLE_CASH_TYPE_POCKET~" }
function Gain.line(g: any): string
	local hard = "\u{00A0}" -- as in the game's line: "+ 540 $ " and the icon
	local much = if g.money == nil then "+ " .. g.n else "+ " .. Gain.money(g.money)
	local icon = Gain.icons[g.key]
	return much .. (if icon ~= nil then " " .. icon else "") .. hard .. (if Gain.taker == 2 then "~BLIP_PICKER_LUCIA~"
		else "~BLIP_PICKER_JASON~")
end

-- Where the game keeps the price in force: one for each family, they change apart from each other.
Gain.prices = { n_cash = 0x856BD98, n_drugs = 0x856BD9C, n_jewels = 0x856BDA0 }

function Gain.money(n: number): string
	local t = tostring(math.floor(n + 0.5))
	if #t > 3 then
		t = string.sub(t, 1, -4) .. "," .. string.sub(t, -3)
	end
	return "$" .. t
end

-- What a piece of loot sells for now, as the game's own gain line counts it. The item list has several
-- prices for each thing; the game keeps the one in force, and it can change as you go on in the story.
function Gain.worth(item: number): number?
	local base = tonumber(call("VISE::_GAME_IMAGE_BASE", "->u64"))
	local function u32(p: number): number
		local b = mem(p, 4)
		return if b ~= nil then buffer.readu32(b, 0) else 0
	end
	local function ptr(p: number): number
		return u32(p + 4) * 4294967296 + u32(p)
	end
	local db = if base ~= nil then ptr(base + 0xABB9AA8) else 0
	local where = Gain.prices[NAMES[item] or ""]
	if base == nil or db < 0x10000 or where == nil then
		return nil
	end
	local price = u32(base + where)
	price = if price ~= 0 then price else 0x30AA1CF3
	local list, low, high = ptr(db + 0x60), 0, u32(db + 0x68) % 65536 - 1
	while low <= high and list >= 0x10000 do
		local mid = (low + high) // 2
		local at = list + mid * 0x28
		local id = u32(at)
		if id == item then
			local prices = ptr(at + 0x18)
			for i = 0, math.min(u32(at + 0x20) % 65536, 64) - 1 do
				local one = prices + i * 0x30
				if u32(one) == price then
					local money = ptr(one + 0x10)
					for c = 0, math.min(u32(one + 0x18) % 65536, 8) - 1 do
						if u32(money + c * 8) == LOOT_CASH then
							return u32(money + c * 8 + 4) * u32(one + 4)
						end
					end
				end
			end
			return nil
		elseif id < item then
			low = mid + 1
		else
			high = mid - 1
		end
	end
	return nil
end

-- The game refuses a line while its display is hidden: tried again for a while.
local function draw_gains(dt: number)
	local g = gains[1]
	if g == nil then
		return
	end
	g.age += dt
	local ok, id = pcall(vise.gameui.hud, 11, nil, Gain.line(g), nil, 3)
	if ok and id then
		if g.age > 1.0 then
			log(string.format("gain: shown after %.0f s", g.age))
		end
		table.remove(gains, 1)
	elseif g.age > 60.0 then -- the cinematic camera hides it for long
		log("gain: the game did not show " .. Gain.line(g))
		table.remove(gains, 1)
	end
end

function Walk.is_cash(item: Loot): boolean
	return item.item == LOOT_CASH
end

function Walk.cash_there(j: any): boolean
	for _, item in j.scan.found do
		if Walk.is_cash(item) then
			return true
		end
	end
	return #(j.scan.tills or {}) > 0
end

-- Shut tills. Your partner opens them with the game's own gesture, from the cashier's side; safes and
-- locked doors stay yours.
Walk.tills = { ["4306C6398CC9A8B8"] = true, ["6A54FCE6354A2F0D"] = true, ["37EED4C419F3AB47"] = true, ["7BA37DEC1485C5B0"] = true,
	["2F2FFA11161ED137"] = true }
Walk.drawer = { point = 0xFCACFC25, sheet = 0x84F4A6E6, desk = 0xE1F0B6DD } -- the drawer's place on the till, and the gesture

-- The drawers under the desks of a bank, and the bundles of marked bills in them.
Walk.desks = { ["929462B02E2B6545"] = true, ["E9599BADF4685266"] = true }
Walk.notes = { "BD2A16E130122F21", "CD618C56171950A2", "96CBFC2474941578" }

-- The bundles of a desk: shut, they lie under it; open, the drawer has brought them out in front.
function Walk.notes_of(j: any, till: any): ({ Loot }, boolean, boolean)
	local free, shut, met, any_left = {}, false, {}, false
	local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", till.h)
	if type(fx) ~= "number" or type(fy) ~= "number" then
		return free, false, true
	end
	till.stand = till.stand or Walk.cashier(j, till)
	for _, model in Walk.notes do
		for side = -2, 2 do
			local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", till.at.x + fy * side * 0.05,
				till.at.y - fx * side * 0.05, till.at.z + 0.75, 0.45, "0x" .. model, false, false, false)
			local where = if type(h) == "string" and valid(h) and not met[h] then position(h) else nil
			if where ~= nil then
				met[h] = true
				if not looted[h] and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
					any_left = true
					if (where.x - till.at.x) * fx + (where.y - till.at.y) * fy < 0.03 then
						local item: any = { slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h,
							desk = till.h, stand = till.stand, drawer = true }
						table.insert(free, item)
					else
						shut = true
					end
				end
			end
		end
	end
	return free, shut, not any_left
end

function Walk.spot_till(scan: any, h: string, model: string, at: Point)
	if looted[h] then
		return
	end
	for _, t in scan.known_tills or {} do
		if t.h == h then
			return
		end
	end
	local till = { h = h, model = model, at = at, desk = Walk.desks[model] }
	scan.known_tills, scan.tills = scan.known_tills or {}, scan.tills or {}
	table.insert(scan.known_tills, till)
	table.insert(scan.tills, till)
	if (scan.total or 0) == 0 then
		scan.total = 1 -- something to do here: no need for the game's whole object list
	end
end

-- The bundles of a till: those one can take now, whether some are shut in, whether some were taken.
function Walk.drawer_of(j: any, till: any): ({ Loot }, boolean, boolean)
	if till.desk then
		return Walk.notes_of(j, till)
	end
	local free, shut, gone, met = {}, false, false, {}
	for _, off in { { 0, 0 }, { 0.15, 0 }, { -0.15, 0 }, { 0, 0.15 }, { 0, -0.15 } } do
		for _, model in Walk.bundles do
			local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", till.at.x + off[1], till.at.y + off[2],
				till.at.z, 0.7, "0x" .. model, false, false, false)
			if type(h) == "string" and valid(h) and not met[h] then
				met[h] = true
				local where = position(h)
				if looted[h] or call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) == true then
					gone = true
				elseif where ~= nil then
					local item: Loot = { slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h,
						item = LOOT_CASH } :: any
					if shut_in(j.partner, item) then
						shut = true
					else
						table.insert(free, item)
					end
				end
			end
		end
	end
	return free, shut, gone
end

-- A bundle that cannot be reached: true when a shut till holds it.
function Walk.in_till(j: any, item: Loot): boolean
	if item_of(item) ~= LOOT_CASH then
		return false
	end
	local _, h = meets({ x = item.at.x, y = item.at.y, z = item.at.z + 0.7 }, item.at, ANYTHING, j.partner)
	local model = if h ~= nil then string.sub(tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)), 3) else ""
	local at = if h ~= nil then position(h) else nil
	if h == nil or at == nil or not Walk.tills[model] then
		log(string.format("loot: %s is shut in %s, not a till your partner knows", item.model, if model ~= "" then model
			else "a wall"))
		return false
	end
	Walk.spot_till(j.scan, h, model, at)
	j.shut = j.shut or {}
	table.insert(j.shut, { at = item.at, till = h })
	return true
end

-- Where the cashier stands: behind the till, somewhere one can walk to from where you are.
function Walk.cashier(j: any, till: any): Point?
	local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", till.h)
	local w, me, p = j.scan.walk, j.scan.me, position(j.partner)
	if type(fx) ~= "number" or type(fy) ~= "number" or w == nil or me == nil or p == nil then
		return nil
	end
	local far = if till.desk then 1.0 else 0.8
	local want = { x = till.at.x - fx * far, y = till.at.y - fy * far }
	local best, near = nil, 0.7
	local ci, cj = math.floor((want.x - me.x) / 0.4 + 0.5), math.floor((want.y - me.y) / 0.4 + 0.5)
	for i = ci - 2, ci + 2 do
		for k = cj - 2, cj + 2 do
			local x, y = me.x + i * 0.4, me.y + k * 0.4
			local d = math.sqrt((x - want.x) ^ 2 + (y - want.y) ^ 2)
			if w.been[i * 1000 + k] and d < near then
				best, near = { x = x, y = y, z = p.z }, d
			end
		end
	end
	return best
end

function Walk.walk_to(j: any, at: Point)
	j.since = 0.0
	call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", j.partner, at.x, at.y, at.z, 1.0, string.rep("\0", 16),
		false, 0, 0.0)
end

function Walk.emptied(j: any, till: any): boolean
	for _, at in j.paid or {} do
		if distance(at, till.at) < 0.7 then
			return true
		end
	end
	return false
end

-- Sends your partner to the next shut till. False when there is none.
function Walk.to_till(j: any): boolean
	local tills = j.scan.tills or {}
	while #tills > 0 do
		local till = table.remove(tills, 1)
		local free, shut, gone = Walk.drawer_of(j, till)
		if #free > 0 then
			for _, item in free do
				if not j.scan.seen or not j.scan.seen[item.h] then
					if j.scan.seen then
						j.scan.seen[item.h] = true
					end
					table.insert(j.queue, item) -- it is open already
				end
			end
		elseif not shut and (gone or Walk.emptied(j, till)) then
			looted[till.h] = true -- you emptied it, and the game shut it again
		elseif Walk.purse() <= 0 and not till.desk then
			j.purse = true
		elseif call("ENTITY::DOES_ENTITY_EXIST", "h->b", till.h) == true then
			local stand = Walk.cashier(j, till)
			if stand == nil then
				log(string.format("loot: till %s, its drawer cannot be walked to", till.model))
			else
				j.till, till.stand = till, stand
				j.stage, j.age = "till", 0.0
				set_deaf(j.partner)
				set_armed(j.partner, false)
				Gain.taker = if call("PED::IS_PED_MALE", "h->b", j.partner) == true then 3 else 2
				call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
				j.freed = true
				Walk.walk_to(j, stand)
				return true
			end
		end
	end
	if #j.queue > 0 then
		j.stage, j.age = "next", 0.0
		return true
	end
	return false
end

-- Walks up to the till, opens it, waits for the drawer. True once done with it.
function Walk.till_step(j: any): boolean
	local till = j.till
	if call("ENTITY::DOES_ENTITY_EXIST", "h->b", till.h) ~= true then
		return true
	end
	if j.stage == "till" then
		local p = position(j.partner)
		if p == nil then
			return true
		end
		local d = math.sqrt((p.x - till.stand.x) ^ 2 + (p.y - till.stand.y) ^ 2)
		local off = math.sqrt((p.x - till.at.x) ^ 2 + (p.y - till.at.y) ^ 2)
		if j.age < 0.2 or till.near == nil or d < till.near - 0.15 then
			till.near, till.near_at = d, j.age
		end
		local halted = j.age - till.near_at >= 3.0
		if d < 0.5 or (halted and off < 1.6) or (till.desk and off < 1.4 and j.age - till.near_at >= 0.5) then
			local away = Walk.off(j.partner, p, till.at)
			if away > 0.6 and (till.faced == nil or j.age - till.faced < 1.5) then
				if till.faced == nil then
					till.faced = j.age
					call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", j.partner, till.at.x, till.at.y, p.z, 2500)
				end
				return false
			end
			till.tries = (till.tries or 0) + 1
			local b = buffer.create(0x60)
			buffer.writeu32(b, 0x08, if till.desk then Walk.drawer.desk else Walk.drawer.sheet)
			buffer.writestring(b, 0x10, till.h)
			buffer.writeu32(b, 0x30, Walk.drawer.point)
			buffer.writei32(b, 0x34, 4) -- the target is that point of the object
			local fine = call("TASK::_TASK_ENTITY_INTERACTION", "h,buf->b", j.partner, b)
			log(string.format("loot: opening till %s, %.1f m from it, %s, %.1f %.1f for %.1f %.1f, looking %.1f away", till.model,
				off, tostring(fine), p.x, p.y, till.at.x, till.at.y, Walk.off(j.partner, p, till.at)))
			looted[till.h] = true -- one try each
			j.stage, j.age, j.peek = "drawer", 0.0, 1.0
		elseif halted and not till.again then
			till.again, till.near = true, nil
			j.tills_later = j.tills_later or {}
			table.insert(j.tills_later, till)
			log(string.format("loot: no way to till %s for now, %.1f m away, the rest first", till.model, off))
			return true
		elseif halted or j.age >= 20.0 then
			log(string.format("loot: till %s not reached, %.1f m away", till.model, off))
			return true
		elseif j.since >= CONFIG.loot_reissue_s then
			Walk.walk_to(j, till.stand)
		end
		return false
	end
	if j.age < j.peek then
		return false -- the hand is still on the drawer
	end
	local free, sliding = Walk.drawer_of(j, till)
	if #free == 0 and till.tries < 3 and j.age < 2.0 and call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", j.partner, 330) ~= true then
		log(string.format("loot: till %s, the hand never moved, once more", till.model))
		j.stage, j.age, till.faced, till.near = "till", 0.0, nil, nil
		return false
	end
	if (#free == 0 or till.desk and sliding) and j.age < 4.0 then
		if j.peek >= 1.25 and j.peek < 1.5 then
			Walk.hold(j.partner, 4.0) -- or the game has them walk away
		end
		j.peek = j.age + 0.25
		return false
	end
	log(string.format("loot: till %s, %d bundles after %.1f s", if #free > 0 then "open" else "has nothing", #free, j.age))
	for _, item in free do
		j.scan.seen[item.h] = true
		table.insert(j.queue, item)
	end
	if #free > 0 then
		j.tills = (j.tills or 0) + 1
		for i = #(j.shut or {}), 1, -1 do
			if j.shut[i].till == till.h then
				table.remove(j.shut, i)
			end
		end
	end
	if till.desk then
		Walk.hold(j.partner, 4.0)
		return true -- these go into the bag, by the usual way
	end
	-- Straight on to the money, from where they stand: left without a task, the game has them step away.
	local first = table.remove(j.queue, #j.queue - #free + 1)
	if #free > 0 and first ~= nil then
		if Walk.reach_for(j, first) then
			j.loot, j.stage, j.age = first, "grab", 0.0
			return false
		end
		table.insert(j.queue, first)
	end
	Walk.hold(j.partner, 4.0)
	return true
end

Walk.missed = {}
function Walk.miss(item: any)
	mark_looted(item)
	Walk.missed[item.h or loot_key(item.slot, item.flags)] = true
end

function Walk.once_more(j: any, item: any, walk: boolean?): boolean
	if item.what ~= "jewels" and not walk or item.again then
		return false
	end
	item.again = true
	j.later = j.later or {}
	table.insert(j.later, item)
	return true
end

-- A counter between your partner and the spot, low enough to get over: the game's own climb, as with your own button.
function Walk.over(j: any, item: any): boolean
	local p, to = position(j.partner), item.stand
	if p == nil or to == nil or item.hopped or Walk.known(Walk.nohop, p, 1.2) then
		return false
	end
	local flat = math.sqrt((p.x - to.x) ^ 2 + (p.y - to.y) ^ 2)
	if flat < 1.0 or flat > 4.0 then
		return false
	end
	local here, there = { x = p.x, y = p.y, z = p.z - 0.35 }, { x = to.x, y = to.y, z = p.z - 0.35 }
	local near, far = meets(here, there, SOLID, j.partner), meets(there, here, SOLID, j.partner)
	if near == nil or far == nil or distance(here, near) > 1.6 or distance(near, far) > 1.5
		or meets({ x = p.x, y = p.y, z = p.z + 0.35 }, { x = to.x, y = to.y, z = p.z + 0.35 }, 511, j.partner) ~= nil then
		return false
	end
	item.hopped = true
	j.hop = { to = to, from = p }
	j.stage, j.age = "hop", 0.0
	call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", j.partner, to.x, to.y, p.z, 2500)
	return true
end

-- How far your partner looks away from a place, in radians.
function Walk.off(ped: string, p: Point, to: Point): number
	local now = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) -- radians
	local off = (if type(now) == "number" then now else 0.0) - math.atan2(-(to.x - p.x), to.y - p.y)
	return math.abs((off + math.pi) % (2 * math.pi) - math.pi)
end

-- True once your partner has landed, or could not.
function Walk.hopping(j: any): boolean
	local hop, p = j.hop, position(j.partner)
	if p == nil then
		return true
	end
	if not hop.up then
		local off = Walk.off(j.partner, p, hop.to)
		if off < 0.5 then
			hop.up, j.age = true, 0.0
			call("TASK::TASK_CLIMB", "h,b->", j.partner, false)
		elseif j.age > 1.5 and not hop.again then -- still busy with the last gesture: asked once more
			hop.again = true
			call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", j.partner, hop.to.x, hop.to.y, p.z, 2500)
		elseif j.age > 3.0 then
			table.insert(Walk.nohop, hop.from)
			log(string.format("loot: did not turn to the counter, %.1f off", off))
			return true
		end
		return false
	end
	if j.age < 0.4 or (call("PED::IS_PED_CLIMBING", "h->b", j.partner) == true or p.z > hop.from.z + 0.25) and j.age < 5.0 then
		hop.down = nil
		return false
	end
	hop.down = hop.down or j.age
	if j.age - hop.down < 0.2 then
		return false
	end
	local over = (p.x - hop.from.x) * (hop.to.x - hop.from.x) + (p.y - hop.from.y) * (hop.to.y - hop.from.y) > 0.5 * ((hop.to.x - hop.from.x) ^ 2 + (hop.to.y - hop.from.y) ^ 2)
	if not over then
		table.insert(Walk.nohop, hop.from)
	end
	log(string.format("loot: %s the counter after %.1f s", if over then "over" else "not over", j.age))
	return true
end

-- Jewels in or near a wall case got no place to stand, and the game then took the long way to them.
function Walk.chosen(partner: string, item: any): boolean
	local p = position(partner)
	if item.stand ~= nil or item.what ~= "jewels" or p == nil or not displayed(partner, item) then
		return false
	end
	local across = item.across
	item.stand = if Walk.behind_glass(partner, item) then Walk.before(item) else Walk.beside(partner, item)
	local s = item.stand
	if s == nil or item.across or (s.x - p.x) ^ 2 + (s.y - p.y) ^ 2 > 2.5 ^ 2
		or meets({ x = p.x, y = p.y, z = p.z - 0.35 }, { x = s.x, y = s.y, z = p.z - 0.35 }, SOLID, partner) ~= nil then
		item.stand, item.across = nil, across -- only a short way with nothing on it: the game may know no way to the others
	end
	item.why = if item.stand == nil then "it, by a wall case" else nil
	return false
end

function Walk.other_side(j: any, item: any, more: number): boolean
	local p = position(j.partner)
	if not item.across or item.put_off or item.what ~= "jewels" or more == 0 or p == nil or distance(p, item.at) > 3.0 then
		return false
	end
	item.put_off = true
	return true
end

-- The next jewel along the same counter: as many steps to the side as it lies from the last one. Behind a counter the
-- floor is not known, and the game would send your partner round it for a jewel an arm and a half away.
function Walk.sidestep(j: any, item: any): boolean
	local p, last = position(j.partner), j.last
	if item.stepped or p == nil or last == nil or item.what ~= "jewels" or math.abs(last.z - item.at.z) > 0.3 then
		return false
	end
	local function flat(a: Point, b: Point): number
		return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
	end
	local function free(a: Point, b: Point): boolean
		for _, up in { -0.35, 0.3 } do
			if meets({ x = a.x, y = a.y, z = a.z + up }, { x = b.x, y = b.y, z = a.z + up }, SOLID, j.partner) ~= nil then
				return false
			end
		end
		return true
	end
	local d = flat(p, item.at)
	if d > 2.8 or flat(p, last) > 1.5 or flat(last, item.at) > 2.2 then
		return false
	end
	for _, back in { 0.0, 0.3 } do
		local to = { x = p.x + item.at.x - last.x, y = p.y + item.at.y - last.y, z = p.z }
		local off = math.max(flat(to, item.at), 0.1)
		to.x += (to.x - item.at.x) / off * back
		to.y += (to.y - item.at.y) / off * back
		if free(p, to) and meets({ x = to.x, y = to.y, z = to.z + 0.65 }, above(item.at), SOLID, j.partner) == nil then
			item.stand, item.stepped, item.across = to, true, false
			return true
		end
	end
	return false
end

-- Money is known long before the displays. Far away, it waits a moment for them: your partner starts with what is close.
function Walk.money_waits(j: any): boolean
	local p, near = position(j.partner), math.huge
	if p == nil or not j.scan.inside or j.scan.swept or (j.scan.time or 0) >= 4.0 then
		return false
	end
	for _, item in j.scan.found do
		if not Walk.is_cash(item) then
			return false
		end
		near = math.min(near, distance(item.at, p))
	end
	for _, till in j.scan.tills or {} do
		near = math.min(near, distance(till.at, p))
	end
	return near > 4.0
end

-- A shut till closer than everything else comes first. True when your partner is on the way to it.
function Walk.till_near(j: any): boolean
	local p, tills = position(j.partner), j.scan.tills or {}
	if p == nil or #tills == 0 then
		return false
	end
	table.sort(tills, function(a, b)
		return distance(a.at, p) < distance(b.at, p)
	end)
	local near = distance(tills[1].at, p)
	for _, item in j.queue do
		if distance(item.at, p) <= near then
			return false
		end
	end
	return Walk.to_till(j)
end

-- The next thing to grab; when nothing is left, tells you the total and sends your partner back.
function Walk.side(j: any, me: string): ((Loot) -> boolean)?
	local you, they, now = position(me), position(j.partner), vise.time.clock()
	if you == nil or they == nil then
		return nil
	end
	local function by_you(item: Loot, within: number): boolean
		local d = distance(item.at, you)
		return d < within and d <= distance(item.at, they) + 0.5
	end
	for _, item in j.queue do
		if by_you(item, 1.6) and not same_object(j.scan.pool, item) then -- gone, and not by your partner's hand
			if j.duo == nil then
				log("loot: you take from here too, your side is left to you")
			end
			j.duo = now
			break
		end
	end
	if j.duo == nil or now - j.duo > 15.0 then
		return nil
	end
	return function(item: Loot): boolean
		return by_you(item, 3.0)
	end
end

local function next_loot(j: Job, me: string)
	local queue = j.queue :: { Loot }
	if #queue > 0 and Walk.till_near(j) then
		return
	end
	local from, picks = vise.time.clock(), 0
	while #queue > 0 do
		picks += 1
		if vise.time.clock() - from > 0.003 or picks > 3 then
			j.stage, j.age = "next", 0.0 -- goes on at the next picture, or the game would stutter
			return
		end
		local item = take_closest(queue, j.partner, j.last, Walk.side(j, me)) :: Loot
		if not Walk.is_cash(item) and not Bag.search() then
			table.insert(queue, item)
			j.stage, j.age, j.held = "scan", 0.0, 0.0 -- it needs a bag, and those are still being looked for
			return
		end
		if same_object(j.scan.pool, item) then
			local h = object_of(item)
			if h ~= nil and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) == true then
				mark_looted(item) -- you emptied it meanwhile
			elseif not Walk.here(j.scan, item.at) then
				log(string.format("loot: %s is out of this room, at %.1f %.1f %.1f", item.model, item.at.x, item.at.y, item.at.z))
			elseif (item :: any).desk == nil and not Walk.open_to_you(j.scan, item.at, me, if displayed(j.partner, item)
				or Walk.by_case(item) or Walk.behind_glass(j.partner, item) then 0.9 else 0.3) then
				j.doors = (j.doors or 0) + 1
				log(string.format("loot: %s cannot be walked to, at %.1f %.1f %.1f", item.model, item.at.x, item.at.y, item.at.z))
				Walk.miss(item)
			elseif shut_in(j.partner, item) then
				if not Walk.once_more(j, item) and not Walk.in_till(j, item) then
					j.locked += 1
				end
			elseif not Walk.sidestep(j, item) and not Walk.chosen(j.partner, item) and Walk.other_side(j, item, #queue) then
				j.across = j.across or {}
				table.insert(j.across, item) -- all of that side in one go, once this one is done
			elseif ready_for(j, item) then
				j.loot, j.stage, j.age = item, "fetch", 0.0
				j.last, j.closest, j.closer = item.at, math.huge, 0.0
				local p, to = position(j.partner), item.stand
				if p ~= nil then
					log(string.format("loot: from %.1f %.1f to %s for %.2f %.2f%s", p.x, p.y,
						if to ~= nil then string.format("%.1f %.1f", to.x, to.y) else (item :: any).why or "it", item.at.x,
						item.at.y, if (item :: any).across then ", other side" else ""))
				end
				j.from, j.moved, j.asked = position(j.partner), false, false
				set_deaf(j.partner)
				Gain.taker = if call("PED::IS_PED_MALE", "h->b", j.partner) == true then 3 else 2
				if not j.freed then
					j.freed = true
					call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false) -- or they keep doing what they do
				end
				free_hand(j.partner)
				if not Walk.over(j, item) then
					give(j, me)
				end
				return
			elseif j.stage == "bag" or j.stage == "pass" then
				return
			end
		end
	end
	if j.across ~= nil and #j.across > 0 then
		log(string.format("loot: %d on the other side", #j.across))
		for _, item in j.across do
			table.insert(queue, item)
		end
		j.across, j.stage, j.age = nil, "next", 0.0
		return
	end
	if j.later ~= nil and #j.later > 0 and (not j.scan.inside or j.scan.swept) then
		log(string.format("loot: second try for %d", #j.later))
		for _, item in j.later do
			table.insert(queue, item)
		end
		j.later, j.stage, j.age = nil, "next", 0.0
		return
	end
	if Walk.to_till(j) then
		return
	end
	if j.scan.inside and Walk.look_again(j) then -- at once, before the rest of the room
		j.scan.swept, j.scan.done = false, false
	end
	if j.scan.inside and not j.scan.swept then
		j.stage, j.age, j.held = "scan", 0.0, 0.0 -- not everything has been looked at yet
		Walk.hold(j.partner, 8.0)
		return
	end
	if j.tills_later ~= nil then
		j.scan.tills, j.tills_later = j.tills_later, nil
		log("loot: the till again")
		if Walk.to_till(j) then
			return
		end
	end
	if Walk.next_floor(j) then
		return
	end
	j.locked += #(j.shut or {})
	log(string.format("loot: worth $%d", j.value or 0))
	log(string.format("loot: %d real gestures, %d of them in a row, %d simple ones, %d behind closed doors", j.gestures or 0,
		j.chained or 0, j.plain or 0, j.doors or 0))
	log(string.format("loot: %d times a little off the chosen spot", j.settled or 0))
	local spent = {}
	for stage, s in j.spent or {} do
		table.insert(spent, string.format("%s %.0f", stage, s))
	end
	table.sort(spent)
	log("loot: seconds: " .. table.concat(spent, ", "))
	log(string.format("loot: %d pieces, $%d, %d panes, %d locked away%s", j.pieces, j.took, j.smashed, j.locked,
		if j.full then ", no more room" else ""))
	if j.pieces > 0 or j.took > 0 then
		tell("loot", if j.full then "no_room" elseif j.purse then "purse" else nil, true)
	elseif Bag.pocket == nil and Bag.search() then
		log("loot: your partner's bags could not be found")
		tell("loot", "failed")
	else
		tell("loot", if j.full then "no_room" elseif j.purse then "purse" else "no_loot", false)
	end
	set_deaf(nil)
	j.order, j.stage, j.age = "back", "return", 0.0
	give(j, me)
end

-- Puts it in a bag; the game is asked a moment later whether it is there.
local function stow(j: Job, me: string, item: number)
	local kinds: { any }, share = { { item = item, n = 1 } }, 0
	for _, other in j.along or {} do
		local what, known = other.item :: number, false
		share += 1 / math.max(Bag.most(what), 1)
		for _, k in kinds do
			if k.item == what then
				k.n += 1
				known = true
			end
		end
		if not known then
			table.insert(kinds, { item = what, n = 1 })
		end
	end
	local row, more = Bag.room(j.partner, item, 1, share)
	if row == nil and Talk.home.another(j, more, item) then
		return
	elseif row == nil then
		j.full = true
		next_loot(j, me)
		return
	end
	(j.loot :: Loot).item = item
	for _, k in kinds do
		k.had = Bag.count(k.item)
		Bag.put(row, k.item, k.n)
	end
	j.kinds = kinds
	j.stage, j.age = "stowed", 0.0
end

local BROWSE_LOW = 0x7D7D1A98 -- the game's gesture for what lies near the floor
local BLOW = 139 -- the game's task while a blow is given

-- Your partner's right hand goes to the thing itself, then to the bag at their side. The game bends
-- the arm; it has to be told again every frame.
local HAND_S = 0.55 -- how long the hand stays at the bag
local hand: any = nil

local function drive_hand(dt: number)
	if hand == nil then
		return
	end
	hand.age += dt
	if hand.age > 3.0 or (hand.at == nil and hand.age > HAND_S) or not alive(hand.ped) then
		hand = nil -- the arm falls back by itself
		return
	end
	local to = hand.at or point(call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", hand.ped, 0.22, 0.12, -0.08))
	local chest = position(hand.ped)
	if to == nil or chest == nil then
		return
	end
	-- What is out of reach is still picked up low, over the counter: a straight arm at shoulder height
	-- looks like pointing at it.
	local dx, dy = to.x - chest.x, to.y - chest.y
	local d = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
	local k = math.min(1.0, 0.55 / d)
	local z = math.max(chest.z - 0.2, math.min(to.z + 0.05, chest.z + 0.45))
	call("PED::SET_PED_CAN_ARM_IK", "h,b->", hand.ped, true)
	call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", hand.ped, 4, string.rep("\0", 16), -1,
		chest.x + dx * k, chest.y + dy * k, z, 0, 250, 250)
end

local function is_low(partner: string, item: Loot): boolean
	local p = position(partner)
	return p ~= nil and item.at.z - p.z < -0.6
end

-- The game never deletes what lies in a showcase, but it lets it be hidden and moved: it goes
-- far under the floor. True only when it really left its place.
local function put_away(item: Loot): boolean
	local h = object_of(item)
	if h == nil then
		return false
	end
	call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
	call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, item.at.x, item.at.y, item.at.z - 20.0, false, false,
		false, 0.0)
	local now = position(h)
	if now ~= nil and now.z < item.at.z - 15.0 then
		return true
	end
	call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
	call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, true, true, false)
	return false
end

-- Jewels are a loose piece of their stand. Taking them takes that piece off; the stand, the cushion
-- or the box stays, marked as emptied, as after your own hand.
local JEWELS = 3
local function empty(item: Loot): boolean
	local h = object_of(item)
	if h == nil or NAMES[item.item or 0] ~= "n_jewels" then
		return false
	end
	call("ENTITY::_BREAK_ENTITY_FRAGMENT_AT_BONE", "h,i32,b->", h, JEWELS, true)
	if call("ENTITY::_IS_FRAGMENT_BONE_BROKEN", "h,i32->b", h, JEWELS) ~= true then
		return false
	end
	Talk.home.emptied(call, h, item.at, vise.native.resolve, Settings.get("loot_diagnostic"), log)
	if not display_noticed[h] then
		display_noticed[h] = true
		if Settings.get("loot_notice") then
			Talk.notes.why("loot_display", "loot")
		end
	end
	return true
end

-- One gesture takes everything of the same kind on that part of the shelf, as yours does.
-- Nothing in between but the glass just broken: the case next to it has its own.
function Walk.same_glass(j: any, item: any, other: Loot): boolean
	local at, glass = pane(j.partner, other)
	return at == nil or glass == nil or glass == item.glass or is_model(glass, other.model)
end

Walk.better = 0.23 -- where nothing is known yet: 11 of 48 displays seen

-- What is left of a broken pane can still be in the way of the eyes; straight from above an open case is free,
-- and the one next to it, still shut, is not.
function Walk.together(j: any, item: any, other: Loot): boolean
	local top = above(other.at)
	if not Walk.same_glass(j, item, other) and (Walk.behind_glass(j.partner, other) or meets({ x = top.x, y = top.y,
		z = top.z + 0.5 }, top, GLASS, j.partner) ~= nil) then
		log("loot: " .. other.model .. " left for now, glass in the way")
		return false
	elseif shut_in(j.partner, other, true) then
		log("loot: " .. other.model .. " left for now, shut in")
		return false
	elseif (other :: any).lid ~= nil then
		log("loot: " .. other.model .. " left for now, under glass")
		return false
	end
	return true
end

function Walk.refresh(item: Loot): boolean
	if NAMES[item.item or 0] ~= "n_jewels" then
		return true
	end
	local now, undrawn = Walk.held_here(item)
	if undrawn and item.item == 0x961EDE90 and (item :: any).drawn == nil then
		-- The game draws only near you, and not always in time.
		now = if math.random() < (if Walk.odds then Walk.odds(item) else Walk.better) then 0xF0C21B48 else nil
	elseif Walk.odds and not undrawn and (item :: any).drawn == nil then
		Walk.odds(item, now)
	end
	if now == nil and item.h ~= nil and not (item :: any).known then
		local n = call("ENTITY::_GET_OBJECT_ITEM_HASH", "h->i32", item.h) -- the game's own answer, once the glass is broken
		now = if type(n) == "number" and NAMES[n % 4294967296] == "n_jewels" then n % 4294967296 else nil
	end
	(item :: any).drawn = true
	if now ~= nil and now ~= item.item then
		log(string.format("loot: %s holds %08X since the glass broke", item.model, now))
		item.item = now
	end
	return true
end

function Walk.paces(j: any, item: any, at: Point): boolean
	local t = j.trail
	if t == nil or t.item ~= item then
		t = { item = item, long = 0.0, last = at, due = 0.0 }
		j.trail = t
	end
	t.long += distance(at, t.last)
	t.last = at
	if j.age < t.due then
		return false
	end
	t.due = j.age + 0.5
	if not item.again and not Talk.home.mapped() and j.from ~= nil and distance(j.from, item.at) < 3.5
		and distance(at, item.at) > distance(j.from, item.at) + 1.5 then
		j.trail = nil
		log(string.format("loot: the long way round after %.0f s, something else first", j.age))
		return true
	end
	for _, p in t do
		if type(p) == "table" and p.age ~= nil and j.age - p.age >= 3.0 and t.long - p.long >= 3.0
			and distance(at, p.at) < 0.6 then
			j.trail = nil
			log(string.format("loot: up and down after %.0f s, something else first", j.age))
			return true
		end
	end
	table.insert(t, { at = at, age = j.age, long = t.long })
	return false
end

function Walk.yours(item: any): boolean
	return item.h ~= nil and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", item.h) == true
end

-- Measured on the player: four bundles at a time from a safe, two from a drawer, one from a counter.
function Walk.handful(j: any, item: any): number
	if item.drawer then
		return 2
	end
	for _, at in j.scan.safes or {} do
		if math.abs(at.x - item.at.x) < 0.55 and math.abs(at.y - item.at.y) < 0.55 and item.at.z > at.z - 0.1
			and item.at.z < at.z + 1.6 then
			return 4
		end
	end
	if item.model == "12ED3C80EFE31982" then
		return 4
	end
	-- A vault's trolley: five at a time, to the last ones. A few bundles on a counter: one by one.
	local piles, n = j.scan.piles or {}, if item.model == "BDC9610CA967B2BB" then 12 else 0
	j.scan.piles = piles
	for _, at in piles do
		if distance(at, item.at) < 1.0 then
			return 5
		end
	end
	for _, other in j.queue do
		if NAMES[item_of(other)] == "n_cash" and distance(other.at, item.at) < 0.6 then
			n += if other.model == "BDC9610CA967B2BB" then 12 else 1
		end
	end
	if n >= 12 then
		table.insert(piles, item.at)
		return 5
	end
	return 1
end

function Walk.heap(j: any, item: any)
	local p, listed, n = position(j.partner), {}, 0
	item.desk = item.desk or item.h or loot_key(item.slot, item.flags)
	for _, other in j.queue do
		if NAMES[item_of(other)] == "n_cash" and distance(other.at, item.at) < 0.4
			and math.abs(other.at.z - item.at.z) < 0.16 then
			other.desk, other.stand = item.desk, p
		end
		local h = object_of(other)
		if h ~= nil then
			listed[h] = true
		end
	end
	local around, k = { item.at }, 0
	while k < math.min(#around, 6) do -- from each one found, the next one behind it
		k += 1
		local c = around[k]
		for _, model in { Walk.notes[1], Walk.notes[2], Walk.notes[3], "12ED3C80EFE31982", "BDC9610CA967B2BB" } do
			for _, off in { { 0, 0, 0 }, { 0.08, 0, 0 }, { -0.08, 0, 0 }, { 0, 0.08, 0 }, { 0, -0.08, 0 }, { 0, 0, 0.05 },
				{ 0, 0, -0.05 } } do
				local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", c.x + off[1], c.y + off[2],
					c.z + off[3], 0.3, "0x" .. model, false, false, false)
				if type(h) == "string" and valid(h) and h ~= item.h and h ~= j.held_h and not listed[h] and not looted[h]
					and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
					listed[h] = true
					local where = position(h)
					local other: any = { slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h,
						desk = item.desk, stand = p, drawer = item.drawer }
					if where ~= nil and math.abs(where.z - item.at.z) < 0.16 and distance(where, item.at) < 0.4
						and NAMES[item_of(other)] == "n_cash" then
						if j.scan.seen ~= nil then
							j.scan.seen[h] = true
						end
						table.insert(j.queue, other)
						table.insert(around, where)
						n += 1
					end
				end
			end
		end
	end
	if n > 0 then
		log(string.format("loot: %d more bundles behind it", n))
	end
end

local function along_with(j: Job, item: Loot): { Loot }
	local queue, out = j.queue :: { Loot }, {}
	if NAMES[item.item or 0] == "n_cash" then -- as many as your own hand
		local most = Walk.handful(j, item) - 1
		if most < 1 then
			return out
		end
		for i = #queue, 1, -1 do
			local other: any = queue[i]
			if other.desk == (item :: any).desk and NAMES[item_of(other)] == "n_cash" and distance(other.at, item.at) < 0.3
				and not Walk.yours(other) and same_object(j.scan.pool, other)
				and Bag.room(j.partner, item_of(item), 1, (#out + 1) / math.max(Bag.most(item_of(other)), 1)) ~= nil
				and (other.desk ~= nil or not shut_in(j.partner, other, true)) then
				table.insert(out, table.remove(queue, i))
				if #out >= most then
					break
				end
			end
		end
		return out
	end
	if NAMES[item.item or 0] ~= "n_jewels" then
		return out
	end
	for _, aside in { j.later or {}, j.across or {} } do
		for i = #aside, 1, -1 do
			local other = aside[i]
			if (other.at.x - item.at.x) ^ 2 + (other.at.y - item.at.y) ^ 2 < 0.52 ^ 2 then
				if aside == j.across then
					other.put_off = nil -- looked at again from here, and put aside again if it still asks to go round
				end
				table.insert(queue, table.remove(aside, i))
			end
		end
	end
	local share = 0
	local function off(other: Loot): number
		return (other.at.x - item.at.x) ^ 2 + (other.at.y - item.at.y) ^ 2
	end
	local near: { Loot } = {}
	for _, other in queue do
		if NAMES[other.item or 0] == "n_jewels" and math.abs(other.at.z - item.at.z) < 0.15 and off(other) < 0.52 ^ 2 then
			table.insert(near, other)
		end
	end
	table.sort(near, function(a, b)
		return off(a) < off(b)
	end)
	for _, other in near do
		if #out < 3 and not Walk.yours(other) and Walk.refresh(other)
			and Bag.room(j.partner, item.item :: number, 1, share + 1 / math.max(Bag.most(other.item :: number), 1)) ~= nil
			and same_object(j.scan.pool, other) and Walk.together(j, item, other) then
			table.insert(out, other)
			table.remove(queue, table.find(queue, other))
			share += 1 / math.max(Bag.most(other.item :: number), 1)
		end
	end
	return out
end

local function stow_move(partner: string, item: Loot)
	if not is_low(partner, item) then
		hand = { ped = partner, at = nil, age = 0.0 }
	end
end

-- What the game wants to strike something: who, and what. Left to itself the game has them kick, which cannot reach a
-- wall case. These are the two gestures you make, with or without a gun in hand, struck from where they stand.
local function blow(partner: string, glass: string, at: Point): buffer
	local p = position(partner)
	local b = buffer.create(0x80)
	buffer.writestring(b, 0, partner)
	buffer.writestring(b, 0x10, glass)
	buffer.writeu8(b, 0x21, 1) -- no walking up to it: a cabinet under the case would stop them
	buffer.writeu32(b, 0x24, if p ~= nil and at.z > p.z + 0.25 then 0x950B9B12 else 0xCEFD78A3)
	return b
end

local PICKING = 330 -- the game's task while the hand takes the thing
local function own_gesture(partner: string, item: Loot): boolean
	local h = object_of(item)
	if h == nil then
		return false
	end
	local b = buffer.create(0x60)
	buffer.writei32(b, 0x04, 2)     -- pick up
	buffer.writestring(b, 0x10, h)
	buffer.writei32(b, 0x34, 2)     -- the target is an object
	return call("TASK::_TASK_ENTITY_INTERACTION", "h,buf->b", partner, b) == true
end

-- The amount in a bundle goes to your wallet, once.
do
	local found, add = pcall(require, "partner_cash")
	if found then
		add(Walk, mem, u32_at, u64_at, image_base, log)
	else
		log("loot: partner_cash.luau is missing")
	end
end

function Walk.pay(j: any, item: Loot)
	local now = wallet(0)
	-- Fixed by the game, else drawn as the game does, else nothing: never a sum of ours.
	local amount = math.min(j.cash or j.drawn or 0, Walk.purse())
	if j.cash == nil then
		log(string.format("loot: %s: %s", item.model, if j.drawn ~= nil then "$" .. j.drawn .. " by the game's table"
			else "amount not told by the game, nothing paid"))
	end
	log(string.format("loot: cash, %s", if j.cash ~= nil then "$" .. j.cash .. " in it" else "amount not told by the game"))
	if now ~= nil and now > j.cash_before then
		amount = now - j.cash_before -- the game paid already
	elseif wallet(amount) == nil then
		amount = 0
	end
	j.took += amount
	j.paid = j.paid or {}
	table.insert(j.paid, item.at)
	if amount > 0 then
		gain("$", 1, amount)
	end
end

function Walk.reach_for(j: any, item: Loot): boolean
	j.held_h = object_of(item)
	local told = if j.held_h ~= nil then call("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", j.held_h) else nil
	j.cash = if type(told) == "number" and told > 0 then told else nil
	if told == -1 and (item :: any).sum == nil then
		(item :: any).sum = Walk.draw ~= nil and Walk.draw(item) or 0 -- once, before the hand takes it away
	end
	j.drawn = if told == -1 and (item :: any).sum > 0 then (item :: any).sum else nil
	j.cash_before, j.picked, j.mine = wallet(0) or 0, nil, false
	Walk.hold(j.partner, 4.0)
	j.own = own_gesture(j.partner, item)
	return j.own
end

-- Another bundle within the same reach: from what was seen, or else asked of the game.
function Walk.next_bundle(j: any, item: Loot, level: boolean?): Loot?
	if Walk.purse() <= 0 then
		return nil
	end
	local queue = j.queue
	for i = #queue, 1, -1 do
		local other = queue[i]
		if item_of(other) == LOOT_CASH and distance(other.at, item.at) < 0.6 and same_object(j.scan.pool, other)
			and not (level and math.abs(other.at.z - item.at.z) > 0.15) then
			local h = object_of(other)
			if h ~= nil and h ~= j.held_h and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true
				and not shut_in(j.partner, other) then
				table.remove(queue, i)
				return other
			end
		end
	end
	for _, off in { { 0, 0 }, { 0.12, 0 }, { -0.12, 0 }, { 0, 0.12 }, { 0, -0.12 } } do
		for _, model in Walk.bundles do
			local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", item.at.x + off[1], item.at.y + off[2],
				item.at.z, 0.5, "0x" .. model, false, false, false)
			if type(h) == "string" and vise.native.handle_valid(h) and h ~= j.held_h and not looted[h]
				and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
				local where = position(h)
				local other: Loot = { slot = 0, flags = 0, index = 0, at = where or item.at, model = model, d = 0, h = h,
					item = nil } :: any
				if where ~= nil and item_of(other) == LOOT_CASH and not (level and math.abs(where.z - item.at.z) > 0.15)
					and not shut_in(j.partner, other) then
					if j.scan.seen ~= nil then
						j.scan.seen[h] = true
					end
					return other
				end
			end
		end
	end
	return nil
end

-- A machine that counts money holds a few bundles, and your own hand takes them all at once.
function Walk.same_pile(j: any, item: Loot)
	for n = 0, 7 do
		local model = if n < 4 then "835467D409DEC45F" else "A696888355E27D7A"
		local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", item.at.x, item.at.y, item.at.z, 0.35,
			"0x" .. model, false, false, false)
		if type(h) ~= "string" or not valid(h) or looted[h] or h == j.held_h
			or call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) == true then
			continue
		end
		local told, where = call("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", h), position(h)
		if type(told) ~= "number" or told <= 0 or j.cash == nil or where == nil
			or not put_away({ slot = 0, flags = 0, index = 0, at = where, model = model, d = 0, h = h } :: any) then
			continue
		end
		call("ENTITY::_SET_ENTITY_FULLY_LOOTED", "h,b->", h, true)
		looted[h] = true
		j.cash += told
		log(string.format("loot: $%d of the same pile", told))
	end
end

-- While the hand holds a bundle. True when this bundle is dealt with, or still on its way.
function Walk.fistful(j: any, item: Loot)
	local sum = j.cash or j.drawn
	for _ = 2, Walk.handful(j, item) do
		if sum == nil or sum >= Walk.purse() then
			return
		end
		local other: any = Walk.next_bundle(j, item, true)
		local h = if other ~= nil then object_of(other) else nil
		if h == nil then
			return
		end
		local told = call("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", h)
		if told == -1 then
			told = other.sum or Walk.draw ~= nil and Walk.draw(other) or 0
		end
		if type(told) ~= "number" or told <= 0 or not put_away(other) then
			table.insert(j.queue, other) -- left for a gesture of its own
			return
		end
		call("ENTITY::_SET_ENTITY_FULLY_LOOTED", "h,b->", h, true)
		looted[h] = true
		mark_looted(other)
		sum += told
		j.cash = sum
		log(string.format("loot: $%d in the same hand", told))
	end
end

function Walk.chain(j: any, item: Loot): boolean
	if item_of(item) ~= LOOT_CASH or j.held_h == nil or j.picked == nil then
		return false
	end
	local h = j.held_h
	local gone = call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) ~= true
	if not gone and call("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) ~= true then
		return j.age - j.picked < 1.8 -- past that, the older way
	end
	if gone then
		log("loot: the gesture itself took " .. item.model)
	end
	mark_looted(item)
	looted[h] = true
	j.gestures = (j.gestures or 0) + 1
	Walk.same_pile(j, item)
	Walk.fistful(j, item)
	Walk.pay(j, item)
	j.spots = j.spots or {}
	table.insert(j.spots, item.at)
	local other = Walk.next_bundle(j, item)
	if other ~= nil and Walk.reach_for(j, other) then
		j.loot, j.age = other, 0.0
		j.chained = (j.chained or 0) + 1
	else
		if other ~= nil then
			table.insert(j.queue, other)
		end
		j.own, j.stage, j.age = false, "pocket", 0.0 -- let the hand reach the pocket
	end
	return true
end

local function grab_move(partner: string, item: Loot)
	free_hand(partner)
	if is_low(partner, item) then
		call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", partner, BROWSE_LOW, 4000, true, 0, -1.0,
			false)
	else
		hand = { ped = partner, at = item.at, age = 0.0 }
	end
end

-- A blow of yours brings the whole pane down. The game's call only opens a hole, so it is given for every jewel under that pane.
function Walk.shatter(j: any, item: any)
	local p, n = position(j.partner), 0
	if p == nil or item.glass == nil then
		return
	end
	for _, list in { j.queue, j.later or {}, j.across or {} } do
		for _, other in list do
			if n < 24 and other.what == "jewels" and math.abs(other.at.z - item.at.z) < 0.4
				and (other.at.x - item.at.x) ^ 2 + (other.at.y - item.at.y) ^ 2 < 2.0 ^ 2 then
				local top = above(other.at)
				local hit, glass = meets({ x = top.x, y = top.y, z = top.z + 0.5 }, top, GLASS, j.partner)
				if hit ~= nil and glass == item.glass then
					local d = math.max(distance(p, hit), 0.1)
					call("PHYSICS::BREAK_ENTITY_GLASS", "h,v3,f32,v3,u64,i32,b->", glass, hit.x, hit.y, hit.z, 0.5,
						(hit.x - p.x) / d, (hit.y - p.y) / d, (hit.z - p.z) / d, 0, 0, true)
					table.insert(Walk.broken, hit)
					n += 1
				end
			end
		end
	end
	if n > 0 then
		log(string.format("loot: the same pane broken over %d more", n))
	end
end

-- Once a floor is done: the way to what lies on another one, stairs included, without opening anything.
function Walk.climb(j: any, me: string): string
	local c, scan = j.climb, j.scan
	if c.to == nil then
		if c.open == nil then
			local floor = meets(scan.me, { x = scan.me.x, y = scan.me.y, z = scan.me.z - 1.6 }, SOLID, me)
			c.open, c.next, c.been = { { 0, 0, if floor ~= nil then floor.z else scan.me.z - 1.0, 0 } }, 1, {}
		end
		started = vise.time.clock()
		local rays = 0
		while c.to == nil and c.open[c.next] ~= nil and rays < 160 and (rays == 0 or in_time()) do
			local cell = c.open[c.next]
			c.next += 1
			rays += 1
			local cx, cy = scan.me.x + cell[1] * 0.4, scan.me.y + cell[2] * 0.4
			for _, at in c.left do -- the first one found is the fewest steps away
				if c.to == nil and math.abs(cell[3] + 1.2 - at.z) < 0.9 and (cx - at.x) ^ 2 + (cy - at.y) ^ 2 < 1.5 ^ 2 then
					c.to, c.steps = { x = cx, y = cy, z = cell[3] + 1.0 }, cell[4]
				end
			end
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local i, k = cell[1] + d[1], cell[2] + d[2]
				local key, z = i .. ":" .. k .. ":", math.floor(cell[3] + 0.5)
				if (i * i + k * k) * 0.16 < scan.reach ^ 2 and not (c.been[key .. z] or c.been[key .. z + 1]
					or c.been[key .. z - 1]) then
					local x, y = scan.me.x + i * 0.4, scan.me.y + k * 0.4
					rays += 2
					if meets({ x = cx, y = cy, z = cell[3] + 1.1 }, { x = x, y = y, z = cell[3] + 1.1 }, 81, me) == nil then
						local floor = meets({ x = x, y = y, z = cell[3] + 0.9 }, { x = x, y = y, z = cell[3] - 0.55 }, SOLID, me)
						if floor ~= nil and math.abs(floor.z - cell[3]) <= 0.5 and Walk.indoors(scan, x, y, floor.z + 1.0) then
							c.been[key .. math.floor(floor.z + 0.5)] = true
							table.insert(c.open, { i, k, floor.z, cell[4] + 1 })
						end
					end
				end
			end
		end
		if c.to == nil then
			return if c.open[c.next] ~= nil then "wait" else "none"
		end
		log(string.format("loot: %d things on another floor, %d steps away", #c.left, c.steps))
		j.age, c.at, c.age = 0.0, nil, 0.0
		call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
		Walk.walk_to(j, c.to)
		return "wait"
	end
	local p = position(j.partner)
	if p == nil or j.age > 45.0 then
		return "none"
	elseif math.abs(p.z - c.to.z) < 0.7 and (p.x - c.to.x) ^ 2 + (p.y - c.to.y) ^ 2 < 1.5 ^ 2 then
		return "there"
	end
	if c.at == nil or distance(p, c.at) > 0.5 then
		c.at, c.age = p, j.age
	elseif j.age - c.age > 9.0 then
		return "none"
	end
	if j.since >= 4.0 then
		Walk.walk_to(j, c.to)
	end
	return "wait"
end

function Walk.next_floor(j: any): boolean
	j.storeys = j.storeys or {}
	table.insert(j.storeys, j.scan.me.z)
	local left = {}
	for _, at in j.scan.upper or {} do
		local new = true
		for _, z in j.storeys do
			new = new and math.abs(at.z - z) > 1.6
		end
		if new then
			table.insert(left, at)
		end
	end
	if j.scan.outdoors or j.full or #left == 0 or #j.storeys > 3 then
		return false
	end
	j.climb, j.stage, j.age = { left = left }, "climb", 0.0
	return true
end

local function step_loot(j: Job, me: string)
	Talk.home.bags(j, me, Bag.rows, call, log)
	Talk.home.map(j.scan, j.partner, j.queue, meets)
	if car_of(j.partner) ~= nil then
		finish(nil, false)
		return
	end
	if j.stage == "out" then
		if Talk.home.out(j, call) then
			j.stage, j.age, j.from, j.moved = "fetch", 0.0, position(j.partner), false
			j.closest, j.closer = math.huge, 0.0;
			(j :: any).mark = nil
			give(j, me)
		end
		return
	end
	if j.stage == "pass" then
		local how = Talk.home.pass(j, me, call, Bag.rows, log, function()
			Bag.take(j, me)
		end)
		if how == "stuck" then
			j.full = true
			next_loot(j, me)
		end
		if how ~= "free" then
			return
		end
	end
	if j.stage == "bag" then
		local state = Bag.take(j, me)
		if state == "wait" then
			return
		end
		log("bag: " .. state .. " (" .. j.bag.stage .. ")")
		Bag.drop(j)
		if state ~= "done" and Talk.home.retake(j, me, call, log) then
			return
		end
		local held = Talk.home.held(j)
		if state == "done" and held ~= nil then
			stow(j, me, held)
		elseif state == "done" then
			next_loot(j, me)
		else
			finish("failed", true)
		end
		return
	end
	if j.stage == "next" then
		next_loot(j, me)
		return
	end
	if j.stage == "climb" then
		local state = Walk.climb(j, me)
		if state == "wait" then
			return
		end
		local scan = if state == "there" then new_scan(j.partner) else nil
		if scan == nil or scan.outdoors then
			log("loot: no open way to what lies on another floor")
			j.scan.upper = nil
			j.stage, j.age = "next", 0.0
			return
		end
		log(string.format("loot: on another floor after %.0f s", j.age))
		j.scan, j.queue, j.last, j.spots, j.again = scan, {}, nil, nil, 0
		j.stage, j.age, j.held = "scan", 0.0, 0.0
		Walk.hold(j.partner, 8.0)
		return
	end
	if j.stage == "till" or j.stage == "drawer" then
		if Walk.till_step(j) then
			next_loot(j, me)
		end
		return
	end
	local item = j.loot :: Loot
	if j.stage == "hop" then
		if Walk.hopping(j) then
			j.stage, j.age, j.from, j.moved = "fetch", 0.0, position(j.partner), false
			j.closest, j.closer = math.huge, 0.0
			give(j, me)
		end
		return
	end
	if (j.stage == "fetch" or j.stage == "turn" and j.age >= 0.3 or j.stage == "grab" and not j.own and not j.mine
		and j.age >= CONFIG.grab_s) and Walk.yours(item) then
		log("loot: you took it first (" .. j.stage .. ")")
		next_loot(j, me)
		return
	end
	if j.stage == "fetch" then
		local at = position(j.partner)
		if not same_object(j.scan.pool, item) then
			next_loot(j, me) -- you took it first
			return
		end
		local d = if at ~= nil then distance(at, item.at) else math.huge
		if at ~= nil and j.from ~= nil and distance(at, j.from) > 0.6 then
			j.moved = true
		end
		local mark = (j :: any).mark
		if at ~= nil and (mark == nil or mark.item ~= item or distance(at, mark.at) > 0.5) then
			mark = { item = item, at = at, age = j.age };
			(j :: any).mark = mark
		end
		local stuck = if j.moved then j.age >= CONFIG.stuck_s and (mark == nil or j.age - mark.age >= 2.5 or j.age >= 30.0)
			else j.age >= CONFIG.still_s
		if at ~= nil and not stuck and Walk.paces(j, item, at) then
			stuck, (item :: any).loose = true, true
		end
		if item.stand ~= nil and not (item :: any).loose and at ~= nil and (stuck or not j.moved and j.age >= 1.5)
			and d > 1.2 then
			log(string.format("loot: no way to %.1f %.1f, the game chooses", item.stand.x, item.stand.y))
			table.insert(Walk.noway, item.stand);
			(item :: any).loose, item.stand = true, nil
			j.from, j.moved, j.age, j.closest, j.closer = at, false, math.min(j.age, 1.5), math.huge, 0.0;
			(j :: any).mark = nil
			give(j, me)
			return
		end
		local near = d <= CONFIG.grab_m
		if near and at ~= nil and not stuck then
			local flat = math.sqrt((at.x - item.at.x) ^ 2 + (at.y - item.at.y) ^ 2)
			local left = if item.stand ~= nil then math.sqrt((at.x - item.stand.x) ^ 2 + (at.y - item.stand.y) ^ 2) else flat
			near = item.stand ~= nil and left < 0.35
				or flat <= 1.0 and (item.stand == nil or meets({ x = at.x, y = at.y, z = at.z + 0.65 }, above(item.at), SOLID,
					j.partner) == nil)
			if left < j.closest - 0.08 then
				j.closest, j.closer = left, j.age
			elseif not near and j.age - j.closer >= 0.6 then
				near = true
				j.settled = (j.settled or 0) + 1
			end
		end
		if near or (stuck and d <= CONFIG.counter_m) then
			log(string.format("loot: there in %.1f s, %.1f m from the start", j.age, if at ~= nil
				and j.from ~= nil then distance(at, j.from) else -1))
			Walk.hold(j.partner, 4.0)
			j.stage, j.age = "turn", 0.3 -- the gesture turns them by itself
			j.cash_before = wallet(0) or 0
		elseif stuck and not j.moved and Talk.home.loose(j, item, me, call, log) then
			return
		elseif stuck then
			log(string.format("loot: %s not reached, %.0f m away, %s", item.model, d, if j.moved then "blocked"
				else "your partner did not move"))
			if not Walk.once_more(j, item, j.moved) then
				Walk.miss(item)
			end
			next_loot(j, me)
		elseif j.since >= CONFIG.loot_reissue_s then
			if not j.moved then
				call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
			end
			give(j, me)
		end
	elseif j.stage == "turn" and j.age >= 0.3 then
		local at, glass = pane(j.partner, item)
		if at ~= nil and glass ~= nil and not is_model(glass, item.model) and (item.panes or 0) < CONFIG.panes then
			if not item.struck and not Walk.stubborn[call("ENTITY::GET_ENTITY_MODEL", "h->u64", glass) or ""]
				and call("TASK::TASK_MELEE", "buf->i32", blow(j.partner, glass, item.at)) ~= nil then
				free_hand(j.partner)
				item.struck, (item :: any).glass = true, glass -- the game walks them up to it and strikes
				local p = position(j.partner)
				log(string.format("loot: strikes from %.1f m of the glass, looking %.1f away, %.1f m of the jewel",
					if p ~= nil then math.sqrt((p.x - at.x) ^ 2 + (p.y - at.y) ^ 2) else -1,
					if p ~= nil then Walk.off(j.partner, p, at) else -1,
					if p ~= nil then math.sqrt((p.x - item.at.x) ^ 2 + (p.y - item.at.y) ^ 2) else -1))
				j.stage, j.age, j.swing = "strike", 0.0, nil;
				(j :: any).blow_at, (j :: any).blow_again, (j :: any).still = p, false, 0.0
				return
			end
			item.panes = (item.panes or 0) + 1
			j.smashed += 1
			table.insert(Walk.broken, at);
			(item :: any).glass = glass
			item.case = call("ENTITY::GET_ENTITY_MODEL", "h->u64", glass)
			local p = position(j.partner) or at
			local d = math.max(distance(p, at), 0.1)
			call("PHYSICS::BREAK_ENTITY_GLASS", "h,v3,f32,v3,u64,i32,b->", glass, at.x, at.y, at.z, 0.5,
				(at.x - p.x) / d, (at.y - p.y) / d, (at.z - p.z) / d, 0, 0, true)
			j.age = 0.0 -- and look again
		elseif at ~= nil and glass ~= nil and not is_model(glass, item.model) or not in_reach(j.partner, item) then
			j.locked += 1
			local p, near = position(j.partner), {}
			for _, c in cases do
				table.insert(near, string.format("%.1f", math.sqrt((c.x - item.at.x) ^ 2 + (c.y - item.at.y) ^ 2)))
			end
			if p ~= nil then
				local wall, what = meets({ x = p.x, y = p.y, z = p.z + 0.65 }, above(item.at), SOLID, j.partner)
				log(string.format("loot: your partner %.2f %.2f %.2f, meant to stand %s, stopped by %s %.2f m before it, cases at %s",
					p.x, p.y, p.z, if item.stand ~= nil then string.format("%.2f %.2f", item.stand.x, item.stand.y)
						else "anywhere",
					if what ~= nil then string.sub(tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", what)), 3, 8)
						else "a wall",
					if wall ~= nil then distance(wall, item.at) else -1, table.concat(near, " ")))
			end
			log(string.format("loot: %s is behind something closed, at %.1f %.1f %.1f, %s", item.model, item.at.x, item.at.y,
				item.at.z, if at ~= nil then "glass" else "solid"))
			next_loot(j, me)
		else
			free_hand(j.partner)
			j.picked = nil
			local p = position(j.partner)
			if p ~= nil then
				log(string.format("loot: reaches from %.1f m", math.sqrt((p.x - item.at.x) ^ 2 + (p.y - item.at.y) ^ 2)))
			end
			local told = call("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", object_of(item) or string.rep("\0", 16))
			j.cash = if type(told) == "number" and told > 0 then told else nil
			j.mine = false
			Walk.reach_for(j, item)
			if not j.own then
				grab_move(j.partner, item)
			end
			j.stage, j.age = "grab", 0.0
		end
	elseif j.stage == "strike" then
		local swinging = call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", j.partner, BLOW) == true
		if swinging and j.swing == nil then
			j.swing = j.age
		end
		local here = position(j.partner)
		if here ~= nil and (j.blow_at == nil or distance(here, j.blow_at) > 0.15) then
			j.blow_at, j.still = here, j.age -- still on their way to it
		end
		local idle = j.age - math.min(j.still or 0.0, j.age)
		if j.swing == nil and not j.blow_again and idle >= 0.5 then
			j.still = j.age
			local p = here
			j.blow_again = true
			if p ~= nil and j.blow_at ~= nil and distance(p, j.blow_at) < 0.2 then -- not even on their way to it
				call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
				call("TASK::TASK_MELEE", "buf->i32", blow(j.partner, item.glass, item.at))
				log("loot: the blow is given again")
			end
		end
		-- The blow lands about a third of a second in; without one, the glass is broken all the same.
		if j.swing ~= nil and j.age - j.swing >= 0.35 or (j.swing == nil and (j.age >= 2.2 or j.blow_again and j.age - (j.still
			or 0.0) >= 0.55)) then
			log(string.format("loot: %s the glass after %.1f s", if j.swing ~= nil then "struck" else "no blow at", j.age))
			local wall, me = if j.swing == nil and item.glass ~= nil then position(item.glass) else nil, position(j.partner)
			-- the game cannot strike some wall cases: no more waiting at that kind
			if wall ~= nil and me ~= nil and wall.z > me.z + 0.5 then
				Walk.stubborn[call("ENTITY::GET_ENTITY_MODEL", "h->u64", item.glass) or ""] = true
				log("loot: this kind of wall case is broken without a blow from now on")
			end
			Walk.shatter(j, item)
			local p = position(j.partner)
			if p ~= nil and not item.returned and (p.x - item.at.x) ^ 2 + (p.y - item.at.y) ^ 2 > 1.7 ^ 2 then
				item.returned = true -- the blow took them away from it
				j.from, j.moved, j.closest, j.closer = p, false, math.huge, 0.0;
				j.mark, j.stage, j.age = nil, "fetch", 0.0
				call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
				give(j, me)
				return
			end
			-- the blow goes to its end; the hand then turns them by itself
			j.stage, j.age = "turn", if j.swing ~= nil then 0.05 else 0.3
		end
	elseif j.stage == "grab" and j.own then
		if j.picked == nil and call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", j.partner, PICKING) == true then
			j.picked = j.age
		end
		if Walk.chain(j, item) then
			return
		end
		if j.picked ~= nil and j.age - j.picked >= 0.4 then
			j.own, j.mine, j.age = false, true, CONFIG.grab_s
			j.gestures = (j.gestures or 0) + 1
		elseif j.picked == nil and j.age >= 2.5 then
			j.own, j.age = false, 0.0 -- the game did not start: the simple gesture instead
			j.plain = (j.plain or 0) + 1
			call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", j.partner, item.at.x, item.at.y, item.at.z, 1500)
			grab_move(j.partner, item)
		end
	elseif j.stage == "pocket" then
		if j.age >= 0.45 then
			next_loot(j, me)
		end
	elseif j.stage == "grab" and j.age >= CONFIG.grab_s then
		mark_looted(item)
		local here = same_object(j.scan.pool, item)
		if item.what ~= "jewels" then
			j.spots = j.spots or {}
			table.insert(j.spots, item.at)
		end
		if not here and not j.mine then
			log("loot: someone else took " .. item.model)
			next_loot(j, me)
			return
		end
		item_of(item)
		Walk.refresh(item)
		local cash = call("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", object_of(item) or string.rep("\0", 16))
		j.cash = if type(cash) == "number" and cash > 0 then cash else j.cash
		j.along = {}
		j.away = not here or empty(item)
		if not here then
			log("loot: the gesture itself took " .. item.model)
			if object_of(item) ~= nil then
				remove_pickup(item, "OBJECT::DELETE_OBJECT")
			end
		elseif j.away then
			for _, other in along_with(j, item) do
				if empty(other) then
					mark_looted(other)
					table.insert(j.along, other)
				else
					table.insert(j.queue, other) -- on its own, later
				end
			end
		else
			j.away = put_away(item)
		end
		if NAMES[item.item or 0] == "n_cash" and (j.away or not here) then
			Walk.heap(j, item)
			for _, other in along_with(j, item) do
				if put_away(other) then
					mark_looted(other)
					table.insert(j.along, other)
				else
					table.insert(j.queue, other)
				end
			end
		end
		if not j.away then
			remove_pickup(item, "OBJECT::DELETE_OBJECT")
		end
		if j.picked == nil then
			stow_move(j.partner, item)
		end
		j.stage, j.age = "check", 0.0
	elseif j.stage == "check" and j.age >= (if j.away then 0.2 else 0.4) then
		if not j.away and same_object(j.scan.pool, item) then
			if not j.asked then
				j.asked, j.age = true, 0.0
				remove_pickup(item, "ENTITY::DELETE_ENTITY")
				return
			end
			log("loot: the game kept " .. item.model .. ", not taken") -- you can still take it yourself
		elseif item_of(item) == LOOT_CASH then
			Walk.pay(j, item)
		else
			stow(j, me, item_of(item))
			return
		end
		next_loot(j, me)
	elseif j.stage == "stowed" and j.age >= 0.1 then
		local more, value, missing, told = 0, 0, false, {}
		for _, k in j.kinds do
			local came = math.max(Bag.count(k.item) - k.had, 0)
			missing = missing or came < k.n
			more += came
			local each = Gain.worth(k.item) or 0
			value += each * came
			table.insert(told, string.format("%d of %08X at $%d", came, k.item, each))
		end
		if missing and j.age < 2.0 then
			return
		end
		if more > 0 then
			j.pieces += more
			j.value = (j.value or 0) + value
			Talk.took(NAMES[item.item :: number])
			gain(NAMES[item.item :: number] or "n_loot", more, if value > 0 then value else nil)
		end
		if more == 0 then
			log(string.format("loot: %08X did not reach the bag", item.item :: number))
		elseif missing or #j.kinds > 1 then
			log("loot: " .. (if missing then "not all reached the bag: " else "in one go: ") .. table.concat(told, ", "))
		end
		next_loot(j, me)
	end
end

-- True while a fight keeps your partner from the loot. A gesture under way is let through: it lasts a second or two.
Walk.guard = { near_m = 40.0, close_m = 12.0, hidden_m = 6.0, calm_s = 4.0, far_s = 8.0, hidden_s = 20.0, left_m = 45.0,
	longest_s = 180.0 }
Walk.breaks = { scan = true, next = true, fetch = true, turn = true, strike = true, till = true, climb = true }
function Walk.enemies(ped: string, at: Point, reach: number): number
	local n = call("PED::COUNT_PEDS_IN_COMBAT_WITH_TARGET_WITHIN_RADIUS", "h,v3,f32,i32->i32", ped, at.x, at.y, at.z, reach, 0)
	return if type(n) == "number" then n else 0
end

-- True when one of you has lost health since the last look.
function Walk.hurt(j: any, me: string): boolean
	local hit = false
	j.health = j.health or {}
	for name, ped in { me = me, partner = j.partner } do
		local n = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
		if type(n) == "number" then
			hit = hit or n < (j.health[name] or n)
			j.health[name] = n
		end
	end
	return hit
end

function Walk.fight(j: any, me: string, dt: number): boolean
	local d = j.danger
	if d == nil and not Walk.breaks[j.stage] then
		return false
	end
	j.look = (j.look or 0.5) + dt
	if j.look >= 0.5 then
		j.look = 0.0
		local a, b = position(me), position(j.partner)
		local police = tonumber(call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)) or 0 -- they do not stop a robbery
		local G = Walk.guard
		local fair = police == 0 and a ~= nil and b ~= nil and valid(j.partner)
		local all = if fair then Walk.enemies(me, a, G.near_m) + Walk.enemies(j.partner, b, G.near_m) else 0
		local reach = if j.braved or d ~= nil and d.unhurt >= G.hidden_s then G.hidden_m else G.close_m
		local close = if all > 0 then Walk.enemies(me, a, reach) + Walk.enemies(j.partner, b, reach) else 0
		local hit = Walk.hurt(j, me) and all > 0
		-- Some enemies hide and never come: once the fight has cooled down, only a close one or a wound counts.
		local n = if j.braved and close == 0 and not hit then 0 else all
		if d ~= nil then
			d.unhurt = if hit then 0.0 else d.unhurt + 0.5 -- one who hides behind a wall may stay there for ever
			d.far = if close > 0 or hit then 0.0 else d.far + 0.5
			if all > 0 and d.far >= G.far_s then
				log(string.format("loot: %d enemies left, none near: the loot goes on", all))
				j.braved, n, d.calm = true, 0, G.calm_s
			end
		end
		if n > 0 and d == nil then
			d = { age = 0.0, calm = 0.0, far = 0.0, unhurt = 0.0 }
			j.danger = d
			log(string.format("loot: %d enemies in a fight, the loot waits (%s)", n, j.stage))
			if j.loot ~= nil and (j.stage == "fetch" or j.stage == "turn" or j.stage == "strike") then
				table.insert(j.queue, j.loot)
				j.loot, j.stage = nil, "next"
			end
			hand = nil
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
			set_deaf(nil)
		elseif n > 0 then
			d.calm = 0.0
		end
	end
	if d == nil then
		return false
	end
	d.age += dt
	d.calm += dt
	local p = position(me)
	if d.age > Walk.guard.longest_s or p == nil or distance(p, j.scan.me) > Walk.guard.left_m then
		log("loot: given up, the fight went on or you left")
		say(if d.age > Walk.guard.longest_s then "loot_fight" else "loot_left")
		finish(nil, false)
		return true
	elseif d.calm < Walk.guard.calm_s then
		return true
	end
	log(string.format("loot: calm again after %.0f s", d.age))
	j.danger = nil
	set_deaf(j.partner)
	Walk.unpost(j.partner)
	call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
	j.age, j.held, j.since = 0.0, 5.0, 100.0 -- the walk is given again
	if j.stage == "till" then
		Walk.walk_to(j, j.till.stand)
	elseif j.stage == "climb" and j.climb ~= nil then
		j.climb.at = nil
	end
	return false
end

local LOOT_STAGES: { [string]: boolean } = { out = true, pass = true, climb = true, hop = true, pocket = true, till = true,
	drawer = true, next = true, bag = true, fetch = true, turn = true, strike = true, grab = true, check = true, stowed = true }

local function step(dt: number)
	Bring.note(dt)
	local j = job
	if j == nil then
		return
	end
	j.age += dt
	j.since += dt
	if j.order == "loot" then
		j.spent = j.spent or {}
		j.spent[j.stage] = (j.spent[j.stage] or 0) + dt
	end
	local me = player()
	if me == nil or partner_ped() ~= j.partner then
		log("no longer the same partner")
		if j.steal ~= nil and Steal.sale ~= nil then
			Steal.sale.away(j)
		end
		finish(nil, false)
		return
	end
	if in_story() then
		log("a mission or cutscene is on")
		finish("busy", false) -- the story decides what your partner does now
		return
	end

	if j.order == "loot" and Walk.fight(j, me, dt) then
		return
	end
	if (j.order == "loot" or j.order == "boot") and Walk.unpost(j.partner) then
		j.posts = (j.posts or 0) + 1 -- the game gives the post back, and they would aim at nothing
		if j.posts <= 3 then
			log("their post came back, lifted again")
		end
	end
	if j.order == "loot" and (j.stage == "scan" or j.stage == "next" or j.stage == "fetch") then
		free_hand(j.partner)
		if j.stage == "scan" then
			Talk.home.left(j, me, call, log)
			j.held = (j.held or 0.0) + dt
			if j.held >= 5.0 then
				j.held = 0.0
				Walk.hold(j.partner, 8.0)
			end
		end
	end
	if LOOT_STAGES[j.stage] then
		step_loot(j, me)
	elseif j.steal ~= nil then
		local on, key, clear = Steal.step(j, me, dt)
		if not on then
			finish(key, clear == true)
		end
	elseif j.bring ~= nil then
		local on, key, clear = Bring.step(j, me, dt)
		if not on then
			finish(key, clear == true)
		end
	elseif j.boot ~= nil then
		local on, key = Boot.step(j, me, dt)
		if not on then
			Talk.home.stowed(j)
			Boot.cancel(j)
			if key ~= nil then
				tell("boot", key)
			end
			set_deaf(nil)
			j.order, j.stage, j.age = "back", "return", 0.0
			call("TASK::CLEAR_PED_TASKS", "h,b,b->", j.partner, false, false)
			give(j, me)
		end
	elseif j.stage == "enter" then
		local car = j.car :: string
		if drives(j.partner, car) and (j.order ~= "haul" or Boot.at_wheel(j.partner, car)) then
			if j.order == "haul" then
				j.stage, j.age = "ask", 0.0
				Walk.hold(j.partner, 12.0) -- without a task they get out before the trip is asked for
			elseif j.order == "sell" then
				finish("ready_sell", false)
			elseif j.order == "drive" then
				finish("done", false)
			elseif j.lead == nil then
				j.stage = "wait"
			else
				j.stage = "convoy"
				give(j, me)
				say("following")
			end
		elseif not alive(car) or not wheel_free(car) and car_of(j.partner) ~= car and j.since > 5.0 then
			finish("failed", true)
		elseif j.age > CONFIG.enter_timeout_s then
			finish("failed", true)
		elseif j.since >= CONFIG.enter_reissue_s then
			give(j, me)
		end
	elseif j.stage == "convoy" or j.stage == "wait" then
		if not alive(j.car) or car_of(j.partner) ~= j.car then
			finish(nil, false) -- you or the game gave another order
			return
		end
		local mine = car_of(me)
		if mine ~= nil and mine ~= j.car and mine ~= j.lead then
			j.lead, j.stage = mine, "convoy"
			give(j, me)
		end
	elseif j.stage == "attack" then
		if not alive(j.target) or call("PED::WAS_PED_KNOCKED_OUT", "h->b", j.target) == true then
			finish("done", true)
		elseif j.age > CONFIG.kill_timeout_s then
			finish("failed", true)
		elseif j.weapon ~= nil and j.since >= 1.0 then
			j.since = 0.0
			if weapon_of(j.partner) ~= j.weapon then -- keeps what was in hand
				call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", j.partner, j.weapon, true, 0, false, false, 0)
			end
		end
	elseif j.stage == "return" then
		if Talk.home.gone(me, j.partner) then -- the game has taken them away: nothing left to wait for
			finish(nil, false)
		elseif apart(me, j.partner) <= 4.0 and not Talk.home.seated(me, j.partner) then
			Talk.over("back", nil, true)
			finish(nil, true)
		elseif j.age > CONFIG.walk_timeout_s then
			finish(nil, true)
		elseif j.since >= CONFIG.reissue_s and not Talk.home.on() then
			give(j, me)
		end
	end
end

-- Menus and events ----------------------------------------------------------------------

local pending: string? = nil      -- an order from the menu page or another mod
local list_target: string? = nil  -- what you aimed at when the wheel opened

vise.events.on("better_partner:order", function(payload: any)
	if type(payload) == "table" and table.find(ORDERS, payload.order) ~= nil then
		pending = payload.order
	end
end)

local Switch: any = { on = true, want = true, left = 0.0, look = 0.0 }
local bridge = MenuBridge.new()
local page = bridge:add_menu("better_partner", "Better Partner", "In game: hold D-pad right for the wheel.")
for _, order in ORDERS do
	page:add_action(order, TEXT.en[order], "Give this order now.", function()
		pending = order
	end)
end
page:add_toggle("on", "Better Partner on", "Off: the game's own partner menu, nothing else.", true, function(on: boolean)
	Switch.want = on
end)
local SETTING_OPTIONS = {
	{ "prompts", "All mod prompts", "Off: hide mod notices, sale notifications and status titles." },
	{ "loot_notice", "Loot display notices", "Show a notice when a jewelry stand is emptied." },
	{ "loot_diagnostic", "Loot display diagnostics", "Log stock cleanup and optional native availability." },
	{ "sale_notice", "Sale notifications", "Show the partner's sale notification." },
	{ "wheel_hint", "Wheel reply hint", "Mention Meet up on the wheel when chat replies are unavailable." },
	{ "sale_contact", "Better Partner SMS contact", "Opt in to a separate sale-reply contact on stock VISE." },
	{ "picker_prompts", "Car picker prompts", "Hide car picker instructions without disabling selection or highlighting." },
	{ "vise_ini_notice", "VISE restart notice", "Show a VISE popup when the adapter changes vise.ini." },
}
for _, option in SETTING_OPTIONS do
	page:add_toggle(option[1], option[2], option[3], Settings.get(option[1]), function(on: boolean)
		if not Settings.set(option[1], on) then
			log("setting could not be saved: " .. option[1])
			page:set_toggle(option[1], Settings.get(option[1]))
		elseif (option[1] == "sale_contact" or option[1] == "prompts") and not on and Steal.sale ~= nil then
			Steal.sale.close()
		end
	end)
end
page:add_action("preview_vise_notice", "Preview restart notice",
	"Show the VISE restart notice without changing vise.ini. Requires All mod prompts and VISE restart notice.", function()
	RestartNotice.preview()
end)
local DEBUG_LABELS = { off = "Off", errors = "Errors", verbose = "Verbose" }
local function debug_label(): string
	return "Debug: " .. (DEBUG_LABELS[Settings.get("debug_level")] or "Off")
end
page:add_action("debug_level", debug_label(), "Cycle debugging in vise.log: Off, Errors, Verbose.", function()
	local current = Settings.get("debug_level")
	local next_level = if current == "off" then "errors" elseif current == "errors" then "verbose" else "off"
	if not Settings.set("debug_level", next_level) then
		log("setting could not be saved: debug_level")
	else
		page:set_label("debug_level", debug_label())
	end
end)
local WHEEL_STYLES = { "default", "native-muted", "native-neutral", "upstream-original" }
local WHEEL_STYLE_LABELS = {
	default = "Wheel icons: Fork atlas",
	["native-muted"] = "Wheel icons: Native muted",
	["native-neutral"] = "Wheel icons: Native neutral",
	["upstream-original"] = "Wheel icons: Upstream original",
}
local function wheel_style(): string
	local style = Settings.get("wheel_icon_style")
	return if table.find(WHEEL_STYLES, style) ~= nil then style else "upstream-original"
end
local function wheel_style_label(): string
	return WHEEL_STYLE_LABELS[wheel_style()] or WHEEL_STYLE_LABELS["upstream-original"]
end
page:add_action("wheel_icon_style", wheel_style_label(),
	"Cycle wheel icon atlas style: Fork atlas, Native muted, Native neutral, Upstream original.", function()
	local at = math.max(1, table.find(WHEEL_STYLES, wheel_style()) or 1)
	local next_style = WHEEL_STYLES[at % #WHEEL_STYLES + 1]
	if not Settings.set("wheel_icon_style", next_style) then
		log("setting could not be saved: wheel_icon_style")
	else
		page:set_label("wheel_icon_style", wheel_style_label())
	end
end)
page:add_action("reset_settings", "Reset Better Partner settings", "Restore the defaults in partner_config.luau.", function()
	if not Settings.reset() then
		log("settings could not be reset")
	else
		for _, option in SETTING_OPTIONS do
			page:set_toggle(option[1], Settings.get(option[1]))
		end
		page:set_label("debug_level", debug_label())
		page:set_label("wheel_icon_style", wheel_style_label())
		if not (Settings.get("sale_contact") and Settings.get("prompts")) and Steal.sale ~= nil then
			Steal.sale.close()
		end
	end
end)
bridge:sync(true)

-- The game's partner menu ----------------------------------------------------------------
--
-- Holding D-pad right makes the game register its choices (A to drive, Y to split up or meet again...) as
-- interactions on you, and drop them when you let go. This watches the game's interaction list
-- for them (read only) and shows them with the orders in one wheel, drawn like the weapon wheel.
-- The game's own lines are hidden by inhibiting its choices meanwhile, which also stops its
-- buttons: a game choice, pressed or pointed at, is given back and its action simulated.

local OPTION_POOL = 0xA9B3F48
local OPTION_SIZE = 0xF20
local MENU: { [number]: string } = {
	[0x0E235304] = "A", [0xC11A5A52] = "Y", [0x98E6E599] = "switch", [0x2FE1502C] = "X", [0x8EF9F631] = "B",
	[0xA06704BC] = "Y",
}
local ACTIONS: { [string]: number } = { A = 0x37933367, Y = 0x771D6E13, B = 0x22A3B800, X = 0xA4DB0458 }
local OPENER = 0x044558E2 -- the "hold D-pad right" line itself, not a choice
local MENU_SCRIPT = 0x5B5EEFFE -- the game script that makes these choices
local HOLD = 0xF72F6DE8 -- the action that keeps the game's partner menu open (D-pad right)
local INHIBITED = 0x28  -- why a choice is off when only the mod holds it back
local GAME: { [string]: string } = { drive = "A", split = "Y", bag = "B", extra = "X", more = "other" } -- the game's own choices
local SHORTCUT: { [string]: string } = { LB = "loot", RS = "mycar" } -- B stays the game's: it gives a bag or a weapon

type Menu = {
	taken: { [string]: boolean }, slots: { [number]: number }, polls: number,
	ids: { [string]: number },      -- button -> the game's interaction
	off: { [string]: boolean },     -- the game's choices that cannot be made now
	side: { [number]: number },     -- a place with several orders -> the one shown
	me: string?,                    -- who you were when it opened
	pick: number?, still: number, shown: number, done: boolean,
	boot: boolean?,                 -- your partner holds a bag
	at: { [string]: number },       -- button -> its slot
	says: { [string]: string },     -- button -> the game's own words for it, now
	hand: { any }?,                 -- what could be handed over when the wheel opened
	act: number?,                   -- what the choice without a known button does
}
local options: any = nil        -- where the list is; false when it is not the layout this knows
local option_flags: buffer? = nil
local menu: Menu? = nil
local since_poll = 0.0
-- quiet: no wheel until you let go of D-pad right. no_sub: the game's second question never came.
local Now: any = { frozen = false, still_open = false, yaw_from = nil, yaw_moved = 0.0, waited = 0.0, since_sync = 0.0,
	warm = false, quiet = false, no_sub = false }

local function read_options(): buffer?
	if not options then
		local first = options == nil
		options = false
		local base = image_base()
		local at = if base ~= nil then u64_at(base + OPTION_POOL) else nil
		local head = if at ~= nil then mem(at, 0x38) else nil
		if at ~= nil and head ~= nil and buffer.readu32(head, 8) == OPTION_SIZE then
			local items, flags = u64_at(at), u64_at(at + 0x28)
			local count = buffer.readu32(head, 12)
			if items ~= nil and flags ~= nil and count > 0 and count <= 1024 then
				options = { items = items, flags = flags, count = count, mask = buffer.readu32(head, 0x30) }
			end
		end
		if options == false and first then
			log("the game's menu could not be found")
		end
	end
	return if options then mem(options.flags, options.count * 4) else nil
end

local function completed(id: number): boolean
	return call("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", id) == true
end

-- The wheel's look: places and sizes measured on the game's weapon wheel.
local TILE_W, TILE_H = 190, 121
local PLACES = { { 0, -272 }, { 232, -162 }, { 293, 0 }, { 232, 162 }, { 0, 272 }, { -232, 162 }, { -293, 0 }, { -232, -162 } }
local KEYS: { [string]: string } = { hand = "B", drive = "A", split = "Y", bag = "B", extra = "X", loot = "LB", mycar = "RS" }
local WHITE = { 255, 255, 255, 1 }
local GREY = { 190, 190, 196, 1 }
local RING = { 66, 65, 72, 0.28 }
local TILE_FILL = { 214, 211, 205 }
local TILE_ALPHA = { off = 0.07, normal = 0.13, selected = 0.2 }
local TILE_FADE = { off = 0.28, normal = 0.48 }
local TILE_BORDER = { off = 0.18, selected = 0.34 }
local TILE_SELECT = { pad = 3, width = 2.75 }
local TILE_BAND = { 47, 44, 54, 0.82 }
local CENTER_SOFT = { 8, 7, 12, 0.14 }

-- One sign per action, five to a row in the picture.
local MARKS: { [string]: number } = { -- the small round mark on some
	bag = 0, weapon = 0, bag_back = 1, weapon_back = 1, swap = 2, back = 3, boot = 4, slow = 4, speed = 5, help = 7, follow = 8,
}
local ICONS: { [string]: number } = {
	boot = 20, glow = 21, bag_back = 22, weapon_back = 23, help = 24,
	haul = 0, apart = 6, drive = 0, sell = 1, follow = 2, mycar = 3, callcar = 3, loot = 4, back = 5, split = 6, join = 7,
		bag = 8, fence = 9,
	weapon = 10, swap = 11, distract = 12, wait = 13, stop = 14, speed = 15, slow = 16, food = 17, call = 18, other = 19,
}

-- The game's font as VISE draws it has no accented capitals: the letter, then its accent.
local title = require("partner_title")

-- A button's choice changes, so the game's words are shown and pick the picture. First match counts.
local KINDS: { { string } } = TEXT.kinds
local UPPER: { [string]: string } = TEXT.upper

local function kind_said(said: string): string
	said = string.lower(said)
	for _, k in KINDS do
		if string.find(said, k[1], 1, true) ~= nil then
			local back = (k[2] == "bag" or k[2] == "weapon")
				and (string.find(said, "repren", 1, true) or string.find(said, "prendre l", 1, true)
				or string.find(said, "take", 1, true))
			return if back then k[2] .. "_back" else k[2]
		end
	end
	return "other"
end

-- "Donner...": the game asks bag or weapon afterwards. The wheel has both on that place, the bag first.
function Now.asks(said: string?): boolean
	return said ~= nil and (string.find(said, "%.%.%.$") ~= nil or string.find(said, "…", 1, true) ~= nil)
end

-- The entries of the give place: the game's own choice when it has one (order "bag", or "more" for one
-- on no button of ours), ours for the rest (order "hand").
function Now.entries(m: Menu): { any }
	local out: { any } = {}
	for _, e in m.hand or {} do
		table.insert(out, { order = "hand", name = e.name, item = e.item, e = e, why = e.why })
	end
	local function game(order: string, name: string): boolean
		for _, x in out do
			if x.name == name then -- of several weapons the first one is the one the game gives
				x.order, x.why = order, nil
				return true
			end
		end
		return false
	end
	if m.ids.B ~= nil then
		local said = m.says.B
		local kind = kind_said(said or "")
		if Now.asks(said) and kind == "weapon" and not Now.no_sub then
			for i, name in { "bag", "weapon" } do
				if not game("bag", name) then
					table.insert(out, i, { order = "bag", name = name })
				end
			end
		elseif MARKS[kind] ~= nil and MARKS[kind] <= 1 and not Now.asks(said) then
			if m.off.bag and m.hand ~= nil and #out > 0 then
				return out -- the game shows it but refuses it now
			elseif not game("bag", kind) then
				table.insert(out, 1, { order = "bag", name = kind })
			end
		else
			table.insert(out, 1, { order = "bag" })
		end
	end
	if m.ids.other ~= nil then
		local kind = kind_said(m.says.other or "")
		if not (string.find(kind, "_back", 1, true) ~= nil and game("more", kind))
			and (#out == 0 or m.ids.X ~= nil) then
			table.insert(out, { order = "more" })
		end
	end
	return out
end

function Now.entry(m: Menu): (any, number, number)
	local all = Now.entries(m)
	local at = m.side[3]
	if at == nil then
		at = 1
		for i = #all, 1, -1 do
			at = if all[i].why == nil then i else at
		end
	end
	at = math.clamp(at, 1, math.max(#all, 1))
	return all[at], at, #all
end

function Now.giving(m: Menu): string? -- the answer to the game's "Donner..."
	if Now.no_sub or not Now.asks(m.says.B) or kind_said(m.says.B) ~= "weapon" then
		return nil
	end
	local e = Now.entry(m)
	return if e ~= nil and e.order == "bag" then e.name else nil
end

function Now.pair(m: Menu, i: number): { string }?
	if WHEEL[i] == "drive" then
		return if m.at.A == nil or Now.means(m, "A") == "drive" then Now.wheel else Now.asked
	end
	return nil
end

function Now.sides_of(m: Menu, i: number): (number, number)
	local pair = Now.pair(m, i)
	if pair ~= nil then
		return m.side[i] or 1, #pair
	end
	if WHEEL[i] ~= "bag" then
		return m.side[i] or 1, if SIDES[WHEEL[i]] ~= nil then #SIDES[WHEEL[i]] else 0
	end
	local _, at, n = Now.entry(m)
	return at, if n > 1 then n else 0
end

function Now.upper(said: string): string
	local out = ""
	for letter in string.gmatch(said, "[%z\1-\127\194-\244][\128-\191]*") do
		out ..= UPPER[letter] or string.upper(letter)
	end
	return out
end

local function kind_of(m: Menu, order: string): string
	if order == "hand" then
		return Now.entry(m).name
	end
	local key = GAME[order]
	if key == nil then
		return order
	end
	if m.at[key] == nil then
		return order -- not offered: greyed under its usual icon
	end
	return order == "bag" and Now.giving(m) or kind_said(m.says[key] or "")
end

local function name_of(m: Menu, order: string): string
	if order == "hand" then
		return words("t_" .. Now.entry(m).name)
	end
	local key = GAME[order]
	if key == nil or m.at[key] == nil then
		return words("t_" .. order)
	end
	local said = m.says[key]
	local give = if order == "bag" then Now.giving(m) else nil
	if said == nil or give ~= nil then
		return words("t_" .. (give or "other"))
	end
	return Now.upper(said)
end

-- What tile i holds now: the game's X choice replaces the sale, the last tile needs one on B.
local function tile_order(m: Menu, i: number): string
	local pair = Now.pair(m, i)
	if pair ~= nil then
		return pair[m.side[i] or 1]
	end
	local order = WHEEL[i]
	local sides = SIDES[order]
	if sides ~= nil then
		return sides[m.side[i] or 1]
	end
	if order == "bag" then
		local e = Now.entry(m)
		return if e ~= nil then e.order else ""
	elseif order == "extra" and m.ids.X == nil then -- only the game's own choices go there
		for _, e in Now.entries(m) do
			if e.order == "more" then
				return ""
			end
		end
		return if m.ids.other ~= nil then "more" else ""
	end
	return order
end

local function is_off(m: Menu, order: string): boolean
	return if order == "hand" then Now.entry(m).why ~= nil else m.off[order] == true
end

-- What stands under the name of one of our own entries: the weapon, or with whom.
function Now.about(e: any): string
	if e.why ~= nil then
		return Give.words(e.why)
	end
	return Give.words("s_to")
end

-- The game's text for a label code (read only): lists of sections, newest last, each a hash table.
Now.why, Now.heard = {}, {}
Now.wheel, Now.asked = { "drive", "haul", "sell" }, { "drive", "sell" }
function Now.means(m: Menu, key: string): string?
	local said = if m.at[key] ~= nil then m.says[key] else nil
	if said ~= nil and Now.heard[said] == nil then
		Now.heard[said] = kind_said(said)
	end
	return if said ~= nil then Now.heard[said] else nil
end

-- The place of the game's own "to the fence", whatever its button: it is shown at the top right.
function Now.fence_of(m: Menu, what: string?): string?
	for order, key in GAME do
		if Now.means(m, key) == (what or "fence") and m.slots[m.at[key]] ~= nil then
			return order
		end
	end
	return nil
end

function Now.by_phone(m: Menu): boolean
	if m.phone == nil then
		local pal = partner_ped()
		m.phone = pal ~= nil and m.me ~= nil and Bring.own(m.me, pal) == nil
	end
	return m.phone
end

function Now.ordered(): string
	local a = Order.account()
	return if a ~= nil and a.sub and a.left > 0 then "s_order" else "s_phone"
end

function Now.no(m: Menu, order: string): string?
	if Now.story and (m.at[GAME[order] or ""] == nil) then
		return "w_mission"
	end
	if order == "drive" and m.at.A == nil then
		return Now.why.back or if m.me ~= nil and car_of(m.me) ~= nil then "w_seated" else "w_no_car"
	end
	if order == "boot" and Now.why.boot == nil then
		return if m.why ~= "no_partner" then "w_" .. tostring(m.why) else nil
	end
	return Now.why[order]
end

Now.sale = false
Now.unsold = TEXT.unsold
if Steal.sale ~= nil then
	Steal.sale.loaded = function(car: string): boolean
		local store = Boot.look(car)
		return store ~= nil and store.bags > 0
	end
end

function Now.swap(m: any): boolean
	if not m.swap or m.at.A ~= nil then
		return false
	end
	finish(nil, true)
	Talk.game("drive")
	Talk.home.swap.begin(Talk.notes)
	return true
end

function Now.opened(m: any, pal: string?)
	local me = m.me
	Now.why = {}
	Now.story = in_story()
	m.off.haul = true
	if pal == nil or me == nil or job == nil and apart(me, pal) > 250 then -- the game parks a partner who is gone far off the map
		for _, own in { "sell", "follow", "mycar", "callcar", "boot", "loot", "back", "haul" } do
			m.off[own], Now.why[own] = true, "w_gone"
		end
		return
	end
	m.swap = Talk.home.swap.ready(me, pal, call, log)
	local ride = car_of(pal)
	if ride ~= nil and (tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", ride)) or 0.0) > 1.5 then
		for _, own in { "sell", "follow", "mycar", "callcar", "boot", "loot", "back" } do
			if own ~= "back" or Talk.home.together() ~= false then -- driving off after you parted: may still be called back
				m.off[own], Now.why[own] = true, "w_rolling"
			end
		end
	end
	local seat = car_of(me)
	if not m.off.mycar and seat ~= nil and call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", seat) ~= true
		and Bring.own(me, pal) == nil then
		m.off.mycar, Now.why.mycar = true, "w_seated"
	end
	if not m.off.callcar then
		local a = Order.account()
		local why = if seat ~= nil and call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", seat) ~= true then "w_seated"
			elseif a == nil then nil elseif a.busy then "w_coming" elseif not a.sub then "w_premium" elseif a.left <= 0 then "w_credit" else nil
		m.off.callcar, Now.why.callcar = why ~= nil, why
	end
	local bag = Boot.holds(pal)
	local car, no = nil, "a mission"
	if not m.off.sell then
		car, no = Boot.loaded(me, pal, list_target)
		m.off.haul = car == nil
		Now.why.haul = if car == nil then "w_" .. no else nil
	end
	if not Now.sale and not m.off.sell then
		local found, why = nil, "failed"
		if Steal.sale ~= nil then
			local car_there, _, no_sale = Steal.sale.choose(list_target, me, pal)
			found, why = car_there, no_sale
		end
		if found == nil and not Steal.pick.other(why, me, pal) then
			m.off.sell, Now.why.sell = true, Now.unsold[why] or "w_stopped"
			log("sale: not now, " .. tostring(why))
		end
	end
	log(string.format("fence: bag %s, bags in a boot: %s", tostring(bag), if car ~= nil then "yes" else no))
end

local texts: { [number]: string } = {}
Now.texts = texts
local looking: { hash: number, at: number }? = nil

local function text_in(base: number, section: number, hash: number): string?
	local pool = mem(base + 0xAB44380, 0x70)
	local items = u64_at(base + 0xAB443B8)
	if pool == nil or items == nil then
		return nil
	end
	local i = bit32.band(section - buffer.readu32(pool, 8), 0x3FFFFF)
	local a = if i < buffer.readu32(pool, 0x10) then u64_at(items + i * buffer.readu32(pool, 0x40)) else nil
	local t = if a ~= nil then u64_at(a) else nil
	local head = if t ~= nil then mem(t, 16) else nil
	local groups = if t ~= nil then u64_at(t + 8) else nil
	if head == nil or groups == nil then
		return nil
	end
	local n = buffer.readu32(head, 0)
	local g = if n > 0 then bit32.band(bit32.rshift(hash, 7), n - 1) else 0
	for _ = 1, 3 do
		local b = mem(groups + g * 0x110, 0x110)
		if b == nil then
			return nil
		end
		local free = false
		for k = 0, 15 do
			local mark = buffer.readu8(b, k)
			if mark == bit32.band(hash, 0x7F) and buffer.readu32(b, 16 + k * 16) == hash then
				local entry = u64_at(groups + g * 0x110 + 24 + k * 16)
				local chars = if entry ~= nil then u64_at(entry + 8) else nil
				local c = if chars ~= nil then mem(chars, 96) else nil
				return if c ~= nil then string.match(buffer.tostring(c), "^[^%z]*") else nil
			end
			free = free or mark >= 0x80
		end
		if free then
			return nil
		end
		g = bit32.band(g + 1, n - 1)
	end
	return nil
end

local function look_up()
	local l = looking
	local base = image_base()
	if l == nil or base == nil then
		return
	end
	local lists, blocks = u64_at(base + 0xAB444A0), u64_at(base + 0xAB44480)
	local count = u32_at(base + 0xAB4449C) or 0
	if l.at < 0 then
		l.at = count
	end
	l.at -= 1
	if l.at < 0 or count > 512 or lists == nil or blocks == nil then
		texts[l.hash], looking = "", nil
		return
	end
	local which = u32_at(lists + l.at * 8 + 4)
	local block = if which ~= nil then u64_at(blocks + which * 8) else nil
	local head = if block ~= nil then mem(block, 16) else nil
	local entries = if block ~= nil then u64_at(block + 8) else nil
	local size = if head ~= nil then buffer.readu32(head, 4) else 0
	local list = if entries ~= nil and size > 0 and size <= 64 then mem(entries, size * 8) else nil
	if list ~= nil then
		for j = size - 1, 0, -1 do
			local found = text_in(base, buffer.readu32(list, j * 8 + 4), l.hash)
			if found ~= nil then
				texts[l.hash], looking = found, nil
				return
			end
		end
	end
end

-- A choice's words: a short text in the label, a longer one it points at, or the code of a game text.
-- A weapon's name: its text has the weapon's own hash.
local function read_words(m: Menu, key: string)
	local at = u64_at(options.items + m.at[key] * OPTION_SIZE + 0xF0)
	local label = if at ~= nil then mem(at, 0x18) else nil
	if at == nil or label == nil then
		return
	end
	local said: string? = nil
	local short, size, hash = buffer.readu8(label, 0x17), buffer.readu16(label, 0x10), buffer.readu32(label, 0)
	if short >= 0x80 then
		said = string.sub(buffer.tostring(label), 9, 8 + math.min(short - 0x80, 15))
	elseif size > 0 and size <= 160 then
		local text = u64_at(at + 8)
		local b = if text ~= nil then mem(text, size) else nil
		said = if b ~= nil then buffer.tostring(b) else nil
	end
	if (said == nil or said == "") and hash ~= 0 then
		said = texts[hash]
		if said == nil and looking == nil then
			looking = { hash = hash, at = -1 }
		end
	end
	if said == nil then
		return
	end
	-- Without the pictures and colours the game puts between ~ signs.
	said = string.gsub(string.gsub(string.gsub(said, "%z.*", ""), "~[^~]*~", ""), "\194\160", " ")
	said = string.match(said, "^%s*(.-)%s*$") or ""
	if said ~= "" and m.says[key] ~= said then
		m.says[key] = said
		local order = "split"
		for o, k in GAME do
			order = if k == key then o else order
		end
		log("game choice " .. key .. ": " .. said .. ", shows " .. kind_of(m, order))
	end
end

local icons: any = nil
local icon_style: string?, missing_icon_style: string? = nil, nil
local function icon_picture(style: string): string
	return if style == "default" then "better_partner_signs.png" else "alternates/better_partner_signs." .. style .. ".png"
end
local function load_icons(force: boolean?)
	local style = wheel_style()
	if not force and icons ~= nil and icon_style == style then
		return
	end
	local next_icons = Draw.picture(icon_picture(style))
	if next_icons == nil and style ~= "default" then
		if missing_icon_style ~= style then
			log("wheel icon style not found; using default: " .. style)
			missing_icon_style = style
		end
		style = "default"
		next_icons = Draw.picture(icon_picture(style))
	end
	if next_icons ~= nil then
		icons, icon_style = next_icons, style
	elseif icons == nil then
		log("wheel icon atlas could not be loaded")
	end
end

-- A part of the picture, in its pixels.
local function draw_part(x: number, y: number, w: number, h: number, color: any, u: number, v: number, pw: number, ph: number)
	Draw.image(icons, x, y, w, h, color, { u / 1712, v / 800, (u + pw) / 1712, (v + ph) / 800 })
end

local function draw_icon(kind: string, x: number, y: number, w: number, h: number, color: any)
	local n = ICONS[kind] or ICONS.other
	draw_part(x, y, w, h, color, n % 5 * 192, n // 5 * 144, 192, 144)
end

Now.shots = {}
function Now.shot(item: number): string?
	local key = Now.shots[item]
	if key ~= nil then
		return if key ~= "" then key else nil
	end
	Now.shots[item] = ""
	local base = image_base()
	local at = if base ~= nil then u64_at(base + 0xABB75A0) else nil
	local list = if at ~= nil then u64_at(at + 0x110) else nil
	local size = if at ~= nil then mem(at + 0x118, 2) else nil
	if list == nil or size == nil then
		return nil
	end
	local low, high = 0, buffer.readu16(size, 0) - 1
	while low <= high do
		local mid = (low + high) // 2
		local row = mem(list + mid * 0x30, 0x30)
		if row == nil then
			return nil
		end
		local hash = buffer.readu32(row, 0)
		if hash == item then
			local from = u64_at(list + mid * 0x30 + 0x20)
			for k = 0, math.min(buffer.readu16(row, 0x28), 8) - 1 do
				local b = if from ~= nil then mem(from + k * 0x18, 0x18) else nil
				if b ~= nil and buffer.readu32(b, 0x14) == 0xAB4B056D then
					Now.shots[item] = string.format("0x%08X%08X", buffer.readu32(b, 4), buffer.readu32(b, 0))
					return Now.shots[item]
				end
			end
			return nil
		elseif hash < item then
			low = mid + 1
		else
			high = mid - 1
		end
	end
	return nil
end

-- The game's picture of a weapon, twice as wide as high. False while the game loads it: our own sign then.
function Now.draw_shot(item: number?, cx: number, cy: number, w: number, alpha: number): boolean
	local key = if item ~= nil then Now.shot(item) else nil
	local ui: any = (vise :: any).gameui
	if key == nil or type(ui) ~= "table" or type(ui.texture_set) ~= "function" then
		return false
	end
	local ok, ready = pcall(ui.texture_set, key)
	if not ok or ready ~= true then
		return false
	end
	local wide, high = Draw.width(), Draw.height()
	call("GRAPHICS::_DRAW_SPRITE_WITH_UV", "u64,u64,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->", key, key,
		cx / wide, cy / high, w / wide, w / 2 / high, 0.0, 255, 255, 255, math.floor(alpha * 255), 0.0, 0.0, 1.0, 1.0)
	return true
end

function Now.button(name: string, cx: number, cy: number, h: number, a: number)
	Steal.pick.mark(name, cx, cy, h, a)
end

local function draw_tile(m: Menu, i: number, cx: number, cy: number)
	local order = tile_order(m, i)
	local x, y = cx + PLACES[i][1] - TILE_W / 2, cy + PLACES[i][2] - TILE_H / 2
	local on = m.pick == i
	local off = order == "" or is_off(m, order)
	Draw.rect(x, y, TILE_W, TILE_H, { TILE_FILL[1], TILE_FILL[2], TILE_FILL[3],
		if on then TILE_ALPHA.selected elseif off then TILE_ALPHA.off else TILE_ALPHA.normal })
	if on then
		Draw.shape("fade_down", x, y, TILE_W, TILE_H * 0.55, { 255, 255, 255, if off then TILE_FADE.off else TILE_FADE.normal })
		Draw.frame(x - TILE_SELECT.pad, y - TILE_SELECT.pad, TILE_W + TILE_SELECT.pad * 2, TILE_H + TILE_SELECT.pad * 2,
			TILE_SELECT.width, WHITE)
	end
	Draw.frame(x, y, TILE_W, TILE_H, 1.5, { 0, 0, 0, if on then TILE_BORDER.selected else TILE_BORDER.off })
	if order == "" then
		return
	end
	local side, sides = Now.sides_of(m, i)
	if sides > 0 then
		local under = y + TILE_H + 14
		if on and wheel_font.ready() then
			Now.button("btn_lt", x - 29, cy + PLACES[i][2], 34, 1)
			Now.button("btn_rt", x + TILE_W + 29, cy + PLACES[i][2], 34, 1)
		end
		if wheel_font.ready() then
			title(side .. " / " .. sides, cx + PLACES[i][1], under, 27, 100, if on then WHITE else GREY)
		end
	end
	if icons ~= nil then
		local doing = job ~= nil and job.order == order or order == "hand" and Give.run ~= nil
			and Give.run.name == Now.entry(m).name
		local band = if doing then "doing" elseif off and order == "hand" then Now.entry(m).why
			elseif off and Now.no(m, order) ~= nil then Now.no(m, order) :: string else nil
		local kind, color, up = kind_of(m, order), { 255, 255, 255, if off then 0.35 else 1 }, 0
		if doing then
			draw_icon("glow", x, y, TILE_W, TILE_H, { 255, 70, 150, 0.85 })
		end
		if band ~= nil then
			up = 32
			Draw.rect(x, y + TILE_H - up, TILE_W, up, TILE_BAND)
			if wheel_font.ready() then
				title(Give.words(band), x + TILE_W / 2, y + TILE_H - 25, 25, 176, WHITE)
			end
		end
		if WHEEL[i] ~= "bag" or not Now.draw_shot(Now.entry(m).item, x + TILE_W / 2, y + 60 - up * 0.45, 164, color[4]) then
			draw_icon(kind, x + 35, y + 15 - up * 0.45, 120, 90, color)
		end
		if kind == "haul" or kind == "callcar" then
			draw_icon(if kind == "haul" then "fence" else "call", x + 98, y + 46 - up * 0.8, 88, 66, color)
		end
		if MARKS[kind] ~= nil then
			draw_part(x + TILE_W - 38, y + TILE_H - 37 - up, 37, 37, color, MARKS[kind] * 60, 736, 60, 60)
		end
	end
	local key = KEYS[order]
	if key ~= nil and (GAME[order] ~= nil or not m.taken[key]) and wheel_font.ready() then
		Now.button(if key == "RS" then "btn_r3" else "btn_" .. string.lower(key), x + TILE_W - 19, y + 17, if key == "LB" then 32
			else 26, if off then 0.35 else 1)
	end
end

local function read_screen()
	local w, h = buffer.create(8), buffer.create(8)
	call("GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", w, h)
	local sw, sh = buffer.readi32(w, 0), buffer.readi32(h, 0)
	if sw >= 320 and sh >= 200 and sw <= 16384 and sh <= 16384 then
		Draw.set_screen(sw, sh)
	end
end

local function draw_wheel(m: Menu, dt: number)
	Draw.begin_frame(dt)
	m.shown = math.min(1, m.shown + dt / 0.12)
	Draw.set_alpha(m.shown)
	local cx, cy = Draw.width() / 2, Draw.height() / 2 - 11
	Draw.shape("soft", cx - 250, cy - 102, 500, 204, CENTER_SOFT)
	if icons ~= nil then -- the ring through the slots
		Draw.image(icons, cx - 282, cy - 282, 564, 564, RING, { 960 / 1712, 0, 1, 0.94 })
	end
	for i = 1, #WHEEL do
		draw_tile(m, i, cx, cy)
	end
	local order = if m.pick ~= nil then tile_order(m, m.pick) else "none"
	local off = is_off(m, order)
	if wheel_font.ready() then
		title(name_of(m, order), cx, cy - 29, 36, 284, if off then GREY else WHITE)
		local e = if m.pick ~= nil and WHEEL[m.pick] == "bag" then Now.entry(m) else nil
		if m.pick == nil then
			Now.button("btn_rs", cx, cy + 27, 34, 1)
		else
			title(if e ~= nil and (order == "hand" or order ~= "none" and not off and e.item ~= nil) then Now.about(e)
				else Give.words(if off and Now.no(m, order) ~= nil then Now.no(m,
				order) :: string elseif off then "s_off" elseif GAME[order] ~= nil then "s_other" elseif order == "mycar"
				and Now.by_phone(m) then Now.ordered() else "s_" .. order), cx, cy + 15, 25, 284, GREY)
		end
	end
	Draw.set_alpha(1)
	Draw.end_frame()
end

-- While the wheel is up the right stick points, and X and B do not also act in the world. The
-- game's A and Y and the character switch stay as they are.
local LOOK = { 0xA987235F, 0xD2047988 }
local TRIGGERS = { 0xF84FA74F, 0x07CE1E61, 0xD7CAFCEF, 0xF4330038, 0x5B9FD4E2, 0x6E1F639B } -- aim, fire, accelerate, brake
-- weapon wheel, select, draw, look behind (foot, car), special
Now.keys = { 0xAC4BD4F1, 0x080B8809, 0x9469BE68, 0x9959A6F0, 0xCAE9B017, 0xCEE12B50 }
function Now.hush()
	for _, control in Now.keys do
		call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
	end
end
local QUIET = {
	0xE30CD707, 0xB2F377E8, 0xD9D0E1C0, 0xDB096B85, -- reload, melee, jump, duck; not cover, which shares RB with the switch
}

-- The camera stands still meanwhile: the look actions are off and the look speed is next to nothing
-- (the game reads 0 as normal speed). A separate tick handler gives the speed back.

local function camera_yaw(): number?
	local _, _, z = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
	return if type(z) == "number" then z else nil
end

local function hold_camera()
	if not Now.frozen then
		Now.yaw_from, Now.yaw_moved = camera_yaw(), 0.0
	end
	Now.frozen, Now.still_open = true, true
	for _, control in LOOK do
		call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, true)
	end
	call("CAMERA::_SET_LOOK_SENSITIVITY_SCALE", "f32->", 0.0001)
	local yaw = camera_yaw()
	if yaw ~= nil and Now.yaw_from ~= nil then
		Now.yaw_moved = math.max(Now.yaw_moved, math.abs((yaw - Now.yaw_from + 180) % 360 - 180))
	end
end

local function free_camera()
	if Now.frozen then
		Now.frozen = false
		call("CAMERA::_SET_LOOK_SENSITIVITY_SCALE", "f32->", 1.0)
		log(string.format("camera moved %.1f degrees behind the wheel", Now.yaw_moved))
	end
end

-- Which tile the stick points at. Let it rest in the middle and nothing is chosen.
local function point_wheel(m: Menu, dt: number)
	local x, y = vise.input.pad_axis("RX"), -vise.input.pad_axis("RY")
	if x == 0 and y == 0 then
		x, y = Steal.pick.mouse(m)
	end
	if x * x + y * y > 0.25 then
		local i = math.floor((math.deg(math.atan2(y, x)) + 90) / (360 / #WHEEL) + 0.5) % #WHEEL + 1
		m.pick = if tile_order(m, i) ~= "" then i else nil
		m.still = 0.0
	else
		m.still += dt
		if m.still > 0.4 then
			m.pick = nil
		end
	end
end

-- A game choice: given back to the game, then its action is simulated while the menu is kept open.
type Force = { order: string, key: string, menu: Menu, frames: number, pressed: number, sub: string?, from: number?, trip: any,
	part: boolean?, want: boolean?, open: number? }
local force: Force? = nil

local function hold_menu()
	call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, HOLD, 1.0)
end

-- The game took "Donner...": its second question, hidden too, gets the answer the wheel showed.
function Now.answer(f: Force)
	local m = menu
	hold_menu()
	f.frames += 1
	for _, key in { "A", "B", "X", "Y" } do
		if m ~= nil and m.at[key] ~= nil and m.slots[m.at[key]] ~= nil and m.ids[key] ~= f.from
			and kind_said(m.says[key] or "") == f.sub and string.find(m.says[key], "%.%.%.$") == nil then
			call("PLAYER::_INCLUDE_INTERACTION", "i32->", m.ids[key])
			f.key, f.menu, f.frames, f.pressed, f.sub, f.from, f.open = key, m, 0, 0, nil, nil, 0
			return
		end
	end
	if f.frames > 60 then
		force, Now.no_sub = nil, true -- from now on "Donner..." opens the game's question in the wheel
		log("the game did not ask what to give")
		say("press_game")
	end
end

function Now.find(f: Force)
	local m = menu
	hold_menu()
	f.frames += 1
	-- with bags on them the game only offers the fence
	local order = if m == nil then nil elseif f.want then (if (Now.means(m, "Y") == "join" or Now.means(m, "Y") == "help")
		and m.slots[m.at.Y] ~= nil and not m.off.split then "split" else nil) elseif not f.part then Now.fence_of(m)
		else Now.fence_of(m, "split") or Now.fence_of(m)
	if job ~= (f.trip or nil) then
		force = nil
	elseif m ~= nil and order ~= nil then
		local key = GAME[order]
		log("the game offers " .. (if f.part then "to part" else "the fence") .. " on " .. key)
		f.key, f.menu, f.frames, f.from, f.open = key, m, 0, nil, nil
		if not f.part then
			f.trip.stage = "press"
		end
	elseif f.frames > 90 then
		force = nil
		log("the game does not offer the fence, menu " .. (if m ~= nil then "open" else "closed"))
	end
end

function Now.trip(dt: number)
	local j: any = job
	if force ~= nil and force.trip ~= nil then
		call("GRAPHICS::_SET_ANIMPOSTFX_STRENGTH", "u32,f32->", 0x7C3F462F, 0.0)
		call("GRAPHICS::_SET_ANIMPOSTFX_STRENGTH", "u32,f32->", 0x9BF22E99, 0.0) -- the one for a partner who is away
	end
	local want = if Steal.sale ~= nil then Steal.sale.want else nil
	if want and j == nil and force == nil and menu == nil and not vise.input.pad_is_down("DPAD_RIGHT") then
		Steal.sale.want, Now.quiet = nil, true
		force = { order = "split", key = "Y", menu = nil :: any, frames = 0, pressed = 0, from = 0, trip = false, part = true,
			want = want }
		return
	end
	if j ~= nil and j.steal ~= nil and j.steal.part and force == nil and menu == nil
		and not vise.input.pad_is_down("DPAD_RIGHT") then
		j.steal.part, Now.quiet = nil, true
		force = { order = "split", key = "Y", menu = nil :: any, frames = 0, pressed = 0, from = 0, trip = j, part = true }
		return
	end
	if j == nil or j.order ~= "haul" or force ~= nil then
		return
	end
	if j.stage == "press" then
		Talk.home.keep(j.car, call)
		finish(nil, false) -- the trip is the game's from here
	elseif j.stage == "seat" then
		local car, me = car_of(j.partner), player()
		if car ~= nil and Boot.at_wheel(j.partner, car) then
			j.car, j.stage, j.age = car, "ask", 0.0
		elseif j.age >= 60.0 then
			finish("failed", true)
		elseif j.age >= 15.0 and car == nil and me ~= nil then
			if wheel_free(j.car) then
				j.stage, j.age = "enter", 0.0
				give(j, me)
			else
				finish("haul_wheel", false)
			end
		end
	elseif j.stage == "ask" then
		j.clock += dt
		if not Boot.at_wheel(j.partner, j.car) then
			finish("failed", false)
		elseif j.clock >= 1.5 and menu == nil and not vise.input.pad_is_down("DPAD_RIGHT") then
			if j.tries >= 4 then
				finish("ready_sell", false)
				return
			end
			j.tries += 1
			j.clock, Now.quiet = 0.0, true
			force = { order = "fence", key = "Y", menu = nil :: any, frames = 0, pressed = 0, from = 0, trip = j }
		end
	end
end

Now.hidden = {}
function Now.give_back()
	for id in Now.hidden do
		call("PLAYER::_INCLUDE_INTERACTION", "i32->", id)
		call("PLAYER::_HOLD_INTERACTION_CLEAR", "i32->", id)
	end
	Now.hidden = {}
end

local function step_force(): string?
	local f = force
	if f == nil then
		return nil
	end
	if f.trip ~= nil and f.from ~= nil then
		Now.find(f)
		return nil
	end
	if f.from ~= nil then
		Now.answer(f)
		return nil
	end
	local m = f.menu
	f.frames += 1
	local taken = completed(m.ids[f.key])
	local gone = m.slots[m.at[f.key]] == nil
	if taken or (gone and f.pressed > 0) then
		force = nil
		if f.want then
			Steal.sale.taken()
		elseif f.part and Now.means(m, f.key) == "fence" then
			Steal.sale.fenced = true
			log("sale: the car first, then the bags to the fence")
		end
		log(string.format("the game took %s after %d frames (%s)", f.order, f.frames, if taken then "completed" else "closed"))
		if f.sub ~= nil then
			f.from, f.frames, force = m.ids[f.key], 0, f
		end
		return nil
	elseif not gone and f.frames < 50 then
		hold_menu()
		-- Lets the game see the choice again, and your own press end, first.
		if f.open == nil and (m.late[f.key] == nil or f.frames > 25)
			and (f.frames > 25 or f.key == "other" or not vise.input.pad_is_down(f.key)) then
			f.open = f.frames
			call("PLAYER::_INCLUDE_INTERACTION", "i32->", m.ids[f.key])
		elseif f.open ~= nil and f.frames == f.open + 2 and u32_at(options.items + m.at[f.key] * OPTION_SIZE + 0x78) == 0x25 then
			f.frames = 50
		elseif f.open ~= nil and f.frames >= f.open + 2 then
			f.pressed += 1
			if f.pressed == 1 then
				log("giving " .. f.key .. " to the game")
			end
			if f.pressed <= 6 or f.pressed > 12 then -- a tap, then held down for a choice that wants that
				call("PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", 0, ACTIONS[f.key] or m.act, 1.0)
			end
		end
		return nil
	end
	force = nil
	log(string.format("the game did not take %s (%s, %d presses)", f.order, if gone then "menu closed" else "still open",
		f.pressed))
	if f.part then
		return nil -- asked again a little later
	elseif f.trip and job == f.trip and f.trip.order == "haul" then
		f.trip.stage, f.trip.clock = "ask", 0.0
		return nil
	elseif f.order == "haul" then
		if job ~= nil and (job :: Job).stage == "seat" then
			(job :: Job).age = 15.0 -- then without the game's choice
		end
		return nil
	end
	if f.order == "drive" and kind_of(m, "drive") == "drive" then
		return "drive"
	end
	say("press_game")
	return nil
end

local function make_choice(m: Menu, order: string)
	local key = GAME[order]
	local means = Now.means(m, key)
	Talk.home.chose(means)
	if means == "fence" then
		finish(nil, true) -- a new order replaces the one going on
	end
	Talk.game(kind_said(m.says[key] or ""))
	local sub = if order == "bag" then Now.giving(m) else nil
	Now.quiet = sub ~= nil or not Now.asks(m.says[key])
	hold_menu()
	force = { order = order, key = key, menu = m, frames = 0, pressed = 0, sub = sub }
end

-- The choice pointed at when you let go.
function Now.hand(m: Menu, how: string)
	local e = Now.entry(m)
	m.done, Now.quiet = true, true
	log(how .. " " .. e.name)
	local pal = partner_ped()
	local no = if m.me ~= nil and pal ~= nil then Give.begin(e.e, m.me, pal) else "no_partner"
	if no ~= nil then
		say(no, "hand")
	end
end

local function take(m: Menu, order: string): string? -- answers an order of ours; the game's own choice is made at once
	if order == "hand" then
		if is_off(m, order) then
			log("hand: not now: " .. Now.entry(m).why)
		else
			Now.hand(m, "picked with the stick:")
		end
		return nil
	end
	if m.off[order] then
		log(order .. " is not available")
		return nil
	end
	log("picked " .. order .. " with the stick")
	if GAME[order] == nil then
		return order
	end
	make_choice(m, order)
	return nil
end

local function choose(m: Menu, order: string): string?
	if order == "drive" and Now.swap(m) then
		return nil
	end
	local taken = take(m, order)
	local me, pal = m.me, if taken == "haul" then partner_ped() else nil
	if me == nil or pal == nil then
		return taken
	end
	local car = Boot.loaded(me, pal, list_target)
	if car ~= nil and not Talk.home.bare(Boot, pal, car) and not Steal.pick.wants(taken, me, pal) and not Boot.at_wheel(pal, car)
		and Now.means(m, "A") == "drive" and m.ids.A ~= nil and not m.off.drive
		and (car_of(me) == car or call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h") == car) then
		make_choice(m, "drive")
		if force ~= nil then
			(force :: Force).order = "haul"
		end
		Boot.by_game = true
	end
	return taken
end

local function watch_wheel(m: Menu, dt: number, held: boolean): string?
	if player() ~= m.me then -- switched
		m.done, Now.quiet = true, true
		return nil
	end
	if vise.input.pad_just_pressed("B") then -- the give place, whatever it shows now
		local order = tile_order(m, 3)
		if order == "hand" and not is_off(m, order) then
			Now.hand(m, "pressed B:")
			return nil
		elseif order == "more" and not m.off.more then
			m.done = true
			make_choice(m, order)
			return nil
		elseif order == "hand" then
			log("hand: not now: " .. Now.entry(m).why)
			Talk.notes.why(Now.entry(m).why, order)
		end
	end
	if m.at.A == nil and vise.input.pad_just_pressed("A") then
		if Now.swap(m) then
			m.done, Now.quiet, Now.hold = true, true, "A"
			return nil
		end
		Talk.notes.why(Now.no(m, "drive"), "drive")
	end
	for order, key in GAME do
		if key ~= "other" and (key ~= "B" or tile_order(m, 3) == "bag") and vise.input.pad_just_pressed(key) and m.ids[key] ~= nil
			and not m.off[order] then
			m.done = true
			log("pressed " .. key .. " for " .. order .. ": " .. tostring(m.says[key]))
			make_choice(m, order)
			return nil
		end
	end
	for key, order in SHORTCUT do
		if vise.input.pad_just_pressed(key) and not (m.act ~= nil and call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0,
			m.act) == true) then
			if m.off[order] then
				log(order .. " is not available")
				Talk.notes.why(Now.no(m, order) or "busy", order)
				continue
			end
			m.done, Now.quiet, Now.hold = true, true, key
			log("picked " .. order .. " with " .. key)
			return order
		end
	end
	if not held then
		m.done = true
		if m.pick == nil then log("closed without a choice") end
		return if m.pick ~= nil then choose(m, tile_order(m, m.pick)) else nil
	end
	Now.hush()
	for _, control in QUIET do
		call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
	end
	hold_menu() -- so that it is still there on the frame you let go
	hold_camera()
	point_wheel(m, dt)
	-- One place, several orders: LT and RT go from one to the next, as on the weapon wheel.
	local side, sides = 1, 0
	if m.pick ~= nil then
		side, sides = Now.sides_of(m, m.pick)
	end
	if sides > 0 then
		for _, control in TRIGGERS do
			call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, false)
		end
		local step = if vise.input.pad_just_pressed("RT") then 1 elseif vise.input.pad_just_pressed("LT") then -1 else 0
		if step ~= 0 then
			m.side[m.pick] = (side - 1 + step) % sides + 1
		end
	end
	draw_wheel(m, dt)
	return nil
end

local function note_slot(m: Menu, slot: number, flags: number, button: string)
	if button == "switch" then
		m.slots[slot] = flags -- the game's: its hint and its button stay
		return
	end
	local o = mem(options.items + slot * OPTION_SIZE, 0x250)
	local id = if o ~= nil then buffer.readu32(o, 0x248) else 0
	local function used(key: string): boolean
		return m.ids[key] ~= nil and m.ids[key] ~= id and m.slots[m.at[key]] ~= nil
	end
	if used(button) then
		button = "other" -- two on one button
		if used(button) then
			return -- no place left: its own line stays on screen
		end
	end
	if button == "other" and o ~= nil and Now.action_of[buffer.readu32(o, 0x24)] == nil then
		return -- the wheel could not make this choice: the same
	end
	m.taken[button], m.slots[slot] = true, flags
	if o == nil or id == 0 then
		return
	end
	m.ids[button], m.at[button] = id, slot
	if button == "other" then
		m.act = Now.action_of[buffer.readu32(o, 0x24)]
	end
	read_words(m, button)
	local f = force
	if f == nil or f.menu ~= m or f.key ~= button or f.from ~= nil or f.open == nil then
		m.late[button] = 0
		Now.hidden[id] = true
		call("PLAYER::_HOLD_INTERACTION", "i32->", id)
	end
end

function Now.hide(m: Menu)
	for key, n in m.late do
		local at = options.items + m.at[key] * OPTION_SIZE
		if m.slots[m.at[key]] == nil then
			m.late[key] = nil
		elseif n > 0 and u32_at(at + 0x70) ~= 0x14 or n > 2 then
			m.late[key], m.grey[key] = nil, u32_at(at + 0x78) == 0x25 -- others (229) only last a moment
			Now.hidden[m.ids[key]] = true
			call("PLAYER::_INHIBIT_INTERACTION", "i32->", m.ids[key])
		else
			m.late[key] = n + 1
		end
	end
end

-- Whether the game would refuse a choice, apart from the mod holding it back.
local codes: { [string]: number } = {}
local function refused(m: Menu, key: string): boolean
	local slot = m.at[key]
	local why = if slot ~= nil then u32_at(options.items + slot * OPTION_SIZE + 0x78) else nil
	if why == nil or m.grey[key] then
		return true
	end
	if codes[key] ~= why then
		codes[key] = why
		if why > 1 then log(string.format("game choice %s: state %X", key, why)) end
	end
	return why ~= 1 and why ~= 0 and why ~= INHIBITED
end

-- Called every tick. The order chosen, once.
local function watch_menu(dt: number): string?
	if Now.hold ~= nil then
		Now.hush()
		Now.hold = if vise.input.pad_is_down(Now.hold) then Now.hold else nil
	end
	Now.trip(dt)
	local held = vise.input.pad_is_down("DPAD_RIGHT")
	local m = menu
	local chosen = step_force()
	if chosen == nil and m ~= nil and not m.done then
		chosen = watch_wheel(m, dt, held)
	end
	if not held and force == nil then
		Now.quiet = false
		if menu == nil and next(Now.hidden) ~= nil then
			Now.give_back()
		end
	end
	since_poll += dt
	-- every tick: no line is seen before it is hidden
	if since_poll < (if held or force ~= nil then 0.0 elseif m ~= nil then 0.1 else 1.0) then
		return chosen
	end
	since_poll = 0.0
	Now.shut = if held or force ~= nil then 0 else (Now.shut or 0) + 1
	if Now.shut > 20 and m ~= nil then
		log("wheel: a choice was left behind")
		m, menu = nil, nil
	end
	if Now.shut > 0 and m == nil and options then
		Now.items, options = options.items, false
	end
	local flags = read_options()
	if options and Now.items ~= nil and Now.items ~= options.items then
		log("the game's menu moved")
		Now.items = nil
	end
	local old = option_flags
	option_flags = flags
	if flags == nil or old == nil or buffer.len(old) ~= buffer.len(flags) then
		return chosen
	end

	if m ~= nil then
		for slot, was in m.slots do
			if buffer.readu32(flags, slot * 4) ~= was then
				m.slots[slot] = nil
			end
		end
	end
	if looking ~= nil then
		look_up()
	end
	if m ~= nil and m.done and next(m.slots) == nil then
		m, menu = nil, nil
	end
	if (held or force ~= nil) and (m == nil or not m.done or Now.quiet) then
		for slot = 0, options.count - 1 do
			local f = buffer.readu32(flags, slot * 4)
			if f ~= buffer.readu32(old, slot * 4) and bit32.band(options.mask, bit32.bnot(f)) == 0 then
				local def = u32_at(options.items + slot * OPTION_SIZE + 0x24) or 0
				local button: string? = MENU[def]
				local act = Now.action_of[def]
				button = if act == 0x970EED9E then "switch" else button
				if button == nil and def ~= OPENER and u32_at(options.items + slot * OPTION_SIZE + 0x24C) == MENU_SCRIPT then
					log(string.format("unlisted game choice %08X on %08X", def, act or 0))
					button = if act ~= HOLD then "other" else nil
				end
				if button == "other" then
					button = Now.key_of[act or 0] or button
				end
				if button ~= nil then
					local pal = if m == nil then partner_ped() else nil
					local open: Menu = m or { late = {}, grey = {}, taken = {}, slots = {}, polls = 0, ids = {}, off = {},
						pick = nil, still = 0.0, shown = 0.0, done = Now.quiet, at = {}, says = {}, side = {}, me = player() }
					if m == nil and not Now.quiet then
						list_target = aimed()
						open.why = if pal ~= nil then Boot.refusal(pal, list_target) else "no_partner"
						open.off.boot = open.why ~= nil
						open.hand = if pal ~= nil and open.me ~= nil and not in_story() then Give.list(open.me, pal) else {}
						if in_story() then -- the game's own choices only
							open.why = "no_partner"
							for _, own in { "sell", "follow", "mycar", "callcar", "boot", "loot", "back" } do
								open.off[own] = true
							end
						end
						Now.opened(open, pal)
						read_screen()
						log("wheel open")
					end
					m, menu = open, open
					note_slot(open, slot, f, button)
				end
			end
		end
	end
	if m == nil then
		return chosen
	end
	if next(m.slots) == nil then
		menu = nil
		return chosen
	end
	m.polls += 1
	Now.hide(m)
	for order, key in GAME do
		if not m.done or force ~= nil then
			if m.at[key] ~= nil and (m.says[key] == nil or m.polls % 15 == 14) then
				read_words(m, key)
			end
			m.off[order] = refused(m, key) and not (key == "A" and m.at.A == nil and (m :: any).swap)
		end
	end
	return chosen
end

-- The game's table of choices ------------------------------------------------------------

-- A choice names an action of the game's; this is the button behind it. The last three were seen in play.
local KEY_OF: { [number]: string } = { [0x37933367] = "A", [0x22A3B800] = "B", [0xA4DB0458] = "X", [0x771D6E13] = "Y",
	[0xF8982F00] = "X", [0x26A18F47] = "X", [0xC70BFBB8] = "X" }

local DEFS = 0xA9B3EB8              -- -> definitions, then their number
local DEF_SIZE = 0x150
local action_of: { [number]: number } = {}
Now.action_of, Now.key_of = action_of, KEY_OF
local defs: any = nil

-- The game's table of choices, read once, a few reads a tick.
local function load_defs()
	if defs == nil then
		local base = image_base()
		local head = if base ~= nil then mem(base + DEFS, 16) else nil
		local n = if head ~= nil then buffer.readu16(head, 8) else 0
		defs = { at = if base ~= nil then u64_at(base + DEFS) else nil, n = n, next = 0 }
	end
	for _ = 1, 3 do
		if defs.at == nil or defs.next >= defs.n then
			return
		end
		local k = math.min(12, defs.n - defs.next)
		local b = mem(defs.at + defs.next * DEF_SIZE, k * DEF_SIZE)
		if b ~= nil then
			for i = 0, k - 1 do
				action_of[buffer.readu32(b, i * DEF_SIZE)] = buffer.readu32(b, i * DEF_SIZE + 8)
			end
		end
		defs.next += k
	end
end

function Switch.tick(dt: number)
	Switch.look -= dt
	if Switch.id == nil and Switch.look <= 0.0 then -- the mod's tile on the phone
		Switch.look = 5.0
		local pic = Draw.picture("better_partner_app.png")
		local ok, id = pcall(function()
			return vise.gameui.phone.app_add("better_partner", words("app"), (pic :: any).key)
		end)
		Switch.id = if ok and type(id) == "number" then id else nil
	end
	local ok, n = pcall(function()
		return if Switch.id ~= nil then vise.gameui.phone.app_poll(Switch.id) else 0
	end)
	if ok and type(n) == "number" and n > 0 then
		Switch.want = not Switch.want
		page:set_toggle("on", Switch.want)
		Switch.left = 1.8
	end
	if Switch.want ~= Switch.on and Give.run == nil then -- a bag between two hands gets there first
		Switch.on = Switch.want
		if not Switch.on then
			finish(nil, true)
			menu, force, pending = nil, nil, nil
			Now.give_back()
			free_camera()
		end
		log(if Switch.on then "turned on" else "turned off")
	end
	if Switch.left > 0.0 and menu == nil then
		Switch.left -= dt
		if Settings.get("prompts") then
			Draw.begin_frame(dt)
			title(words(if Switch.want then "m_on" else "m_off"), Draw.width() / 2, 60, 30, 700, WHITE)
			Draw.end_frame()
		end
	end
end

Talk.notes.setup({ call = call, log = log, story = in_story, voices = Talk, enabled = function() return Settings.get("prompts") end,
	diagnostic = function(key: string?, order: string?)
		Debug.failure(order, key)
	end })
Talk.door.setup({ call = call, log = log })
Talk.setup({ call = call, log = log, show = log, story = in_story, enemies = Walk.enemies, holds = Boot.holds,
	cash = function(): boolean
	for item, name in if Bag.pocket ~= nil then NAMES else {} do
		if name == "n_cash" and Bag.count(item) > 0 then
			return true
		end
	end
	return false
end })
vise.on_tick(function(dt: number)
	if Switch.on and vise.native.available() then
		Talk.tick(dt, job, Give.run)
	end
	if vise.native.available() then
		Talk.notes.tick(dt, job, Switch.on)
		Talk.door.tick(dt, Switch.on and job == nil and Give.run == nil)
	end
end)

vise.on_tick(function(dt: number)
	Settings.poll(dt)
	RestartNotice.changed(Settings.vise_ini_change())
	Now.since_sync += dt
	if Now.since_sync >= 0.25 then
		Now.since_sync = 0.0
		bridge:poll()
		page:set_label("debug_level", debug_label())
		page:set_label("wheel_icon_style", wheel_style_label())
		if bridge:is_dirty() then
			bridge:sync(false)
		end
		if Now.warm then
			load_icons(false)
		end
	end
	if not vise.native.available() then
		return
	end
	RestartNotice.tick(dt)

	if not Now.warm then
		Now.warm = true -- loads the wheel's pictures now, not when it first opens
		read_screen()
		load_icons(true)
		Draw.begin_frame(dt)
		Draw.end_frame()
	end
	local ui_active = menu ~= nil and not menu.done or vise.input.pad_is_down("DPAD_RIGHT")
		or Steal.pick.order ~= nil or Switch.left > 0.0 and Settings.get("prompts")
	wheel_font.tick(dt, ui_active)
	Order.tick()
	if Steal.sale ~= nil and Steal.sale.busy() then
		Steal.sale.paid = function() -- the game shows the money itself
			Steal.sale.write()
		end
		Steal.sale.lost = function()
			Talk.notes.why("sell_lost", "sell")
		end
		Steal.sale.tick(dt, player())
	end
	Switch.tick(dt)
	if not Switch.on then
		pending = nil
		return
	end
	load_defs()
	local picked = Steal.pick.tick(dt, watch_menu(dt), Now)
	if picked ~= nil then
		start(picked, Steal.pick.target or list_target)
	end

	if pending ~= nil then
		local order = pending :: string
		pending = nil
		start(order, aimed())
	end

	-- The object scan runs every tick, a part at a time.
	local j = job
	if j ~= nil and j.stage == "scan" then
		j.scan.time = (j.scan.time or 0.0) + dt
	end
	if j ~= nil and j.stage == "scan" and not j.scan.done then
		local me = player()
		if j.scan.inside and not j.scan.swept then
			-- Only when the room shows nothing is the game's whole object list read: that takes long.
			j.scan.swept = me == nil or sweep(j.scan, me)
			j.scan.done = j.scan.swept and j.scan.total > 0
		else
			j.scan.done = scan_some(j.scan)
		end
	elseif j ~= nil and j.scan ~= nil and j.scan.inside and not j.scan.swept then
		-- Your partner is already at work; the rest of the room is still being looked over.
		local me = player()
		j.scan.time += dt
		j.scan.swept = me == nil or sweep(j.scan, me)
		j.scan.done = j.scan.swept
	end
	if j ~= nil and j.scan ~= nil and j.scan.done and not j.scan.told then
		j.scan.told = true
		log(string.format("loot: %d objects seen, %d to grab, %s, %.1f s, %d wall cases", j.scan.live,
			math.max(j.scan.total or 0, #j.scan.found),
			if j.scan.outdoors then "outside" else "inside", j.scan.time, #cases))
	end
	if j ~= nil and j.stage == "scan" and j.danger == nil and (j.scan.done or (#j.scan.found > 0 or #(j.scan.tills or {}) > 0)
		and j.scan.inside and not j.scan.swept) and not Walk.money_waits(j) and (Walk.cash_there(j) or Bag.search()) then
		local me = player()
		j.queue = j.scan.found
		if me ~= nil then
			next_loot(j, me)
		end
	end

	drive_hand(dt)
	if menu == nil then
		draw_gains(dt)
	end
	Talk.home.step(dt, player(), partner_ped(), job ~= nil and job.order ~= "back")
	Now.waited += dt
	local every = CONFIG.tick_s
	if job ~= nil then
		if job.steal ~= nil or job.bring ~= nil and job.bring.stage ~= "phone" then
			every = 0.0 -- driving
		elseif Walk.quick[job.stage] then
			every = 0.04
		elseif job.stage == "fetch" then
			every = 0.1
		end
	end
	if Now.waited >= every then
		local spent = math.min(Now.waited, 1.0)
		Now.waited = 0.0
		step(spent)
	end
end)

vise.on_tick(function(dt: number)
	if vise.native.available() then
		pcall(function()
			Bag.met(dt)
			Bag.early(dt, if Bag.tried then nil else partner_ped())
		end)
	end
end)

-- On its own, so that the camera is freed even if the handler above fails.
vise.on_tick(function()
	if Now.frozen and not Now.still_open then
		free_camera()
	end
	Now.still_open = false
end)

-- Natives work here on a reload or a removal, not on shutdown.
vise.on_unload(function(reason: string)
	if reason ~= "shutdown" then
		free_camera()
		Steal.pick.stop()
		Now.give_back()
		Talk.door.stop(true)
		if Steal.sale ~= nil then
			Steal.sale.close()
			Steal.sale.settle()
		end
		finish(nil, true)
	end
end)

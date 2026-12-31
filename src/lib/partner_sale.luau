-- "Car to sell": your partner drives the car to the nearest buyer by themselves, sells it there and the money comes in, as with the fence.
-- The game has no way in to its own sale from outside its shop menu, so the price is worked out here by the shop's own rules (row of the
-- price table, damage), the day's limit too, and the money goes in through the game's own bank transaction. The shop does not see these
-- sales: they have their own count, kept in your save, or in the mod's own file where the saves cannot be used. Only stolen cars; a car is gone before it is paid, and paid once.
-- SPDX-License-Identifier: GPL-3.0-or-later
return function(d: any): any
	local call, log, Steal = d.call, d.log, d.steal
	local function option(name: string, fallback: boolean): boolean
		local value = if d.settings ~= nil then d.settings(name) else nil
		return if type(value) == "boolean" then value else fallback
	end
	local Sale: any = {
		speed = 24.0, slow = 9.0,           -- m/s; the last stretch
		-- by the roads, round what stands there, no red lights; 0x4000 would hold them at the street's speed limit (20 km/h seen)
		flags = 0x10022F,
		slow_m = 60.0, park_m = 14.0, near_m = 45.0, give_up_m = 80.0,
		away_m = 120.0,                     -- lost from here on: the game took them away on their way, the trip goes on unseen
		drive_s = 1200.0, unseen = 16.0,    -- m/s for the part nobody sees
		name = "Better Partner Sales", limit = 15000,
		street = {},                        -- cars looked at and allowed
	}
	-- Pay 'n' Spray, all of them share one count of the day.
	local SHOPS = {
		{ -2703.9, 4013.3, 24.8, "Ambrosia" }, { -1828.9, 357.1, 3.4, "Balsero" }, { -632.4, -252.9, 3.0, "Downtown" },
		{ -6302.8, -665.8, 8.6, "Grassrivers" }, { -5746.9, 6637.1, 14.7, "Grayson" }, { -2965.9, -3442.3, 9.0, "Hamlet" },
		{ -2479.0, -6044.7, 3.1, "Key Lento" }, { -1134.3, 1208.3, 6.7, "La Perle" }, { -1077.5, 6522.1, 28.7, "Millport" },
		{ 1823.7, 917.3, 3.9, "Ocean Beach" }, { -6584.7, 3905.2, 0.0, "Port Gellhorn" }, { -1572.7, -1630.2, 3.7, "Salton" },
		{ -6428.3, -6280.7, 3.2, "Southwind" }, { -443.7, 1766.1, 3.1, "Stockyard" }, { 313.1, 3752.3, 10.0, "Waning Sands" },
		{ 1488.3, 2146.1, 5.5, "Washington Beach" }, { -4980.5, -3443.7, 4.5, "Watson Bay" },
			{ 135.0, 289.9, 2.9, "Waxman Island" },
		{ -4206.4, -264.9, 11.1, "West Vice-Dale" },
	}
	local MOSES = { -6443.2, 3284.5, 5.4, "Moses" }
	local OPENS = { [0x3A402C7E] = 0x9E77F306, [0xBCD8A25F] = 0x74113C00 } -- a tracker, and what lets you sell it
	-- none, basic, and one the shop never refuses
	local PLAIN = { [0] = true, [0xFFFFFFFF] = true, [0x8BC8BE8D] = true, [0x2147F71C] = true }

	local BARRED = { [0xFBC312FD] = true, [0xFDC63D86] = true, [0x58AA0CBE] = true }

	function Sale.buyer_label(buyer: any): string?
		if type(buyer) == "table" and type(buyer[4]) == "string" then
			return if buyer[4] == "Moses" then "Moses" else "Pay 'n' Spray (" .. buyer[4] .. ")"
		end
		return nil
	end

	local function open(id: number): boolean
		return call("UNLOCK::UNLOCK_IS_VISIBLE", "u32,i32->b", id, 0) == true
	end
	local function flat(h: string, to: any): number
		local p = d.position(h)
		return if p ~= nil then math.sqrt((p.x - to[1]) ^ 2 + (p.y - to[2]) ^ 2) else math.huge
	end

	-- The buyer for a car standing there: the nearest Pay 'n' Spray, Moses before those buy cars, nobody before Moses.
	function Sale.buyer(from: string): any
		if not open(0x9DEA54FB) then
			return if call("MISC::_CONDITION_IS_ACTIVE", "u32->b", 0x860D7A94) == true then MOSES else nil
		end
		local best, near = nil, math.huge
		for _, shop in SHOPS do
			local m = flat(from, shop)
			if m < near then
				best, near = shop, m
			end
		end
		return best
	end

	-- A car the game has registered to one of you: its record is a row of your inventory or your partner's. Seen in play: 0 on stolen cars and those of the street.
	function Sale.registered(car: string): boolean
		local inv, id = buffer.create(8), buffer.create(16)
		call("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", car, inv, id)
		local owner = buffer.readi32(inv, 0)
		return owner ~= 0 and owner ~= -1
	end

	-- Why the shop would not take it, or nil. `known`: you or your partner drove it before.
	function Sale.refusal(car: string, known: boolean): string?
		if Sale.registered(car) then
			return "sell_own" -- whatever else is known of it, the stolen mark included
		end
		local item = tonumber(call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->i32", car, Steal.TRACKER_SLOT))
		if item == nil then
			return "steal_unsure"
		elseif call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", car) ~= true
			and (known or call("VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "h->b", car) ~= true
			and call("VEHICLE::_VEHICLE_IS_KEY_LOCKED", "h->b", car) ~= true) then
			-- a car of yours is never taken to be sold. After a load the game has no "last car" (seen in play): the parked cars of the street need a key, yours do not
			return "sell_own"
		end
		item %= 4294967296
		-- cars of the story, as the shop tells them
		for hash, refused in { [0xEFBEAB71] = false, [0x50B8B193] = true, [0x4B4CB035] = true } do
			if call("DECORATOR::DECOR_EXIST_ON", "h,u32->b", car, hash) == true
				and call("DECORATOR::DECOR_GET_BOOL", "h,u32->b", car, hash) == refused then
				return "sell_story"
			end
		end
		if BARRED[(tonumber(call("DECORATOR::DECOR_GET_INT", "h,u32->i32", car, 0x45EEBD7D)) or 0) % 4294967296] then
			return "sell_story"
		end
		if not PLAIN[item] and not (OPENS[item] ~= nil and open(OPENS[item])) then
			return "steal_tracker"
		end
		return nil
	end

	-- (car, buyer, why not). The one aimed at, the one your partner drives, the one you look at, then the last one you drove.
	function Sale.choose(target: string?, me: string, partner: string): (string?, any, string?)
		local last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
		local own = call("PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", partner)
		local now = d.car_of(partner)
		local car = if target ~= nil and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", target) == true then target
			elseif now ~= nil and d.drives(partner, now) then now
			else Steal.looked_at(me, nil)
		if car == nil then
			for _, h in { last, own } do
				if d.alive(h) and d.apart(me, h) <= 60.0 then
					car = h
					break
				end
			end
		end
		if car == nil then
			return nil, nil, "no_car"
		end
		local buyer = Sale.buyer(car)
		if buyer == nil then
			return nil, nil, "sell_later"
		end
		local known = car == last or car == own or car == now
		local no = if Sale.trip ~= nil then "sell_busy" else Sale.refusal(car, known)
			or Steal.refusal(car, me, partner, known, 200.0) or Sale.closed(car, buyer)
		if no == nil and Sale.loaded ~= nil and Sale.loaded(car) then
			no = "sell_bags" -- the loot in the boot would go with the car
		end
		if no == nil then
			Sale.street[car] = true
		end
		return if no == nil then car else nil, buyer, no
	end

	-- What was sold, in the playthrough's own save: the day's start, the day's total here and at Moses', the models sold before.
	local function book(): any
		local gen, text, why = vise.gameui.save_get(Sale.name)
		if type(gen) ~= "number" then
			gen, text = -1, vise.storage.get(Sale.name)
		elseif why ~= nil then
			return nil
		end
		local b: any = { gen = gen, start = 0, shop = 0, moses = 0, models = {} }
		if type(text) == "string" then
			local start, shop, moses, models = string.match(text, "^1;(%d+);(%d+);(%d+);(.*)$")
			if start == nil then
				return nil
			end
			b.start, b.shop, b.moses = tonumber(start), tonumber(shop), tonumber(moses)
			for one in string.gmatch(models, "%x+") do
				table.insert(b.models, one)
			end
		end
		local now = tonumber(call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i64"))
		if now == nil or now <= 0 then
			return nil
		end
		if math.floor(math.abs(now - b.start) / 86400) ~= 0 then -- as the shop counts its day
			b.start, b.shop, b.moses = now - now % 86400 + 1, 0, 0
		end
		return b
	end
	local function limit(b: any, buyer: any): (number, number)
		if buyer ~= MOSES then
			return b.shop, Sale.limit
		end
		return b.moses, if open(0x84A9205D) then 30000 elseif open(0xD961C9C9) then 15000 else 5000
	end
	local function model(car: string): string
		return string.upper(string.gsub(tostring(call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)), "^0x", ""))
	end

	-- One row of the game's price table: what `item` costs under `kind`, in cash. Reads only.
	local function mem(a: number, n: number): buffer?
		local ok, b = pcall(vise.memory.read, a, n)
		return if ok then b else nil
	end
	local function u64(b: buffer, at: number): number
		return buffer.readu32(b, at + 4) * 4294967296 + buffer.readu32(b, at)
	end
	function Sale.row(item: number, kind: number): number?
		local base = tonumber(call("VISE::_GAME_IMAGE_BASE", "->u64"))
		local head = if base ~= nil then mem(base + 0xABB9AA8, 8) else nil
		local t = if head ~= nil and u64(head, 0) > 0xFFFF then mem(u64(head, 0) + 0x60, 16) else nil
		if t == nil then
			return nil
		end
		local list, low, high = u64(t, 0), 0, buffer.readu16(t, 8) - 1
		while low <= high do
			local mid = (low + high) // 2
			local e = mem(list + mid * 0x28, 0x28)
			if e == nil then
				return nil
			end
			local id = buffer.readu32(e, 0)
			if id == item then
				for i = 0, math.min(buffer.readu16(e, 0x20), 64) - 1 do
					local r = mem(u64(e, 0x18) + i * 0x30, 0x30)
					if r ~= nil and buffer.readu32(r, 0) == kind then
						for c = 0, math.min(buffer.readu16(r, 0x18), 8) - 1 do
							local one = mem(u64(r, 0x10) + c * 8, 8)
							if one ~= nil and buffer.readu32(one, 0) == 0x7C407083 then
								return buffer.readu32(one, 4)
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

	-- The shop's price, damage taken off. Fitted parts are not counted: such a car brings a little less than you would get.
	function Sale.price(car: string, b: any): number?
		local function key(v: any): number return (tonumber(v) or 0) % 4294967296 end
		local function num(v: any): number return tonumber(v) or 0.0 end
		local item = key(call("VEHICLE::_GET_ITEM_VARIANT", "u32->i32",
			key(call("VEHICLE::_GET_CURRENT_VEHICLE_ITEM", "h->i32", car))))
		local kind = if table.find(b.models, model(car)) ~= nil then 0x8B79220E -- a model sold before brings less
			elseif call("MISC::_CONDITION_IS_ACTIVE", "u32->b", 0x63F7F2EB) == true then 0xE93EDD98 else 0xF6F67907
		local p = Sale.row(item, kind) or Sale.row(item, 0x30AA1CF3)
		if p == nil or p <= 0 then
			return nil
		end
		if call("UNLOCK::UNLOCK_IS_UNLOCKED", "u32,i32->b", 0x1BAD7D5, 0) == true
			and call("UNLOCK::UNLOCK_IS_UNLOCKED", "u32,i32->b", 0x4746FC61, 0) == true then
			p += math.floor(p * 0.1)
		end
		local hurt = (1.5 * num(call("VEHICLE::_GET_VEHICLE_ENGINE_DAMAGE_LEVEL", "h->f32",
			car)) + num(call("VEHICLE::_GET_VEHICLE_BODY_DAMAGE_LEVEL", "h->f32", car))
			+ 5.0 * num(call("VEHICLE::_GET_VEHICLE_PART_RELATIVE_DAMAGE_TOTAL", "h->f32", car))
			+ (if num(call("VEHICLE::_GET_VEHICLE_PART_GROUP_DAMAGE", "h,u32->f32", car, 0xBF7DCC43)) > 0 then 0.2
				else 0.0)) / 0.77 * math.sqrt(1000.0)
		if hurt ~= hurt then
			return nil
		end
		local off = math.clamp(math.floor(hurt), 0, 20000)
		off = math.min(if off <= 25 then 0 else off, math.floor(p * 0.5))
		off -= off % 5
		p -= off
		return p - p % 5
	end

	local function room(): number -- what the bank still takes
		return tonumber(call("VISE::_BANK_ROOM", "->i64")) or -1
	end
	-- Pays in. With the buyer's name when VISE takes one; the original VISE takes the sum alone and refuses the rest before
	-- anything is paid. -1: the bank is busy, or cannot.
	local function pay(t: any): number
		if not Sale.plain then
			local n = call("VISE::_BANK_CREDIT", "i64,u32,u32->i64", t.price, if t.buyer == MOSES then 0 else 0x727D30EC, 0)
			if n ~= nil then
				return tonumber(n) or -1
			end
			Sale.plain = true
		end
		return tonumber(call("VISE::_BANK_CREDIT", "i64->i64", t.price)) or -1
	end

	-- Why there is no sale today, or nil.
	function Sale.closed(car: string, buyer: any): string?
		local b = book()
		if b == nil or Sale.dead then
			return "failed"
		end
		local sold, most = limit(b, buyer)
		if sold >= most then
			return "sell_limit"
		end
		local p = Sale.price(car, b)
		return if p == nil then "sell_story" elseif room() < p then "failed" else nil
	end

	local function drive(j: any)
		local s, at = j.steal, j.steal.sale
		s.since, s.still, s.pace = 0.0, 0.0, nil
		call("PED::SET_DRIVER_ABILITY", "h,f32->", j.partner, 1.0)
		call("PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", j.partner, 1.0)
		call("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->", j.partner, s.car, at[1], at[2], at[3],
			Sale.speed, 0, 0, Sale.flags, 5.0, 25.0)
	end
	local function stop(j: any)
		j.steal.since = 0.0
		call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", j.steal.car, 6.0, 2, false, false)
		Steal.stay(j)
	end

	function Sale.go(j: any)
		local s = j.steal
		local b = book()
		if call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", s.car) ~= true then
			if not Sale.street[s.car] then
				b = nil -- not known for a car of the street: no price, no sale
				log("sale: not a stolen car, called off")
			else
				call("VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", s.car, true) -- taken unlocked, the game does not say so
			end
		end
		s.price = if b ~= nil then Sale.price(s.car, b) else nil
		s.gen, s.model = if b ~= nil then b.gen else nil, model(s.car)
		log(string.format("sale: to %s, %.0f m, worth $%s, stolen %s", s.sale[4], flat(s.car, s.sale), tostring(s.price),
			tostring(call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", s.car))))
		s.retries, s.told, s.you, s.left = 0, 0.0, 0.0, flat(s.car, s.sale)
		Sale.fenced, Sale.buyer_name = nil, nil
		drive(j)
	end

	-- One step on the way, whether you follow or not. (goes on, key, clear) as the car orders give it.
	function Sale.step(j: any, me: string, dt: number, mine: string?): (boolean, string?, boolean?)
		local s = j.steal
		if s.price == nil then
			return false, "failed", true
		end
		local v = tonumber(call("ENTITY::GET_ENTITY_SPEED", "h->f32", s.car)) or 0.0
		local left = flat(s.car, s.sale)
		if s.apart and s.left ~= nil and math.abs(left - s.left) > 200.0 then
			return true -- the game has just put them and the car away somewhere else: the trip counts from where they were
		end
		s.left, s.you = left, if mine == s.car then 0.0 else d.apart(me, s.car)
		s.still = if v < 0.5 then s.still + dt else 0.0
		-- At the wheel: part on purpose, by the game's own "part and take the vehicle" (the mod gives it unseen when it sees `part`).
		-- Without it the game takes them for lost at 250 m, writes "I can't see you any more" and makes you wait before you can meet
		-- again. On foot they would run off without the car. For a while after meeting again the game refuses it. All seen in play.
		s.part_t = (s.part_t or 10.0) + dt
		if not s.apart then
			s.apart = call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == false
			if s.apart then
				log(string.format("sale: parted %s, %.0f m from you", if s.parts ~= nil and s.you < 200.0 then "on purpose"
					else "by the game", s.you))
			elseif s.you < 100.0 and s.part_t >= 4.0 and mine ~= s.car and (s.parts or 0) < 4 then
				s.part_t, s.parts, s.part = 0.0, (s.parts or 0) + 1, true
			end
		end
		-- Once apart the game gives them a way of its own, 2 km from the shop (seen in play): sent to the shop again, at once and
		-- whenever they stray.
		if s.apart and not s.parking then
			s.best = math.min(s.best or left, left)
			s.lone = (s.lone or 0.0) + dt
			if s.lone >= 1.0 and not s.led or left > s.best + 80.0 and s.since > 10.0 then
				log(string.format("sale: %s, sent to the shop, %.0f m left", if s.led then "strayed" else "alone now", left))
				s.led, s.best = true, left
				drive(j)
			end
		end
		s.told += dt
		if s.told >= 5.0 then
			s.told = 0.0
			log(string.format("sale: %.0f m left, %.0f km/h, %.0f m from you", left, v * 3.6, s.you))
		end
		s.about = if left <= Sale.near_m then (s.about or 0.0) + dt else 0.0 -- circling by the shop, five minutes seen in play
		if s.parking then
			if s.still >= 0.75 then
				log(string.format("sale: parked %.0f m from %s", left, s.sale[4]))
				Steal.to(j, "leave")
				s.tried = 1
				Steal.out(j)
			elseif s.since > 5.0 then
				stop(j)
			end
		elseif left <= Sale.park_m + v * 0.5 or s.about >= 20.0 or left <= Sale.near_m and s.still >= 3.0
			or left <= Sale.give_up_m and s.still >= 6.0 and s.retries >= 2 then
			s.parking = true
			stop(j)
		elseif s.age > Sale.drive_s then
			return false, "bring_stuck", true
		elseif s.still >= 8.0 then
			if mine == s.car or s.you > 8.0 then -- else you stand in their way (seen in play): they wait for you to move
				s.retries += 1
			end
			if s.retries > 30 then -- a red light with cars in front took more than two minutes (seen in play)
				return false, "bring_stuck", true
			end
			log("sale: stopped, sent again")
			drive(j)
		else
			s.mark = s.mark or left
			if v > 5.0 and s.since > 20.0 or left < s.mark - 30.0 then -- they do get closer
				s.retries, s.mark = 0, math.min(left, s.mark)
			end
			local pace = if left < Sale.slow_m then Sale.slow else Sale.speed
			if pace ~= s.pace and s.since > 0.5 then
				s.pace = pace
				call("TASK::SET_DRIVE_TASK_CRUISE_SPEED", "h,f32->", j.partner, pace)
			end
		end
		return true
	end

	-- Your partner is no longer at the wheel: far from you the game took them away on their way, and the trip goes on unseen.
	-- At the shop they got out. Anything else (dead, thrown out, wrecked) is no sale. True when it goes on.
	function Sale.away(j: any): boolean
		local s = j.steal
		if s == nil or s.sale == nil or s.price == nil or Sale.trip ~= nil or (s.stage ~= "deliver" and s.stage ~= "leave") then
			return false
		end
		if call("ENTITY::DOES_ENTITY_EXIST", "h->b", j.partner) == true
			and call("ENTITY::IS_ENTITY_DEAD", "h->b", j.partner) == true then
			return false
		end
		s.apart = s.apart or call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == false
		if s.stage == "deliver" and s.you < Sale.away_m and not (s.apart and (not d.alive(s.car) or d.apart(j.partner,
			s.car) > 500.0)) then
			return false
		end
		Sale.trip = { car = s.car, price = s.price, gen = s.gen, model = s.model, buyer = s.sale, clock = 0.0, wait = 0.0,
			needs = if s.stage == "leave" then 4.0 else math.clamp(s.left / Sale.unseen, 20.0, 240.0) }
		log(string.format("sale: goes on out of sight, %.0f m left, %.0f s", s.left, Sale.trip.needs))
		return true
	end

	local function empty(car: string): boolean
		for seat = -1, 2 do
			if call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", car, seat) ~= true then
				return false
			end
		end
		return true
	end

	-- True once the car is no longer in the world.
	local function taken(t: any, me: string?): boolean
		if not d.valid(t.car) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", t.car) ~= true then
			return true
		end
		if t.asked == nil and me ~= nil and t.wait >= (t.tell or 5.0) then
			t.tell = t.wait + 60.0
			log(string.format("sale: the car is still there, empty %s, stolen %s, %.0f m from you", tostring(empty(t.car)),
				tostring(call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", t.car)), d.apart(me, t.car)))
		end
		if t.asked == nil and me ~= nil and empty(t.car) and call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", t.car) == true
			and (d.apart(me, t.car) > 40.0 or t.wait > 20.0 and d.apart(me, t.car) > 6.0) then
			if room() < t.price then
				return false -- never taken when it cannot be paid
			end
			t.asked = true
			-- without it, removing a car of the street crashes
			call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", t.car, true, true)
			local b = buffer.create(16)
			buffer.writestring(b, 0, t.car)
			call("VEHICLE::DELETE_VEHICLE", "buf->", b)
		end
		return false
	end

	-- A card sent while your phone is out never shows (seen in play), so the message waits for it to be put away.
	function Sale.phone_out(): boolean
		local ok, out = pcall(function()
			return (vise.gameui :: any).phone.is_open()
		end)
		return ok and out == true
	end

	-- The text goes in your partner's own conversation too, with two answers, as after the fence. It lives in memory: nothing goes in the save.
	local ANSWERS = { "Let's meet up!", "Great! I'll see you later.", { "Yeah omw", "On my way" }, "See you in a bit." }
	local function text(s: string): buffer
		local b = buffer.create(#s + 1)
		buffer.writestring(b, 0, s)
		return b
	end
	local function sms(who: number, said: string, mine: boolean)
		Sale.count = (Sale.count or 0) + 1
		call("VISE::_SMS_SEND", "u32,buf,i32,u32->u32", who, text(said), if mine then 1 else 0, 0)
	end
	local function choices(who: number, said: string)
		call("VISE::_SMS_SET_REPLIES", "u32,buf->i32", who, text(said))
	end
	local function story(who: number): boolean
		if d.resolve ~= nil and d.resolve("VISE::_SMS_STORY_THREAD") == nil then
			return false
		end
		local ok, has = pcall(call, "VISE::_SMS_STORY_THREAD", "u32->b", who)
		return ok and has == true
	end
	local function contact(): number?
		if Sale.contact ~= nil then
			return Sale.contact
		end
		local ok, id, err = pcall(function()
			if d.contact ~= nil then
				return d.contact("Better Partner", "Sale replies")
			end
			return vise.gameui.phone_contact_add("Better Partner", "Sale replies", "0x0000000000000000")
		end)
		if ok and type(id) == "number" and id > 0 then
			Sale.contact = id
			return id
		end
		log("sale: could not add Better Partner SMS contact: " .. tostring(if ok then err or id else id))
		return nil
	end
	function Sale.ask(who: number, said: string, supported: boolean?)
		if not option("prompts", true) then
			return
		end
		if supported == nil then
			supported = story(who)
		end
		if not supported then
			if option("sale_contact", false) then
				local id = contact()
				if id ~= nil then
					who = id
				else
					return
				end
			else
				log("sale: no conversation to answer in")
				return
			end
		end
		if not supported then
			log("sale: question is in the Better Partner SMS contact")
		end
		if supported and not Sale.awake then
			Sale.awake = true
			pcall(function()
				local ui = vise.gameui :: any
				local id = ui.phone_contact_add(".", "", "0x0000000000000000")
				if id then
					ui.phone_contact_remove(id)
				end
			end)
		end
		if (Sale.count or 0) > 10 then
			call("VISE::_SMS_CLEAR_THREAD", "u32->b", who)
			Sale.count = 0
		end
		local a = ANSWERS
		sms(who, said, false)
		choices(who, a[1] .. "\n" .. a[2])
		Sale.chat = { who = who, a = a, t = 0.0, poll = 0.0, dedicated = not supported }
		if supported then
			log("sale: the question is in the conversation")
		end
	end
	function Sale.close()
		if Sale.contact == nil then
			return
		end
		local id = Sale.contact
		call("VISE::_SMS_CLEAR_THREAD", "u32->b", id)
		local ok, removed, err = pcall(function()
			if d.remove_contact ~= nil then
				return d.remove_contact(id)
			end
			return vise.gameui.phone_contact_remove(id)
		end)
		if not ok or removed ~= true then
			log("sale: could not remove Better Partner SMS contact: " .. tostring(if ok then err or removed else removed))
		else
			Sale.contact = nil
		end
		if Sale.chat ~= nil and Sale.chat.dedicated then
			Sale.chat, Sale.want = nil, nil
		end
	end

	-- After a yes: the game's own "Meet up" (a call, about half a minute), or its "call for backup" when you are in trouble.
	local function come(c: any, dt: number)
		if c.said and Sale.phone_out() then
			return -- nothing can be asked with the phone in hand: that time does not count
		end
		c.t += dt
		c.press -= dt
		if c.t > 360.0 then
			log("sale: they could not come")
			Sale.chat, Sale.want = nil, nil
		elseif c.said and c.press <= 0.0 then
			c.press = 10.0 -- greyed for about two minutes after you part (seen in play): asked again until it is taken
			Sale.want = true
			log("sale: asking the game to bring them")
		end
	end

	function Sale.taken() -- the game took it: they are on their way
		if Sale.chat ~= nil then
			Sale.chat.press = 60.0
		end
	end

	local function chat(dt: number)
		local c = Sale.chat
		if call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == true then
			log("sale: together again" .. (if c.come then string.format(", %.0f s after the answer", c.t) else ""))
			choices(c.who, "")
			Sale.chat, Sale.want = nil, nil
		elseif c.come then
			if c.said == nil and c.t > 4.0 then -- the time the game's own partner takes to write
				c.said = true
				sms(c.who, c.a[3][math.random(#c.a[3])], false)
			end
			come(c, dt)
		else
			c.t += dt
			c.poll -= dt
			if c.poll > 0.0 then
				return
			end
			c.poll = 0.2
			local picked = call("VISE::_SMS_POLL_REPLY", "u32,i32->i32,u32", c.who, -3)
			if picked ~= 0 and picked ~= 1 then
				if c.t > 60.0 then -- the game's own delay after the fence, seen twice in play
					log("sale: no answer, they say so and go their own way")
					choices(c.who, "")
					sms(c.who, c.a[4], false)
					if not Sale.phone_out() then
						Sale.card(c.who, c.a[4])
					end
					Sale.chat = nil
				end
				return
			end
			log("sale: you answered " .. (if picked == 0 then "yes" else "no"))
			choices(c.who, "")
			sms(c.who, c.a[picked + 1], true)
			if picked == 0 then
				c.come, c.t, c.press = true, 0.0, 0.0
			else
				Sale.chat = nil -- nothing more is said, as after the fence
			end
		end
	end

	-- The money, then the day's count. Nil when the bank did not take it.
	local function book_in(t: any, b: any): number?
		local paid = pay(t)
		if paid < 0 then
			return nil
		end
		Sale.buyer_name = Sale.buyer_label(t.buyer)
		Sale.trip = nil
		if t.buyer == MOSES then
			b.moses += paid
		else
			b.shop += paid
		end
		if table.find(b.models, t.model) == nil then
			table.insert(b.models, t.model)
			if #b.models > 200 then
				table.remove(b.models, 1)
			end
		end
		local note = string.format("1;%d;%d;%d;%s", b.start, b.shop, b.moses, table.concat(b.models, ","))
		local kept: any = nil
		if b.gen < 0 then
			vise.storage.set(Sale.name, note)
			kept = vise.storage.get(Sale.name) == note
		else
			kept = vise.gameui.save_set(Sale.name, b.gen, note)
		end
		log(string.format("sale: sold to %s for $%d, today $%d, noted %s", t.buyer[4], paid, if t.buyer == MOSES then b.moses
			else b.shop, tostring(kept)))
		return paid
	end
	-- The mod stops or is reloaded: a car already gone is paid now, or it never would be.
	function Sale.settle()
		local t = Sale.trip
		local b = if t ~= nil and t.gone then book() else nil
		if b ~= nil and b.gen == t.gen then
			book_in(t, b)
		end
	end

	function Sale.tick(dt: number, me: string?)
		if Sale.chat ~= nil then
			chat(dt)
		end
		local note = Sale.note
		if note ~= nil then
			note.wait += dt
			note.calm = if Sale.phone_out() then 0.0 else note.calm + dt
			if note.calm >= 1.0 or note.wait > 120.0 then
				Sale.note = nil
				Sale.send()
			end
		end
		local t = Sale.trip
		if t == nil then
			return
		end
		local now = tonumber(call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i64")) or 0
		if now < (t.now or 0) then
			log("sale: an older save was loaded, nothing is paid")
			Sale.trip = nil
			return
		end
		t.now = now
		t.clock += dt
		if t.clock < t.needs then
			return
		end
		t.wait += dt
		t.since = (t.since or 1.0) + dt
		if t.since < 1.0 then
			return
		end
		t.since = 0.0
		if t.wait > 180.0 then
			Sale.dead = t.gone == true -- a bank that never answers: no other car is taken for nothing
			log("sale: called off, " .. (if t.gone then "the bank did not answer" else "the car is still there"))
			Sale.trip = nil
			if Sale.lost ~= nil then
				Sale.lost()
			end
			return
		end
		local b = book()
		if b == nil then
			return
		elseif b.gen ~= t.gen then
			log("sale: another save was loaded, nothing is paid")
			Sale.trip = nil
			return
		end
		if not t.gone then
			t.gone = taken(t, me)
			t.wait = if t.gone then 0.0 else t.wait -- the bank gets its own time: the car is gone, it must be paid
			return
		end
		local paid = book_in(t, b)
		if paid == nil then
			return -- the game's bank is busy: asked again
		end
		if paid > 0 and Sale.paid ~= nil then
			Sale.paid(paid)
		end
	end
	-- Your partner writes that it is sold and asks whether to come. "Meet up" on the wheel is the yes; saying nothing is the no.
	local WORDS = { "I sold the car. I can meet you, or see you later.", "It's sold. I can meet you, or see you later.",
		"Car's sold. I can meet you, or see you later." }
	local NAMES = { [0x072B3FF4] = "Jason", [0xD058819F] = "Lucia" }
	-- as in the game's own conversations
	local FACES = { [0x072B3FF4] = "0xAFDFB932A8245058", [0xD058819F] = "0x2B1E7A738B07F219" }
	function Sale.busy(): boolean
		return Sale.trip ~= nil or Sale.note ~= nil or Sale.chat ~= nil
	end
	function Sale.write(): boolean
		if Sale.fenced then -- they left with bags, by the game's own trip to the fence: the game writes when that is done
			Sale.fenced = nil
			log("sale: the game writes once the bags are sold")
			return true
		end
		if call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") == false and Sale.phone_out() then
			log("sale: your phone is out, the message waits")
			Sale.note = { wait = 0.0, calm = 0.0 }
			return true
		end
		return Sale.send()
	end
	function Sale.card(who: number, said: string): any
		if not option("prompts", true) or not option("sale_notice", true) then
			return nil
		end
		local name = text(if who == Sale.contact then "Better Partner" else NAMES[who] or "")
		local face = FACES[who]
		if face == nil then
			return call("VISE::_PHONE_NOTIFY", "u32,buf,buf,buf,u32->u32", who, name, name, text(said), 1)
		end
		local ok, id = pcall(call, "VISE::_PHONE_NOTIFY", "u32,buf,buf,buf,u32,u64,u32->u32", who, name, name, text(said), 1,
			face, 5000)
		if ok and (tonumber(id) or 0) ~= 0 then
			return id
		end
		return call("VISE::_PHONE_NOTIFY", "u32,buf,buf,buf,u32->u32", who, name, name, text(said), 1) -- without the face
	end
	function Sale.send(): boolean
		local who = (tonumber(call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")) or 0) % 4294967296
		local name = NAMES[who]
		if name == nil or call("PLAYER::_IS_SWITCH_PARTNER_ACTIVE", "->b") ~= false then
			return false -- still with you: nothing to ask
		end
		local all = WORDS
		Sale.said = (Sale.said or math.random(#all)) % #all + 1
		local line = all[Sale.said]
		if Sale.buyer_name ~= nil then
			line = "I sold the car to " .. Sale.buyer_name .. ". I can meet you, or see you later."
		end
		local supported = story(who)
		local hint = option("wheel_hint", true) and supported == false
		local notice = if hint then line .. " Use Meet up on the wheel." else line
		-- 1: a text message. Kept in memory only, nothing goes in your save.
		local id = Sale.card(who, notice)
		if option("prompts", true) and option("sale_notice", true) then
			log("sale: message from " .. name .. ", " .. tostring(id) .. ": " .. notice)
		else
			log("sale: notification disabled")
		end
		Sale.ask(who, line, supported)
		return true
	end
	return Sale
end

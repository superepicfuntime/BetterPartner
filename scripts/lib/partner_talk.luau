-- Spoken exchanges for Better Partner: who says what, when, never twice in a row, never over someone else.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- The lines are in partner_talk_scenes.luau (made by make_scenes.py). The mod hands over its own `call`.
-- Nothing here ever makes an order wait, and nothing cuts a line that is playing.

local ok_data, DATA = pcall(require, "partner_talk_scenes")
if not ok_data or type(DATA) ~= "table" then
	DATA = {}
end

local T: any = {}

-- Everything that can be tuned. chance: 0..1, gap: seconds before the same kind may speak again.
T.SETTINGS = {
	gap_s = 0.25,          -- between two lines of an exchange
	heard_s = 1.2,         -- an accepted line not heard by then was silent
	line_s = 15.0,         -- longest line
	tries = 4,             -- lines tried when the game refuses
	reach_m = 40.0,        -- further apart the partner says nothing
	order_wait_s = 5.0,    -- how long an order's exchange waits for a silence
	over_wait_s = 10.0,
	event_wait_s = 3.0,
	yield_s = 1.5,         -- after a choice of the game: its own lines first
	between_s = 8.0,       -- between two things nobody asked for
	same_line_s = 90.0,    -- a line said less than this ago is avoided, whatever the scene
	you_speak = 0.65,      -- your character says the order too; else only the answer
	you_again_s = 20.0,    -- not twice for the same order in that time
	answers = 0.95,
	done = 0.8,
	same_no_s = 10.0,      -- the same reason is not said again sooner
	-- fresh: glass, a lock, the loot goes on
	during = { first = 12.0, every = 25.0, chance = 0.3, gap = 45.0, most = 2, fresh = 0.6 },
	events = {
		fight_over = { chance = 0.7, gap = 60.0 }, police_start = { chance = 0.6, gap = 120.0 },
		police_lost = { chance = 0.8, gap = 60.0 }, crash = { chance = 0.5, gap = 45.0 },
		player_hurt = { chance = 0.4, gap = 90.0 }, partner_hurt = { chance = 0.5, gap = 60.0 },
		big_haul = { chance = 1.0, gap = 30.0 }, first_bag = { chance = 0.8, gap = 30.0 },
		long_search = { chance = 0.6, gap = 90.0 }, got_in = { chance = 0.25, gap = 240.0 },
		got_out = { chance = 0.15, gap = 240.0 }, together_again = { chance = 0.6, gap = 180.0 },
	} :: { [string]: { chance: number, gap: number } },
	-- quiet: nobody spoke for that long; every: seconds between two chances
	idle = {
		walk = { quiet = 120.0, every = 180.0, chance = 0.4 },
		drive = { quiet = 120.0, every = 180.0, chance = 0.4 },
		wait = { quiet = 120.0, every = 180.0, chance = 0.4 },
	} :: { [string]: { quiet: number, every: number, chance: number } },
	big_haul = 5000,
}

-- Ends that are not failures; and the texts a line may replace (only when a line about that very reason is spoken).
local GOOD = { done = true, boot_done = true, boot_part = true, steal_parked = true, bring_ready = true, bring_seat = true,
	ready_sell = true, looted = true }
T.COVER = { no_loot = "reason", no_car = "reason", bring_ready = "reason", bring_seat = "reason", failed = "any" }

local call: any, log: any, show: any, story: any, enemies: any, holds: any, cash: any = nil, nil, nil, nil, nil, nil, nil
local S: any = nil

local function fresh()
	S = { t = 0.0, run = nil, queue = {}, bad = {}, silent = {}, used = {}, last = {}, serial = {}, cooled = {}, asked = {},
		no = {}, vars = {}, said = {},
		cur = nil, w = nil, poll = 1.0, spoke = 0.0, free = 0.0, ev = {}, idle_at = -1000.0, game = nil, blocked = 0.0 }
end
fresh()
T.state = function(): any
	return S
end

-- Other scenes than the file's (tests).
function T.load(data: any)
	DATA = data
	table.clear(T.pools)
end

function T.setup(o: any)
	call, log, show, story, enemies, holds, cash = o.call, o.log, o.show, o.story, o.enemies, o.holds, o.cash
	T.random = o.random or math.random
	fresh()
end

-- ---------------------------------------------------------------- what is going on
local function num(v: any): number
	return if type(v) == "number" then v else tonumber(v) or 0
end

local function car_of(ped: string): string?
	if call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) ~= true then
		return nil
	end
	local car = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
	return if type(car) == "string" and vise.native.handle_valid(car) then car else nil
end

local function ped_of(name: string): string?
	local h = call(name, "->h")
	return if type(h) == "string" and vise.native.handle_valid(h) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
		and call("ENTITY::IS_ENTITY_DEAD", "h->b", h) == false then h else nil
end

local function look(): any
	local me, pal = ped_of("PLAYER::PLAYER_PED_ID"), ped_of("PLAYER::_GET_PARTNER_PED")
	if me == nil or pal == nil or me == pal then
		return nil
	end
	local old = if S.w ~= nil and S.w.me == me and S.w.pal == pal then S.w else nil
	if old == nil and S.w ~= nil then
		S.queue, S.run, S.game = {}, nil, nil -- someone else is played now
	end
	local w: any = { me = me, pal = pal, at = S.t }
	if old ~= nil then
		w.voice = old.voice
	else
		-- 072B3FF4 is Jason, D058819F is Lucia: the partner tells who the player is.
		local h = num(call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")) % 4294967296
		local lucia = if h == 0x072B3FF4 then true elseif h == 0xD058819F then false
			else call("PED::IS_PED_MALE", "h->b", me) == false
		w.voice = if lucia then { p = "L", b = "J" } else { p = "J", b = "L" }
	end
	w.stars = num(call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me))
	local ax, ay, az = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
	local bx, by, bz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pal, true)
	w.x, w.y, w.z = num(ax), num(ay), num(az)
	w.apart = math.sqrt((w.x - num(bx)) ^ 2 + (w.y - num(by)) ^ 2 + (w.z - num(bz)) ^ 2)
	w.foes = num(enemies(me, { x = w.x, y = w.y, z = w.z }, 40.0)) + num(enemies(pal, { x = num(bx), y = num(by), z = num(bz) },
		40.0))
	w.car, w.pal_car = car_of(me), car_of(pal)
	w.speed = if w.car ~= nil then num(call("ENTITY::GET_ENTITY_SPEED", "h->f32", w.car)) * 3.6 else 0.0
	w.hp, w.pal_hp = num(call("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)), num(call("ENTITY::GET_ENTITY_HEALTH", "h->i32", pal))
	w.hurt_at = if old ~= nil and w.hp < old.hp then S.t else if old ~= nil then old.hurt_at else -1000.0
	w.pal_hurt_at = if old ~= nil and w.pal_hp < old.pal_hp then S.t else if old ~= nil then old.pal_hurt_at else -1000.0
	w.moved = if old == nil then 0.0 else math.sqrt((w.x - old.x) ^ 2 + (w.y - old.y) ^ 2)
	w.still = if old ~= nil and w.moved < 0.05 then old.still + (S.t - old.at) else 0.0
	return w
end

-- One word of `needs`. Only asked when a scene wants it.
local NEEDS: { [string]: (any, any, any) -> any } = {
	police = function(w) return w.stars end,
	enemies = function(w) return w.foes end,
	hurt = function(w) return S.t - w.hurt_at <= 10.0 end,
	partner_hurt = function(w) return S.t - w.pal_hurt_at <= 10.0 end,
	indoors = function(w)
		return num(call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", w.me)) ~= 0
	end,
	on_foot = function(w) return w.car == nil end,
	driving = function(w)
		return w.car ~= nil and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", w.car, -1) == w.me
	end,
	passenger = function(w)
		return w.car ~= nil and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", w.car, -1) ~= w.me
	end,
	same_car = function(w) return w.car ~= nil and w.car == w.pal_car end,
	partner_driving = function(w)
		return w.pal_car ~= nil and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", w.pal_car, -1) == w.pal
	end,
	partner_in_car = function(w) return w.pal_car ~= nil end,
	partner_on_foot = function(w) return w.pal_car == nil end,
	speed = function(w) return w.speed end,
	near = function(w) return w.apart < 12.0 end,
	far = function(w) return w.apart > 40.0 end,
	apart = function(w) return w.apart end,
	water = function(w) return call("ENTITY::IS_ENTITY_IN_WATER", "h->b", w.me) == true end,
	night = function(_w)
		local h = call("CLOCK::GET_CLOCK_HOURS", "->i32")
		return type(h) == "number" and (h >= 21 or h < 6)
	end,
	day = function(_w)
		local h = call("CLOCK::GET_CLOCK_HOURS", "->i32")
		return type(h) == "number" and h >= 6 and h < 21
	end,
	partner_bag = function(w) return holds(w.pal) == true end,
	stolen_car = function(w) return w.car ~= nil and call("VEHICLE::IS_VEHICLE_STOLEN", "h->b", w.car) == true end,
	loot = function(_w, j) return if j ~= nil then num(j.value) + num(j.took) else 0 end,
	cash = function(_w, j) return if j ~= nil then num(j.took) else 0 end,
	pieces = function(_w, j) return if j ~= nil then num(j.pieces) else 0 end,
	full = function(_w, j) return j ~= nil and j.full == true end,
	purse = function(_w, j) return j ~= nil and j.purse == true end,
	target_male = function(_w, j) return j ~= nil and j.target ~= nil and call("PED::IS_PED_MALE", "h->b", j.target) == true end,
	target_female = function(_w, j) return j ~= nil and j.target ~= nil
		and call("PED::IS_PED_MALE", "h->b", j.target) == false end,
	bag_cash = function() -- reading the bags is slow, they change slowly
		if S.cash_at == nil or S.t - S.cash_at > 20.0 then
			S.cash_at, S.has_cash = S.t, cash ~= nil and cash() == true
		end
		return S.has_cash
	end,
	goods = function(_w, _j, what) return S.cur ~= nil and S.cur.goods == what end,
	smashed = function(_w, j) return if S.cur ~= nil and S.t - (S.cur.smash_at or -99) <= 20.0 then num(j.smashed) else 0 end,
	locked = function(_w, j) return if S.cur ~= nil and S.t - (S.cur.lock_at or -99) <= 20.0 then num(j.locked) else 0 end,
	resumed = function() return S.cur ~= nil and S.t - (S.cur.calm_at or -99) <= 20.0 end,
	picking = function(w, j)
		return j ~= nil and j.steal ~= nil and j.steal.car ~= nil
			and call("PED::_IS_PED_STEALING_VEHICLE", "h,h->b", w.pal, j.steal.car) == true
	end,
	give = function(_w, j, what) return j ~= nil and j.kind ~= nil and not j.back and (what == "any" or what == j.kind) end,
	take = function(_w, j, what) return j ~= nil and j.kind ~= nil and j.back == true and (what == "any" or what == j.kind) end,
	seconds = function(_w, _j) return if S.cur ~= nil then S.t - S.cur.from else 0 end,
}
T.NEEDS = NEEDS

local function need(word: string, w: any, reason: string?): boolean
	local no, name, op, n = string.match(word, "^(!?)([%a_]+)([<>]?=?)(.*)$")
	local yes
	if name == "reason" or string.sub(word, 1, 7) == "reason:" or string.sub(word, 1, 8) == "!reason:" then
		no = if string.sub(word, 1, 1) == "!" then "!" else ""
		yes = string.match(word, ":(.*)$") == reason
	else
		local ask = if name ~= nil then NEEDS[name] else nil
		if ask == nil then
			return false
		end
		w.memo = w.memo or {}
		local v: any = w.memo[word]
		if v == nil then
			v = ask(w, if S.cur ~= nil then S.cur.job else nil, string.match(word, ":(.*)$"))
			w.memo[word] = v
		end
		if op == ">=" then
			yes = num(v) >= num(n)
		elseif op == "<" then
			yes = num(v) < num(n)
		else
			yes = v == true or type(v) == "number" and v > 0
		end
	end
	return if no == "!" then not yes else yes
end

-- ---------------------------------------------------------------- the scenes
local pools: { [string]: { any } } = {}
T.pools = pools
local function pool(key: string): { any }
	local p = pools[key]
	if p ~= nil then
		return p
	end
	p = {}
	pools[key] = p
	for _, row in string.split(DATA[key] or "", "\n") do
		local f = string.split(row, "\t")
		if #f >= 8 then -- f[1]: the exchange's group; memory goes by it, its versions count as one
			local s: any = { id = f[1], tone = f[2], player = f[3], weight = num(f[4]), cooldown = num(f[5]), pick = f[6] == "k",
				needs = if f[7] ~= "" then string.split(f[7], ",") else {}, lines = {},
					fresh = string.find(f[7], "%f[%a]smashed") ~= nil or string.find(f[7], "%f[%a]locked") ~= nil
					or string.find(f[7], "resumed", 1, true) ~= nil or string.find(f[7], "picking", 1, true) ~= nil,
					reason = string.find(f[7], "reason:", 1, true) ~= nil and string.find(f[7], "!reason:", 1, true) == nil }
			for _, one in string.split(f[8], ";") do
				local who, voice, hash, vars = string.match(one, "^([pb])([JL])(%x+):(.+)$")
				if who ~= nil then
					local list: { number } = {}
					for _, v in string.split(vars :: string, ",") do
						table.insert(list, num(v))
					end
					table.insert(s.lines, { who = who, voice = voice, hash = tonumber(hash :: string, 16), vars = list,
						key = voice :: string .. hash :: string })
				end
			end
			table.insert(p, s)
		end
	end
	return p
end

local function tone(w: any): { string }
	if w.foes > 0 then
		return { "combat", "intense", "calm" }
	elseif w.stars >= 2 or S.t - w.hurt_at <= 10.0 or S.t - w.pal_hurt_at <= 10.0 then
		return { "intense", "calm" }
	elseif w.stars == 1 then
		return { "lowkey", "stealth", "calm" }
	end
	return { "calm" }
end

-- The lines of a scene for the two who are there, or nil when it cannot be said now.
local function lines_of(s: any, w: any): { any }?
	local out: { any } = {}
	for _, l in s.lines do
		if w.voice[l.who] == l.voice then
			if S.bad[l.key] or l.who == "b" and w.apart > T.SETTINGS.reach_m then
				return nil
			end
			table.insert(out, l)
		end
	end
	return if #out > 0 then out else nil
end

local function recent(lines: { any }): boolean
	for _, l in lines do
		local all = true
		for _, v in l.vars do
			local at = S.said[l.key .. ":" .. v]
			all = all and at ~= nil and S.t - at < T.SETTINGS.same_line_s
		end
		if all then
			return true
		end
	end
	return false
end

local function fits(key: string, tones: { string }, w: any, reason: string?, tired: boolean?): { any }
	for _, want in tones do
		local out: { any }, exact: { any } = {}, {}
		for _, s in pool(key) do
			if s.tone == want and (s.player == "any" or s.player == w.voice.p) and (tired or (S.cooled[s.id] or 0) <= S.t) then
				local lines, ok = lines_of(s, w), true
				if lines ~= nil then
					for _, word in s.needs do
						if not need(word, w, reason) then
							ok = false
							break
						end
					end
					if ok then
						table.insert(out, s)
						if s.reason or s.fresh then
							table.insert(exact, s)
						end
					end
				end
			end
		end
		if #exact > 0 then
			return exact
		elseif #out > 0 then
			return out
		end
	end
	return {}
end

-- The hand-picked ones come back after two others; a heavy scene (weight 5) may come twice in a round, three others apart;
-- the rest once a round. Inside a round: chance by weight. A line just said, in whatever scene, is avoided.
local function draw(key: string, list: { any }, w: any): any
	if #list == 0 then
		return nil
	end
	local n = (S.serial[key] or 0) + 1
	local function ago(s: any): number
		return if S.last[s.id] ~= nil then n - S.last[s.id] else math.huge
	end
	local function part(keep: (any) -> boolean): { any }
		local out: { any } = {}
		for _, s in list do
			if keep(s) then
				table.insert(out, s)
			end
		end
		return out
	end
	local least = math.huge
	for _, s in list do
		if s.pick and ago(s) >= 3 then
			least = math.min(least, S.used[s.id] or 0)
		end
	end
	local out = part(function(s) return s.pick and ago(s) >= 3 and (S.used[s.id] or 0) == least end)
	if #out == 0 then
		local function open(s: any): boolean
			local used = S.used[s.id] or 0
			return not s.pick and (used == 0 or used == 1 and s.weight >= 5 and ago(s) >= 4)
		end
		out = part(open)
		if #out == 0 then
			for _, s in list do
				if not s.pick then
					S.used[s.id] = 0
				end
			end
			out = part(function(s) return not s.pick and ago(s) >= 2 end)
			out = if #out > 0 then out else part(function(s) return ago(s) >= 2 end)
			out = if #out > 0 then out else list
		end
		local new: { any } = {}
		for _, s in out do
			if not recent(lines_of(s, w) or {}) then
				table.insert(new, s)
			end
		end
		out = if #new > 0 then new else out
	end
	local sum = 0
	for _, s in out do
		sum += math.max(s.weight, 1)
	end
	local at = T.random() * sum
	for _, s in out do
		at -= math.max(s.weight, 1)
		if at < 0 then
			return s
		end
	end
	return out[#out]
end

local function spent(key: string, s: any)
	S.serial[key] = (S.serial[key] or 0) + 1
	S.last[s.id] = S.serial[key]
	S.used[s.id] = (S.used[s.id] or 0) + 1
	S.cooled[s.id] = if s.cooldown > 0 then S.t + s.cooldown else nil
end

local function choose(action: string, moment: string, w: any, reason: string?): (any, string)
	local tones = tone(w)
	if (moment == "during" or moment == "idle") and w.foes > 0 then
		tones = { "combat", "intense" }
	end
	local general: any, where = nil, ""
	for _, a in { action, "any" } do
		local key = a .. "|" .. moment
		local list = fits(key, tones, w, reason)
		if #list == 0 and moment ~= "during" and moment ~= "event" and moment ~= "idle" then
			list = fits(key, tones, w, reason, true) -- asked for: better the oldest one than silence
		end
		local s = draw(key, list, w)
		if s ~= nil and (reason == nil or s.reason) then
			return s, key
		elseif s ~= nil and general == nil then
			general, where = s, key
		end
	end
	return general, where
end

local function variation(l: any): number
	local used = S.vars[l.key]
	if used == nil then
		used = { last = 0 }
		S.vars[l.key] = used
	end
	local out: { number } = {}
	for _, v in l.vars do
		if not used[v] then
			table.insert(out, v)
		end
	end
	if #out == 0 then
		for _, v in l.vars do
			used[v] = nil
			if v ~= used.last or #l.vars == 1 then
				table.insert(out, v)
			end
		end
	end
	return out[math.clamp(math.floor(T.random() * #out) + 1, 1, #out)]
end

-- ---------------------------------------------------------------- one exchange at a time
-- A step is a line, or { ask = moment } : chosen when its turn comes, so the answer fits what is true then.
local function push(run: any)
	run.i, run.tries, run.t, run.gap, run.refused = 1, 0, 0.0, 0.0, {}
	run.expires = S.t + run.wait
	table.insert(S.queue, run)
end

local function drop(run: any, why: string)
	if run.text ~= nil and not run.spoken then
		show(run.text)
	end
	if #run.steps >= run.i then
		log(string.format("voice: %s stops, %s", run.name, why))
	end
	if S.run == run then
		S.run = nil
	end
end

local function playing(ped: string): number
	return num(call("AUDIO::_GET_PLAYING_SPEECH_CONTEXT", "h->u32", ped))
end

local function play(ped: string, l: any, v: number): boolean
	local b = buffer.create(0x60)
	buffer.writeu32(b, 0x10, l.hash)
	buffer.writei32(b, 0x18, v)
	buffer.writeu32(b, 0x1C, 0xA7D938A5)
	buffer.writeu32(b, 0x24, 4)
	buffer.writeu32(b, 0x28, 2)
	buffer.writeu32(b, 0x40, 2)
	buffer.writeu32(b, 0x44, 0x00010101)
	return call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", ped, b) == true
end

-- `from`: what the lines were drawn for. When one is refused, its group goes and another is drawn.
local function stamp(lines: { any }?, from: any): { any }
	local out: { any } = {}
	for _, l in lines or {} do
		table.insert(out, setmetatable({ from = from }, { __index = l }))
	end
	return out
end

local function mine_only(lines: { any }?): { any }
	local out: { any } = {}
	for _, l in lines or {} do
		if l.who == "b" then
			break
		end
		table.insert(out, l)
	end
	return out
end

local function after(run: any)
	run.i += 1
	run.gap, run.heard, run.now = T.SETTINGS.gap_s, nil, nil
	run.expires = S.t + 2.0
	if run.i > #run.steps then
		drop(run, "")
	end
end

local function step(dt: number)
	local run, w = S.run, S.w
	if run == nil then
		while #S.queue > 0 and S.queue[1].expires <= S.t do
			drop(table.remove(S.queue, 1), "too late")
		end
		run = table.remove(S.queue, 1)
		S.run = run
	end
	if run == nil or w == nil then
		return
	end
	local mine, theirs = playing(w.me), playing(w.pal)
	if mine ~= 0 or theirs ~= 0 then
		S.spoke = S.t
	end
	if run.now ~= nil then -- a line of ours
		local l = run.now
		run.t += dt
		if (if l.who == "p" then mine else theirs) ~= 0 then
			run.heard = true
			run.spoken = run.spoken or l.from.reason ~= nil
		elseif run.heard or run.t > T.SETTINGS.heard_s then
			if not run.heard then
				S.silent[l.key] = (S.silent[l.key] or 0) + 1
				if S.silent[l.key] >= 2 then
					S.bad[l.key] = true
				end
				log("voice: " .. l.key .. " accepted but not heard")
			end
			after(run)
		end
		if run.t > T.SETTINGS.line_s and run.now == l then
			after(run)
		end
		return
	end
	if mine ~= 0 or theirs ~= 0 or S.talks then
		if run.i > 1 and (mine ~= 0 or theirs ~= 0) then
			drop(run, "the game speaks")
		elseif run.expires <= S.t then
			drop(run, "no silence")
		end
		return
	end
	run.gap -= dt
	if run.gap > 0 then
		return
	end
	if run.unasked and w.foes > 0 and tone(w)[1] ~= run.tone then
		drop(run, "a fight")
		return
	end
	local l = run.steps[run.i]
	if l.ask ~= nil then
		local s, key = choose(l.action, l.ask, w, l.reason)
		if s == nil then
			after(run)
			return
		end
		spent(key, s)
		table.remove(run.steps, run.i)
		for n, one in stamp(if l.ask == "order" and run.steps[run.i] ~= nil then mine_only(lines_of(s, w)) else lines_of(s, w),
			l) do
			table.insert(run.steps, run.i + n - 1, one)
		end
		l = run.steps[run.i]
		if l == nil then
			after(run)
			return
		end
	end
	if l.who == "b" and w.apart > T.SETTINGS.reach_m then
		drop(run, "too far")
		return
	end
	local v = variation(l)
	if play(if l.who == "p" then w.me else w.pal, l, v) then
		S.said[l.key .. ":" .. v], S.spoke = S.t, S.t
		S.vars[l.key][v], S.vars[l.key].last = true, v
		run.now, run.t, run.heard, run.refused = l, 0.0, nil, {}
		log(string.format("voice: %s %s %s %d", run.name, if l.who == "p" then "you" else "partner", l.key, v))
		return
	end
	S.bad[l.key] = true
	table.insert(run.refused, l.key)
	run.tries += 1
	log("voice: the game refuses " .. l.key)
	if run.tries >= T.SETTINGS.tries then
		-- Everything refused in a row: the moment, not the lines.
		if #run.refused >= T.SETTINGS.tries then
			for _, k in run.refused do
				S.bad[k] = nil
			end
		end
		run.i = #run.steps + 1
		drop(run, "refused")
		return
	end
	-- What is left of that scene goes, another one is drawn for the same moment.
	local from = l.from
	while #run.steps >= run.i and run.steps[run.i].from == from do
		table.remove(run.steps, run.i)
	end
	if from.ask ~= nil then
		table.insert(run.steps, run.i, from)
	elseif run.i > #run.steps then
		drop(run, "refused")
	end
end

local function begin(name: string, action: string, moment: string, wait: number, reason: string?): any
	local w = look()
	if S.w == nil or w == nil or w.me ~= S.w.me then
		S.w = w
	end
	if w == nil or story() then
		return nil
	end
	local s, key = choose(action, moment, w, reason)
	if s == nil then
		return nil
	end
	spent(key, s)
	return { name = name, wait = wait, steps = stamp(lines_of(s, w), { ask = moment, action = action, reason = reason }),
		scene = s, tone = s.tone }
end

local function answered(run: any, action: string)
	local at = nil
	for i, l in run.steps do
		if l.who == "b" then
			at = at or i
		end
	end
	local own = false
	for _, a in { action, "any" } do
		for _, s in pool(a .. "|answer") do
			own = own or s.pick and lines_of(s, S.w) ~= nil and (S.serial[a .. "|answer"] or 0) + 1 - (S.last[s.id] or -9) >= 3
		end
	end
	if at == nil or own then -- nobody answers yet, or the user chose an answer
		while at ~= nil and #run.steps >= at do
			table.remove(run.steps)
		end
		table.insert(run.steps, { ask = "answer", action = action })
	end
end

local function clear_queue()
	S.queue, S.game = {}, nil
	local run = S.run
	if run ~= nil then -- a line being said ends, the rest is dropped
		if run.now == nil then
			S.run = nil
		else
			while #run.steps > run.i do
				table.remove(run.steps)
			end
		end
	end
end

local function exchange(order: string): any
	local again = S.t - (S.asked[order] or -1000.0) < T.SETTINGS.you_again_s
	local run = if not again and T.random() < T.SETTINGS.you_speak then begin(order, order, "order", T.SETTINGS.order_wait_s)
		else nil
	if run ~= nil then
		S.asked[order] = S.t
	end
	if run == nil and S.w ~= nil and not story() then
		run = { name = order, wait = T.SETTINGS.order_wait_s, steps = {} }
	end
	if run == nil and S.w == nil and not story() then
		S.w = look()
		run = if S.w ~= nil then { name = order, wait = T.SETTINGS.order_wait_s, steps = {} } else nil
	end
	if run ~= nil then
		answered(run, order)
		if T.random() >= T.SETTINGS.answers then
			while #run.steps > 0 and (run.steps[#run.steps].ask ~= nil or run.steps[#run.steps].who == "b") do
				table.remove(run.steps)
			end
		end
	end
	return if run ~= nil and #run.steps > 0 then run else nil
end

-- An order was given and accepted.
function T.order(order: string, j: any)
	local was = S.cur
	if was ~= nil and was.game and was.order == order and S.t - was.from < 10.0 then
		was.job, was.over = j, nil -- the wheel's own choice already had its words
		return
	end
	clear_queue()
	S.cur = { order = order, job = j, from = S.t, said = S.t, pieces = 0, took_at = S.t }
	local run = exchange(order)
	if run ~= nil then
		push(run)
	end
end

-- The end of an order (or its refusal). True: a line about it is coming and stands for the text; if it fails, the text is shown.
function T.over(order: string, key: string?, good: boolean?, refused: boolean?): boolean
	local cur = S.cur
	if not refused then
		if cur == nil or cur.over or cur.order ~= order then
			return false
		end
		cur.over = true
	end
	local again = order .. ":" .. tostring(key)
	if refused and S.t - (S.no[again] or -1000.0) < T.SETTINGS.same_no_s then
		return false
	end
	good = if good ~= nil then good else key == nil or GOOD[key] == true
	local moment = if good then "done" else "fail"
	if good and T.random() >= T.SETTINGS.done then
		return false
	end
	local ending = begin(order, order, moment, T.SETTINGS.over_wait_s, key)
	if ending == nil then
		return false
	end
	local how = if key ~= nil then T.COVER[key] else nil
	S.no[again] = S.t
	local covers = how == "any" or how == "reason" and ending.scene.reason
	local run = ending
	if refused then
		clear_queue()
		local first = begin(order, order, "order", T.SETTINGS.order_wait_s)
		if first ~= nil then
			local asked = mine_only(first.steps)
			if #asked > 0 then
				first.steps = stamp(asked, {}) -- refused by the game: only the "no" is left
				for _, l in ending.steps do
					table.insert(first.steps, l)
				end
				run = first
			end
		end
	end
	run.text = if covers then key else nil
	push(run)
	return covers
end

-- Something said while the order goes on (the car is there...). Same answer as `over`.
function T.note(order: string, key: string): boolean
	local cur = S.cur
	local was = cur ~= nil and cur.over
	local covers = T.over(order, key)
	if cur ~= nil then
		cur.over = was
	end
	return covers
end

-- What kind of thing was just taken ("n_cash", "n_jewels", "n_drugs").
function T.took(kind: string?)
	if S.cur ~= nil and kind ~= nil then
		S.cur.goods = string.sub(kind, 3)
	end
end

-- A choice of the game's own: it speaks first, if it wants to.
function T.game(kind: string)
	local a = if string.sub(kind, 1, 3) == "bag" or string.sub(kind, 1, 6) == "weapon" then "give" else kind
	if a == "other" or a == "food" or a == "swap" or a == "speed" or a == "slow" or a == "stop" then
		return
	end
	local cur = S.cur
	if cur ~= nil and cur.order == a and S.t - cur.from < 3.0 then
		return -- our own order used the game's choice
	end
	clear_queue()
	S.game = { action = a, at = S.t }
	S.cur = { order = a, from = S.t, said = S.t, over = true, game = true, pieces = 0, took_at = S.t }
end

local function event(name: string)
	local rule = T.SETTINGS.events[name]
	if S.run ~= nil or #S.queue > 0 or S.t < S.free or S.t < (S.ev[name] or 0) or T.random() >= rule.chance then
		return
	end
	local run = begin(name, name, "event", T.SETTINGS.event_wait_s)
	if run ~= nil then
		run.unasked = true
		S.ev[name], S.free = S.t + rule.gap, S.t + T.SETTINGS.between_s
		push(run)
	end
end

local function working(w: any)
	local cur = S.cur
	local j = cur.job
	if cur.order == "loot" and j ~= nil then
		if num(j.pieces) + num(j.took) > cur.pieces then
			cur.pieces, cur.took_at = num(j.pieces) + num(j.took), S.t
		end
		if j.stage == "bag" and cur.stage ~= "bag" then
			cur.bags = (cur.bags or 0) + 1
			if cur.bags == 1 and cur.pieces > 0 or cur.bags == 2 then
				event("first_bag")
			end
		end
		cur.stage = j.stage
		if num(j.smashed) > (cur.smashed or 0) then
			cur.smash_at, cur.new = S.t, true
		elseif num(j.locked) > (cur.locked or 0) then
			cur.lock_at, cur.new = S.t, true
		elseif cur.danger ~= nil and j.danger == nil then
			cur.calm_at, cur.new = S.t, true
		end
		cur.smashed, cur.locked, cur.danger = num(j.smashed), num(j.locked), j.danger
		if not cur.big and num(j.value) + num(j.took) >= T.SETTINGS.big_haul then
			cur.big = true
			event("big_haul")
		elseif S.t - cur.took_at >= 45.0 and j.danger == nil then
			cur.took_at = S.t
			event("long_search")
		end
	end
	local D = T.SETTINGS.during
	if cur.order == "follow" and cur.broke == nil and NEEDS.picking(w, j) then
		cur.broke, cur.new = true, true
	end
	local new = cur.new
	cur.new = nil
	if (cur.times or 0) < D.most and S.t - (cur.talked or -1000.0) >= D.gap
		and (new or S.t - cur.from >= D.first and S.t - cur.said >= D.every) and S.t >= S.free and (new or S.t - S.spoke >= 4.0)
		and S.run == nil and #S.queue == 0 then
		cur.said = S.t
		if T.random() < (if new then D.fresh else D.chance) then
			local run = begin(cur.order, cur.order, "during", T.SETTINGS.event_wait_s)
			if run ~= nil then
				run.unasked = true
				cur.times, cur.talked = (cur.times or 0) + 1, S.t
				S.free = S.t + T.SETTINGS.between_s
				push(run)
			end
		end
	end
end

local function idle(w: any)
	local how = if w.car ~= nil and w.car == w.pal_car then "drive"
		elseif w.car ~= nil or w.pal_car ~= nil or w.apart > 12.0 then nil
		elseif w.still > 10.0 then "wait" else "walk"
	if how == nil or w.stars > 0 or w.foes > 0 or S.run ~= nil or #S.queue > 0 or S.t < S.free then
		return
	end
	local rule = T.SETTINGS.idle[how]
	if S.t - S.spoke < rule.quiet or S.t - S.idle_at < rule.every then
		return
	end
	S.idle_at = S.t
	if T.random() < rule.chance then
		local run = begin("idle " .. how, how, "idle", T.SETTINGS.event_wait_s)
		if run ~= nil then
			run.unasked = true
			push(run)
		end
	end
end

local function watch(busy: boolean)
	local old = S.w
	local w = look()
	S.w = w
	if w == nil then
		S.queue, S.run, S.game = {}, nil, nil
		return
	end
	-- A conversation of the game (phone, scene). One that never ends while nobody speaks does not count.
	local talks = call("AUDIO::_IS_ANY_SCRIPTED_CONVERSATION_ONGOING", "b->b", false) == true
	-- stays so until the game itself says it is over: our own lines do not start it anew
	local stuck = talks and S.blocked >= 30.0
	if playing(w.me) ~= 0 or playing(w.pal) ~= 0 then
		S.spoke, S.blocked = S.t, if stuck then S.blocked else 0.0
	elseif talks then
		S.blocked += 0.25
	else
		S.blocked = 0.0
	end
	S.talks = talks and S.blocked < 30.0
	if S.talks then
		S.spoke = S.t
	end
	if old == nil or old.me ~= w.me then
		return
	end
	if w.foes > 0 then
		S.calm, S.fought = nil, true
	elseif S.fought then
		S.calm = S.calm or S.t
		if S.t - S.calm >= 5.0 then
			S.fought = nil
			event("fight_over")
		end
	end
	if w.stars > 0 and old.stars == 0 then
		event("police_start")
	elseif w.stars == 0 and old.stars > 0 then
		event("police_lost")
	end
	if w.car ~= nil and w.car == old.car and old.speed - w.speed >= 35.0 and w.apart <= 25.0 then
		event("crash")
	elseif not S.fought and w.hurt_at == S.t then
		event("player_hurt")
	elseif not S.fought and w.pal_hurt_at == S.t then
		event("partner_hurt")
	end
	local both, before = w.car ~= nil and w.car == w.pal_car, old.car ~= nil and old.car == old.pal_car
	if both and not before then
		event("got_in")
	elseif before and w.car == nil and w.pal_car == nil then
		event("got_out")
	end
	if w.apart > 60.0 then
		S.away = S.away or S.t
	elseif w.apart < 12.0 then
		if S.away ~= nil and S.t - S.away >= 30.0 then
			event("together_again")
		end
		S.away = nil
	end
	if busy then
		if S.cur ~= nil and not S.cur.over then
			working(w)
		end
	else
		idle(w)
	end
end

-- Every tick. j: the mod's order, hand: its hand-over, nil without.
function T.tick(dt: number, j: any, hand: any)
	S.t += dt
	S.poll += dt
	if hand ~= S.hand then
		if hand ~= nil then
			T.order("give", hand)
		elseif S.hand ~= nil then
			T.over("give", S.hand.why, num(S.hand.kept) >= 2.0)
		end
		S.hand = hand
	end
	if S.poll >= 0.25 then
		S.poll = 0.0
		S.quiet = story()
		if S.quiet then
			S.queue, S.run, S.game, S.fought = {}, nil, nil, nil
			S.spoke = S.t
			return
		end
		watch(j ~= nil or hand ~= nil)
	end
	if S.quiet then
		return
	end
	local g = S.game
	if g ~= nil and S.w ~= nil then
		if playing(S.w.me) ~= 0 or playing(S.w.pal) ~= 0 or S.talks then
			S.game = nil -- the game's own words
		elseif S.t - g.at >= T.SETTINGS.yield_s then
			S.game = nil
			local run = exchange(g.action)
			if run ~= nil then
				push(run)
			end
		end
	end
	step(dt)
end


-- A fault here must never reach the mod: the voices stop, the orders go on.
for _, name in { "order", "over", "note", "game", "took", "tick" } do
	local f = T[name]
	T[name] = function(...: any): any
		if T.broken then
			return false
		end
		local ok, out = pcall(f, ...)
		if not ok then
			T.broken = true
			log("voice: stopped, " .. tostring(out))
			return false
		end
		return out
	end
end

return T

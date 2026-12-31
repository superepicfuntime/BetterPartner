-- "Come back to me" after you have parted, alone, on a line: you at 0, your partner further along it.
local T = require("vise_test")
local R = require("partner_return")
local ME, PAL, CAR, MINE = T.handle(1), T.handle(2), T.handle(3), T.handle(4)
local W: any
local N: { [string]: any } = {}
N["PLAYER::_IS_SWITCH_PARTNER_ACTIVE"] = function() return W.together end
N["ENTITY::GET_ENTITY_COORDS"] = function(h) return if h == ME then W.me else W.x, 0.0, 0.0 end
N["PED::IS_PED_IN_ANY_VEHICLE"] = function() return W.car ~= nil end
N["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function() return 0 end
N["PED::GET_VEHICLE_PED_IS_USING"] = function(h) return if h == ME then W.mine else W.car end
N["TASK::TASK_LEAVE_VEHICLE"] = function(h, c) T.equal(h, PAL); T.equal(c, W.car); W.outs += 1; if not W.jammed then W.car = nil end end
N["TASK::TASK_GO_TO_ENTITY"] = function(h, to) T.equal(h, PAL); T.equal(to, ME); T.equal(W.car, nil); W.sent += 1; W.walk = true end
local function new(o: any?)
	W = { together = false, me = 0.0, x = 20.0, outs = 0, sent = 0, asks = 0, logs = {}, free = math.huge, t = 0.0 }
	for k, v in o or {} do W[k] = v end
	R.stop("new")
	W.steal = { sale = {} }
end
local function begin(): boolean
	return R.begin(ME, PAL, function(name: string, _s: string, ...) return (N[name] or error("another native: " .. name))(...) end, function(t) table.insert(W.logs, t) end, W.steal)
end
local function run(s: number, busy: boolean?, gone: boolean?)
	for i = 1, math.floor(s * 20 + 0.5) do
		if i % 20 == 0 then T.wait(0.02) end
		W.t += 0.05
		if W.walk then W.x = math.max(W.me + 1.5, W.x - 0.1); if W.x <= W.me + 1.6 then W.walk = false end elseif W.v then W.x += W.v * 0.05 end
		R.step(0.05, ME, if gone then nil else PAL, busy == true)
		if W.steal.sale.want then W.steal.sale.want = nil; W.asks += 1; if W.t >= W.free then W.together = true end end
	end
end
local function said(text: string): boolean return string.find(table.concat(W.logs, "|"), text, 1, true) ~= nil end

T.test("together: nothing to do", function() new({ together = true }); T.equal(begin(), false); run(20); T.equal(W.sent + W.outs + W.asks, 0) end)
T.test("already gone: nothing to do", function() new({ x = 6000.0 }); T.equal(begin(), false); T.equal(R.on(), false); run(20); T.equal(W.sent + W.asks, 0) end)
T.test("parted, on foot: walks back, asked until the game takes it, then stops", function()
	new({ free = 60.0 }); T.equal(begin(), true); run(15); T.truthy(W.x < 4.0); T.equal(W.sent, 1)
	run(80); T.equal(R.on(), false); T.truthy(said("together again")); T.truthy(W.asks >= 5 and W.asks <= 8)
	local n = W.asks; run(30); T.equal(W.asks, n)
end)
T.test("together, in a car of their own: told to get out; in yours, or on foot: not", function()
	new({ together = true, car = CAR }); begin(); N["PED::IS_PED_IN_ANY_VEHICLE"] = function(h) return if h == ME then W.mine ~= nil else W.car ~= nil end
	T.equal(R.seated(ME, PAL), true); T.equal(W.outs, 0); T.equal(R.seated(ME, PAL, true), true); T.equal(W.outs, 1); T.equal(R.seated(ME, PAL, true), false); T.equal(W.outs, 1)
	W.car, W.mine = MINE, MINE; T.equal(R.seated(ME, PAL, true), false); T.equal(W.outs, 1)
	W.car, W.mine = CAR, MINE; T.equal(R.seated(ME, PAL, true), true); T.equal(W.outs, 2)
end)
T.test("together, you sit in a car, they are on foot: the game brings them, no walk order (seen live: they stood still)", function()
	new({ together = true, mine = MINE }); begin(); N["PED::IS_PED_IN_ANY_VEHICLE"] = function(h) return if h == ME then W.mine ~= nil else W.car ~= nil end
	T.equal(R.seated(ME, PAL, true), true); T.equal(W.outs, 0)
	W.together = false; T.equal(R.seated(ME, PAL, true), false)
	W.together, W.mine = true, nil; T.equal(R.seated(ME, PAL, true), false)
end)
T.test("at the wheel: gets out first", function() new({ car = CAR }); begin(); run(16); T.equal(W.outs, 1); T.truthy(W.x < 4.0) end)
T.test("the car will not open: not told every frame", function() new({ car = CAR, jammed = true }); begin(); run(20); T.truthy(W.outs >= 4 and W.outs <= 6); T.equal(W.sent, 0) end)
T.test("in your car with you: left there", function() new({ car = MINE, mine = MINE, x = 1.0 }); begin(); run(20); T.equal(W.outs, 0) end)
T.test("walks off again: told again", function()
	new(); begin(); run(12); T.equal(W.sent, 1); W.v = 1.5; run(6); T.truthy(W.sent >= 2); W.v = nil; run(10); T.truthy(W.x < 4.0)
end)
T.test("the game takes them away: not told any more, still asked", function() new({ free = 40.0 }); begin(); run(3); W.walk = false; W.x = 4000.0; local n = W.sent; run(30); T.equal(W.sent, n); T.truthy(W.asks >= 2); run(20); T.truthy(said("together again")) end)
T.test("no partner to be found for a while: no error", function() new(); begin(); run(1); run(15, false, true); T.equal(R.on(), true); T.truthy(W.asks >= 1) end)
T.test("just parted, walking off: left to go, then asked back at once", function()
	new({ together = true, x = 5.0 }); R.chose("split"); run(4); T.equal(begin(), true); run(14); T.equal(W.sent + W.outs + W.asks, 0)
	W.together, W.x = false, 4000.0; run(4); T.equal(W.asks, 1); T.equal(W.sent, 0); W.free = 0.0; run(12); T.truthy(said("together again")); T.equal(R.on(), false)
end)
T.test("parted long ago and met since: nothing to do", function() new({ together = true }); R.chose("split"); run(100); T.equal(begin(), false) end)
T.test("they never left: not asked later on", function() new({ together = true }); R.chose("split"); run(2); begin(); run(95); T.equal(R.on(), false); W.together = false; run(30); T.equal(W.asks, 0) end)
T.test("you part again: no longer asked back", function() new({ together = true }); R.chose("split"); begin(); run(5); R.chose("split"); W.together = false; run(30); T.equal(W.asks, 0) end)
T.test("another choice changes nothing", function() new({ together = true }); run(100); R.chose("join"); R.chose(nil); T.equal(begin(), false) end)
T.test("another order meanwhile: not called off it, the game is still asked", function() new(); begin(); run(25, true); T.equal(W.sent, 0); T.truthy(W.asks >= 2) end)
T.test("far but around: the game is asked all the same", function() new({ x = 90.0, car = CAR, jammed = true }); begin(); run(30); T.truthy(W.asks >= 2) end)
T.test("never taken: gives up", function() new(); begin(); run(905); T.truthy(W.asks <= 36); T.equal(R.on(), false); T.truthy(said("did not take it")) end)
T.test("a sale's question is open: that one asks", function() new(); W.steal.sale.chat = {}; begin(); run(30); T.equal(W.asks, 0) end)

T.test("an emptied stand is marked, leaves the loot list, and its light goes out", function()
	for _, old in { false, true } do
		local said = {}
		R.emptied(function(name: string, _s: string, h: any, y: any, z: any): ...any
			table.insert(said, name)
			if name == "VISE::_LOOT_DISPLAY_TAKEN" then
				T.equal(h + y + z, 6.0)
				if old then error("unknown native") end
				return 1
			end
			T.equal(h, CAR)
			if name == "ENTITY::GET_ENTITY_COORDS" then return 1.0, 2.0, 3.0 end
			if name == "ENTITY::_SET_CARRIABLE_PICKUP_LIGHT" then T.equal(y, false) end
			return nil
		end, CAR)
		T.equal(table.concat(said, " "), "ENTITY::_SET_ENTITY_FULLY_LOOTED TASK::MAKE_OBJECT_NOT_CARRIABLE ENTITY::_SET_CARRIABLE_PICKUP_LIGHT ENTITY::GET_ENTITY_COORDS VISE::_LOOT_DISPLAY_TAKEN")
	end
end)

T.test("a stand the blow has moved is looked for where the shop had put it", function()
	for _, known in { "shop", "now" } do
		local asked = {}
		R.emptied(function(name: string, _s: string, x: any): ...any
			if name == "ENTITY::GET_ENTITY_COORDS" then return 1.05, 2.0, 3.0 end
			if name == "VISE::_LOOT_DISPLAY_TAKEN" then
				local where = if x == 1.0 then "shop" else "now"
				table.insert(asked, where)
				return if where == known then 1 else 0
			end
			return nil
		end, CAR, { x = 1.0, y = 2.0, z = 3.0 })
		T.equal(table.concat(asked, " "), if known == "shop" then "shop" else "shop now")
	end
end)

T.test("stock VISE: an emptied stand is still marked without calling the optional loot native", function()
	local calls = {}
	R.emptied(function(name: string, _s: string, h: any, on: any): ...any
		table.insert(calls, name)
		if name == "ENTITY::_SET_CARRIABLE_PICKUP_LIGHT" then T.equal(on, false) end
		return nil
	end, CAR, nil, function(name: string): string?
		T.equal(name, "VISE::_LOOT_DISPLAY_TAKEN")
		return nil
	end)
	T.equal(table.concat(calls, " "), "ENTITY::_SET_ENTITY_FULLY_LOOTED TASK::MAKE_OBJECT_NOT_CARRIABLE ENTITY::_SET_CARRIABLE_PICKUP_LIGHT")
end)

T.test("patched VISE: an emptied stand checks the display after stock cleanup", function()
	local calls = {}
	R.emptied(function(name: string, _s: string): ...any
		table.insert(calls, name)
		if name == "ENTITY::GET_ENTITY_COORDS" then return 1.0, 2.0, 3.0 end
		if name == "VISE::_LOOT_DISPLAY_TAKEN" then return 1 end
		return nil
	end, CAR, nil, function() return "0x56495345474C4F57" end)
	T.equal(table.concat(calls, " "), "ENTITY::_SET_ENTITY_FULLY_LOOTED TASK::MAKE_OBJECT_NOT_CARRIABLE ENTITY::_SET_CARRIABLE_PICKUP_LIGHT ENTITY::GET_ENTITY_COORDS VISE::_LOOT_DISPLAY_TAKEN")
end)

T.test("stock diagnostics: reads the entity flag and logs only once for each stand", function()
	local calls, logs = {}, {}
	local function native(name: string): ...any
		table.insert(calls, name)
		if name == "ENTITY::_IS_ENTITY_FULLY_LOOTED" then return true end
		return nil
	end
	local function resolve() return nil end
	local function log(line: string) table.insert(logs, line) end
	R.emptied(native, CAR, nil, resolve, true, log)
	R.emptied(native, CAR, nil, resolve, true, log)
	T.equal(#logs, 1)
	T.equal(logs[1], "loot display: stock fully_looted=true, optional native=false")
	T.equal(table.concat(calls, " "), "ENTITY::_SET_ENTITY_FULLY_LOOTED TASK::MAKE_OBJECT_NOT_CARRIABLE ENTITY::_SET_CARRIABLE_PICKUP_LIGHT ENTITY::_IS_ENTITY_FULLY_LOOTED ENTITY::_SET_ENTITY_FULLY_LOOTED TASK::MAKE_OBJECT_NOT_CARRIABLE ENTITY::_SET_CARRIABLE_PICKUP_LIGHT")
end)

T.test("the bags are told once, then only when they change", function()
	local on, said = 1, {}
	local j: any = { partner = PAL, stage = "fetch" }
	local function look()
		j.bags_at = nil
		R.bags(j, ME, function() return { {} } end, function(_n: string, _s: string, h: any) return if h == PAL then on else 2 end, function(t) table.insert(said, t) end)
	end
	look(); look(); on = 2; look(); look()
	T.equal(table.concat(said, " | "), "bags: 1 on them, 1 in the pocket, 2 on you, while fetch | bags: 2 on them, 1 in the pocket, 2 on you, while fetch")
end)

T.test("a bag holds what the game's holds: 51 jewels leave it open, 52 fill it", function()
	local function tagged(class: number) return function(_n: string, _s: string, _item: number, tag: number) return tag == class end end
	local each = R.holds(tagged(0x3F31C960), 0x961EDE90, 2500)
	T.equal(51 / each < 0.9879, true); T.equal(52 / each < 0.9879, false)
	T.equal(R.holds(tagged(0x57ADE6F1), 0x4D394EFD, 99), 20)
	T.equal(R.holds(tagged(0), 0x661B9048, 99), 99) -- without a class: the database's own limit
	T.equal(R.holds(tagged(0), 0x123, 1), 0)
end)
T.test("after a blow on the glass: held as soon as the blow is over, once; not before another take", function()
	local blow, holds = true, 0
	local function native(name: string, _s: string, h: any)
		T.equal(h, PAL)
		if name == "TASK::GET_IS_TASK_ACTIVE" then return blow end
		T.equal(name, "TASK::TASK_STAND_STILL"); holds += 1; return nil
	end
	local j: any = { partner = PAL, stage = "turn" }
	R.steady(j, native); T.equal(holds, 0) -- facing the glass, no blow yet
	j.stage = "strike"; R.steady(j, native); T.equal(holds, 0)
	j.stage = "turn"; R.steady(j, native); T.equal(holds, 0) -- the arm is still moving
	blow = false; R.steady(j, native); R.steady(j, native); T.equal(holds, 1)
	j.stage = "grab"; R.steady(j, native); j.stage = "fetch"; R.steady(j, native); j.stage = "turn"; R.steady(j, native); T.equal(holds, 1)
end)

-- Both bags are full: one goes to you if you have room, else on the floor, and the loot goes on.
local BAG, OTHER = T.handle(7), T.handle(8)
local function idb(n: number): buffer local b = buffer.create(16); buffer.writeu32(b, 0, n); return b end
local function passing(o: any)
	local w: any = { d = 1.0, up = 0.0, mine = 0, can = true, car = false, first = BAG, linked = 1, on = PAL, pocket = true, lets = true, takes = true, drops = 0, gives = 0, walks = 0, clears = 0, busy = 0.0, log = {} }
	for k, v in o do w[k] = v end
	local j: any = { partner = PAL, stage = "pass", age = 0.0 }
	local F: { [string]: any } = {}
	F["ENTITY::GET_ENTITY_COORDS"] = function(h) return if h == ME then 0.0 else w.d, 0.0, if h == ME then 0.0 else w.up end
	F["ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS"] = function(h) return if h == ME then w.mine elseif w.on == PAL then 2 else 1 end
	F["PED::_CAN_PED_CARRY_ANOTHER_ENTITY"] = function(h) T.equal(h, ME); return w.can end
	F["PED::IS_PED_IN_ANY_VEHICLE"] = function(h) T.equal(h, ME); return w.car end
	F["PED::_GET_FIRST_ENTITY_PED_IS_CARRYING"] = function(h) T.equal(h, PAL); return w.first end
	F["ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY"] = function(h, inv, id) T.equal(h, BAG); buffer.writeu32(inv, 0, 5); buffer.writeu32(id, 0, w.linked) end
	F["TASK::_TASK_DROP_ENTITY"] = function(h, r)
		T.equal(h, PAL); T.equal(buffer.len(r), 128); T.equal(buffer.readu32(r, 0), 4); T.equal(buffer.readstring(r, 4, 16), BAG)
		w.drops += 1; T.truthy(w.free); if w.lets and w.drops > (w.deaf or 0) then w.on, w.gone_at = nil, j.age + 0.3 end
	end
	F["ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY"] = function(h, to) T.equal(h, BAG); return w.on == to end
	F["TASK::TASK_CARRIABLE"] = function(h, _a, to) T.equal(h, BAG); T.equal(to, ME); T.equal(w.pocket, false); w.gives += 1; if w.takes then w.on = ME; w.mine += 1 end end
	F["TASK::TASK_GO_TO_ENTITY"] = function(h, to) T.equal(h, PAL); T.equal(to, ME); T.truthy(w.s0 >= w.busy); w.walks += 1; w.going = w.walk; w.free = false end
	F["TASK::GET_IS_TASK_ACTIVE"] = function(h, t) T.equal(h, PAL); T.equal(t, 330); return w.s0 < w.busy end
	F["TASK::CLEAR_PED_TASKS"] = function(h) T.equal(h, PAL); T.truthy(w.s0 >= w.busy); w.clears += 1; w.free = true end
	F["TASK::TASK_STAND_STILL"] = function(h, ms) T.equal(h, PAL); T.equal(w.on, nil); T.equal(w.gives, 0); T.truthy(ms >= 5000); w.holds = (w.holds or 0) + 1 end
	local function rows() return if w.pocket then { { id = idb(1) }, { id = idb(2) } } else { { id = idb(2) } } end
	local how, n = "wait", 0
	while how == "wait" and n < 400 do
		n += 1; j.age += 0.05; w.s0 = n * 0.05
		if w.gone_at and j.age >= w.gone_at then w.pocket = false end
		if w.going then w.d = math.max(1.0, w.d - 0.1) end
		how = R.pass(j, ME, function(name: string, _s: string, ...) return (F[name] or error("another native: " .. name))(...) end, rows, function(t) table.insert(w.log, t) end, function() T.equal(j.bag.stage, "make"); T.equal(w.drops, 0); w.made = (w.made or 0) + 1; if w.makes ~= false then j.bag.stage = "find" end end)
	end
	w.how, w.s, w.j = how, n * 0.05, j
	return w
end
T.test("full bags, you have room: the bag is yours, once the game has let go of it", function()
	for _, mine in { 0, 1 } do
		local w = passing({ mine = mine }); T.equal(w.how, "free"); T.equal(w.on, ME); T.equal(w.drops, 1); T.equal(w.gives, 1); T.equal(w.walks, 0); T.truthy(w.s < 1.5)
	end
end)
T.test("full bags, you are across the shop: your partner comes to you first", function()
	local w = passing({ d = 9.0, walk = true }); T.equal(w.how, "free"); T.equal(w.on, ME); T.truthy(w.walks >= 1 and w.walks <= 3)
end)
T.test("full bags and no room on you, or you cannot take it: on the floor, without walking", function()
	for _, o in { { mine = 2 }, { can = false }, { car = true }, { d = 40.0 }, { up = 3.2, d = 5.0 } } :: { any } do
		local w = passing(o); T.equal(w.how, "free"); T.equal(w.drops, 1); T.equal(w.gives, 0); T.equal(w.walks, 0); T.equal(w.on, nil)
	end
end)
T.test("the way to you is blocked: on the floor after a while", function()
	local w = passing({ d = 9.0 }); T.equal(w.how, "free"); T.equal(w.gives, 0); T.equal(w.drops, 1); T.truthy(w.s < 11.0)
end)
T.test("the bag does not reach you: it lies there, the loot goes on", function() local w = passing({ takes = false }); T.equal(w.how, "free"); T.equal(w.gives, 1) end)
T.test("what is carried is not one of the bags, or nothing: left alone", function()
	for _, o in { { linked = 9 }, { first = false } } :: { any } do local w = passing(o); T.equal(w.how, "stuck"); T.equal(w.drops, 0); T.equal(R.may(w.j), false) end
end)
T.test("the bag will not come off: given up, not asked for ever", function() local w = passing({ lets = false }); T.equal(w.how, "stuck"); T.truthy(w.drops >= 4 and w.drops <= 7); T.truthy(w.s < 8.0); T.equal(R.may(w.j), false); T.equal(w.j.stage, "next") end)
T.test("eight bags at most in one order", function()
	local j: any = {}; T.equal(R.may(j), true); j.passed = 7; T.equal(R.may(j), true); j.passed = 8; T.equal(R.may(j), false)
	T.equal(passing({}).j.passed, 1)
end)
T.test("no room: a new bag if a place is free, else one is handed over; what the hand holds waits for it", function()
	local j: any = {}; T.equal(R.another(j, true, 5), true); T.equal(j.stage, "bag"); T.equal(j.bag.stage, "make"); T.equal(R.held(j), 5); T.equal(R.held(j), nil)
	j = { stage = "grab" }; T.equal(R.another(j, false, 7), true); T.equal(j.stage, "pass"); T.equal(j.restow, 7)
	j = { stage = "grab", stuck = true }; T.equal(R.another(j, false, 7), false); T.equal(j.stage, "grab"); T.equal(j.restow, nil)
	local w = passing({}); T.equal(w.j.stage, "bag"); T.equal(passing({ makes = false }).j.bag.stage, "make"); T.equal(passing({ lets = false }).j.stage, "next")
end)

-- A bag that slips off your partner in the middle of a gesture (seen in play, 48 jewels in it): picked up again.
local function slip(o: any)
	local w: any = { at = nil, back = 0, log = {}, on = 2, exists = true, d = 1.0 }
	for k, v in o do w[k] = v end
	local ids, j = { { id = idb(1) }, { id = idb(2) } }, { partner = PAL, stage = "grab", age = 0.0 } :: any
	local F: { [string]: any } = {}
	F["ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS"] = function(h) return if h == PAL then w.on else 0 end
	F["PED::_GET_FIRST_ENTITY_PED_IS_CARRYING"] = function() return if w.on == 2 then BAG else OTHER end
	F["ENTITY::DOES_ENTITY_EXIST"] = function() return w.exists end
	F["ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY"] = function(h, to) return if h == OTHER then to == PAL else to == w.at end
	F["ENTITY::GET_ENTITY_COORDS"] = function(h) return if h == BAG then w.d else 0.0, 0.0, 0.0 end
	F["TASK::TASK_CARRIABLE"] = function(h, _a, to) T.equal(h, BAG); T.equal(to, PAL); w.back += 1; if w.takes ~= false then w.at, w.on = PAL, 2 end end
	F["ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY"] = function(h, inv, id) buffer.writeu32(id, 0, 2) end
	F["PED::IS_PED_IN_ANY_VEHICLE"] = function() return false end -- you, on foot
	local function native(name: string, _s: string, ...) return (F[name] or error("another native: " .. name))(...) end
	local function rows() return ids end
	local function look() R.bags(j, ME, rows, native, function(t) table.insert(w.log, t) end) end
	w.at = PAL; look(); look(); w.at, w.on, ids = w.holder, 1, { { id = idb(1) } }
	if w.stage then j.stage = w.stage end
	look(); w.look, w.j, w.set = look, j, function(r) ids = r end
	w.step = function() j.age += 0.05; return R.pass(j, ME, native, rows, function() end) end
	return w
end
T.test("a bag slips off: picked up again, and what the hand holds waits for it", function()
	local w = slip({}); T.equal(w.back, 1); w.look(); T.equal(w.back, 1)
	T.equal(R.another(w.j, true, 5), true); T.equal(w.j.stage, "pass"); T.equal(w.step(), "wait")
	w.set({ { id = idb(1) }, { id = idb(2) } }); T.equal(w.step(), "free"); T.equal(w.j.stage, "bag"); T.equal(w.j.bag.stage, "link"); T.equal(w.j.bag.object, BAG)
	T.equal(buffer.readu32(w.j.bag.row.id, 0), 2); T.equal(R.held(w.j), 5)
end)
T.test("it does not come back: a new bag after two seconds", function()
	local w = slip({ takes = false }); T.equal(R.another(w.j, true, 5), true); w.j.age = 0.0
	local n = 0; while w.step() == "wait" and n < 200 do n += 1 end
	T.truthy(n >= 35 and n <= 45); T.equal(w.j.bag.stage, "make"); T.equal(R.held(w.j), 5)
end)
T.test("a bag you took, one that is gone or far away, and one just handed over: left alone", function()
	for _, o in { { holder = ME }, { exists = false }, { d = 20.0 }, { stage = "pass" }, { stage = "bag" } } :: { any } do
		local w = slip(o); T.equal(w.back, 0); w.j.stage = "next"; w.look(); w.look(); T.equal(w.back, 0)
	end
end)
T.test("the hand is still taking: the bag waits for the end of the gesture, then your partner stands free", function()
	local w = passing({ busy = 1.5 }); T.equal(w.how, "free"); T.equal(w.on, ME); T.equal(w.drops, 1); T.truthy(w.s > 1.5 and w.s < 3.0)
	w = passing({ busy = 60.0 }); T.equal(w.how, "stuck"); T.equal(w.drops, 0); T.truthy(w.s < 8.0)
end)
T.test("the game did not take it: asked again a second later", function() local w = passing({ deaf = 2 }); T.equal(w.how, "free"); T.equal(w.drops, 3); T.equal(w.clears, 3); T.truthy(w.s < 4.5) end)
T.test("the new bag lies ready before the full one comes off: else your partner picks that one up again", function()
	for _, o in { {}, { mine = 2 }, { deaf = 2 } } :: { any } do
		local w = passing(o); T.equal(w.made, 1); T.equal(w.j.bag.stage, "find"); T.truthy(w.j.bag.age >= 0.5); T.equal(w.j.bag.had, 1)
	end
	T.equal(passing({ lets = false }).j.bag, nil)
end)
-- Seen in play (27/12): your partner took the full bag up again just as the new one came. Both places taken, and the loot stopped.
local function raced(o: any)
	local w = passing({ mine = 2 }); local j, given, log = w.j, 0, {}
	local on, exists = o.on, if o.gone then false else true
	local function native(n: string, _s: string, h: any, a: any, b: any)
		T.equal(h, BAG)
		if n == "ENTITY::DOES_ENTITY_EXIST" then return exists end
		if n == "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY" then return on == a end
		if n == "TASK::TASK_CARRIABLE" then T.equal(b, PAL); T.truthy(on ~= PAL); given += 1; return nil end
		error("asks " .. n)
	end
	return j, function() j.restow, j.bag, j.stage, j.age = 5, nil, "bag", 3.0; return R.retake(j, ME, native, function(t) table.insert(log, t) end) end, function() return given end
end
T.test("taken up again as the new one came: your partner keeps it, then puts it down anew", function()
	local j, again, given = raced({}); T.equal(again(), true); T.equal(given(), 1); T.equal(j.stage, "pass"); T.equal(j.pass.stage, "back"); T.equal(j.pass.bag, BAG); T.equal(j.age, 0.0); T.equal(j.restow, 5)
	T.equal(again(), true); T.equal(again(), true); T.equal(again(), false); T.equal(given(), 3) -- not for ever
	j, again, given = raced({ on = PAL }); T.equal(again(), true); T.equal(given(), 0) -- already on them
end)
T.test("the new bag fails for another reason: nothing is taken back from you, nor what is gone", function()
	for _, o in { { on = ME }, { gone = true } } do local j, again, given = raced(o); T.equal(again(), false); T.equal(given(), 0); T.equal(j.stage, "bag") end
	T.equal(R.retake({ partner = PAL }, ME, function() error("asks") end, print), false)
end)
-- Seen in play (27/12): with nothing to do your partner takes the bag up again after 0.7 s; told to stand, never.
T.test("the bag is off: your partner is told to stand at once, else they take it up again", function()
	for _, o in { {}, { mine = 2 }, { deaf = 2 }, { takes = false } } :: { any } do T.equal(passing(o).holds, 1) end
	T.equal(passing({ lets = false }).holds, nil)
end)
-- Seen in play (27/12): in a corner where the game finds no way, a hundred walks in a row failed. Left alone for a moment
-- your partner comes out by themself (three times out of three); walking to you worked twice out of three.
local function corner(o: any)
	local w: any = { x = 0.0, clears = 0, walks = 0 }
	local j: any = { partner = PAL, stage = "fetch", age = 3.0 }
	local function native(n: string, _s: string, h: any, to: any)
		T.equal(h, PAL)
		if n == "ENTITY::GET_ENTITY_COORDS" then return w.x, 0.0, 0.0 end
		if n == "TASK::CLEAR_PED_TASKS" then w.clears += 1; return nil end
		T.equal(n, "TASK::TASK_GO_TO_ENTITY"); T.equal(to, ME); w.walks += 1; return nil
	end
	function w.try(item: any): (boolean, number)
		j.stage, j.age = "fetch", 3.0
		if not R.loose(j, item, ME, native, function() end) then return false, 0 end
		T.equal(j.stage, "out"); local n = 0
		while not R.out(j, native) and n < 200 do n += 1; j.age += 0.05; if o.comes ~= false then w.x += 0.05 end end
		return true, n * 0.05
	end
	return w, j
end
T.test("not a step from where your partner is: left alone until they are out, then the same piece again", function()
	local w = corner({}); local item = {}
	local ok, s = w.try(item); T.equal(ok, true); T.truthy(s >= 0.8 and s < 1.5); T.equal(w.clears, 1); T.equal(w.walks, 0)
	T.equal(w.try(item), false) -- once for one piece
	T.equal(w.try({}), true)
end)
T.test("left alone was not enough: the next time towards you, and not for ever", function()
	local w = corner({ comes = false }); local ok, s = w.try({}); T.equal(ok, true); T.truthy(s < 3.0); T.equal(w.walks, 0)
	w.try({}); T.equal(w.walks, 1)
	local n = 2; while n < 50 and w.try({}) do n += 1 end; T.equal(n, 6)
	w = corner({}); for _ = 1, 20 do T.equal(w.try({}), true) end; T.equal(w.walks, 0) -- each time they came out
end)

-- You leave while your partner empties the place. `you`: car (seated), inside (an interior, 0 outside), x (metres from the start), sat (already in the car when the order was given).

local function leaving(you: any, seconds: number, out: boolean?, later: any?, last: any?, blind: number?): (number, any)
	T.clear_events()
	local j: any = { order = "loot", stage = "grab", partner = PAL, spent = { grab = 0.0 }, scan = { me = { x = 0.0, y = 0.0, z = 0.0 }, outdoors = out == true } }
	local lines, now, map = {}, you, j.scan
	local function native(name: string, _s: string, h: any): ...any
		T.equal(h, ME)
		if name == "PED::IS_PED_IN_ANY_VEHICLE" then return now.car == true end
		if name == "INTERIOR::GET_INTERIOR_FROM_ENTITY" then return now.inside or 0 end
		if name == "ENTITY::GET_ENTITY_COORDS" then return now.x, 0.0, 0.0 end
		error("another native: " .. name)
	end
	for i = 1, math.floor(seconds / 0.1) do
		if later ~= nil and i == 10 then you = later end
		if last ~= nil and i == 30 then you = last end
		j.scan = if i > (blind or 0) then map else nil -- they look the place over first
		now = if i == 1 and not you.sat then { inside = 7, x = 0.0 } else you
		T.wait(1); j.spent.grab += 0.1
		R.left(j, ME, native, function(t) table.insert(lines, t) end)
	end
	return #T.events("better_partner:order"), lines
end
T.test("you get in a car while the bank is emptied: called back by itself, told once", function()
	local n, lines = leaving({ car = true, x = 18.0 }, 3.0); T.equal(n, 1); T.equal(#lines, 1)
end)
T.test("the call did not get through: called again", function() T.truthy(leaving({ car = true, x = 18.0 }, 9.0) >= 2) end)
T.test("you stay in, or go to the boot of your car and come back: the loot goes on", function()
	T.equal(leaving({ inside = 7, x = 30.0 }, 10.0), 0); T.equal(leaving({ x = 18.0 }, 10.0), 0)
end)
T.test("you walk off for good: called back; not when still inside", function()
	T.truthy(leaving({ x = 70.0 }, 6.0) >= 1); T.equal(leaving({ inside = 7, x = 70.0 }, 6.0), 0)
end)
T.test("a car always calls them back, at once: in the open too, close by, or for a moment", function()
	T.equal(leaving({ car = true, x = 18.0 }, 0.8), 1); T.equal(leaving({ car = true, x = 18.0 }, 3.0, true), 1); T.equal(leaving({ car = true, x = 70.0 }, 3.0, true), 1)
	T.equal(leaving({ car = true, x = 18.0 }, 4.0, false, { x = 18.0 }), 1)
end)
T.test("told to loot from your car: they go; driving off, or getting out and in again, calls them back", function()
	T.equal(leaving({ sat = true, car = true, x = 18.0 }, 10.0), 0); T.equal(leaving({ sat = true, car = true, x = 18.0 }, 10.0, true), 0)
	T.truthy(leaving({ sat = true, car = true, x = 18.0 }, 6.0, true, { car = true, x = 70.0 }) >= 1)
	local sat, foot = { sat = true, car = true, x = 18.0 }, { x = 18.0 }
	T.equal(leaving(sat, 2.8, true, foot), 0); T.equal(leaving(sat, 5.0, true, foot, { car = true, x = 18.0 }), 1)
end)
T.test("in the car while they still look the place over: called back all the same", function()
	T.equal(leaving({ car = true, x = 18.0 }, 4.0, true, nil, nil, 20), 1)
end)
T.test("beside you, but a wall between: not there yet; both in or both out: there", function()
	new({ together = true }); begin()
	local mine, theirs = 0, 7
	N["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function(h) return if h == ME then mine else theirs end
	T.equal(R.seated(ME, PAL), true); T.equal(R.seated(ME, PAL, true), false); T.equal(W.outs, 0)
	theirs = 0; T.equal(R.seated(ME, PAL), false); mine, theirs = 7, 9; T.equal(R.seated(ME, PAL), false)
	N["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function() return 0 end
end)

-- Taking one bag back: BAG on the partner's shoulder, its row theirs or yours; the game moves the row with the bag.
local BAG = T.handle(9)
local function hand(o: any): (any, (string) -> any)
	local w: any = { on = PAL, row = PAL, drops = 0, ups = 0, still = 0, logs = {}, t = 0.0 }
	for k, v in o do w[k] = v end
	local r: any = { giver = PAL, taker = ME, pal = PAL, object = BAG, gave = 1, t = 3.6 }
	local function native(name: string, _s: string, a: any, b: any, c: any): any
		if name == "ENTITY::DOES_ENTITY_EXIST" then return not w.gone
		elseif name == "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY" then return w.on == b
		elseif name == "TASK::_TASK_DROP_ENTITY" then w.drops += 1; T.equal(a, PAL); T.equal(buffer.readstring(b, 4, 16), BAG); if w.drops > (w.deaf or 0) then w.on, w.row = nil, nil end
		elseif name == "TASK::TASK_STAND_STILL" then T.equal(a, PAL); w.still += 1
		elseif name == "TASK::TASK_CARRIABLE" then T.equal(a, BAG); T.equal(c, ME); w.ups += 1; if w.ups > (w.missed or 0) then w.on, w.row = ME, ME end
		elseif name ~= "TASK::CLEAR_PED_TASKS" then error("another native: " .. name) end
		return nil
	end
	w.begun = R.put_down(r, native)
	function w.run(s: number): boolean
		for _ = 1, math.floor(s * 10 + 0.5) do r.t += 0.1; if not R.passing(r, native, if w.row == PAL then 1 else 0, function(t) table.insert(w.logs, t) end) then return false end end
		return true
	end
	return w, r
end
T.test("a bag back: set down, then taken up, with its row", function()
	local w = hand({}); T.equal(w.begun, true); T.equal(w.run(4), true); T.equal(w.on, ME); T.equal(w.row, ME); T.equal(w.drops, 1); T.equal(w.ups, 1); T.equal(w.still, 1)
end)
T.test("a bag back: asked again when the bag stays on, or stays on the ground", function()
	local w = hand({ deaf = 2, missed = 1 }); T.equal(w.run(8), true); T.equal(w.on, ME); T.equal(w.drops, 3); T.equal(w.ups, 2)
end)
T.test("a bag back: given up when it never comes off, or is gone", function()
	local w = hand({ deaf = 99 }); T.equal(w.run(10), false); T.equal(w.on, PAL); T.equal(w.ups, 0); T.truthy(w.drops <= 10)
	w = hand({}); w.gone = true; T.equal(w.run(1), false); w = hand({ gone = true }); T.equal(w.begun, false)
end)

-- To the fence with the bag on the shoulder: the game only drives off with one in the boot (seen live).
local function trip(o: any): any
	T.clear_events(); R.stow("back")
	local boot = { holds = function() return o.holds end, loaded = function() return o.car end, look = function() return o.store end }
	local order, target = R.stow("haul", nil, ME, PAL, boot)
	return { order = order, target = target, boot = boot }
end
T.test("to the fence, bag on the shoulder and nothing in the boot: stored first, then the trip, once", function()
	local w = trip({ holds = true, car = "c", store = { bags = 0, room = 2 } }); T.equal(w.order, "boot"); T.equal(w.target, "c")
	R.stowed({ boot = { car = "c", stored = 1 } }); T.equal(#T.events("better_partner:order"), 1)
	T.equal((R.stow("haul", nil, ME, PAL, w.boot)), "haul"); R.stowed({ boot = { car = "c", stored = 1 } }); T.equal(#T.events("better_partner:order"), 1)
end)
T.test("to the fence: straight on with a bag in the boot, none on them, or no car", function()
	T.equal(trip({ holds = true, car = "c", store = { bags = 1, room = 1 } }).order, "haul"); T.equal(trip({ holds = false, car = "c", store = { bags = 0, room = 1 } }).order, "haul")
	T.equal(trip({ holds = true, store = { bags = 0, room = 1 } }).order, "haul"); T.equal(trip({ holds = true, car = "c" }).order, "haul")
end)
T.test("to the fence: nothing stored, or another order in between: no trip afterwards", function()
	trip({ holds = true, car = "c", store = { bags = 0, room = 2 } }); R.stowed({ boot = { car = "c", stored = 0 } }); T.equal(#T.events("better_partner:order"), 0)
	trip({ holds = true, car = "c", store = { bags = 0, room = 2 } }); R.stow("boot", "c", ME, PAL, {}); R.stowed({ boot = { car = "c", stored = 1 } }); T.equal(#T.events("better_partner:order"), 0)
end)

-- The car to the fence: the game removes a car of the street once far from you, and your partner with it (seen live).
local function kept_car(mission: boolean): any
	local w: any = { active = true, set = 0, gone = 0 }
	function w.native(name: string, _s: string, a: any): any
		if name == "ENTITY::IS_ENTITY_A_MISSION_ENTITY" then return mission
		elseif name == "ENTITY::SET_ENTITY_AS_MISSION_ENTITY" then T.equal(a, CAR); w.set += 1
		elseif name == "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED" then T.equal(buffer.readstring(a, 0, 16), CAR); w.gone += 1
		elseif name == "ENTITY::DOES_ENTITY_EXIST" then return true
		elseif name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return w.active
		elseif name ~= "ENTITY::SET_ENTITY_LOAD_COLLISION_FLAG" then error("another native: " .. name) end
		return nil
	end
	function w.run(s: number) for _ = 1, s * 10 do R.step(0.1, ME, PAL, false) end end
	R.keep(CAR, w.native)
	return w
end
T.test("to the fence: the car is kept while they are away, let go once you are together again", function()
	new({ together = true }); local w = kept_car(false); T.equal(w.set, 1); w.run(20); T.equal(w.gone, 0)
	w.active = false; w.run(400); T.equal(w.gone, 0); w.active = true; w.run(3); T.equal(w.gone, 1); w.run(5); T.equal(w.gone, 1)
end)
T.test("to the fence: a car the game keeps itself is left alone; one they never left with is let go", function()
	new({ together = true }); local w = kept_car(true); w.run(200); T.equal(w.set, 0); T.equal(w.gone, 0)
	w = kept_car(false); w.run(100); T.equal(w.gone, 0); w.run(40); T.equal(w.gone, 1)
end)

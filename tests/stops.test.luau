-- "Car to sell", on the way: a car that stops often but gets closer is not given up; one that stays put is.
local T = require("vise_test")
local make = require("partner_sale")
local CAR, PAL, ME = T.handle(1), T.handle(2), T.handle(3)
-- Stands `wait` seconds, then rolls `roll` metres, over and over, from `left` metres of the shop. How it ended, and when.
local function trip(left: number, wait: number, roll: number): (string?, number)
	local w = { x = left, v = 0.0, t = 0.0 }
	local function call(name: string, _s: string, ...): any
		if name == "ENTITY::GET_ENTITY_SPEED" then return w.v
		elseif name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return false end
		return nil
	end
	local Sale = make({ call = call, log = function() end, steal = { stay = function() end, to = function() end, out = function() end },
		position = function() return { x = w.x, y = 0.0, z = 0.0 } end, apart = function() return 300.0 end })
	local s: any = { car = CAR, sale = { 0.0, 0.0, 0.0, "Shop" }, price = 100, retries = 0, told = 0.0, you = 300.0, left = left, still = 0.0, since = 0.0, age = 0.0, apart = true, led = true }
	local cycle, dt = 0.0, 0.25
	for i = 1, 5000 do
		if i % 40 == 0 then T.wait(0.02) end
		cycle += dt; w.t += dt; s.age += dt; s.since += dt
		w.v = if cycle > wait then 8.0 else 0.0
		w.x -= w.v * dt
		if cycle > wait + roll / 8.0 then cycle = 0.0 end
		local on, key = Sale.step({ steal = s, partner = PAL }, ME, dt, nil)
		if not on then return key, w.t end
		if s.parking then return "parked", w.t end
	end
	return nil, w.t
end
T.test("sale: stops at every crossing but gets closer: not given up", function() T.equal((trip(1000.0, 9.0, 40.0)), "parked") end)
T.test("sale: does not move at all: given up after about four minutes, not before (a queue at a red light lasted more than two)", function()
	local how, t = trip(500.0, 1e9, 0.0); T.equal(how, "bring_stuck"); T.truthy(t > 220.0 and t < 270.0)
end)
T.test("sale: inches forward: given up after twenty minutes", function() T.equal((trip(500.0, 9.0, 1.0)), "bring_stuck") end)

T.test("sale: stock VISE skips the unavailable story-thread native without throwing", function()
	local calls = {}
	local Sale = make({ call = function(name: string) table.insert(calls, name); error("unexpected native") end,
		log = function() end, resolve = function(name: string)
			T.equal(name, "VISE::_SMS_STORY_THREAD"); return nil
		end })
	Sale.ask(0x072B3FF4, "I sold the car.")
	T.equal(#calls, 0)
	T.equal(Sale.chat, nil)
end)

T.test("sale: a resolved thread checks support and enables replies only for a supported character", function()
	local calls, supported = {}, false
	local Sale = make({ call = function(name: string, _sig: string, ...: any): any
		table.insert(calls, name)
		if name == "VISE::_SMS_STORY_THREAD" then return supported end
		return nil
	end, log = function() end, resolve = function() return "0x56495345534D5334" end })
	Sale.awake = true
	Sale.ask(0xD058819F, "I sold the car.")
	T.equal(table.concat(calls, " "), "VISE::_SMS_STORY_THREAD")
	T.equal(Sale.chat, nil)
	calls, supported = {}, true
	Sale.ask(0x072B3FF4, "I sold the car.")
	T.equal(table.concat(calls, " "), "VISE::_SMS_STORY_THREAD VISE::_SMS_SEND VISE::_SMS_SET_REPLIES")
	T.equal(Sale.chat.who, 0x072B3FF4)
end)

T.test("sale: buyer names are shown in stock notifications as well as supported chats", function()
	local sent, asked = {}, {}
	local Sale = make({ call = function(name: string): any
		if name == "PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH" then return 0x072B3FF4 end
		if name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return false end
		return nil
	end, log = function() end, resolve = function() return nil end })
	Sale.card = function(who: number, line: string) table.insert(sent, { who, line }); return 1 end
	Sale.ask = function(who: number, line: string, supported: boolean) table.insert(asked, { who, line, supported }) end
	T.equal(Sale.buyer_label({ 0, 0, 0, "Ambrosia" }), "Pay 'n' Spray (Ambrosia)")
	T.equal(Sale.buyer_label({ -6443.2, 3284.5, 5.4, "Moses" }), "Moses")
	T.equal(Sale.buyer_label(nil), nil)
	Sale.buyer_name = "Pay 'n' Spray (Ambrosia)"
	T.equal(Sale.send(), true)
	T.equal(sent[1][1], 0x072B3FF4)
	T.equal(sent[1][2], "I sold the car to Pay 'n' Spray (Ambrosia). I can meet you, or see you later. Use Meet up on the wheel.")
	T.equal(asked[1][2], "I sold the car to Pay 'n' Spray (Ambrosia). I can meet you, or see you later.")
	T.equal(asked[1][3], false)
	Sale.buyer_name = nil
	T.equal(Sale.send(), true)
	T.truthy(string.find(sent[2][2], "I can meet you, or see you later.", 1, true) ~= nil)
	T.equal(string.find(sent[2][2], "Buyer:", 1, true), nil)
end)

T.test("sale: supported partner chats do not repeat the stock wheel instruction", function()
	local sent, asked, supported = {}, {}, true
	local Sale = make({ call = function(name: string): any
		if name == "PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH" then return 0x072B3FF4 end
		if name == "PLAYER::_IS_SWITCH_PARTNER_ACTIVE" then return false end
		if name == "VISE::_SMS_STORY_THREAD" then return supported end
		return nil
	end, log = function() end, resolve = function() return "0x56495345534D5334" end })
	Sale.card = function(who: number, line: string) table.insert(sent, { who, line }); return 1 end
	Sale.ask = function(who: number, line: string, supported: boolean) table.insert(asked, { who, line, supported }) end
	T.equal(Sale.send(), true)
	T.equal(string.find(sent[1][2], "Use Meet up", 1, true), nil)
	T.equal(asked[1][2], sent[1][2])
	T.equal(asked[1][3], true)
	supported = false
	T.equal(Sale.send(), true)
	T.truthy(string.find(sent[2][2], "Use Meet up on the wheel.", 1, true) ~= nil)
	T.equal(asked[2][3], false)
end)

T.test("sale: opt-in dedicated stock contact is reusable and can be removed", function()
	local calls, added, removed = {}, 0, {}
	local Sale = make({ call = function(name: string, _sig: string, who: any): any
		table.insert(calls, { name, who }); return nil
	end, log = function() end, resolve = function() return nil end,
	settings = function(key: string) return if key == "sale_contact" then true else nil end,
	contact = function(name: string) T.equal(name, "Better Partner"); added += 1; return 0x42504152 end,
	remove_contact = function(id: number) table.insert(removed, id); return true end })
	Sale.ask(0xD058819F, "I sold the car.")
	T.equal(added, 1)
	T.equal(Sale.chat.who, 0x42504152)
	T.equal(Sale.chat.dedicated, true)
	T.equal(calls[1][1], "VISE::_SMS_SEND")
	T.equal(calls[1][2], 0x42504152)
	T.equal(calls[2][1], "VISE::_SMS_SET_REPLIES")
	Sale.ask(0xD058819F, "Another sale.")
	T.equal(added, 1)
	Sale.close()
	T.equal(removed[1], 0x42504152)
	T.equal(Sale.contact, nil)
	T.equal(Sale.chat, nil)
end)

T.test("sale: master prompt off suppresses sale cards and SMS without blocking stock fallback", function()
	local calls = {}
	local Sale = make({ call = function(name: string) table.insert(calls, name); return nil end,
		log = function() end, settings = function(key: string) return if key == "prompts" then false else true end })
	Sale.ask(0x072B3FF4, "I sold the car.")
	T.equal(Sale.card(0x072B3FF4, "I sold the car."), nil)
	T.equal(#calls, 0)
	T.equal(Sale.chat, nil)
end)

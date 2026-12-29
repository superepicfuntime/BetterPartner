-- Better Partner: one short text under the picture when an order is refused, or stops before it is done, and why.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Nothing here for a success, for progress, or when you cancel. A key without a text shows nothing and is logged.
-- To add a language, copy a block of TEXT; every key must stay. %s: your partner's name.
local N: any = {}

N.SETTINGS = {
	again_s = 8.0,  -- the same text not twice in that time
	wait_s = 6.0,   -- longest wait for a spoken line to end
	hush_s = 2.0,   -- longest wait for a line that has not begun: it may never come
	after_s = 0.3,  -- between that line and the text
	show_ms = 4000,
	rest = false,   -- also say, after a loot that went well, that things were left out of reach
}

N.TEXT = {
	en = {
		sell_lost = "The sale fell through: the car was not handed over.",
		partner = "Your partner",
		no_room = "Bag full: %s has no room left.",
		purse = "Cash left behind: you cannot carry any more.",
		no_loot = "Nothing to take here.",
		loot_shut = "Loot out of reach: it is locked away or cannot be walked to.",
		loot_rest = "Some loot is still out of reach.",
		loot_left = "Loot abandoned: you are too far away.",
		loot_fight = "Loot abandoned: the fight goes on.",
		steal_tracker = "This car cannot be taken: it has a tracker.",
		steal_cloner = "This car cannot be taken: it needs an electronic key.",
		steal_shut = "This car cannot be taken: it is locked.",
		steal_unsure = "This car cannot be taken: unknown anti-theft device.",
		steal_taken = "This car cannot be taken: someone is in it.",
		steal_yours = "You are already in this car.",
		steal_wreck = "This car can no longer be driven.",
		steal_far = "This car is too far away.",
		steal_stop = "Stop the vehicle first: %s has to get out.",
		steal_path = "%s cannot get to the car.",
		steal_start = "The car does not start.",
		steal_lost = "%s is far behind: wait a little.",
		sell_own = "This car is yours: %s will not sell it.",
		sell_limit = "Sale limit reached for today.",
		sell_busy = "A car sale is already under way.",
		sell_story = "Nobody buys this car.",
		sell_bags = "There are bags in the boot of this car.",
		sell_later = "Nobody buys stolen cars yet.",
		bring_stuck = "The car is stuck on the way.",
		no_delivery = "No car was delivered: check Scooter Bros.",
		order_premium = "Order not possible: Scooter Bros Premium is needed.",
		order_credit = "Order not possible: no delivery left.",
		order_coming = "A delivery is already on its way.",
		order_record = "Order not possible: your car is missing or impounded.",
		order_absent = "Order not possible: your car is not available.",
		order_damaged = "Order not possible: your car is damaged.",
		order_driven = "Order not possible: someone is in your car.",
		order_wanted = "Order not possible: the police are after you.",
		order_moving = "Order not possible: stop moving first.",
		order_place = "Order not possible: no delivery to this place.",
		order_self = "Order not possible: place it yourself on Scooter Bros.",
		no_car = "No car available nearby.",
		no_target = "Aim at someone first.",
		no_partner = "%s is not here.",
		busy = "Not during a mission.",
		in_car = "%s has to be on foot.",
		drive_failed = "%s could not take the wheel.",
		kill_failed = "The target is still alive.",
		boot_full = "The boot is full.",
		boot_part = "Boot full: %s keeps the rest.",
		boot_none = "This car has no boot for the bags.",
		boot_unknown = "Open this boot yourself first.",
		boot_far = "The car is too far away.",
		boot_locked = "The car is locked.",
		boot_path = "%s cannot get to the boot.",
		boot_no_bag = "%s has no bag.",
		boot_failed = "%s could not put the bag away.",
		haul_wheel = "Leave the wheel to %s.",
		haul_empty = "There is no bag to sell.",
		hand_no = "Not possible right now: try again.",
		hand_busy = "%s has to finish handing over first.",
		hand_car = "You both have to be on foot.",
		w_stopped = "Handing over is not available.",
		w_order = "An order is already under way.",
		w_combat = "Not in the middle of a fight.",
		w_far = "%s is too far away.",
		w_no_room = "You have no room left.",
		w_your_bag = "Put your own bag down first.",
		w_two_bag = "%s already has two bags.",
		w_two_weapon = "%s already has two weapons.",
		w_rolling = "Stop the vehicle first.",
		w_seated = "You are already in a car.",
	},
	fr = {
		sell_lost = "Vente annulée : la voiture n'a pas été livrée.",
		partner = "Ton partenaire",
		no_room = "Sac plein : %s n'a plus de place.",
		purse = "Argent laissé sur place : tu ne peux pas en porter plus.",
		no_loot = "Rien à prendre ici.",
		loot_shut = "Butin hors de portée : il est enfermé ou inaccessible.",
		loot_rest = "Il reste du butin hors de portée.",
		loot_left = "Butin abandonné : tu es trop loin.",
		loot_fight = "Butin abandonné : le combat continue.",
		steal_tracker = "Impossible de prendre cette voiture : elle a un traceur.",
		steal_cloner = "Impossible de prendre cette voiture : il faut une clé électronique.",
		steal_shut = "Impossible de prendre cette voiture : elle est verrouillée.",
		steal_unsure = "Impossible de prendre cette voiture : antivol inconnu.",
		steal_taken = "Impossible de prendre cette voiture : elle est occupée.",
		steal_yours = "Tu es déjà dans cette voiture.",
		steal_wreck = "Cette voiture ne peut plus rouler.",
		steal_far = "Cette voiture est trop loin.",
		steal_stop = "Arrête d'abord le véhicule : %s doit descendre.",
		steal_path = "%s ne peut pas rejoindre la voiture.",
		steal_start = "La voiture ne démarre pas.",
		steal_lost = "%s est loin derrière : attends un peu.",
		sell_own = "Cette voiture est à toi : %s ne la vendra pas.",
		sell_limit = "Limite de vente du jour atteinte.",
		sell_busy = "Une vente de voiture est déjà en cours.",
		sell_story = "Personne n'achète cette voiture.",
		sell_bags = "Il y a des sacs dans le coffre de cette voiture.",
		sell_later = "Personne n'achète encore de voitures volées.",
		bring_stuck = "La voiture est bloquée en route.",
		no_delivery = "Aucune voiture livrée : vérifie Scooter Bros.",
		order_premium = "Commande impossible : il faut Scooter Bros Premium.",
		order_credit = "Commande impossible : plus de livraison disponible.",
		order_coming = "Une livraison est déjà en route.",
		order_record = "Commande impossible : ta voiture est introuvable ou à la fourrière.",
		order_absent = "Commande impossible : ta voiture n'est pas disponible.",
		order_damaged = "Commande impossible : ta voiture est endommagée.",
		order_driven = "Commande impossible : quelqu'un est dans ta voiture.",
		order_wanted = "Commande impossible : la police te recherche.",
		order_moving = "Commande impossible : arrête-toi d'abord.",
		order_place = "Commande impossible : pas de livraison à cet endroit.",
		order_self = "Commande impossible : passe-la toi-même sur Scooter Bros.",
		no_car = "Aucune voiture disponible à proximité.",
		no_target = "Vise d'abord quelqu'un.",
		no_partner = "%s n'est pas là.",
		busy = "Pas pendant une mission.",
		in_car = "%s doit être à pied.",
		drive_failed = "%s n'a pas pu prendre le volant.",
		kill_failed = "La cible est toujours en vie.",
		boot_full = "Le coffre est plein.",
		boot_part = "Coffre plein : %s garde le reste.",
		boot_none = "Cette voiture n'a pas de coffre pour les sacs.",
		boot_unknown = "Ouvre d'abord ce coffre toi-même.",
		boot_far = "La voiture est trop loin.",
		boot_locked = "La voiture est verrouillée.",
		boot_path = "%s ne peut pas atteindre le coffre.",
		boot_no_bag = "%s n'a pas de sac.",
		boot_failed = "%s n'a pas pu ranger le sac.",
		haul_wheel = "Laisse le volant à %s.",
		haul_empty = "Il n'y a aucun sac à vendre.",
		hand_no = "Échange impossible pour l'instant : réessaie.",
		hand_busy = "%s doit d'abord finir l'échange en cours.",
		hand_car = "Il faut être à pied tous les deux.",
		w_stopped = "Échange indisponible.",
		w_order = "Un ordre est déjà en cours.",
		w_combat = "Pas en plein combat.",
		w_far = "%s est trop loin.",
		w_no_room = "Tu n'as plus de place.",
		w_your_bag = "Pose d'abord ton sac.",
		w_two_bag = "%s a déjà deux sacs.",
		w_two_weapon = "%s a déjà deux armes.",
		w_rolling = "Arrête d'abord le véhicule.",
		w_seated = "Tu es déjà en voiture.",
	},
}

-- The same reason under another name: the wheel's words, and what a key means for one order ("order:key").
local SAME: { [string]: string } = {
	w_gone = "no_partner", w_no_car = "no_car", w_mission = "busy", w_tracker = "steal_tracker", w_own = "sell_own",
		w_limit = "sell_limit", w_unsold = "sell_story", w_loaded = "sell_bags",
	w_later = "sell_later", w_coming = "order_coming", w_premium = "order_premium", w_credit = "order_credit",
		w_haul_empty = "haul_empty",
	w_in_car = "hand_car", w_not_now = "hand_no",
	["hand:in_car"] = "hand_car", ["hand:failed"] = "hand_no",
	["drive:failed"] = "drive_failed", ["haul:failed"] = "drive_failed", ["kill:failed"] = "kill_failed",
		["boot:failed"] = "boot_failed",
}
-- What partner_delivery.luau answers when the car is not ordered. "" : nothing to say.
local ORDER: { [string]: string } = {
	["no premium"] = "order_premium", ["no credit"] = "order_credit", ["a delivery is under way"] = "order_coming",
	["no record of your car, or impounded"] = "order_record", ["your car is busy"] = "order_absent",
		["your car is not in the world"] = "order_absent",
	["your car is damaged"] = "order_damaged", ["someone drives your car"] = "order_driven", ["wanted"] = "order_wanted",
	["you move too fast"] = "order_moving", ["not a place for deliveries"] = "order_place",
	["not looked up"] = "order_self", ["account not read"] = "order_self", ["the order cannot be named"] = "order_self",
		["no file"] = "order_self",
	["your car is near"] = "", ["a mission"] = "", ["you are down"] = "",
}
-- Known and never shown: successes, progress. After the start of an order also what you or the story decided.
local QUIET = { going = true, following = true, done = true, order_car = true, bring_ready = true, bring_seat = true,
	ready_sell = true, steal_parked = true, boot_done = true, press_game = true }
local QUIET_END = { busy = true, steal_yours = true }
local NAMES = { [0x072B3FF4] = "Jason", [0xD058819F] = "Lucia" }
N.SAME, N.ORDER, N.QUIET = SAME, ORDER, QUIET

local call: any, log: any, french: any, story: any, voices: any = nil, nil, nil, nil, nil
local S: any = nil

function N.setup(o: any)
	call, log, french, story, voices = o.call, o.log, o.french, o.story, o.voices
	S = { t = 0.0, poll = 1.0, quiet = 1.0, shown = {}, job = nil, next = nil, me = nil, switched = -10.0 }
end

function N.words(key: string): string?
	local t: any = if french() then N.TEXT.fr else N.TEXT.en
	local text = t[key]
	if text == nil or string.find(text, "%s", 1, true) == nil then
		return text
	end
	local who = tonumber(call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->i32")) or 0
	local name = NAMES[who % 4294967296]
	if name == nil then
		name = t.partner
		if string.sub(text, 1, 2) ~= "%s" then
			name = string.lower(string.sub(name, 1, 1)) .. string.sub(name, 2)
		end
	end
	return (string.gsub(text, "%%s", name))
end

-- A reason. `order`: whose, where the same key means different things. `ended`: the order had begun; else it was refused.
function N.why(key: string?, order: string?, ended: boolean?)
	if S == nil then
		return
	end
	local j = S.job
	if ended and order == "loot" and j ~= nil and j.order == "loot" then
		if j.noted then
			return -- said when it happened
		end
		local locked = j.locked or 0
		if key == nil and N.SETTINGS.rest and locked > 0 then
			key = "loot_rest"
		elseif key == "no_loot" and locked + (j.doors or 0) > 0 then
			key = "loot_shut"
		end
	end
	if key == nil or QUIET[key] or ended and QUIET_END[key] then
		return
	end
	local k = SAME[(order or "") .. ":" .. key] or SAME[key] or key
	if N.TEXT.en[k] == nil and string.sub(k, 1, 7) == "w_boot_" then
		k = string.sub(k, 3)
	end
	if k == "partner" or N.TEXT.en[k] == nil then
		log("notice: no text for " .. key .. (if order ~= nil then " (" .. order .. ")" else ""))
		return
	end
	local me = call("PLAYER::PLAYER_PED_ID", "->h")
	if S.me ~= nil and me ~= S.me or S.t - S.switched < 1.0 then
		return -- someone else is played now: that is what ended it
	end
	S.next = { key = k, at = S.t }
end

-- Is one of the two speaking, or about to? And: is it heard now?
local function spoken(): (boolean, boolean)
	local v = voices.state()
	if type(v) ~= "table" then
		return false, false
	end
	for _, ped in if v.w ~= nil then { v.w.me, v.w.pal } else {} do
		if (tonumber(call("AUDIO::_GET_PLAYING_SPEECH_CONTEXT", "h->u32", ped)) or 0) ~= 0 then
			return true, true
		end
	end
	return v.run ~= nil or #v.queue > 0 or v.talks == true, false -- the game may say "a conversation" with nobody speaking
end

-- Every tick, after the voices. `j`: the order going on.
function N.tick(dt: number, j: any, on: boolean)
	S.t += dt
	S.poll += dt
	if S.poll >= 0.25 then
		S.poll = 0.0
		local me = call("PLAYER::PLAYER_PED_ID", "->h")
		if me ~= S.me then
			if S.me ~= nil then
				S.next, S.switched = nil, S.t
			end
			S.me = me
		end
	end
	if j ~= S.job then
		S.job = j
		if j ~= nil then
			S.next = nil -- a new order: the old one no longer matters
		end
	end
	if j ~= nil and not j.noted then
		local no = if j.bring ~= nil then j.bring.refused else nil
		if j.order == "loot" and j.full then
			N.why("no_room")
			j.noted = true
		elseif type(no) == "string" then
			j.noted = true
			if ORDER[no] ~= "" then
				N.why(ORDER[no] or no, "mycar")
			end
		end
	end
	local n = S.next
	if n == nil then
		return
	elseif not on or story() and n.key ~= "busy" then
		S.next = nil
		return
	end
	local busy, heard = spoken()
	n.heard = n.heard or heard
	S.quiet = if busy then 0.0 else S.quiet + dt
	if S.quiet < N.SETTINGS.after_s and S.t - n.at < (if n.heard then N.SETTINGS.wait_s else N.SETTINGS.hush_s) then
		return
	end
	S.next = nil
	local text = N.words(n.key)
	if text == nil or S.t - (S.shown[n.key] or -1000.0) < N.SETTINGS.again_s then
		return
	end
	S.shown[n.key] = S.t
	log("notice: " .. n.key .. ": " .. text)
	pcall(vise.subtitle.show, text, N.SETTINGS.show_ms)
end

-- A fault here must never reach the mod: no more texts, the orders go on.
for _, name in { "why", "tick" } do
	local f = N[name]
	N[name] = function(...: any)
		if N.broken then
			return
		end
		local ok, err = pcall(f, ...)
		if not ok then
			N.broken = true
			log("notice: stopped, " .. tostring(err))
		end
	end
end

return N

-- Partner Orders: the way your partner goes round a shop.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- The next piece is the one with the shortest way ON FOOT, not through the counter, and one that stands apart goes before
-- one with many others around it: else it is left behind and costs a long way back at the end.
local M: any = {}

M.SETTINGS = {
	cell = 0.4,    -- the same squares as the loot's own map of the room
	low = 0.65,    -- below your partner's middle: the body of a counter, not the glass on it
	rays = 70,     -- a tick
	per_tick = 12, -- pieces a tick whose places to stand are looked up
	reach = 1.15,  -- from where a piece is taken
	apart = 1.5,   -- pieces nearer than that keep it company
	company = 0.2, -- metres each of them is worth
	last = 0.2,    -- metres a metre from the last piece is worth
	yours = 100.0, -- on your side: last of all
}

-- Two free squares may still have a thin wall between them: `shut` holds the ways that are closed, as square * 4 + way.
local WAYS = { [0] = 1000, 1, -1000, -1 }

-- Called every tick of the loot. `meets` is the mod's own ray.
function M.map(scan: any, partner: string, queue: { any }?, meets: any)
	local w = if scan ~= nil then scan.walk else nil
	if w == nil or w.free == nil or w.open[w.next] ~= nil then
		return -- the room itself is not known yet
	end
	local S, m = M.SETTINGS, scan.route
	if m == nil then
		m = { open = { 0 }, next = 1, free = { [0] = true }, seen = {}, shut = {}, at = scan.me }
		scan.route = m
	end
	if m.done then
		local n = 0
		for _, item in queue or {} do
			if item.reach == nil or item.reach.map ~= m then
				M.places(m, item)
				n += 1
				if n >= S.per_tick then
					return
				end
			end
		end
		return
	end
	local rays, z = 0, m.at.z - S.low
	while rays < S.rays do
		local c = m.open[m.next]
		if c == nil then
			m.done = true
			return
		end
		m.next += 1
		local i = math.floor(c / 1000 + 0.5)
		local k = c - i * 1000
		for way = 0, 3 do
			local key = c + WAYS[way]
			if w.been[key] and not m.seen[key] then -- a square already done has looked this way itself
				rays += 1
				local ti = math.floor(key / 1000 + 0.5)
				local tk = key - ti * 1000
				if meets({ x = m.at.x + i * S.cell, y = m.at.y + k * S.cell, z = z },
					{ x = m.at.x + ti * S.cell, y = m.at.y + tk * S.cell, z = z }, 81, partner) ~= nil then
					m.shut[c * 4 + way] = true
					m.shut[key * 4 + (way + 2) % 4] = true
				elseif not m.free[key] then
					m.free[key] = true
					table.insert(m.open, key)
				end
			end
		end
		m.seen[c] = true
	end
end

function M.places(m: any, item: any)
	local S, out = M.SETTINGS, { map = m }
	local ci, ck = math.floor((item.at.x - m.at.x) / S.cell + 0.5), math.floor((item.at.y - m.at.y) / S.cell + 0.5)
	for i = ci - 3, ci + 3 do
		for k = ck - 3, ck + 3 do
			if m.free[i * 1000 + k] then
				local far = math.sqrt((m.at.x + i * S.cell - item.at.x) ^ 2 + (m.at.y + k * S.cell - item.at.y) ^ 2)
				if far > 0.45 and far <= S.reach then
					table.insert(out, i * 1000 + k)
				end
			end
		end
	end
	item.reach = out
end

local function cell(m: any, x: number, y: number): number?
	local S = M.SETTINGS
	local ci, ck = math.floor((x - m.at.x) / S.cell + 0.5), math.floor((y - m.at.y) / S.cell + 0.5)
	local best, near = nil, 1.0
	for i = ci - 2, ci + 2 do
		for k = ck - 2, ck + 2 do
			if m.free[i * 1000 + k] then
				local far = math.sqrt((m.at.x + i * S.cell - x) ^ 2 + (m.at.y + k * S.cell - y) ^ 2)
				if far < near then
					best, near = i * 1000 + k, far
				end
			end
		end
	end
	return best
end

-- How far every square is on foot from there; kept until your partner stands on another square.
local function far_from(m: any, from: any): { [number]: number }?
	local start = cell(m, from.x, from.y)
	if start == nil then
		return nil
	elseif m.from == start then
		return m.far
	end
	local far, open, n = { [start] = 0.0 }, { start }, 1
	local free, shut, step = m.free, m.shut, M.SETTINGS.cell
	while open[n] ~= nil do
		local c = open[n]
		n += 1
		local d = far[c] + step
		for way = 0, 3 do
			local k = c + WAYS[way]
			if far[k] == nil and free[k] and not shut[c * 4 + way] then
				far[k] = d
				table.insert(open, k)
			end
		end
	end
	m.from, m.far = start, far
	return far
end

function M.ready(scan: any): boolean
	return scan ~= nil and scan.route ~= nil and scan.route.done == true
end

-- On foot from there to a place, or nil when the map cannot tell.
function M.walk(scan: any, from: any, x: number, y: number): number?
	if not M.ready(scan) then
		return nil
	end
	local far, to = far_from(scan.route, from), cell(scan.route, x, y)
	return if far ~= nil and to ~= nil then far[to] else nil
end

local function flat(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- Which piece of the queue comes next.
function M.pick(scan: any, queue: { any }, from: any, last: any, side: ((any) -> boolean)?): number?
	local S, best, least = M.SETTINGS, nil, math.huge
	if from == nil then
		return if #queue > 0 then 1 else nil
	end
	local far = if M.ready(scan) then far_from(scan.route, from) else nil
	if far == nil then -- no map: straight on, and along the counter from the last piece
		for i, item in queue do
			local d = (item.at.x - from.x) ^ 2 + (item.at.y - from.y) ^ 2 + (item.at.z - from.z) ^ 2
			d = math.sqrt(d) + (if side ~= nil and side(item) then S.yours else 0.0)
			if last ~= nil and d < S.yours and math.abs(item.at.x - last.x) + math.abs(item.at.y - last.y) < 1.2 then
				local on = math.sqrt((item.at.x - last.x) ^ 2 + (item.at.y - last.y) ^ 2 + (item.at.z - last.z) ^ 2)
				if on < 0.9 then
					d = on - 10.0
				end
			end
			if d < least then
				best, least = i, d
			end
		end
		return best
	end
	-- How many stand in each 1.5 m square: company is counted over the nine around a piece, cheaply.
	local crowd: { [number]: { any } } = {}
	local function square(v: number): number
		return math.floor(v / S.apart)
	end
	for _, item in queue do
		local key = square(item.at.x) * 100000 + square(item.at.y)
		crowd[key] = crowd[key] or {}
		table.insert(crowd[key], item)
	end
	for i, item in queue do
		if item.reach == nil or item.reach.map ~= scan.route then
			M.places(scan.route, item)
		end
		local d = math.huge
		for _, key in item.reach do
			d = math.min(d, far[key] or math.huge)
		end
		if d == math.huge then -- nowhere to stand by it on the map
			d = flat(item.at, from) + 5.0
		end
		if side ~= nil and side(item) then
			d += S.yours
		end
		if last ~= nil then
			d += S.last * flat(item.at, last)
		end
		if d < least then -- the company only adds to it
			local x, y = square(item.at.x), square(item.at.y)
			for a = x - 1, x + 1 do
				for b = y - 1, y + 1 do
					for _, other in crowd[a * 100000 + b] or {} do
						if flat(other.at, item.at) < S.apart then
							d += S.company
						end
					end
				end
			end
			if d < least then
				best, least = i, d
			end
		end
	end
	return best
end

return M

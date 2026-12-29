-- The game's own draw for plain cash whose sum it has not fixed yet. Reads only: nothing written, no native called.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Used by partner_orders.luau: it gets draw(item) and own_table(base, item) added to `Walk`.
return function(Walk: any, mem: (number, number) -> buffer?, u32_at: (number) -> number?, u64_at: (number) -> number?,
	image_base: () -> number?, log: (string) -> ())
    local ARCH, TABLES = 0x76D5CD0, 0x99A9F98 -- model registry; loot table manager
    local known: { [string]: number } = {}
    local kept: any = {} -- tables already read

    local function table_of_model(base: number, model: string): number?
        if known[model] ~= nil then
            return known[model]
        end
        local count = u32_at(base + ARCH + 4)
        local list, stride = u64_at(base + ARCH - 0x38), u32_at(base + ARCH - 0x30)
        local high, low = tonumber(string.sub(model, 1, 8), 16), tonumber(string.sub(model, 9, 16), 16)
        if count == nil or count == 0 or count > 0x100000 or list == nil or stride == nil or #model ~= 16 or high == nil
	or low == nil then
            return nil
        end
        local at = ((high % count) * (4294967296 % count) + low) % count
        local bucket = mem(base + ARCH + 8 + at * 0x58, 0x20)
        local n = if bucket ~= nil then buffer.readu32(bucket, 4) else 0
        if bucket == nil or n == 0 or n > 512 then
            return nil
        end
        local function p(o: number): number
            return buffer.readu32(bucket, o + 4) * 4294967296 + buffer.readu32(bucket, o)
        end
        local keys, ids = mem(p(8), n * 8), mem(p(0x18), n * 4)
        if keys == nil or ids == nil then
            return nil
        end
        for i = 0, n - 1 do
            if buffer.readu32(keys, i * 8) == low and buffer.readu32(keys, i * 8 + 4) == high then
                local id = bit32.band(buffer.readu32(ids, i * 4), 0x3FFFFF)
                local arch = if id ~= 0x3FFFFF then u64_at(list + id * stride) else nil
                local own = if arch ~= nil then mem(arch + 0x60, 12) else nil
                if own ~= nil and buffer.readu32(own, 0) == low and buffer.readu32(own, 4) == high then
                    known[model] = buffer.readu32(own, 8)
                    return known[model]
                end
            end
        end
        return nil
    end

    -- kind, { { what, chance, sort, min, max } }; nil when the table is not there or asks for a condition
    local function table_rows(base: number, id: number): (number?, any)
        local manager = u64_at(base + TABLES)
        local head = if manager ~= nil then mem(manager, 0x28) else nil
        if manager == nil or head == nil then
            return nil, nil
        end
        local n = buffer.readu16(head, 8)
        local more = if n > 0 and n <= 64 then u64_at(manager) else nil
        local maps = if more ~= nil then mem(more, n * 0x18) else nil
        for k = 0, n do -- the first map, then the others from the last to the first, as the game does
            local b, o = head, 0x10
            if k > 0 then
                if maps == nil then
                    return nil, nil
                end
                b, o = maps, (n - k) * 0x18
            end
            local groups = buffer.readu32(b, o + 8)
            local first = buffer.readu32(b, o + 20) * 4294967296 + buffer.readu32(b, o + 16)
            local g = if groups > 0 then bit32.band(bit32.rshift(id, 7), groups - 1) else 0
            for _ = 1, math.min(groups, 8) do
                local raw = mem(first + g * 0x290, 0x290)
                if raw == nil then
                    return nil, nil
                end
                local open = false
                for i = 0, 15 do
                    local tag = buffer.readu8(raw, i)
                    open = open or tag == 0x80
                    local at = 16 + i * 40
                    if tag == bit32.band(id, 0x7F) and buffer.readu32(raw, at) == id
	and bit32.band(buffer.readu8(raw, at + 0x24), 4) == 0 then
                        local count = buffer.readu16(raw, at + 0x18)
                        local from = buffer.readu32(raw, at + 0x14) * 4294967296 + buffer.readu32(raw, at + 0x10)
                        local list = if count > 0 and count <= 64 then mem(from, count * 0x28) else nil
                        if list == nil then
                            return nil, nil
                        end
                        local rows = {}
                        for r = 0, count - 1 do
                            local q = r * 0x28
                            if buffer.readu32(list, q + 0x10) ~= 0 then
                                return nil, nil -- a condition: not ours to judge
                            end
                            table.insert(rows, { what = buffer.readu32(list, q), chance = buffer.readf32(list, q + 0x14),
                                sort = buffer.readu32(list, q + 0x18), min = buffer.readu32(list, q + 0x1C),
	max = buffer.readu32(list, q + 0x20) })
                        end
                        return buffer.readu32(raw, at + 8), rows
                    end
                end
                if open then
                    break
                end
                g = bit32.band(g + 1, groups - 1)
            end
        end
        return nil, nil
    end

    local function between(min: number, max: number): number -- 140B490B0: normal, middle 0.5, spread 0.2, kept in 0..1
        local u, v, s = 0, 0, 0
        repeat
            u, v = math.random() * 2 - 1, math.random() * 2 - 1
            s = u * u + v * v
        until s > 0 and s < 1
        local r = math.clamp(0.5 + 0.2 * u * math.sqrt(-2 * math.log(s) / s), 0, 1)
        return math.min(max, min + math.floor(r * (max - min + 1) + 0.5))
    end

    local function draw(base: number, id: number, depth: number): number?
        local t = kept[id]
        if t == nil then
            local k, r = table_rows(base, id)
            if r == nil then
                return nil
            end
            t = { kind = k, rows = r }
            kept[id] = t
        end
        local kind, rows = t.kind, t.rows
        if depth > 5 or (kind ~= 1 and kind ~= 3) then
            return nil
        end
        local sum = 0
        local function give(row: any): boolean
            if row.sort == 12 then
                local more = draw(base, row.what, depth + 1)
                sum += more or 0
                return more ~= nil
            elseif row.sort == 8 and row.what == 0x7C407083 then
                sum += between(row.min, row.max)
            end
            return true
        end
        if kind == 1 then -- each row by its own chance (140B48AD0)
            for _, row in rows do
                if row.chance >= math.random() and not give(row) then
                    return nil
                end
            end
            return sum
        end
        local all = 0 -- one row, by weight (140B48BB0)
        for _, row in rows do
            all += row.chance
        end
        local at, seen = math.random() * all, 0
        for i, row in rows do
            seen += row.chance
            if seen >= at or i == #rows then
                return if give(row) then sum else nil
            end
        end
        return nil
    end

    -- A table set on this very object (14302B830: +AEC, else +AF0), read as Walk.held_here does; nil = none or not readable
    function Walk.own_table(base: number, item: any): number?
        if item.h ~= nil and not item.known or type(item.index) ~= "number" then
            return nil -- seen by its handle only: no slot to read
        end
        local kind = base + 0xABBF3B0 + 4 * 0x238
        local words, column, index, stores = u32_at(kind + 0x14), mem(kind + 0x59, 1), u64_at(kind + 0x20), u64_at(kind + 0x30)
        local c = if column ~= nil then buffer.readu8(column, 0) else 0xFF
        if words == nil or words == 0 or words > 4096 or c == 0xFF or index == nil or stores == nil then
            return nil
        end
        local row = mem(index + (words * item.index + c) * 2, 2)
        local first, size = u64_at(stores + c * 16), u32_at(stores + c * 16 + 8)
        if row == nil or buffer.readu16(row, 0) == 0xFFFF or first == nil or size == nil or size < 0xAF4 then
            return nil
        end
        local own = mem(first + buffer.readu16(row, 0) * size + 0xAEC, 8)
        if own == nil then
            return nil
        end
        local a, b = buffer.readu32(own, 0), buffer.readu32(own, 4)
        return if a ~= 0 then a elseif b ~= 0 then b else nil
    end

    -- What the game would draw for this prop; nil = not known, and then nothing may be paid.
    function Walk.draw(item: any): number?
        local base = image_base()
        if base == nil then
            return nil
        end
        local id = Walk.own_table(base, item)
        id = id or table_of_model(base, item.model)
        local sum = if id ~= nil and id ~= 0 then draw(base, id, 0) else nil
        log(string.format("loot: %s table %08X, drawn %s", item.model, id or 0, tostring(sum)))
        return if sum ~= nil and sum > 0 then sum else nil
    end

    -- What each list of the game holds: "list item", in pairs.
    for table_id, item in string.gmatch("05FA28A8 1447376B 0B8C58E6 C4068DE5 2580E821 661B9048 3308D8E8 E60D02F5 3344E561 849EFA14 43139C06 C7E59BAC "
        .. "433C90FF 20B875FC 5184E917 700874C8 596BBD5D 0E75D177 60E94B70 F7E34C21 6FD48C6E B6FB86ED 7018315C 961EDE90 74EA745A 38AA25DF "
        .. "8589708F F0C21B48 8C92A3B7 B86E6A13 8ECB8085 8F9D8CFA A662C172 8F07F1C7 AA29DED8 4D394EFD AD5A5FF2 446B2FFD AE27E6D4 FAEF2A6A "
        .. "CC031149 ED5FEE9F CD90DA7D BEFB879F D080AFF1 2344AD8C F6986759 B09043FB", "(%x+) (%x+)") do
        Walk.special[tonumber(table_id, 16) :: number] = tonumber(item, 16) :: number
    end

    Walk.seen = { n = 0, good = 0 }
    -- How often a plain display turns out better in this shop: some draw one in four, others four in five (counted in
    -- play), so what the game itself has drawn here decides. `drew`: one more of those.
    function Walk.odds(item: any, drew: number?): number
        local s: any = Walk.seen
        if item.at ~= nil and (s.at == nil or (s.at.x - item.at.x) ^ 2 + (s.at.y - item.at.y) ^ 2 > 30.0 ^ 2) then
            s = { n = 0, good = 0 }
            Walk.seen = s
        end
        s.at = item.at or s.at
        if drew == 0x961EDE90 or drew == 0xF0C21B48 then
            s.n += 1
            s.good += if drew == 0xF0C21B48 then 1 else 0
        end
        return (s.good + 2 * Walk.better) / (s.n + 2)
    end
    -- end of the odds

    -- Called off between the hand and the bag: what has left its place goes in all the same, once.
    function Walk.keep(j: any, there: boolean, Bag: any, cash: number)
        local item, inside = j.loot, j.restow
        if inside == nil and (j.stage ~= "check" or there and not j.away) then
            return
        elseif item.item == cash then
            Walk.pay(j, item)
            return
        end
        local all = { inside or item.item }
        for _, other in j.along or {} do
            table.insert(all, other.item)
        end
        j.restow, j.along = nil, nil
        local row = Bag.room(j.partner, all[1], 1)
        for _, what in all do
            if row ~= nil then
                Bag.put(row, what, 1)
            end
        end
        log(string.format("loot: called off with %d in hand, %s", #all, if row ~= nil then "kept" else "no room"))
    end
end

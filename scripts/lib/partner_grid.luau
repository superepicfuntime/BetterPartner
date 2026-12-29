-- Better Partner: the spots on the floor looked at for loot, 20 cm apart, the nearest first. One small buffer for the 19600.
-- SPDX-License-Identifier: GPL-3.0-or-later
return function(reach: number): (number) -> any
	local side = math.ceil(reach * 2 / 0.2)
	local list, from = buffer.create(side * side * 2), table.create(22, 0)
	for pass = 1, 2 do -- the rings' sizes, then the cells, the nearest ring first
		for cell = 0, side * side - 1 do
			local x, y = (cell % side) * 0.2 - reach, (cell // side) * 0.2 - reach -- no call: a load has its own limit of steps
			local ring = math.min(21, 1 + math.floor(math.sqrt(x * x + y * y)))
			if pass == 1 then
				from[ring + 1] += 1
			else
				buffer.writeu16(list, from[ring] * 2, cell)
				from[ring] += 1
			end
		end
		for ring = 2, if pass == 1 then 22 else 0 do
			from[ring] += from[ring - 1]
		end
	end
	return function(n: number): any
		if n > side * side then
			return nil
		end
		local cell = buffer.readu16(list, n * 2 - 2)
		return { x = (cell % side) * 0.2 - reach, y = (cell // side) * 0.2 - reach, z = 0 }
	end
end

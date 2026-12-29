-- A title in the condensed face; its accents are drawn, the face has none.
-- SPDX-License-Identifier: GPL-3.0-or-later
local Draw = require("ui_kit_draw")
local ACCENTS: { [string]: { any } } = {
	["É"] = { "E", 1 }, ["È"] = { "E", -1 }, ["À"] = { "A", -1 }, ["Ê"] = { "E", 0 }, ["Ô"] = { "O", 0 },
}

return function(text: string, cx: number, y: number, size: number, max: number, color: any)
	local plain = ""
	local marks: { { any } } = {}
	for letter in string.gmatch(text, "[%z\1-\127\194-\244][\128-\191]*") do
		local ch = letter
		local a = ACCENTS[ch]
		if a ~= nil then
			table.insert(marks, { plain, a[1], a[2] })
			ch = a[1]
		end
		plain ..= ch
	end
	local wide = Draw.measure(plain, size, "condensed")
	if wide > max then
		size *= max / wide
		wide = Draw.measure(plain, size, "condensed") -- another size of the letters is not quite in proportion
	end
	local x = cx - wide / 2
	Draw.text(plain, x + 1.5, y + 2, { size = size, face = "condensed", color = { 8, 7, 12, 0.8 }, capline = true })
	Draw.text(plain, x, y, { size = size, face = "condensed", color = color, capline = true })
	for _, m in marks do
		local mid = x + Draw.measure(m[1], size, "condensed") + Draw.measure(m[2], size, "condensed") * 0.5
		local r, low, high, thick = size * 0.09, y - size * 0.05, y - size * 0.17, math.max(2, size * 0.07)
		if m[3] == 0 then
			Draw.line(mid - r, low, mid, high, thick, color)
			Draw.line(mid, high, mid + r, low, thick, color)
		else
			Draw.line(mid - r * m[3], low, mid + r * m[3], high, thick, color)
		end
	end
end

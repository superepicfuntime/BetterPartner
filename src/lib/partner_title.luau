-- A title in the condensed face.
-- SPDX-License-Identifier: GPL-3.0-or-later
local Draw = require("ui_kit_draw")

return function(text: string, cx: number, y: number, size: number, max: number, color: any)
	local wide = Draw.measure(text, size, "condensed")
	if wide > max then
		size *= max / wide
		wide = Draw.measure(text, size, "condensed") -- another size of the letters is not quite in proportion
	end
	local x = cx - wide / 2
	Draw.text(text, x + 1.5, y + 2, { size = size, face = "condensed", color = { 8, 7, 12, 0.8 }, capline = true })
	Draw.text(text, x, y, { size = size, face = "condensed", color = color, capline = true })
end

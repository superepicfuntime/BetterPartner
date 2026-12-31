-- Generated from config/BetterPartner.ini. Edit release/plugins/BetterPartner.ini for live defaults.
-- Reload the mod after editing; VISE menu overrides take precedence until reset.
-- SPDX-License-Identifier: GPL-3.0-or-later
return {
	-- Master switch for mod notices, sale notifications, status titles and picker instructions.
	prompts = true,
	-- Show a notice when a jewelry stand is emptied.
	loot_notice = true,
	-- Log stock cleanup and optional native availability.
	loot_diagnostic = false,
	-- Show the partner's sale notification.
	sale_notice = true,
	-- Mention Meet up on the wheel when the original conversation cannot take a reply.
	wheel_hint = true,
	-- Opt in to a separate Better Partner SMS contact when the original conversation cannot take a reply.
	sale_contact = false,
	-- Show car-picker instructions; hiding them does not disable selection or highlighting.
	picker_prompts = true,
	-- Raise VISE's global Luau source limit to 1 MiB (requires restart; set false to opt out).
	raise_vise_source_limit = true,
}

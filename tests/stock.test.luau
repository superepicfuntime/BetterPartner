local T = require("vise_test")

T.test("stock VISE: weapon handover and hostage-watching use public game natives", function()
	for _, name in {
		"TASK::_HANDOVER_ITEM_TO_PED", "TASK::_HAS_SOCIAL_INTERACTION_OPTION", "TASK::_IS_HANDOVER_POSSIBLE",
		"WEAPON::GET_PED_WEAPON_GUID_AT_ATTACH_POINT", "WEAPON::_GET_WEAPONTYPE_OF_PED_WEAPON_GUID",
		"PED::_IS_PED_INTIMIDATED", "PED::IS_PED_FLEEING", "PED::IS_PED_DEFENSIVE_AREA_ACTIVE",
		"TASK::TASK_GO_TO_COORD_ANY_MEANS", "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE",
	} do
		T.truthy(vise.native.resolve(name) ~= nil, name)
	end
end)

T.test("stock VISE: optional display and story-thread natives are absent", function()
	T.equal(vise.native.resolve("VISE::_LOOT_DISPLAY_TAKEN"), nil)
	T.equal(vise.native.resolve("VISE::_SMS_STORY_THREAD"), nil)
end)

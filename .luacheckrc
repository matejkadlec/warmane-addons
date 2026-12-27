-- luacheck of the first-party AddOns. Every global the AddOns read is listed here on purpose: a name that is not in
-- 3.3.5-interface-files/ or in the client's API must not slip in. Look it up there before you add it.
std = "lua51"
max_line_length = 140
exclude_files = { "3.3.5-interface-files", "backports", "tests" }
ignore = {
    "212/self"
}

-- Written by the AddOns: slash commands, the hooked SetItemRef and the saved variables
globals = {
    "SlashCmdList", "SetItemRef", "UISpecialFrames", "_G",
    "WarmaneChatCopySettings", "WarmaneNotAwaySettings", "WarmaneTrackingAidSettings", "WarmaneWGReminderSettings",
    "WarmaneHealerManaSettings", "WarmaneHealerProtectionSettings",
    "WarmaneInstanceTrackerRuns", "WarmaneInstanceTrackerSettings", "WarmaneInstanceTrackerDebug",
    -- Names of the saved variables until the versions of December 2026, read once to take the data over
    "HealerManaSettings", "HealerProtectionSettings", "InstancesData", "SettingsData", "DebugData"
}

read_globals = {
    -- Lua extensions of the client
    "bit", "date", "strsplit", "strtrim", "time", "tinsert", "hooksecurefunc",
    -- API
    "CreateFrame", "GetActiveTalentGroup", "GetCVar", "GetInstanceInfo", "GetLFDChoiceInfo", "GetLFGCompletionReward",
    "GetLFGDeserterExpiration", "GetLFGDungeonInfo", "GetLFGProposal", "GetNumPartyMembers", "GetNumRaidMembers",
    "GetNumTrackingTypes", "GetRealZoneText", "GetSpellCooldown", "GetTalentTabInfo", "GetTime", "GetTrackingInfo",
    "GetWintergraspWaitTime", "GetZoneText", "IsInInstance", "IsPartyLFG", "IsXPUserDisabled", "SendChatMessage",
    "SetCVar", "SetTracking", "UnitAffectingCombat", "UnitCanAttack", "UnitClass", "UnitClassification",
    "UnitCreatureType", "UnitExists", "UnitGUID", "UnitGroupRolesAssigned", "UnitIsDead", "UnitIsDeadOrGhost",
    "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName", "UnitPower", "UnitPowerMax", "UnitPowerType", "UnitReaction",
    "UnitThreatSituation", "UnitXP", "UnitXPMax",
    -- FrameXML
    "CHAT_FRAMES", "ChatFontNormal", "CloseDropDownMenus", "FauxScrollFrame_GetOffset",
    "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset", "FauxScrollFrame_Update",
    "InterfaceOptionsFrame_OpenToCategory", "InterfaceOptions_AddCategory", "IsCombatLog",
    "ScrollFrame_OnScrollRangeChanged", "ScrollingEdit_OnCursorChanged", "ScrollingEdit_OnTextChanged",
    "ScrollingEdit_OnUpdate", "UIDropDownMenu_AddButton", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_Initialize",
    "UIDropDownMenu_SetText", "UIDropDownMenu_SetWidth", "UIParent",
    -- Constants and texts
    "COMBATLOG_OBJECT_REACTION_FRIENDLY", "COMBATLOG_OBJECT_REACTION_HOSTILE", "COMBATLOG_OBJECT_REACTION_MASK",
    "COMBATLOG_OBJECT_REACTION_NEUTRAL", "COMBATLOG_OBJECT_TYPE_GUARDIAN", "COMBATLOG_OBJECT_TYPE_MASK",
    "COMBATLOG_OBJECT_TYPE_NPC", "ERR_GROUP_DISBANDED", "ERR_LEFT_GROUP_YOU", "ERR_UNINVITE_YOU",
    "INSTANCE_BOOT_TIMER", "INSTANCE_LOCK_TIMER", "INSTANCE_LOCK_TIMER_PREVIOUSLY_SAVED", "MAX_PLAYER_LEVEL",
    "NOT_IN_GROUP"
}

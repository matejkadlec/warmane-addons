local tests = {}

local PLAYER = "0x0000000000000001"
local HOSTILE_NPC = 0x840

-- GUID of a creature with this NPC ID (hex digits 7 to 10)
local function GUID(npcId, spawn)
    return string.format("0xF13000%04X%06X", npcId, spawn or 1)
end

local function Enemy(npcId, spawn, fields)
    local unit = { guid = GUID(npcId, spawn), hostile = true }
    for key, value in pairs(fields or {}) do
        unit[key] = value
    end
    return unit
end

-- A healer in combat in a five player dungeon group, the delay after the login is over
local function LoadHealer(wow, instance)
    wow.partySize = 4
    wow.instance = instance or { inside = true, kind = "party", name = "The Nexus" }
    wow.units.player.inCombat = 1
    local addon = wow.Load("WOTLKHealerProtection")
    wow.Wait(61)
    return addon
end

tests["three enemies on the healer warn, two do not"] = function(wow, expect)
    LoadHealer(wow)
    wow.units.target = Enemy(100, 1, { threat = 3 })
    wow.units.party1target = Enemy(100, 2, { threat = 2 })
    wow.Wait(1)
    expect(#wow.sentChat, 0, "two enemies")
    wow.units.party2target = Enemy(100, 3)
    wow.units.party2targettarget = wow.units.player
    wow.Wait(1)
    expect(#wow.sentChat, 1, "three enemies")
    expect(wow.sentChat[1].message, "Healer Protection: I have aggro!", "message")
end

tests["the same enemy counts once"] = function(wow, expect)
    local addon = LoadHealer(wow)
    wow.units.target = Enemy(100, 1, { threat = 3 })
    wow.units.party1target = wow.units.target
    wow.Fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "SWING_DAMAGE", GUID(100, 1), "Mob", HOSTILE_NPC, PLAYER, "Tester", 0)
    expect(addon.aggro.CountAttackers(), 1, "enemies")
end

tests["one boss is enough"] = function(wow, expect)
    LoadHealer(wow)
    wow.units.boss1 = Enemy(26723, 1, { threat = 3 })
    wow.Wait(1)
    expect(#wow.sentChat, 1, "warnings")
end

tests["a boss that targets the healer for a spell does not count"] = function(wow, expect)
    LoadHealer(wow)
    wow.units.boss1 = Enemy(26723, 1, { threat = 0 })
    wow.units.boss1target = wow.units.player
    wow.Wait(1)
    expect(#wow.sentChat, 0, "warnings")
end

tests["enemies that hit the healer count for four seconds, spells of a boss do not"] = function(wow, expect)
    local addon = LoadHealer(wow)
    wow.Fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "SPELL_DAMAGE", GUID(26723), "Boss", HOSTILE_NPC, PLAYER, "Tester", 0)
    wow.Fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "SWING_MISSED", GUID(100, 7), "Mob", HOSTILE_NPC, PLAYER, "Tester", 0)
    local normal, bosses = addon.aggro.CountAttackers()
    expect(normal, 1, "normal enemies")
    expect(bosses, 0, "bosses")
    wow.time = wow.time + 5
    expect(addon.aggro.CountAttackers(), 0, "normal enemies after 5 seconds")
end

tests["a delay of 15 seconds stays"] = function(wow, expect)
    WOTLKHealerProtectionSettings = { enabled = true, alertDelay = 15 }
    LoadHealer(wow)
    expect(WOTLKHealerProtectionSettings.alertDelay, 15, "loaded delay")
    WHPInterfaceOptionsPanel:Show()
    WHPInterfaceOptionsDelaySlider:SetValue(30)
    WHPInterfaceOptionsDelaySlider:SetValue(15)
    wow.Wait(1)
    expect(WOTLKHealerProtectionSettings.alertDelay, 15, "chosen delay")
end

tests["inside and outside have their own settings"] = function(wow, expect)
    LoadHealer(wow, { inside = false, kind = "none", name = "Icecrown" })
    wow.units.target = Enemy(100, 1, { threat = 3 })
    wow.Wait(1)
    expect(#wow.sentChat, 1, "one enemy is enough outside")
    WHPInterfaceOptionsPanel:Show()
    wow.Choose("WHPInterfaceOptionsOutsideMinNonBossDropDown", "2")
    expect(WOTLKHealerProtectionSettings.outsideMinNonBossAggroMobs, 2, "outside count")
    expect(WOTLKHealerProtectionSettings.minNonBossAggroMobs, 3, "inside count")
end

tests["nothing is counted out of combat or outside of a group"] = function(wow, expect)
    local addon = LoadHealer(wow)
    local counts = 0
    local count = addon.aggro.CountAttackers
    addon.aggro.CountAttackers = function() counts = counts + 1; return count() end
    wow.units.player.inCombat = nil
    wow.Wait(5)
    expect(counts, 0, "out of combat")
    wow.units.player.inCombat, wow.partySize = 1, 0
    wow.Wait(5)
    expect(counts, 0, "alone")
end

tests["the NPC ID of a GUID"] = function(wow, expect)
    local getNPCId = wow.Load("WOTLKHealerProtection").aggro.GetNPCId
    expect(getNPCId("0xF13000683300012A"), 26675, "with 0x")
    expect(getNPCId("F13000683300012A"), 26675, "without 0x")
end

return tests

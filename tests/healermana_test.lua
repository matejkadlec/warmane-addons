local tests = {}

-- A healer in a five player dungeon group with 5% mana, the delay after the login is over
local function LoadHealer(wow, partySize)
    wow.partySize = (partySize or 5) - 1
    wow.instance = { inside = true, kind = "party", name = "The Nexus" }
    wow.units.player.mana, wow.units.player.manaMax = 500, 10000
    wow.Load("WOTLKHealerMana")
end

tests["low mana warns the group once per delay"] = function(wow, expect)
    LoadHealer(wow)
    wow.Wait(59)
    expect(#wow.sentChat, 0, "warnings during the first delay")
    wow.Wait(2)
    expect(#wow.sentChat, 1, "warnings")
    expect(wow.sentChat[1].channel, "PARTY", "channel")
    wow.Wait(50)
    expect(#wow.sentChat, 1, "warnings within the delay")
    wow.Wait(15)
    expect(#wow.sentChat, 2, "warnings after the delay")
end

tests["a changed delay counts at once"] = function(wow, expect)
    WOTLKHealerManaSettings = { alertDelay = 180 }
    LoadHealer(wow)
    wow.Wait(40)
    WHMInterfaceOptionsPanel:Show()
    WHMInterfaceOptionsDelaySlider:SetValue(30)
    wow.Wait(1)
    expect(#wow.sentChat, 1, "warnings")
end

tests["enough mana, no mana class and a dead healer stay quiet"] = function(wow, expect)
    LoadHealer(wow)
    wow.units.player.mana = 5000
    wow.Wait(61)
    expect(#wow.sentChat, 0, "enough mana")
    wow.units.player.mana, wow.units.player.isDead = 0, 1
    wow.Wait(5)
    expect(#wow.sentChat, 0, "dead")
    wow.units.player.isDead, wow.units.player.powerType = nil, "ENERGY"
    wow.Wait(5)
    expect(#wow.sentChat, 0, "cat form")
end

tests["a group belongs to the smallest size it fits in"] = function(wow, expect)
    LoadHealer(wow, 4)
    wow.Wait(61)
    expect(#wow.sentChat, 1, "4 players count as 5")

    local sizes = wow.Load("WOTLKHealerMana").healerGroup
    expect(sizes.GetSizeSetting(1), nil, "alone")
    expect(sizes.GetSizeSetting(2), 2, "2 players")
    expect(sizes.GetSizeSetting(9), 10, "9 players")
    expect(sizes.GetSizeSetting(24), 25, "24 players")
    expect(sizes.GetSizeSetting(40), 25, "40 players")
end

tests["2 player groups are off by default"] = function(wow, expect)
    LoadHealer(wow, 2)
    wow.Wait(61)
    expect(#wow.sentChat, 0, "warnings")
    WHMInterfaceOptionsPanel:Show()
    WHMInterfaceOptionsPartySize2:Click()
    wow.Wait(1)
    expect(#wow.sentChat, 1, "warnings after enabling the size")
end

tests["the role decides, without one the talents"] = function(wow, expect)
    LoadHealer(wow)
    wow.roles.damage = true
    wow.Wait(61)
    expect(#wow.sentChat, 0, "damage role")
    wow.roles = {}
    wow.talents = { 0, 0, 71 }
    wow.Wait(1)
    expect(#wow.sentChat, 0, "shadow priest")
    wow.roles.healer = true
    wow.Wait(1)
    expect(#wow.sentChat, 1, "healer role")
end

tests["battlegrounds stay quiet, raids use the raid chat"] = function(wow, expect)
    LoadHealer(wow)
    wow.instance.kind = "pvp"
    wow.Wait(61)
    expect(#wow.sentChat, 0, "battleground")
    wow.instance.kind, wow.raidSize = "raid", 25
    wow.Wait(1)
    expect(wow.sentChat[1].channel, "RAID", "channel")
end

tests["locations: both off is the AddOn off, /whm on turns both on"] = function(wow, expect)
    LoadHealer(wow)
    WHMInterfaceOptionsPanel:Show()
    WHMInterfaceOptionsInsideInstances:Click()
    wow.Wait(70)
    expect(#wow.sentChat, 0, "inside is off")
    WHMInterfaceOptionsOutsideInstances:Click()
    expect(WOTLKHealerManaSettings.enabled, false, "enabled")
    wow.Slash("WHM", "on")
    expect(WOTLKHealerManaSettings.enabledInsideInstances, true, "inside after /whm on")
    expect(WOTLKHealerManaSettings.enabledOutsideInstances, true, "outside after /whm on")
end

tests["saved settings are kept, missing ones get their default"] = function(wow, expect)
    WOTLKHealerManaSettings = { enabled = true, alertDelay = 90, manaThreshold = 20, autoActivatePartySizes = { [2] = true } }
    wow.Load("WOTLKHealerMana")
    expect(WOTLKHealerManaSettings.alertDelay, 90, "delay")
    expect(WOTLKHealerManaSettings.manaThreshold, 20, "threshold")
    expect(WOTLKHealerManaSettings.autoActivatePartySizes[2], true, "2 player groups")
    expect(WOTLKHealerManaSettings.autoActivatePartySizes[5], true, "missing sizes")
end

tests["the sliders save rounded values and only changes by the player"] = function(wow, expect)
    LoadHealer(wow)
    WHMInterfaceOptionsPanel:Show()
    WHMInterfaceOptionsDelaySlider:SetValue(92.4)
    expect(WOTLKHealerManaSettings.alertDelay, 90, "delay")
    expect(WHMInterfaceOptionsDelaySlider.value, 90, "slider")
end

return tests

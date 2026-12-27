local tests = {}

local HOSTILE_NPC, FRIENDLY_NPC, PLAYER_FLAGS = 0x840, 0x810, 0x511
local KERISTRASZA = 26723

local function GUID(npcId, spawn)
    return string.format("0xF13000%04X%06X", npcId, spawn or 1)
end

-- A level 72 player in a five player group, outside of the dungeon
local function LoadPlayer(wow)
    wow.units.player.level, wow.units.player.xp, wow.units.player.xpMax = 72, 1000, 10000
    wow.partySize = 4
    return wow.Load("WarmaneInstanceTracker")
end

local function Enter(wow, name)
    wow.instance = { inside = true, kind = "party", name = name }
    wow.Fire("ZONE_CHANGED_NEW_AREA")
    wow.Wait(2)
end

local function Leave(wow)
    wow.instance = { inside = false, kind = "none", name = "Dalaran" }
    wow.Fire("ZONE_CHANGED_NEW_AREA")
end

-- The combat log reports a kill of the group twice
local function Kill(wow, npcId, spawn, flags)
    for _, event in ipairs({ "PARTY_KILL", "UNIT_DIED" }) do
        wow.Fire("COMBAT_LOG_EVENT_UNFILTERED", 0, event, "0x1", "Tester", 0, GUID(npcId, spawn), "Mob", flags or HOSTILE_NPC)
    end
end

local function GainXP(wow, xp)
    wow.units.player.xp = wow.units.player.xp + xp
    wow.Fire("PLAYER_XP_UPDATE")
end

tests["a run is saved with its time, XP and levels"] = function(wow, expect)
    LoadPlayer(wow)
    Enter(wow, "The Nexus")
    expect(wow.CountPrinted("Entering The Nexus, fastest time: not recorded"), 1, "start message")
    wow.Wait(600)
    GainXP(wow, 2500)
    Kill(wow, KERISTRASZA)
    wow.Wait(2)

    local run = WarmaneInstanceTrackerRuns.instances[1]
    expect(run.name, "The Nexus", "instance")
    expect(run.xpGained, 2500, "XP")
    expect(run.levelsGained, 0.25, "levels")
    expect(math.abs(run.duration - 603) < 3, true, "duration")
    expect(WarmaneInstanceTrackerRuns.instanceStats["Tester||The Nexus"].totalRuns, 1, "total runs")
    expect(wow.sentChat[1].message:match("^%[WIT%] The Nexus completed in 10 min") ~= nil, true, "party summary")
end

tests["a killed mob counts once, players and friendly NPCs do not"] = function(wow, expect)
    LoadPlayer(wow)
    Enter(wow, "The Nexus")
    Kill(wow, 100, 1)
    Kill(wow, 100, 2)
    Kill(wow, 200, 3, FRIENDLY_NPC)
    wow.Fire("COMBAT_LOG_EVENT_UNFILTERED", 0, "UNIT_DIED", nil, nil, 0, "0x0000000000000002", "Healer", PLAYER_FLAGS)
    GainXP(wow, 1000)
    wow.Wait(60)
    Kill(wow, KERISTRASZA, 9)
    GainXP(wow, 200)
    wow.Wait(2)
    expect(wow.CountPrinted("Mobs killed: 3"), 1, "mobs")
    expect(wow.CountPrinted("Average XP per mob: 400"), 1, "XP per mob")
end

tests["bosses that need two deaths"] = function(wow, expect)
    LoadPlayer(wow)
    Enter(wow, "Scarlet Monastery")
    wow.Wait(60)
    Kill(wow, 3976)
    wow.Wait(5)
    expect(#WarmaneInstanceTrackerRuns.instances, 0, "runs after the first death")
    Kill(wow, 3976)
    wow.Wait(2)
    expect(WarmaneInstanceTrackerRuns.instances[1].name, "Scarlet Monastery - Cathedral", "run after the second death")
end

tests["leaving the group early discards the run"] = function(wow, expect)
    LoadPlayer(wow)
    Enter(wow, "The Nexus")
    wow.Fire("CHAT_MSG_SYSTEM", "You leave the group.")
    expect(wow.CountPrinted("You left the instance group early"), 1, "message")
    expect(WarmaneInstanceTrackerRuns.activeRun, nil, "active run")
end

tests["a dungeon in progress is not counted"] = function(wow, expect)
    LoadPlayer(wow)
    wow.proposal = { id = 1, name = "The Nexus", total = 4, completed = 2 }
    wow.Fire("LFG_PROPOSAL_SHOW")
    Enter(wow, "The Nexus")
    expect(wow.CountPrinted("You joined an instance in progress"), 1, "message")
end

tests["a declined proposal of a dungeon in progress does not spoil the next dungeon"] = function(wow, expect)
    LoadPlayer(wow)
    wow.proposal = { id = 1, name = "The Nexus", total = 4, completed = 2 }
    wow.Fire("LFG_PROPOSAL_SHOW")
    wow.proposal = nil
    wow.Fire("LFG_PROPOSAL_FAILED")
    Enter(wow, "Gundrak")
    expect(wow.CountPrinted("in progress"), 0, "in progress message")
    expect(wow.CountPrinted("Entering Gundrak"), 1, "start message")

    -- The next proposal is a fresh dungeon
    wow.Fire("CHAT_MSG_SYSTEM", "You leave the group.")
    Leave(wow)
    wow.proposal = { id = 1, name = "The Nexus", total = 4, completed = 2 }
    wow.Fire("LFG_PROPOSAL_SHOW")
    wow.proposal = { id = 2, name = "The Oculus", total = 4, completed = 0 }
    wow.Fire("LFG_PROPOSAL_SHOW")
    Enter(wow, "The Oculus")
    expect(wow.CountPrinted("Entering The Oculus"), 1, "start message of the fresh dungeon")
end

tests["a reload resumes the run"] = function(wow, expect)
    LoadPlayer(wow)
    Enter(wow, "The Nexus")
    wow.Wait(60)
    wow.Fire("PLAYER_LOGOUT")

    local frames = wow.frames
    for _, frame in ipairs(frames) do
        frame.events, frame.scripts = {}, {}
    end
    local addon = wow.Load("WarmaneInstanceTracker")
    expect(wow.CountPrinted("Resumed tracking of The Nexus after reload"), 1, "message")
    expect(addon.runTracker.GetRunControlState().elapsedSeconds >= 60, true, "elapsed time")
end

tests["the data of version 4.0 is taken over under its new names"] = function(wow, expect)
    InstancesData = {
        instances = { { name = "Gundrak", character = "Tester", duration = 1200, xpGained = 5000, xpEligible = true, level = 77 } }
    }
    SettingsData = { enablePartyMessage = false, statsLevelRange = 10, statsTableScale = 120 }
    DebugData = { deathLog = {} }
    LoadPlayer(wow)
    expect(#WarmaneInstanceTrackerRuns.instances, 1, "runs")
    expect(WarmaneInstanceTrackerRuns.instanceStats["Tester||Gundrak"].averageTime, 1200, "statistics")
    expect(WarmaneInstanceTrackerSettings.enablePartyMessage, false, "party message")
    expect(WarmaneInstanceTrackerSettings.statsTableScale, 120, "table size")
    expect(InstancesData == nil and SettingsData == nil and DebugData == nil, true, "old names are gone")
end

tests["the table, its export and Esc"] = function(wow, expect)
    InstancesData = {
        instances = { { name = "Sunken Temple", character = "Tester", duration = 1200, xpGained = 0, level = 80, levelsGained = 0 } }
    }
    LoadPlayer(wow)
    wow.Slash("WIT", "")
    expect(WITStatsFrame:IsShown(), true, "table")
    expect(table.concat(UISpecialFrames, ","), "OtherAddonFrame,SecondOtherFrame,WITStatsFrame", "Esc list with the table")

    WITInterfaceOptionsExportStatsButton:Click()
    expect(WITExportEditBox:GetText():match("\n(.-)$"), "Tester (80),Sunken Temple (45 - 55),1,0:20:00,0:20:00,-,-", "export")
    expect(table.concat(UISpecialFrames, ","), "OtherAddonFrame,SecondOtherFrame,WITExportFrame", "Esc list with the export")

    WITExportFrame:Hide()
    wow.Slash("WIT", "")
    expect(table.concat(UISpecialFrames, ","), "OtherAddonFrame,SecondOtherFrame", "Esc list at the end")
end

tests["the run controls of the settings"] = function(wow, expect)
    LoadPlayer(wow)
    WITInstanceTrackerInterfaceOptions:Show()
    expect(WITInterfaceOptionsPauseContinueButton.enabled, false, "pause without a run")
    Enter(wow, "The Nexus")
    WITInstanceTrackerInterfaceOptions:Hide()
    WITInstanceTrackerInterfaceOptions:Show()
    WITInterfaceOptionsPauseContinueButton:Click()
    expect(WITInterfaceOptionsPauseContinueButton:GetText(), "Continue", "button while paused")
    WITInterfaceOptionsPauseContinueButton:Click()
    WITInterfaceOptionsStartEndButton:Click()
    expect(wow.CountPrinted("The Nexus completed in"), 1, "ended by hand")
    expect(#WarmaneInstanceTrackerRuns.instances, 0, "a run ended by hand is not saved")
end

tests["the settings are saved"] = function(wow, expect)
    LoadPlayer(wow)
    WITInstanceTrackerInterfaceOptions:Show()
    WITInterfaceOptionsEnablePartyMessage:Click()
    wow.Choose("WITInterfaceOptionsLevelRangeDropDown", "15 levels")
    WITInterfaceOptionsTableScaleSlider:SetValue(74)
    expect(WarmaneInstanceTrackerSettings.enablePartyMessage, false, "party message")
    expect(WarmaneInstanceTrackerSettings.statsLevelRange, 15, "level range")
    expect(WarmaneInstanceTrackerSettings.statsTableScale, 70, "table size")
end

tests["dungeon names"] = function(wow, expect)
    local names = wow.Load("WarmaneInstanceTracker").instanceNames
    expect(names.GetCanonical("The Temple of Atal'Hakkar"), "Sunken Temple", "alias")
    expect(names.AreEquivalent("Zul'Farrak (1)", "zul farrak"), true, "spelling")
    expect(names.AreEquivalent("Scarlet Monastery", "Scarlet Monastery - Library"), true, "wing and zone")
    expect(names.AreEquivalent("Scarlet Monastery - Armory", "Scarlet Monastery - Library"), false, "two wings")
end

return tests

local addonName, addon = ...

local GetNumTrackingTypes = GetNumTrackingTypes
local GetSpellCooldown = GetSpellCooldown
local GetTime = GetTime
local GetTrackingInfo = GetTrackingInfo
local SetTracking = SetTracking
local UnitCreatureType = UnitCreatureType
local UnitExists = UnitExists
local UnitReaction = UnitReaction
local string_format = string.format

local shared = addon.shared

local FULL_NAME = "WOTLKTrackingAid"
local DEFAULTS = { enabled = true }

-- Changing the tracking is a spell and starts the global cooldown
local GLOBAL_COOLDOWN = 1.5
-- UnitReaction up to 4 is hostile or neutral
local NEUTRAL_REACTION = 4

-- Tracking spell of every creature type a Hunter can track (names of the English client)
local TRACKING_SPELLS = {
    Beast = "Track Beasts",
    Demon = "Track Demons",
    Dragonkin = "Track Dragonkin",
    Elemental = "Track Elementals",
    Giant = "Track Giants",
    Humanoid = "Track Humanoids",
    Undead = "Track Undead"
}

local chat = shared.CreateChat("WTA")
local settings = DEFAULTS
local isHunter = false
local eventFrame = CreateFrame("Frame")

-- Time and name of the last change of tracking, by the AddOn or by the player
local lastChangeAt = -GLOBAL_COOLDOWN
local lastTracking = nil
-- Tracking the AddOn has asked for, until the game confirms it
local requestedTracking = nil

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- Name of the active tracking, nil without one
local function GetActiveTracking()
    for id = 1, GetNumTrackingTypes() do
        local name, _, isActive = GetTrackingInfo(id)
        if isActive then
            return name
        end
    end
    return nil
end

-- ID of a tracking spell in the minimap menu, nil when the Hunter has not learned it
local function FindTrackingId(spellName)
    for id = 1, GetNumTrackingTypes() do
        if GetTrackingInfo(id) == spellName then
            return id
        end
    end
    return nil
end

-- Seconds until the tracking can change again: the global cooldown of any spell, or of the last change
local function GetRemainingCooldown(spellName)
    local now = GetTime()
    local remaining = lastChangeAt + GLOBAL_COOLDOWN - now

    local start, duration = GetSpellCooldown(spellName)
    if start and start > 0 and start + duration - now > remaining then
        remaining = start + duration - now
    end
    return remaining
end

-- Track the type of the current target
local function HandleTargetChanged()
    if not UnitExists("target") then
        return
    end

    local reaction = UnitReaction("player", "target")
    if not reaction or reaction > NEUTRAL_REACTION then
        return
    end

    local spellName = TRACKING_SPELLS[UnitCreatureType("target") or ""]
    if not spellName or spellName == GetActiveTracking() then
        return
    end

    local trackingId = FindTrackingId(spellName)
    if not trackingId then
        return
    end

    local remaining = GetRemainingCooldown(spellName)
    if remaining > 0 then
        chat.Print("You need to wait", string_format("%.1f seconds", remaining))
        return
    end

    requestedTracking = spellName
    lastChangeAt = GetTime()
    SetTracking(trackingId)
end

-- The game changed the tracking: report it if the AddOn asked for it, otherwise the player did it by hand
local function HandleTrackingChanged()
    local tracking = GetActiveTracking()
    if tracking == lastTracking then
        return
    end
    lastTracking = tracking

    -- The old tracking can end before the new one starts
    if not tracking then
        return
    end

    if tracking == requestedTracking then
        chat.Print("Switched to:", tracking)
    else
        lastChangeAt = GetTime()
    end
    requestedTracking = nil
end

-- Listen to the game only on a Hunter with the AddOn enabled
local function RefreshActivation()
    if isHunter and settings.enabled then
        lastTracking = GetActiveTracking()
        requestedTracking = nil
        eventFrame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
        eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
    else
        eventFrame:UnregisterEvent("MINIMAP_UPDATE_TRACKING")
        eventFrame:UnregisterEvent("PLAYER_TARGET_CHANGED")
    end
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local SetEnabled = shared.CreateToggle(chat, FULL_NAME, function() return settings.enabled end, function(enabled)
    settings.enabled = enabled
    RefreshActivation()
end)

local panel = shared.CreateOptionsPanel({
    frameName = "WTAInterfaceOptionsPanel", label = "Tracking Aid", title = "WOTLK Tracking Aid"
})
shared.AddText(panel, "User Settings", 18, -52)
shared.AddCheckbox(panel, {
    name = "WTAInterfaceOptionsEnabled", text = "Enable Hunter tracking aid", x = 14, y = -76,
    get = function() return settings.enabled end,
    set = SetEnabled
})

shared.RegisterSlashCommand({
    chat = chat, key = "WTA", command = "/wta", onToggle = SetEnabled,
    help = {
        { "", "Show this help" },
        { "on", "Enable Hunter tracking aid" },
        { "off", "Disable Hunter tracking aid" },
        { "help", "Show this help" }
    }
})

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(_, event, loadedAddon)
    if event == "PLAYER_TARGET_CHANGED" then
        HandleTargetChanged()
    elseif event == "MINIMAP_UPDATE_TRACKING" then
        HandleTrackingChanged()
    elseif event == "ADDON_LOADED" and loadedAddon == addonName then
        WOTLKTrackingAidSettings = shared.ApplyDefaults(WOTLKTrackingAidSettings, DEFAULTS)
        settings = WOTLKTrackingAidSettings
    elseif event == "PLAYER_LOGIN" then
        isHunter = select(2, UnitClass("player")) == "HUNTER"
        if isHunter then
            chat.Print(FULL_NAME .. " loaded")
        end
        RefreshActivation()
    end
end)

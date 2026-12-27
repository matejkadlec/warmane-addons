local addonName, addon = ...

local GetTime = GetTime
local SendChatMessage = SendChatMessage
local UnitAffectingCombat = UnitAffectingCombat
local ipairs = ipairs

local shared = addon.shared
local healerGroup = addon.healerGroup
local aggro = addon.aggro

local FULL_NAME = "WarmaneHealerProtection"
local ALERT_MESSAGE = "Healer Protection: I have aggro!"
local CHECK_INTERVAL = 0.5
local DELAY = { minimum = 5, maximum = 120, step = 5 }
local NORMAL_COUNTS = { 1, 2, 3, 5, 10 }
local BOSS_COUNTS = { 1, 2, 3 }
local DEFAULTS = {
    enabled = true,
    enabledInsideInstances = true,
    enabledOutsideInstances = true,
    autoActivatePartySizes = healerGroup.DEFAULT_SIZES,
    -- Seconds between two warnings and the enemies it takes for one, inside ...
    alertDelay = 60,
    minNonBossAggroMobs = 3,
    minBossAggroMobs = 1,
    -- ... and outside of instances
    outsideAlertDelay = 30,
    outsideMinNonBossAggroMobs = 1,
    outsideMinBossAggroMobs = 1
}
-- Names of the settings of each location
local LOCATION_KEYS = {
    inside = { delay = "alertDelay", normal = "minNonBossAggroMobs", boss = "minBossAggroMobs" },
    outside = {
        delay = "outsideAlertDelay", normal = "outsideMinNonBossAggroMobs", boss = "outsideMinBossAggroMobs"
    }
}

local chat = shared.CreateChat("WHP")
local settings = DEFAULTS
local playerGUID = nil
local lastAlertAt = nil

--------------------------------------------------------------------------------
-- Warning
--------------------------------------------------------------------------------

-- Send at most one warning per delay. The cheap checks come first: counting asks for the target of everyone.
local function CheckAggro()
    if not UnitAffectingCombat("player") then
        return
    end

    local location = healerGroup.GetActiveLocation(settings)
    if not location then
        return
    end

    local keys = LOCATION_KEYS[location]
    local now = GetTime()
    if lastAlertAt and now - lastAlertAt < settings[keys.delay] then
        return
    end

    if not healerGroup.IsPlayerHealer() then
        return
    end

    local normalCount, bossCount = aggro.CountAttackers()
    if normalCount >= settings[keys.normal] or bossCount >= settings[keys.boss] then
        SendChatMessage(ALERT_MESSAGE, healerGroup.GetChatChannel())
        lastAlertAt = now
    end
end

-- Turning the AddOn on in the middle of a fight does not shout at once
local function StartDelay()
    lastAlertAt = GetTime()
    aggro.Reset()
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- true or false when the AddOn and both locations agree, otherwise nil: /whp on and off then change something
local function IsEnabled()
    if settings.enabled and not (settings.enabledInsideInstances and settings.enabledOutsideInstances) then
        return nil
    end
    return settings.enabled
end

local SetEnabled = shared.CreateToggle(chat, FULL_NAME, IsEnabled, function(enabled)
    healerGroup.SetEnabled(settings, enabled)
    StartDelay()
end)

local function GetSettings()
    return settings
end

local function BuildChoices(counts)
    local choices = {}
    for index, count in ipairs(counts) do
        choices[index] = { value = count, text = tostring(count) }
    end
    return choices
end

local panel = shared.CreateOptionsPanel({
    frameName = "WHPInterfaceOptionsPanel", label = "Healer Protection", title = "Warmane Healer Protection"
})
local content = shared.CreateScrollArea(panel, "WHPInterfaceOptionsScrollFrame", 640)

-- The delay and the two enemy counts of one location
local function AddLocationSettings(location, title, namePart, y)
    local keys = LOCATION_KEYS[location]

    local function AddCountDropdown(name, text, key, counts, rowY)
        shared.AddText(content, text, 34, rowY, "GameFontNormalSmall")
        shared.AddDropdown(panel, {
            parent = content, name = "WHPInterfaceOptions" .. namePart .. name, x = 270, y = rowY + 8, width = 70,
            choices = BuildChoices(counts),
            get = function() return settings[key] end,
            set = function(value) settings[key] = value end
        })
    end

    shared.AddText(content, title, 18, y, "GameFontNormal")
    shared.AddText(content, "Warning Delay", 34, y - 28, "GameFontNormalSmall")
    shared.AddSlider(panel, {
        parent = content, name = "WHPInterfaceOptions" .. namePart .. "DelaySlider", x = 150, y = y - 26, unit = "s",
        minimum = DELAY.minimum, maximum = DELAY.maximum, step = DELAY.step,
        get = function() return settings[keys.delay] end,
        set = function(value) settings[keys.delay] = value end
    })
    AddCountDropdown("MinNonBossDropDown", "Min count of aggroed non-boss mobs", keys.normal, NORMAL_COUNTS, y - 62)
    AddCountDropdown("MinBossDropDown", "Min count of aggroed boss mobs", keys.boss, BOSS_COUNTS, y - 96)
end

shared.AddText(content, "User Settings", 18, -8)
healerGroup.AddLocationControls(panel, {
    parent = content, prefix = "WHPInterfaceOptions", text = "Enable Healer Protection Warnings", y = -32,
    getSettings = GetSettings,
    setEnabled = SetEnabled,
    setLocationEnabled = function(location, enabled)
        healerGroup.SetLocationEnabled(settings, location, enabled)
        StartDelay()
    end
})
AddLocationSettings("inside", "Inside Instances", "", -110)
AddLocationSettings("outside", "Outside Instances", "Outside", -248)
healerGroup.AddSizeControls(panel, {
    parent = content, prefix = "WHPInterfaceOptions", y = -390, getSettings = GetSettings
})

shared.RegisterSlashCommand({
    chat = chat, key = "WHP", command = "/whp", onToggle = SetEnabled,
    help = {
        { "", "Show this help" },
        { "on", "Enable healer protection warnings" },
        { "off", "Disable healer protection warnings" },
        { "help", "Show this help" }
    }
})

--------------------------------------------------------------------------------
-- Loading
--------------------------------------------------------------------------------

local function IsChoice(value, counts)
    for _, count in ipairs(counts) do
        if value == count then
            return true
        end
    end
    return false
end

local function LoadSettings()
    -- Up to version 1.0 the settings had a name another AddOn could use too
    settings = shared.ApplyDefaults(WarmaneHealerProtectionSettings or HealerProtectionSettings, DEFAULTS)
    WarmaneHealerProtectionSettings = settings
    HealerProtectionSettings = nil

    for _, keys in pairs(LOCATION_KEYS) do
        settings[keys.delay] = shared.RoundToStep(settings[keys.delay], DELAY.minimum, DELAY.maximum, DELAY.step)
        if not IsChoice(settings[keys.normal], NORMAL_COUNTS) then
            settings[keys.normal] = DEFAULTS[keys.normal]
        end
        if not IsChoice(settings[keys.boss], BOSS_COUNTS) then
            settings[keys.boss] = DEFAULTS[keys.boss]
        end
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if settings.enabled then
            aggro.HandleCombatLog(playerGUID, ...)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        playerGUID = UnitGUID("player")
        aggro.Reset()
    elseif event == "ADDON_LOADED" and ... == addonName then
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")

        LoadSettings()
        StartDelay()
        chat.Print(FULL_NAME .. " loaded")

        local elapsedTime = 0
        self:SetScript("OnUpdate", function(_, elapsed)
            elapsedTime = elapsedTime + elapsed
            if elapsedTime >= CHECK_INTERVAL then
                elapsedTime = 0
                CheckAggro()
            end
        end)
    end
end)

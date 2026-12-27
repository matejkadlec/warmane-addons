local addonName, addon = ...

local GetTime = GetTime
local SendChatMessage = SendChatMessage
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local UnitPower = UnitPower
local UnitPowerMax = UnitPowerMax
local UnitPowerType = UnitPowerType

local shared = addon.shared
local healerGroup = addon.healerGroup

local FULL_NAME = "WarmaneHealerMana"
local ALERT_MESSAGE = "Healer Mana: I'm out of mana!"
local CHECK_INTERVAL = 0.5
local DELAY = { minimum = 30, maximum = 180, step = 5 }
local THRESHOLD = { minimum = 5, maximum = 25, step = 5 }
local DEFAULTS = {
    enabled = true,
    enabledInsideInstances = true,
    enabledOutsideInstances = true,
    autoActivatePartySizes = healerGroup.DEFAULT_SIZES,
    -- Seconds between two warnings
    alertDelay = 60,
    -- Percent of mana left
    manaThreshold = 10
}

local chat = shared.CreateChat("WHM")
local settings = DEFAULTS
local nextAlertAt = 0

--------------------------------------------------------------------------------
-- Warning
--------------------------------------------------------------------------------

-- A dead player has no mana either, but the group knows
local function IsLowMana()
    local powerType, powerName = UnitPowerType("player")
    if powerName ~= "MANA" or UnitIsDeadOrGhost("player") then
        return false
    end

    local maximum = UnitPowerMax("player", powerType)
    return maximum > 0 and UnitPower("player", powerType) * 100 <= maximum * settings.manaThreshold
end

-- Send at most one warning per delay
local function CheckMana()
    local now = GetTime()
    if now < nextAlertAt or not IsLowMana() then
        return
    end

    if healerGroup.GetActiveLocation(settings) and healerGroup.IsPlayerHealer() then
        SendChatMessage(ALERT_MESSAGE, healerGroup.GetChatChannel())
        nextAlertAt = now + settings.alertDelay
    end
end

-- Turning the AddOn on in the middle of a fight does not shout at once
local function StartDelay()
    nextAlertAt = GetTime() + settings.alertDelay
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- true or false when the AddOn and both locations agree, otherwise nil: /whm on and off then change something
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

local panel = shared.CreateOptionsPanel({
    frameName = "WHMInterfaceOptionsPanel", label = "Healer Mana", title = "Warmane Healer Mana"
})
shared.AddText(panel, "User Settings", 18, -52)
healerGroup.AddLocationControls(panel, {
    prefix = "WHMInterfaceOptions", text = "Enable Healer Mana Warnings", y = -76,
    getSettings = GetSettings,
    setEnabled = SetEnabled,
    setLocationEnabled = function(location, enabled)
        healerGroup.SetLocationEnabled(settings, location, enabled)
        StartDelay()
    end
})

shared.AddText(panel, "Warning Delay", 18, -166, "GameFontNormal")
shared.AddSlider(panel, {
    name = "WHMInterfaceOptionsDelaySlider", x = 128, y = -164, unit = "s",
    minimum = DELAY.minimum, maximum = DELAY.maximum, step = DELAY.step,
    get = function() return settings.alertDelay end,
    set = function(value) settings.alertDelay = value end
})

shared.AddText(panel, "Mana Threshold", 18, -216, "GameFontNormal")
shared.AddSlider(panel, {
    name = "WHMInterfaceOptionsThresholdSlider", x = 128, y = -214, unit = "%",
    minimum = THRESHOLD.minimum, maximum = THRESHOLD.maximum, step = THRESHOLD.step,
    get = function() return settings.manaThreshold end,
    set = function(value) settings.manaThreshold = value end
})

healerGroup.AddSizeControls(panel, { prefix = "WHMInterfaceOptions", y = -266, getSettings = GetSettings })

shared.RegisterSlashCommand({
    chat = chat, key = "WHM", command = "/whm", onToggle = SetEnabled,
    help = {
        { "", "Show this help" },
        { "on", "Enable healer mana warnings" },
        { "off", "Disable healer mana warnings" },
        { "help", "Show this help" }
    }
})

--------------------------------------------------------------------------------
-- Loading
--------------------------------------------------------------------------------

local function LoadSettings()
    -- Up to version 1.0 the settings had a name another AddOn could use too
    settings = shared.ApplyDefaults(WarmaneHealerManaSettings or HealerManaSettings, DEFAULTS)
    WarmaneHealerManaSettings = settings
    HealerManaSettings = nil

    settings.alertDelay = shared.RoundToStep(settings.alertDelay, DELAY.minimum, DELAY.maximum, DELAY.step)
    settings.manaThreshold =
        shared.RoundToStep(settings.manaThreshold, THRESHOLD.minimum, THRESHOLD.maximum, THRESHOLD.step)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, _, loadedAddon)
    if loadedAddon ~= addonName then
        return
    end
    self:UnregisterEvent("ADDON_LOADED")

    LoadSettings()
    StartDelay()
    chat.Print(FULL_NAME .. " loaded")

    local elapsedTime = 0
    self:SetScript("OnUpdate", function(_, elapsed)
        elapsedTime = elapsedTime + elapsed
        if elapsedTime >= CHECK_INTERVAL then
            elapsedTime = 0
            CheckMana()
        end
    end)
end)

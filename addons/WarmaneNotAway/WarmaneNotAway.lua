local addonName, addon = ...

local GetCVar = GetCVar
local SetCVar = SetCVar

local shared = addon.shared

local FULL_NAME = "WarmaneNotAway"
-- The game's own option "Auto Clear Away" (Interface -> Controls)
local AUTO_CLEAR_CVAR = "autoClearAFK"
local DEFAULTS = { enabled = true }

local chat = shared.CreateChat("WNA")
local settings = DEFAULTS

-- Switch the game's option on and remember what the player had, so turning the AddOn off can put it back
local function EnableAutoClear()
    local current = GetCVar(AUTO_CLEAR_CVAR)
    if settings.previousValue == nil then
        settings.previousValue = current
    end
    if current ~= "1" then
        SetCVar(AUTO_CLEAR_CVAR, "1")
    end
end

local function RestoreAutoClear()
    if settings.previousValue ~= nil then
        SetCVar(AUTO_CLEAR_CVAR, settings.previousValue)
        settings.previousValue = nil
    end
end

local SetEnabled = shared.CreateToggle(chat, FULL_NAME, function() return settings.enabled end, function(enabled)
    settings.enabled = enabled
    if enabled then
        EnableAutoClear()
    else
        RestoreAutoClear()
    end
end)

local panel = shared.CreateOptionsPanel({
    frameName = "WNAInterfaceOptionsPanel", label = "Not Away", title = "Warmane Not Away"
})
shared.AddText(panel, "User Settings", 18, -52)
shared.AddCheckbox(panel, {
    name = "WNAInterfaceOptionsEnabled", text = "Enable AFK auto-clear", x = 14, y = -76,
    get = function() return settings.enabled end,
    set = SetEnabled
})

shared.RegisterSlashCommand({
    chat = chat, key = "WNA", command = "/wna", onToggle = SetEnabled,
    help = {
        { "", "Show this help" },
        { "on", "Enable AFK auto-clear" },
        { "off", "Disable AFK auto-clear and restore the game's own setting" },
        { "help", "Show this help" }
    }
})

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:SetScript("OnEvent", function(_, event, loadedAddon)
    if event == "ADDON_LOADED" then
        if loadedAddon == addonName then
            WarmaneNotAwaySettings = shared.ApplyDefaults(WarmaneNotAwaySettings, DEFAULTS)
            settings = WarmaneNotAwaySettings
            chat.Print(FULL_NAME .. " loaded")
        end
    elseif settings.enabled then
        EnableAutoClear()
    end
end)

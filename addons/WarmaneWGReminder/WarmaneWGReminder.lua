local addonName, addon = ...

local GetTime = GetTime
local GetWintergraspWaitTime = GetWintergraspWaitTime
local ipairs = ipairs
local math_floor = math.floor
local string_format = string.format

local shared = addon.shared

local FULL_NAME = "WarmaneWGReminder"
local DEFAULTS = { enabled = true }

local REQUIRED_LEVEL = 80
-- Minutes before the battle that get a reminder, longest first
local REMINDER_MINUTES = { 30, 15, 5 }
-- A login this close to the battle shows the exact time once
local LOGIN_NOTICE_SECONDS = 15 * 60
local CHECK_INTERVAL = 5
-- The game reports no time during a battle, but sometimes also for a moment after a loading screen:
-- only a countdown this close to zero counts as the start of the battle
local START_TOLERANCE = 30

local chat = shared.CreateChat("WWR")
local settings = DEFAULTS
local eventFrame = CreateFrame("Frame")

local isActive = false
local isBattleActive = false
-- GetTime() of the next battle, nil while it is unknown
local battleStartsAt = nil
-- [minutes] = true for the reminders of this countdown that are done
local remindersDone = {}

--------------------------------------------------------------------------------
-- Battle timer
--------------------------------------------------------------------------------

-- Seconds until the next battle, nil during a battle or while the game does not know
local function GetTimeUntilBattle()
    local waitTime = GetWintergraspWaitTime()
    if waitTime and waitTime > 0 then
        return waitTime
    end
    return nil
end

local function FormatUnit(value, unit)
    return string_format("%d %s%s", value, unit, value == 1 and "" or "s")
end

-- "2 hours 5 minutes", "4 minutes 30 seconds" or "12 seconds"; a zero second part is left out
local function FormatTime(seconds)
    local hours = math_floor(seconds / 3600)
    local minutes = math_floor(seconds % 3600 / 60)
    local rest = math_floor(seconds % 60)

    if hours > 0 then
        return FormatUnit(hours, "hour") .. (minutes > 0 and " " .. FormatUnit(minutes, "minute") or "")
    elseif minutes > 0 then
        return FormatUnit(minutes, "minute") .. (rest > 0 and " " .. FormatUnit(rest, "second") or "")
    end
    return FormatUnit(rest, "second")
end

-- Mark the reminders this countdown has reached and return the last one that is new
local function UpdateReminders(waitTime)
    local reached = nil
    for _, minutes in ipairs(REMINDER_MINUTES) do
        local isDue = waitTime <= minutes * 60
        if isDue and not remindersDone[minutes] then
            reached = minutes
        end
        remindersDone[minutes] = isDue
    end
    return reached
end

local function CheckBattle()
    local waitTime = GetTimeUntilBattle()

    if not waitTime then
        if battleStartsAt and GetTime() >= battleStartsAt - START_TOLERANCE then
            chat.Print("Battle for Wintergrasp has started!")
            isBattleActive = true
            battleStartsAt = nil
        end
        return
    end

    if isBattleActive then
        chat.Print("Battle for Wintergrasp has ended")
        isBattleActive = false
    end

    local isFirstCheck = battleStartsAt == nil
    battleStartsAt = GetTime() + waitTime
    local reached = UpdateReminders(waitTime)

    if isFirstCheck then
        -- Reminders from before the login are not repeated
        if waitTime < LOGIN_NOTICE_SECONDS then
            chat.Print("Battle for Wintergrasp starts in", FormatTime(waitTime))
        end
    elseif reached then
        chat.Print("Battle for Wintergrasp starts in", FormatUnit(reached, "minute"))
    end
end

--------------------------------------------------------------------------------
-- Activation
--------------------------------------------------------------------------------

local function Activate()
    isActive = true
    CheckBattle()

    local elapsedTime = 0
    eventFrame:SetScript("OnUpdate", function(_, elapsed)
        elapsedTime = elapsedTime + elapsed
        if elapsedTime >= CHECK_INTERVAL then
            elapsedTime = 0
            CheckBattle()
        end
    end)
end

local function Deactivate()
    eventFrame:SetScript("OnUpdate", nil)
    isActive = false
    isBattleActive = false
    battleStartsAt = nil
    remindersDone = {}
end

-- Only level 80 characters can join the battle
local function RefreshActivation(level)
    local shouldBeActive = settings.enabled and level >= REQUIRED_LEVEL
    if shouldBeActive and not isActive then
        Activate()
    elseif isActive and not shouldBeActive then
        Deactivate()
    end
end

-- /wwr works on every level and with the reminders off
local function PrintNextBattle()
    local waitTime = GetTimeUntilBattle()
    if waitTime then
        chat.Print("Next battle for Wintergrasp starts in", FormatTime(waitTime))
    else
        chat.Print("Battle for Wintergrasp is active right now!")
    end
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local SetEnabled = shared.CreateToggle(chat, FULL_NAME, function() return settings.enabled end, function(enabled)
    settings.enabled = enabled
    RefreshActivation(UnitLevel("player"))
end)

local panel = shared.CreateOptionsPanel({
    frameName = "WWRInterfaceOptionsPanel", label = "WG Reminder", title = "Warmane WG Reminder"
})
shared.AddText(panel, "User Settings", 18, -52)
shared.AddCheckbox(panel, {
    name = "WWRInterfaceOptionsEnabled", text = "Enable Wintergrasp reminders", x = 14, y = -76,
    get = function() return settings.enabled end,
    set = SetEnabled
})

shared.RegisterSlashCommand({
    chat = chat, key = "WWR", command = "/wwr", onToggle = SetEnabled, onBare = PrintNextBattle,
    help = {
        { "", "Print when the next Wintergrasp battle starts" },
        { "on", "Enable Wintergrasp reminders" },
        { "off", "Disable Wintergrasp reminders" },
        { "help", "Show this help" }
    }
})

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:SetScript("OnEvent", function(_, event, argument)
    if event == "ADDON_LOADED" and argument == addonName then
        WarmaneWGReminderSettings = shared.ApplyDefaults(WarmaneWGReminderSettings, DEFAULTS)
        settings = WarmaneWGReminderSettings
    elseif event == "PLAYER_LOGIN" then
        local level = UnitLevel("player")
        if level >= REQUIRED_LEVEL and settings.enabled then
            chat.Print(FULL_NAME .. " loaded")
        end
        RefreshActivation(level)
    elseif event == "PLAYER_LEVEL_UP" then
        -- UnitLevel can still return the old level here
        RefreshActivation(argument)
    end
end)

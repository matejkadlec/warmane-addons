local addonName, addon = ...

local shared = addon.shared
local runTracker = addon.runTracker
local ui = addon.ui

local FULL_NAME = "WarmaneInstanceTracker"

local EVENTS = {
    "ADDON_LOADED",
    "ZONE_CHANGED_NEW_AREA",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_LOGOUT",
    "PLAYER_XP_UPDATE",
    "PLAYER_LEVEL_UP",
    "COMBAT_LOG_EVENT_UNFILTERED",
    "PLAYER_DEAD",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST",
    "PARTY_MEMBERS_CHANGED",
    "UNIT_AURA",
    "CHAT_MSG_SYSTEM",
    "LFG_PROPOSAL_SHOW",
    "LFG_PROPOSAL_UPDATE",
    "LFG_PROPOSAL_FAILED",
    "LFG_COMPLETION_REWARD"
}

local chat = shared.CreateChat("WIT")
local eventFrame = CreateFrame("Frame")

--------------------------------------------------------------------------------
-- Windows
--------------------------------------------------------------------------------

local statsTable, exportDialog, optionsPanel

-- Esc closes the export dialog before the stats table
local function UpdateEscOrder()
    addon.uiSpecialFrames.UpdateEscOrder(statsTable.IsShown(), exportDialog.IsShown())
end

exportDialog = ui.CreateExportDialog({ onVisibilityChanged = UpdateEscOrder })
statsTable = ui.CreateStatsTable({
    toggleConfig = function() optionsPanel.Open() end,
    onExport = function(csvText) exportDialog.Show(csvText) end,
    onVisibilityChanged = UpdateEscOrder
})

local SetInstanceTracking = shared.CreateToggle(
    chat, FULL_NAME, runTracker.IsInstanceTrackingEnabled, runTracker.SetInstanceTrackingEnabled)

--------------------------------------------------------------------------------
-- Setup
--------------------------------------------------------------------------------

runTracker.SetCallbacks({
    refreshStatsTable = function()
        if statsTable.IsShown() then
            statsTable.Refresh()
        end
    end,
    -- OnUpdate runs only while a start or a completion is scheduled
    setAutoStartUpdateEnabled = function(enabled)
        eventFrame:SetScript("OnUpdate", enabled and runTracker.HandleUpdate or nil)
    end
})

shared.RegisterSlashCommand({
    chat = chat, key = "WIT", command = "/wit", onToggle = SetInstanceTracking, onBare = statsTable.Toggle,
    help = {
        { "", "Open or close the stats table" },
        { "on", "Enable instance tracking" },
        { "off", "Disable instance tracking" },
        { "help", "Show this help" }
    }
})

for _, event in ipairs(EVENTS) do
    eventFrame:RegisterEvent(event)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" then
        runTracker.HandleEvent(event, ...)
    elseif ... == addonName then
        addon.utils.InitializeSavedData()
        runTracker.LoadSettingsFromSavedData()
        optionsPanel = ui.CreateInterfaceOptions({
            openStatsTable = statsTable.Show,
            exportStatsTable = statsTable.Export,
            setInstanceTracking = SetInstanceTracking
        })
        chat.Print(FULL_NAME .. " loaded")
    end
end)

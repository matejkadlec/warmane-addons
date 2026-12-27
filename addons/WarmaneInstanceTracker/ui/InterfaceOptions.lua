local _, addon = ...

local CreateFrame = CreateFrame
local math_floor = math.floor
local string_format = string.format

local shared = addon.shared

addon.ui = addon.ui or {}

local CHARACTER_FILTER_CHOICES = {
    { value = "current", text = "Current character" },
    { value = "all", text = "All characters" }
}

local LEVEL_RANGE_CHOICES = {
    { value = 0, text = "Ignore level range" },
    { value = 5, text = "5 levels" },
    { value = 10, text = "10 levels" },
    { value = 15, text = "15 levels" },
    { value = 20, text = "20 levels" }
}

-- "1 h 5 min 30 sec", "5 min 30 sec" or "30 sec"
local function FormatElapsed(seconds)
    local hours = math_floor(seconds / 3600)
    local minutes = math_floor(seconds % 3600 / 60)
    local rest = seconds % 60

    if hours > 0 then
        return string_format("%d h %d min %d sec", hours, minutes, rest)
    elseif minutes > 0 then
        return string_format("%d min %d sec", minutes, rest)
    end
    return string_format("%d sec", rest)
end

-- Create the Instance Tracker panel in the Interface Options.
-- options: openStatsTable(), exportStatsTable(), setInstanceTracking(enabled)
addon.ui.CreateInterfaceOptions = function(options)
    local utils = addon.utils
    local runTracker = addon.runTracker

    local panel = shared.CreateOptionsPanel({
        frameName = "WITInstanceTrackerInterfaceOptions", label = "Instance Tracker",
        title = "Warmane Instance Tracker", isDefault = true
    })

    local function AddButton(name, text, x, y, width, onClick)
        local button = CreateFrame("Button", name, panel, "UIPanelButtonTemplate")
        button:SetWidth(width)
        button:SetHeight(22)
        button:SetPoint("TOPLEFT", x, y)
        button:SetText(text)
        button:SetScript("OnClick", function()
            onClick()
            panel.Refresh()
        end)
        return button
    end

    -- Statistics and the current run
    shared.AddText(panel, "Run Statistics", 18, -52)
    AddButton("WITInterfaceOptionsOpenStatsButton", "Open Run Statistics", 18, -76, 150, options.openStatsTable)
    AddButton("WITInterfaceOptionsExportStatsButton", "Export Run Statistics", 184, -76, 160, options.exportStatsTable)

    local currentRunText = shared.AddText(panel, "", 18, -120, "GameFontHighlightSmall")
    local elapsedText = shared.AddText(panel, "", 18, -140, "GameFontHighlightSmall")

    local statusButton = AddButton("WITInterfaceOptionsStatusButton", "Status", 18, -166, 78, runTracker.PrintStatus)
    local startEndButton = AddButton("WITInterfaceOptionsStartEndButton", "Start", 104, -166, 78, function()
        if runTracker.GetRunControlState().hasRun then
            runTracker.EndManual(false)
        else
            runTracker.StartManual()
        end
    end)
    local pauseButton = AddButton("WITInterfaceOptionsPauseContinueButton", "Pause", 190, -166, 98, function()
        if runTracker.GetRunControlState().isPaused then
            runTracker.ContinueManual()
        else
            runTracker.PauseManual()
        end
    end)
    local resetButton = AddButton("WITInterfaceOptionsResetButton", "Reset", 296, -166, 78, runTracker.ResetManual)

    local function RefreshRunControls()
        local run = runTracker.GetRunControlState()
        currentRunText:SetText("Current run: " .. (run.hasRun and run.instanceName or "No active run"))
        elapsedText:SetText("Time Elapsed: " .. FormatElapsed(run.elapsedSeconds))
        startEndButton:SetText(run.hasRun and "End" or "Start")
        pauseButton:SetText(run.isPaused and "Continue" or "Pause")

        for _, button in ipairs({ statusButton, pauseButton, resetButton }) do
            if run.hasRun then
                button:Enable()
            else
                button:Disable()
            end
        end
    end
    panel.refreshers[#panel.refreshers + 1] = RefreshRunControls

    -- The elapsed time goes on while the panel is open
    local elapsedTime = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        elapsedTime = elapsedTime + elapsed
        if elapsedTime >= 1 then
            elapsedTime = 0
            RefreshRunControls()
        end
    end)

    shared.AddText(panel, "User Settings", 18, -212)
    shared.AddCheckbox(panel, {
        name = "WITInterfaceOptionsEnableInstanceTracking", text = "Enable instance tracker", x = 14, y = -236,
        get = runTracker.IsInstanceTrackingEnabled, set = options.setInstanceTracking
    })
    shared.AddCheckbox(panel, {
        name = "WITInterfaceOptionsEnablePartyMessage", text = "Enable party message", x = 14, y = -264,
        get = utils.IsPartyMessageEnabled, set = runTracker.SetPartyMessageEnabled
    })

    shared.AddText(panel, "Table Settings", 18, -308)
    shared.AddText(panel, "Show characters", 18, -334, "GameFontNormal")
    shared.AddDropdown(panel, {
        name = "WITInterfaceOptionsCharacterFilterDropDown", x = 128, y = -326, width = 150,
        choices = CHARACTER_FILTER_CHOICES,
        get = utils.GetStatsCharacterFilterMode, set = runTracker.SetStatsCharacterFilterMode
    })
    shared.AddText(panel, "Level range", 18, -368, "GameFontNormal")
    shared.AddDropdown(panel, {
        name = "WITInterfaceOptionsLevelRangeDropDown", x = 128, y = -360, width = 150,
        choices = LEVEL_RANGE_CHOICES,
        get = utils.GetStatsLevelRange, set = runTracker.SetStatsLevelRange
    })
    shared.AddText(panel, "Table size", 18, -410, "GameFontNormal")
    shared.AddSlider(panel, {
        name = "WITInterfaceOptionsTableScaleSlider", x = 128, y = -408, unit = "%",
        minimum = 50, maximum = 150, step = 10,
        get = utils.GetStatsTableScale, set = runTracker.SetStatsTableScale
    })

    shared.AddText(panel, "Developer Settings", 18, -466)
    shared.AddCheckbox(panel, {
        name = "WITInterfaceOptionsEnableDebugPrinting", text = "Enable debug printing", x = 14, y = -490,
        get = utils.IsDebugPrintingEnabled, set = runTracker.SetDebugPrintingEnabled
    })
    shared.AddCheckbox(panel, {
        name = "WITInterfaceOptionsEnableDebugLogging", text = "Enable debug logging", x = 14, y = -518,
        get = utils.IsDebugLoggingEnabled, set = runTracker.SetDebugLoggingEnabled
    })

    return panel
end

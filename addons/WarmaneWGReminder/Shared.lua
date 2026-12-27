-- Shared helpers of the Warmane AddOns: chat messages, slash commands and Interface Options controls.
-- The original is shared/Shared.lua in the repository. scripts/copy-shared.sh copies it into the AddOn folders,
-- so every AddOn stays standalone. Never edit a copy.
local _, addon = ...

local ipairs = ipairs
local pairs = pairs
local print = print
local type = type
local math_floor = math.floor
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local CreateFrame = CreateFrame

local ORANGE = "|cFFFF8000"
local YELLOW = "|cFFFFFF00"
local RED = "|cFFFF0000"

local PARENT_CATEGORY_NAME = "Warmane AddOns"
local PARENT_PANEL_NAME = "WarmaneAddOnsInterfaceOptionsPanel"

local shared = {}
addon.shared = shared

--------------------------------------------------------------------------------
-- Chat
--------------------------------------------------------------------------------

-- Chat output of one AddOn: orange [PREFIX], yellow text, orange values, red errors
function shared.CreateChat(prefix)
    local chat = {}

    function chat.Format(message, value)
        if value ~= nil then
            return string_format("%s[%s] %s%s %s%s|r", ORANGE, prefix, YELLOW, message, ORANGE, value)
        end
        return string_format("%s[%s] %s%s|r", ORANGE, prefix, YELLOW, message)
    end

    function chat.Print(message, value)
        print(chat.Format(message, value))
    end

    function chat.PrintError(message)
        print(string_format("%s[%s] %sFailed to %s|r", ORANGE, prefix, RED, message))
    end

    return chat
end

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Register /command with the subcommands on, off and help.
-- options: chat, key (SlashCmdList key), command ("/wcc"), help ({ { subcommand, description }, ... }),
--          onToggle(enabled), onBare() for the command without arguments (default: help)
function shared.RegisterSlashCommand(options)
    local chat = options.chat
    local command = options.command

    local function PrintHelp()
        chat.Print("Available commands:")
        for _, line in ipairs(options.help) do
            local usage = line[1] ~= "" and command .. " " .. line[1] or command
            print(string_format("  %s%s %s- %s|r", ORANGE, usage, YELLOW, line[2]))
        end
    end

    local handlers = {
        on = function() options.onToggle(true) end,
        off = function() options.onToggle(false) end,
        help = PrintHelp
    }

    _G["SLASH_" .. options.key .. "1"] = command
    SlashCmdList[options.key] = function(input)
        local subcommand, arguments = strsplit(" ", strtrim(input or ""), 2)
        subcommand = string_lower(subcommand or "")

        if subcommand == "" then
            (options.onBare or PrintHelp)()
            return
        end

        local handler = handlers[subcommand]
        if not handler then
            chat.PrintError(string_format("find subcommand '%s'. Use %s help to see available commands", subcommand, command))
            return
        end

        if strtrim(arguments or "") ~= "" then
            chat.PrintError(string_format("execute command. Wrong number of arguments for '%s' (expected 0)", subcommand))
            return
        end

        handler()
    end
end

-- Build the function behind /command on|off and the enable checkbox: it reports the change in chat.
-- apply(enabled) saves the setting and starts or stops the AddOn.
function shared.CreateToggle(chat, fullName, isEnabled, apply)
    return function(enabled)
        local stateName = enabled and "enabled" or "disabled"
        if isEnabled() == enabled then
            chat.Print(string_format("%s is already %s.", fullName, stateName))
            return
        end

        apply(enabled)
        chat.Print(string_format("%s %s.", fullName, stateName))

        -- The settings can be open while the player types the command
        if shared.panel and shared.panel:IsShown() then
            shared.panel.Refresh()
        end
    end
end

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

-- Return the settings table with every missing or wrongly typed value set to its default
function shared.ApplyDefaults(settings, defaults)
    if type(settings) ~= "table" then
        settings = {}
    end

    for key, default in pairs(defaults) do
        if type(default) == "table" then
            settings[key] = shared.ApplyDefaults(settings[key], default)
        elseif type(settings[key]) ~= type(default) then
            settings[key] = default
        end
    end

    return settings
end

-- Limit a number to the range and the steps of a slider
function shared.RoundToStep(value, minimum, maximum, step)
    local rounded = math_floor(value / step + 0.5) * step
    if rounded < minimum then
        return minimum
    elseif rounded > maximum then
        return maximum
    end
    return rounded
end

--------------------------------------------------------------------------------
-- Interface Options
--------------------------------------------------------------------------------

-- The "Warmane AddOns" category: the first AddOn creates it, clicking it opens one of the child panels
local function EnsureParentCategory(openPanel, isDefault)
    local parentPanel = _G[PARENT_PANEL_NAME]
    if not parentPanel then
        parentPanel = CreateFrame("Frame", PARENT_PANEL_NAME)
        parentPanel.name = PARENT_CATEGORY_NAME
        parentPanel:Hide()

        local title = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -16)
        title:SetText(PARENT_CATEGORY_NAME)

        parentPanel:SetScript("OnShow", function(self)
            if self.warmaneRedirecting or not self.warmaneOpenDefaultChild then
                return
            end
            self.warmaneRedirecting = true
            self.warmaneOpenDefaultChild()
            self.warmaneRedirecting = false
        end)

        InterfaceOptions_AddCategory(parentPanel)
    end

    if isDefault or not parentPanel.warmaneOpenDefaultChild then
        parentPanel.warmaneOpenDefaultChild = openPanel
    end
end

-- Create an AddOn's settings panel. panel.Refresh() updates every control added with the functions below,
-- panel.Open() shows the panel.
-- options: frameName, label (in the category list), title, isDefault (opens on a click on "Warmane AddOns")
function shared.CreateOptionsPanel(options)
    local panel = CreateFrame("Frame", options.frameName)
    panel.name = options.label
    panel.parent = PARENT_CATEGORY_NAME
    panel.refreshers = {}
    panel:Hide()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(options.title)

    function panel.Refresh()
        for _, refresh in ipairs(panel.refreshers) do
            refresh()
        end
    end

    function panel.Open()
        InterfaceOptionsFrame_OpenToCategory(panel)
    end

    shared.panel = panel
    panel.refresh = panel.Refresh
    panel:SetScript("OnShow", panel.Refresh)

    EnsureParentCategory(panel.Open, options.isDefault)
    InterfaceOptions_AddCategory(panel)

    return panel
end

-- Put the controls of a long panel into a scrollable area; pass the returned frame as "parent" of the controls
function shared.CreateScrollArea(panel, frameName, height)
    local scrollFrame = CreateFrame("ScrollFrame", frameName, panel, "UIPanelScrollFrameTemplate")
    scrollFrame.scrollBarHideable = true
    scrollFrame:SetPoint("TOPLEFT", 0, -44)
    scrollFrame:SetPoint("BOTTOMRIGHT", -28, 16)

    local content = CreateFrame("Frame", frameName .. "Child", scrollFrame)
    content:SetWidth(560)
    content:SetHeight(height)
    scrollFrame:SetScrollChild(content)
    ScrollFrame_OnScrollRangeChanged(scrollFrame)

    return content
end

-- Add a text; fontObject defaults to a section header
function shared.AddText(parent, text, x, y, fontObject)
    local fontString = parent:CreateFontString(nil, "ARTWORK", fontObject or "GameFontNormalMed3")
    fontString:SetPoint("TOPLEFT", x, y)
    fontString:SetText(text)
    return fontString
end

-- Add a checkbox.
-- options: parent (default: the panel), name, text, x, y, get(), set(checked),
--          isChild (small, and greyed out while isAvailable() is false)
function shared.AddCheckbox(panel, options)
    local template = options.isChild and "InterfaceOptionsSmallCheckButtonTemplate" or "InterfaceOptionsCheckButtonTemplate"
    local checkbox = CreateFrame("CheckButton", options.name, options.parent or panel, template)
    local label = _G[options.name .. "Text"]
    checkbox:SetPoint("TOPLEFT", options.x, options.y)
    label:SetText(options.text)

    checkbox:SetScript("OnClick", function(self)
        options.set(self:GetChecked() and true or false)
        panel.Refresh()
    end)

    panel.refreshers[#panel.refreshers + 1] = function()
        checkbox:SetChecked(options.get())
        if not options.isAvailable then
            return
        end
        if options.isAvailable() then
            checkbox:Enable()
            label:SetFontObject("GameFontHighlightSmall")
        else
            checkbox:Disable()
            label:SetFontObject("GameFontDisableSmall")
        end
    end

    return checkbox
end

-- Add a slider with its value next to it.
-- options: parent, name, x, y, minimum, maximum, step, unit (shown after the numbers), get(), set(value)
function shared.AddSlider(panel, options)
    local parent = options.parent or panel
    local slider = CreateFrame("Slider", options.name, parent, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", options.x, options.y)
    slider:SetWidth(170)
    slider:SetMinMaxValues(options.minimum, options.maximum)
    slider:SetValueStep(options.step)
    _G[options.name .. "Low"]:SetText(options.minimum .. options.unit)
    _G[options.name .. "High"]:SetText(options.maximum .. options.unit)

    local valueText = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    valueText:SetPoint("LEFT", slider, "RIGHT", 18, 0)

    slider:SetScript("OnValueChanged", function(self, value)
        local rounded = shared.RoundToStep(value, options.minimum, options.maximum, options.step)
        if rounded ~= value then
            self:SetValue(rounded)
            return
        end

        valueText:SetText(rounded .. options.unit)
        -- Refresh sets the slider too: only a change by the player is saved
        if rounded ~= options.get() then
            options.set(rounded)
        end
    end)

    panel.refreshers[#panel.refreshers + 1] = function()
        slider:SetValue(options.get())
        valueText:SetText(options.get() .. options.unit)
    end

    return slider
end

-- Add a dropdown menu.
-- options: parent, name, x, y, width, choices ({ { value = ..., text = ... }, ... }), get(), set(value)
function shared.AddDropdown(panel, options)
    local dropdown = CreateFrame("Frame", options.name, options.parent or panel, "UIDropDownMenuTemplate")
    dropdown:SetPoint("TOPLEFT", options.x, options.y)
    UIDropDownMenu_SetWidth(dropdown, options.width)
    UIDropDownMenu_Initialize(dropdown, function()
        for _, choice in ipairs(options.choices) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = choice.text
            info.value = choice.value
            info.checked = options.get() == choice.value
            info.func = function()
                options.set(choice.value)
                panel.Refresh()
            end
            UIDropDownMenu_AddButton(info)
        end
    end)

    panel.refreshers[#panel.refreshers + 1] = function()
        for _, choice in ipairs(options.choices) do
            if choice.value == options.get() then
                UIDropDownMenu_SetText(dropdown, choice.text)
            end
        end
    end

    return dropdown
end

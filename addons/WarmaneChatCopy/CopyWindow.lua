-- The window that collects the copied messages
local _, addon = ...

local CreateFrame = CreateFrame

local copyWindow = {}
addon.copyWindow = copyWindow

local frame = nil
local editBox = nil

local function CreateWindow()
    frame = CreateFrame("Frame", "WarmaneChatCopyFrame", UIParent)
    frame:SetWidth(500)
    frame:SetHeight(160)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 5, right = 5, top = 5, bottom = 5 }
    })
    frame:SetBackdropColor(0, 0, 0, 0.9)
    frame:Hide()

    -- The window moves by dragging any part outside of the text
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Warmane Chat Copy")

    local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", 1, 1)

    local clearButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    clearButton:SetWidth(60)
    clearButton:SetHeight(20)
    clearButton:SetPoint("TOPRIGHT", -30, -6)
    clearButton:SetText("Clear")
    clearButton:SetScript("OnClick", function()
        editBox:SetText("")
    end)

    local scrollFrame = CreateFrame("ScrollFrame", "WarmaneChatCopyScrollFrame", frame, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 10, -30)
    scrollFrame:SetPoint("BOTTOMRIGHT", -30, 10)

    editBox = CreateFrame("EditBox", "WarmaneChatCopyEditBox", scrollFrame)
    -- ScrollingEdit_OnUpdate needs both before the cursor moved for the first time
    editBox.cursorOffset = 0
    editBox.cursorHeight = 0
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFontObject(ChatFontNormal)
    editBox:SetWidth(455)
    editBox:SetHeight(120)
    editBox:SetScript("OnTextChanged", function(self)
        ScrollingEdit_OnTextChanged(self, scrollFrame)
    end)
    editBox:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
    editBox:SetScript("OnUpdate", function(self, elapsed)
        ScrollingEdit_OnUpdate(self, elapsed, scrollFrame)
    end)
    editBox:SetScript("OnEscapePressed", function()
        frame:Hide()
    end)
    scrollFrame:SetScrollChild(editBox)

    -- A click below the text goes into the text too
    scrollFrame:EnableMouse(true)
    scrollFrame:SetScript("OnMouseUp", function()
        editBox:SetFocus()
    end)

    -- Every opening starts with an empty window
    frame:SetScript("OnHide", function()
        editBox:SetText("")
        editBox:ClearFocus()
    end)
end

-- Open the window if needed and add one message below the others, everything selected for Ctrl+C
function copyWindow.Add(text)
    if not frame then
        CreateWindow()
    end
    frame:Show()

    local current = editBox:GetText()
    editBox:SetText(current == "" and text or current .. "\n" .. text)
    editBox:SetFocus()
    editBox:HighlightText()
end

function copyWindow.Hide()
    if frame then
        frame:Hide()
    end
end

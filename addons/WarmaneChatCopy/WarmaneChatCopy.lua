local addonName, addon = ...

local shared = addon.shared
local messageLinks = addon.messageLinks
local copyWindow = addon.copyWindow

local FULL_NAME = "WarmaneChatCopy"
local DEFAULTS = {
    enabled = true,
    -- Messages without a channel (system, say, whisper, ...) are copied by a click on their text
    linkText = true
}

local chat = shared.CreateChat("WCC")
local settings = DEFAULTS

-- Chat windows whose messages already pass through AddMessage below
local hookedFrames = {}

--------------------------------------------------------------------------------
-- Chat hooks
--------------------------------------------------------------------------------

-- Add copy links to everything a chat window shows, whichever AddOn prints it
local function HookChatFrame(frame)
    if hookedFrames[frame] then
        return
    end
    hookedFrames[frame] = true

    local originalAddMessage = frame.AddMessage
    frame.AddMessage = function(self, message, ...)
        -- The combat log has its own links and prints too many lines to touch them all
        if settings.enabled and not IsCombatLog(self) then
            message = messageLinks.AddCopyLinks(message, settings.linkText)
        end
        return originalAddMessage(self, message, ...)
    end
end

-- CHAT_FRAMES also holds the whisper windows the game opens later
local function HookChatFrames()
    for _, frameName in ipairs(CHAT_FRAMES) do
        HookChatFrame(_G[frameName])
    end
end

-- The game knows no copy links: handle them before SetItemRef shows an error for them
local originalSetItemRef = SetItemRef
function SetItemRef(link, ...)
    if not messageLinks.IsCopyLink(link) then
        return originalSetItemRef(link, ...)
    end

    if not settings.enabled then
        return
    end

    local text = messageLinks.GetText(link)
    if text then
        copyWindow.Add(text)
    end
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local SetEnabled = shared.CreateToggle(chat, FULL_NAME, function() return settings.enabled end, function(enabled)
    settings.enabled = enabled
    if not enabled then
        copyWindow.Hide()
    end
end)

local panel = shared.CreateOptionsPanel({
    frameName = "WCCInterfaceOptionsPanel", label = "Chat Copy", title = "Warmane Chat Copy"
})
shared.AddText(panel, "User Settings", 18, -52)
shared.AddCheckbox(panel, {
    name = "WCCInterfaceOptionsEnabled", text = "Enable chat copy", x = 14, y = -76,
    get = function() return settings.enabled end,
    set = SetEnabled
})
shared.AddCheckbox(panel, {
    name = "WCCInterfaceOptionsLinkText", text = "Copy messages without a channel by clicking their text",
    x = 34, y = -102, isChild = true,
    isAvailable = function() return settings.enabled end,
    get = function() return settings.linkText end,
    set = function(checked) settings.linkText = checked end
})

shared.RegisterSlashCommand({
    chat = chat, key = "WCC", command = "/wcc", onToggle = SetEnabled,
    help = {
        { "", "Show this help" },
        { "on", "Enable chat copy" },
        { "off", "Disable chat copy" },
        { "help", "Show this help" }
    }
})

--------------------------------------------------------------------------------
-- Loading
--------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, _, loadedAddon)
    if loadedAddon ~= addonName then
        return
    end
    self:UnregisterEvent("ADDON_LOADED")

    WarmaneChatCopySettings = shared.ApplyDefaults(WarmaneChatCopySettings, DEFAULTS)
    settings = WarmaneChatCopySettings

    HookChatFrames()
    hooksecurefunc("FCF_OpenTemporaryWindow", HookChatFrames)
    chat.Print(FULL_NAME .. " loaded")
end)

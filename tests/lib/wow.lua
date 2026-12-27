-- A small stand-in for the 3.3.5a client: enough API to load an AddOn from its .toc and to play events to it.
-- Tests set the state (wow.units, wow.time, ...) and read what the AddOn did (wow.printed, wow.sentChat, ...).
local wow = {}

local function Noop() end

--------------------------------------------------------------------------------
-- Frames
--------------------------------------------------------------------------------

local frameMethods = {}
local frameMeta = {
    __index = function(_, key)
        local method = frameMethods[key]
        if method then
            return method
        end
        -- Unknown methods do nothing; unknown fields (lower case) are nil like in the game
        if type(key) == "string" and key:match("^[A-Z]") then
            return Noop
        end
        return nil
    end
}

local function NewFrame(kind, name, parent)
    local frame = setmetatable({
        kind = kind, frameName = name, frameParent = parent, scripts = {}, events = {}, shown = true, text = "", enabled = true
    }, frameMeta)
    wow.frames[#wow.frames + 1] = frame
    if name then
        _G[name] = frame
    end
    return frame
end

function frameMethods:GetName() return self.frameName end
function frameMethods:GetParent() return self.frameParent end
function frameMethods:SetScript(script, handler) self.scripts[script] = handler end
function frameMethods:GetScript(script) return self.scripts[script] end
function frameMethods:RegisterEvent(event) self.events[event] = true end
function frameMethods:UnregisterEvent(event) self.events[event] = nil end
function frameMethods:IsShown() return self.shown end
function frameMethods:Enable() self.enabled = true end
function frameMethods:Disable() self.enabled = false end
function frameMethods:SetText(text)
    self.text = text or ""
    if self.scripts.OnTextChanged then
        self.scripts.OnTextChanged(self)
    end
end
function frameMethods:GetText() return self.text end
function frameMethods:SetChecked(checked) self.checked = checked and 1 or nil end
function frameMethods:GetChecked() return self.checked end
function frameMethods:CreateFontString() return NewFrame("FontString", nil, self) end
function frameMethods:CreateTexture() return NewFrame("Texture", nil, self) end
function frameMethods:SetScale(scale) self.scale = scale end
function frameMethods:AddMessage(message) self.messages[#self.messages + 1] = message end

function frameMethods:Show()
    if not self.shown then
        self.shown = true
        if self.scripts.OnShow then
            self.scripts.OnShow(self)
        end
    end
end

function frameMethods:Hide()
    if self.shown then
        self.shown = false
        if self.scripts.OnHide then
            self.scripts.OnHide(self)
        end
    end
end

function frameMethods:SetValue(value)
    if value ~= self.value then
        self.value = value
        if self.scripts.OnValueChanged then
            self.scripts.OnValueChanged(self, value)
        end
    end
end

-- Click like the player: a disabled button does nothing, a check button changes its state first
function frameMethods:Click()
    if not self.enabled then
        return
    end
    if self.kind == "CheckButton" then
        self.checked = not self.checked and 1 or nil
    end
    self.scripts.OnClick(self)
end

--------------------------------------------------------------------------------
-- State and API
--------------------------------------------------------------------------------

-- Put the client back to a level 80 player without a group, in the open world
function wow.Reset()
    wow.frames = {}
    wow.printed = {}
    wow.sentChat = {}
    wow.categories = {}
    wow.time = 1000
    wow.wallTime = 1700000000
    wow.units = { player = { name = "Tester", guid = "0x0000000000000001", level = 80, class = "PRIEST", xp = 0, xpMax = 1000 } }
    wow.partySize, wow.raidSize = 0, 0
    wow.instance = { inside = false, kind = "none", name = "Dalaran" }
    wow.roles = {}
    wow.talents = { 0, 51, 20 }
    wow.cvars = { autoClearAFK = "0" }
    wow.wintergrasp = nil
    wow.tracking = {}
    wow.activeTracking = nil
    wow.spellCooldown = { 0, 0 }
    wow.proposal = nil
    wow.dropdown = nil

    _G.SlashCmdList = {}
    _G.UISpecialFrames = { "OtherAddonFrame", "SecondOtherFrame" }
    _G.UIParent = NewFrame("Frame", "UIParent")
    _G.WOTLKAddOnsInterfaceOptionsPanel = nil
    _G.CHAT_FRAMES = { "ChatFrame1", "ChatFrame2" }
    for _, name in ipairs(CHAT_FRAMES) do
        NewFrame("ScrollingMessageFrame", name).messages = {}
    end
    _G.SetItemRef = function(link) wow.gameLink = link end
    _G.FCF_OpenTemporaryWindow = function() end
    _G.SetTracking = function(id)
        wow.activeTracking = id
        wow.Fire("MINIMAP_UPDATE_TRACKING")
    end
end

local constants = {
    COMBATLOG_OBJECT_REACTION_MASK = 0xF0, COMBATLOG_OBJECT_REACTION_HOSTILE = 0x40,
    COMBATLOG_OBJECT_REACTION_NEUTRAL = 0x20, COMBATLOG_OBJECT_REACTION_FRIENDLY = 0x10,
    COMBATLOG_OBJECT_TYPE_MASK = 0xFC00, COMBATLOG_OBJECT_TYPE_NPC = 0x800, COMBATLOG_OBJECT_TYPE_GUARDIAN = 0x2000,
    MAX_PLAYER_LEVEL = 80,
    ERR_GROUP_DISBANDED = "Your group has been disbanded.", ERR_LEFT_GROUP_YOU = "You leave the group.",
    ERR_UNINVITE_YOU = "You have been removed from the group.", NOT_IN_GROUP = "You are not in a group.",
    INSTANCE_BOOT_TIMER = "You are not in this instance's group. You will be teleported in %d %s.",
    INSTANCE_LOCK_TIMER = "You have entered an instance that is already in progress! You will be saved to %s in %s!",
    INSTANCE_LOCK_TIMER_PREVIOUSLY_SAVED = "This instance has been previously saved by your group. %s %s"
}
for name, value in pairs(constants) do
    _G[name] = value
end

-- WoW's own Lua functions
_G.time = function() return wow.wallTime end
_G.date = os.date
_G.tinsert = table.insert
_G.strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.strsplit = function(separator, text, limit)
    local parts = {}
    while not limit or #parts < limit - 1 do
        local first, last = text:find(separator, 1, true)
        if not first then
            break
        end
        parts[#parts + 1] = text:sub(1, first - 1)
        text = text:sub(last + 1)
    end
    parts[#parts + 1] = text
    return unpack(parts)
end
_G.bit = {
    band = function(left, right)
        local result, value = 0, 1
        while left > 0 and right > 0 do
            if left % 2 == 1 and right % 2 == 1 then
                result = result + value
            end
            left, right, value = math.floor(left / 2), math.floor(right / 2), value * 2
        end
        return result
    end
}
_G.hooksecurefunc = function(name, hook)
    local original = _G[name]
    _G[name] = function(...)
        original(...)
        hook(...)
    end
end
_G.print = function(message) wow.printed[#wow.printed + 1] = message end

local function Unit(token) return wow.units[token] end
local function Field(field)
    return function(token)
        local unit = Unit(token)
        return unit and unit[field]
    end
end

_G.CreateFrame = function(kind, name, parent, template)
    local frame = NewFrame(kind, name, parent)
    if name and (kind == "CheckButton" or kind == "Slider") then
        for _, suffix in ipairs({ "Text", "Low", "High" }) do
            NewFrame("FontString", name .. suffix, frame)
        end
    end
    frame.template = template
    return frame
end
_G.GetTime = function() return wow.time end
_G.UnitExists = function(token) return Unit(token) and 1 or nil end
_G.UnitName = Field("name")
_G.UnitGUID = Field("guid")
_G.UnitLevel = Field("level")
_G.UnitXP = Field("xp")
_G.UnitXPMax = Field("xpMax")
_G.UnitCreatureType = Field("creatureType")
_G.UnitReaction = function(_, token) return Unit(token) and Unit(token).reaction end
_G.UnitClass = function(token) return "Class", Unit(token).class end
_G.UnitIsPlayer = Field("isPlayer")
_G.UnitIsDead = Field("isDead")
_G.UnitIsDeadOrGhost = Field("isDead")
_G.UnitAffectingCombat = Field("inCombat")
_G.UnitClassification = function(token) return Unit(token).classification or "elite" end
_G.UnitCanAttack = function(_, token) return Unit(token).hostile and 1 or nil end
_G.UnitIsUnit = function(left, right) return Unit(left) and Unit(left) == Unit(right) and 1 or nil end
_G.UnitThreatSituation = function(_, token) return Unit(token) and Unit(token).threat end
_G.UnitGroupRolesAssigned = function() return wow.roles.tank, wow.roles.healer, wow.roles.damage end
_G.UnitPowerType = function() return 0, Unit("player").powerType or "MANA" end
_G.UnitPower = Field("mana")
_G.UnitPowerMax = Field("manaMax")
_G.GetActiveTalentGroup = function() return 1 end
_G.GetTalentTabInfo = function(tab) return "Tree", "icon", wow.talents[tab] end
_G.GetNumPartyMembers = function() return wow.partySize end
_G.GetNumRaidMembers = function() return wow.raidSize end
_G.IsPartyLFG = function() return nil end
_G.IsInInstance = function() return wow.instance.inside and 1 or nil, wow.instance.kind end
_G.GetInstanceInfo = function() return wow.instance.name end
_G.GetRealZoneText = function() return wow.instance.name end
_G.GetZoneText = _G.GetRealZoneText
_G.GetLFGProposal = function()
    local proposal = wow.proposal
    if proposal then
        return true, 1, proposal.id, proposal.name, "texture", "DAMAGER", false, proposal.total, proposal.completed
    end
end
_G.GetLFGCompletionReward = function() return wow.reward end
_G.SendChatMessage = function(message, channel)
    wow.sentChat[#wow.sentChat + 1] = { message = message, channel = channel }
end
_G.GetCVar = function(name) return wow.cvars[name] end
_G.SetCVar = function(name, value) wow.cvars[name] = tostring(value) end
_G.GetWintergraspWaitTime = function() return wow.wintergrasp end
_G.GetNumTrackingTypes = function() return #wow.tracking end
_G.GetTrackingInfo = function(id) return wow.tracking[id], "texture", wow.activeTracking == id and 1 or nil, "spell" end
_G.GetSpellCooldown = function() return wow.spellCooldown[1], wow.spellCooldown[2], 1 end
_G.IsCombatLog = function(frame) return frame == ChatFrame2 end
_G.InterfaceOptions_AddCategory = function(panel) wow.categories[#wow.categories + 1] = panel end
_G.InterfaceOptionsFrame_OpenToCategory = function(panel) wow.openedPanel = panel; panel:Show() end

_G.UIDropDownMenu_SetWidth = Noop
_G.UIDropDownMenu_SetText = function(dropdown, text) dropdown.text = text end
_G.UIDropDownMenu_CreateInfo = function() return {} end
_G.UIDropDownMenu_AddButton = function(info) wow.dropdown[#wow.dropdown + 1] = info end
_G.UIDropDownMenu_Initialize = function(dropdown, initialize)
    dropdown.initialize = initialize
    -- The game fills the menu once right away
    wow.dropdown = {}
    initialize(dropdown)
end
_G.CloseDropDownMenus = Noop
_G.FauxScrollFrame_Update = Noop
_G.FauxScrollFrame_GetOffset = function() return 0 end
_G.FauxScrollFrame_SetOffset = Noop
_G.FauxScrollFrame_OnVerticalScroll = Noop
_G.ScrollFrame_OnScrollRangeChanged = Noop
_G.ScrollingEdit_OnTextChanged = function(self) return -self.cursorOffset + self.cursorHeight end
_G.ScrollingEdit_OnCursorChanged = Noop
_G.ScrollingEdit_OnUpdate = Noop

--------------------------------------------------------------------------------
-- Playing the game
--------------------------------------------------------------------------------

-- Send an event to every frame that registered it
function wow.Fire(event, ...)
    for index = 1, #wow.frames do
        local frame = wow.frames[index]
        if frame.events[event] and frame.scripts.OnEvent then
            frame.scripts.OnEvent(frame, event, ...)
        end
    end
end

-- Let time pass in steps of half a second
function wow.Wait(seconds)
    for _ = 1, seconds * 2 do
        wow.time = wow.time + 0.5
        wow.wallTime = wow.wallTime + 0.5
        for index = 1, #wow.frames do
            local frame = wow.frames[index]
            if frame.shown and frame.scripts.OnUpdate then
                frame.scripts.OnUpdate(frame, 0.5)
            end
        end
    end
end

-- Load an AddOn the way the client does: the files of the .toc in order, then the login events.
-- Returns its private table.
function wow.Load(name)
    local addon = {}
    local toc = assert(io.open("addons/" .. name .. "/" .. name .. ".toc"))
    for line in toc:lines() do
        line = strtrim(line)
        if line ~= "" and not line:match("^#") then
            local path = "addons/" .. name .. "/" .. line:gsub("\\", "/")
            assert(loadfile(path))(name, addon)
        end
    end
    toc:close()

    wow.Fire("ADDON_LOADED", name)
    wow.Fire("PLAYER_LOGIN")
    wow.Fire("PLAYER_ENTERING_WORLD")
    return addon
end

-- Type a slash command
function wow.Slash(key, input)
    SlashCmdList[key](input)
end

-- Open a dropdown menu and choose the entry with this text
function wow.Choose(dropdownName, text)
    wow.dropdown = {}
    _G[dropdownName].initialize()
    for _, info in ipairs(wow.dropdown) do
        if info.text == text then
            info.func(info, info.arg1)
            return
        end
    end
    error("no choice " .. text .. " in " .. dropdownName)
end

-- The chat lines without color codes, and how many of them contain a text
function wow.CountPrinted(text)
    local count = 0
    for _, line in ipairs(wow.printed) do
        if line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find(text, 1, true) then
            count = count + 1
        end
    end
    return count
end

return wow

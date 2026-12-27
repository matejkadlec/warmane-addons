-- Shared by the healer AddOns: is the player the healer, and which group is it in.
-- The original is shared/HealerGroup.lua in the repository. scripts/copy-shared.sh copies it. Never edit a copy.
local _, addon = ...

local ipairs = ipairs
local GetActiveTalentGroup = GetActiveTalentGroup
local GetNumPartyMembers = GetNumPartyMembers
local GetNumRaidMembers = GetNumRaidMembers
local GetTalentTabInfo = GetTalentTabInfo
local IsInInstance = IsInInstance
local UnitClass = UnitClass
local UnitGroupRolesAssigned = UnitGroupRolesAssigned

-- Talent trees that heal
local HEALER_TALENT_TABS = {
    DRUID = { [3] = true },
    PALADIN = { [1] = true },
    PRIEST = { [1] = true, [2] = true },
    SHAMAN = { [3] = true }
}

local healerGroup = {}
addon.healerGroup = healerGroup

-- The group sizes of the settings
healerGroup.SIZES = { 2, 3, 5, 10, 25 }
healerGroup.DEFAULT_SIZES = { [2] = false, [3] = false, [5] = true, [10] = true, [25] = true }

-- Number of players in the raid or party, 1 without a group
function healerGroup.GetGroupSize()
    local raidMembers = GetNumRaidMembers()
    if raidMembers > 0 then
        return raidMembers
    end
    return GetNumPartyMembers() + 1
end

-- The setting a group belongs to: the smallest size it fits in, so 4 players count as a 5 player group and
-- 24 players as a 25 player group. nil without a group.
function healerGroup.GetSizeSetting(groupSize)
    if groupSize < 2 then
        return nil
    end

    for _, size in ipairs(healerGroup.SIZES) do
        if groupSize <= size then
            return size
        end
    end
    return 25
end

-- "inside" a dungeon or raid, "outside" of instances, nil in battlegrounds and arenas
function healerGroup.GetLocation()
    local isInstance, instanceType = IsInInstance()
    if not isInstance then
        return "outside"
    end
    if instanceType == "party" or instanceType == "raid" then
        return "inside"
    end
    return nil
end

-- "RAID", "PARTY" or nil without a group
function healerGroup.GetChatChannel()
    if GetNumRaidMembers() > 0 then
        return "RAID"
    end
    if GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return nil
end

-- Whether most talent points are in a healing tree (a tie counts); a healing class without talents counts too
local function HasHealerTalents()
    local _, class = UnitClass("player")
    local healerTabs = HEALER_TALENT_TABS[class]
    if not healerTabs then
        return false
    end

    local talentGroup = GetActiveTalentGroup(false, false)
    local mostPoints, isHealer = 0, true
    for tab = 1, 3 do
        local _, _, points = GetTalentTabInfo(tab, false, false, talentGroup)
        points = points or 0
        if points > mostPoints then
            mostPoints, isHealer = points, healerTabs[tab] == true
        elseif points == mostPoints and points > 0 and healerTabs[tab] then
            isHealer = true
        end
    end
    return isHealer
end

-- The role from the Dungeon Finder decides; without one the talents do
function healerGroup.IsPlayerHealer()
    local isTank, isHealer, isDamage = UnitGroupRolesAssigned("player")
    if isHealer then
        return true
    end
    if isTank or isDamage then
        return false
    end
    return HasHealerTalents()
end

-- The settings both healer AddOns share: where and in which groups they are active.
-- settings: enabled, enabledInsideInstances, enabledOutsideInstances, autoActivatePartySizes
-- Returns the location ("inside" or "outside") while the AddOn is active, otherwise nil.
function healerGroup.GetActiveLocation(settings)
    if not settings.enabled then
        return nil
    end

    local size = healerGroup.GetSizeSetting(healerGroup.GetGroupSize())
    if not size or not settings.autoActivatePartySizes[size] then
        return nil
    end

    local location = healerGroup.GetLocation()
    if (location == "inside" and settings.enabledInsideInstances)
        or (location == "outside" and settings.enabledOutsideInstances) then
        return location
    end
    return nil
end

-- Turn the AddOn and both of its locations on or off
function healerGroup.SetEnabled(settings, enabled)
    settings.enabled = enabled
    settings.enabledInsideInstances = enabled
    settings.enabledOutsideInstances = enabled
end

-- Turn one location on or off; without any location the AddOn itself is off
function healerGroup.SetLocationEnabled(settings, location, enabled)
    if location == "inside" then
        settings.enabledInsideInstances = enabled
    else
        settings.enabledOutsideInstances = enabled
    end
    settings.enabled = settings.enabledInsideInstances or settings.enabledOutsideInstances
end

-- Add the controls both healer AddOns have: the enable checkbox with the two locations at the top ...
function healerGroup.AddLocationControls(panel, options)
    local shared = addon.shared
    local settings = options.getSettings

    shared.AddCheckbox(panel, {
        parent = options.parent, name = options.prefix .. "Enabled", text = options.text, x = 14, y = options.y,
        get = function() return settings().enabled end,
        set = options.setEnabled
    })
    shared.AddCheckbox(panel, {
        parent = options.parent, name = options.prefix .. "InsideInstances", text = "Enable Inside Instances",
        x = 34, y = options.y - 26, isChild = true,
        isAvailable = function() return settings().enabled end,
        get = function() return settings().enabledInsideInstances end,
        set = function(checked) options.setLocationEnabled("inside", checked) end
    })
    shared.AddCheckbox(panel, {
        parent = options.parent, name = options.prefix .. "OutsideInstances", text = "Enable Outside Instances",
        x = 34, y = options.y - 48, isChild = true,
        isAvailable = function() return settings().enabled end,
        get = function() return settings().enabledOutsideInstances end,
        set = function(checked) options.setLocationEnabled("outside", checked) end
    })
end

-- ... and the group sizes at the bottom
function healerGroup.AddSizeControls(panel, options)
    local shared = addon.shared
    shared.AddText(options.parent or panel, "Auto-Activate On:", 18, options.y)

    for index, size in ipairs(healerGroup.SIZES) do
        shared.AddCheckbox(panel, {
            parent = options.parent, name = options.prefix .. "PartySize" .. size, text = size .. " Player Group",
            x = 14, y = options.y - 14 - (index - 1) * 24,
            get = function() return options.getSettings().autoActivatePartySizes[size] end,
            set = function(checked) options.getSettings().autoActivatePartySizes[size] = checked end
        })
    end
end

-- Matches dungeon names: the game, the Dungeon Finder and older saved data spell many of them differently.
-- No game API: tested in tests/instancetracker_test.lua.
local _, addon = ...

local pairs = pairs
local type = type
local string_gsub = string.gsub
local string_lower = string.lower
local strtrim = strtrim

local DUNGEON_BASE_INSTANCE_NAMES = addon.DUNGEON_BASE_INSTANCE_NAMES
local DUNGEON_INSTANCE_NAME_ALIASES = addon.DUNGEON_INSTANCE_NAME_ALIASES
local DUNGEON_COMPLETION_REQUIREMENTS = addon.DUNGEON_COMPLETION_REQUIREMENTS

local instanceNames = {}
addon.instanceNames = instanceNames

local normalizedInstanceNameAliases = nil

-- Normalize one instance name so final-boss mapping survives format differences
function instanceNames.Normalize(rawName)
    if type(rawName) ~= "string" then
        return nil
    end

    local normalized = strtrim(rawName)
    if normalized == "" then
        return nil
    end

    normalized = string_lower(normalized)
    normalized = string_gsub(normalized, "%s*%(%d+%)%s*$", "")
    normalized = string_gsub(normalized, "[^%w%s]", " ")
    normalized = string_gsub(normalized, "%s+", " ")
    normalized = strtrim(normalized)

    if normalized == "" then
        return nil
    end

    return normalized
end

-- Cache normalized alias keys so punctuation or case differences still resolve
local function GetNormalizedInstanceNameAliases()
    if type(normalizedInstanceNameAliases) == "table" then
        return normalizedInstanceNameAliases
    end

    normalizedInstanceNameAliases = {}
    for aliasName, canonicalName in pairs(DUNGEON_INSTANCE_NAME_ALIASES) do
        local normalizedAlias = instanceNames.Normalize(aliasName)
        if normalizedAlias then
            normalizedInstanceNameAliases[normalizedAlias] = canonicalName
        end
    end

    return normalizedInstanceNameAliases
end

-- Resolve known legacy or client zone names to the AddOn's saved display name
function instanceNames.GetCanonical(rawName)
    if type(rawName) ~= "string" then
        return rawName
    end

    local canonicalName = DUNGEON_INSTANCE_NAME_ALIASES[rawName]
    if canonicalName then
        return canonicalName
    end

    local normalizedName = instanceNames.Normalize(rawName)
    local normalizedAliases = GetNormalizedInstanceNameAliases()

    return normalizedAliases[normalizedName] or rawName
end

-- Compare two instance names after normalization to avoid strict-text mismatches
function instanceNames.AreEquivalent(leftName, rightName)
    local canonicalLeft = instanceNames.GetCanonical(leftName)
    local canonicalRight = instanceNames.GetCanonical(rightName)
    local normalizedLeft = instanceNames.Normalize(canonicalLeft)
    local normalizedRight = instanceNames.Normalize(canonicalRight)

    if not normalizedLeft or not normalizedRight then
        return false
    end

    if normalizedLeft == normalizedRight then
        return true
    end

    local leftBaseName = type(canonicalLeft) == "string" and DUNGEON_BASE_INSTANCE_NAMES[canonicalLeft] or nil
    local rightBaseName = type(canonicalRight) == "string" and DUNGEON_BASE_INSTANCE_NAMES[canonicalRight] or nil

    -- Different known wings should not complete each other just because they share a parent zone.
    if leftBaseName and rightBaseName then
        return false
    end

    if leftBaseName and instanceNames.Normalize(leftBaseName) == normalizedRight then
        return true
    end

    if rightBaseName and normalizedLeft == instanceNames.Normalize(rightBaseName) then
        return true
    end

    return false
end

-- Resolve special completion requirements for the current instance display name
function instanceNames.GetCompletionRequirements(rawInstanceName)
    local canonicalInstanceName = instanceNames.GetCanonical(rawInstanceName)
    local directRequirements = DUNGEON_COMPLETION_REQUIREMENTS[canonicalInstanceName]
    if type(directRequirements) == "table" then
        return directRequirements
    end

    for requiredInstanceName, requirements in pairs(DUNGEON_COMPLETION_REQUIREMENTS) do
        if type(requirements) == "table" and instanceNames.AreEquivalent(requiredInstanceName, canonicalInstanceName) then
            return requirements
        end
    end

    return nil
end

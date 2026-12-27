-- Counts the enemies that attack the player
local _, addon = ...

local GetNumRaidMembers = GetNumRaidMembers
local GetTime = GetTime
local UnitCanAttack = UnitCanAttack
local UnitClassification = UnitClassification
local UnitExists = UnitExists
local UnitGUID = UnitGUID
local UnitIsDead = UnitIsDead
local UnitIsPlayer = UnitIsPlayer
local UnitIsUnit = UnitIsUnit
local UnitThreatSituation = UnitThreatSituation
local bit_band = bit.band
local ipairs = ipairs
local pairs = pairs
local string_gsub = string.gsub
local string_match = string.match
local tonumber = tonumber

local dungeonBossIds = addon.dungeonBossIds

-- An enemy that hit the player this many seconds ago still counts
local ATTACK_MEMORY = 4
-- UnitThreatSituation from 2 up: the enemy attacks the unit (3: and nobody else has more threat)
local IS_TANKING = 2

-- Combat log events of a direct attack; spells are left out, a boss casts them at everyone
local ATTACK_EVENTS = {
    RANGE_DAMAGE = true,
    RANGE_MISSED = true,
    SWING_DAMAGE = true,
    SWING_MISSED = true
}

local BOSS_UNITS = { "boss1", "boss2", "boss3", "boss4" }

-- { unit, its target }: 3.3.5a wants "focus-target", but "targettarget"
local OWN_UNITS = {
    { "target", "targettarget" },
    { "focus", "focus-target" },
    { "mouseover", "mouseovertarget" },
    { "pettarget", "pettargettarget" },
    { "targettarget", "targettargettarget" },
    { "focus-target", "focus-targettarget" },
    { "boss1", "boss1target" },
    { "boss2", "boss2target" },
    { "boss3", "boss3target" },
    { "boss4", "boss4target" }
}

-- The enemies the group has targeted
local function BuildGroupUnits(prefix, size)
    local units = {}
    for index = 1, size do
        units[index] = {
            { prefix .. index .. "target", prefix .. index .. "targettarget" },
            { prefix .. "pet" .. index .. "target", prefix .. "pet" .. index .. "targettarget" }
        }
    end
    return units
end

local PARTY_UNITS = BuildGroupUnits("party", 4)
local RAID_UNITS = BuildGroupUnits("raid", 40)

local aggro = {}
addon.aggro = aggro

-- [GUID] = GetTime() of the last direct attack on the player
local recentAttackers = {}

--------------------------------------------------------------------------------
-- Bosses
--------------------------------------------------------------------------------

-- The NPC ID is in the hex digits 7 to 10 of a 3.3.5a creature GUID ("0x" not counted)
function aggro.GetNPCId(guid)
    local digits = string_match((string_gsub(guid, "^0[xX]", "")), "^%x%x%x%x%x%x(%x%x%x%x)")
    return digits and tonumber(digits, 16)
end

local function IsBoss(guid, unit)
    if dungeonBossIds[aggro.GetNPCId(guid)] then
        return true
    end

    for _, bossUnit in ipairs(BOSS_UNITS) do
        if UnitGUID(bossUnit) == guid then
            return true
        end
    end

    return unit ~= nil and UnitClassification(unit) == "worldboss"
end

--------------------------------------------------------------------------------
-- Attackers
--------------------------------------------------------------------------------

local function IsAttackingPlayer(unit, unitTarget)
    if not UnitExists(unit) or UnitIsPlayer(unit) or UnitIsDead(unit) or not UnitCanAttack("player", unit) then
        return false
    end

    -- A boss also targets a player for a single spell, but its threat still says whom it attacks
    local threat = UnitThreatSituation("player", unit)
    if threat then
        return threat >= IS_TANKING
    end
    return UnitIsUnit(unitTarget, "player") and true or false
end

-- Remember an enemy that attacked the player, from the arguments of COMBAT_LOG_EVENT_UNFILTERED
function aggro.HandleCombatLog(playerGUID, _, subevent, sourceGUID, _, sourceFlags, targetGUID)
    if targetGUID ~= playerGUID or not ATTACK_EVENTS[subevent] or not sourceGUID then
        return
    end

    local reaction = bit_band(sourceFlags, COMBATLOG_OBJECT_REACTION_MASK)
    local sourceType = bit_band(sourceFlags, COMBATLOG_OBJECT_TYPE_MASK)
    if (reaction == COMBATLOG_OBJECT_REACTION_HOSTILE or reaction == COMBATLOG_OBJECT_REACTION_NEUTRAL)
        and (sourceType == COMBATLOG_OBJECT_TYPE_NPC or sourceType == COMBATLOG_OBJECT_TYPE_GUARDIAN) then
        recentAttackers[sourceGUID] = GetTime()
    end
end

-- Return how many normal enemies and how many bosses attack the player right now
function aggro.CountAttackers()
    local seen = {}
    local normalCount, bossCount = 0, 0

    local function AddAttacker(guid, unit)
        if not guid or seen[guid] then
            return
        end
        seen[guid] = true
        if IsBoss(guid, unit) then
            bossCount = bossCount + 1
        else
            normalCount = normalCount + 1
        end
    end

    local function CheckUnits(units)
        for _, unit in ipairs(units) do
            if IsAttackingPlayer(unit[1], unit[2]) then
                AddAttacker(UnitGUID(unit[1]), unit[1])
            end
        end
    end

    CheckUnits(OWN_UNITS)
    local raidSize = GetNumRaidMembers()
    local groupUnits = raidSize > 0 and RAID_UNITS or PARTY_UNITS
    for index = 1, raidSize > 0 and raidSize or #PARTY_UNITS do
        CheckUnits(groupUnits[index])
    end

    local now = GetTime()
    for guid, attackedAt in pairs(recentAttackers) do
        if now - attackedAt > ATTACK_MEMORY then
            recentAttackers[guid] = nil
        else
            AddAttacker(guid)
        end
    end

    return normalCount, bossCount
end

function aggro.Reset()
    recentAttackers = {}
end

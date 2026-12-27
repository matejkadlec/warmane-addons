local _, addon = ...

-- Cache frequently used functions
local time = time
local date = date
local print = print
local type = type
local pcall = pcall
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local bit_band = bit.band
local string_format = string.format
local string_gsub = string.gsub
local string_match = string.match
local string_sub = string.sub
local UnitName = UnitName
local GetTime = GetTime
local SendChatMessage = SendChatMessage
local GetNumPartyMembers = GetNumPartyMembers
local GetNumRaidMembers = GetNumRaidMembers

-- Import local utils from addon namespace
local common = addon.common
local safe = addon.safe
local utils = addon.utils
local format = addon.format
local vars = addon.vars
local instanceNames = addon.instanceNames
local DUNGEON_FINAL_BOSSES = addon.DUNGEON_FINAL_BOSSES
local DUNGEON_DEBUG_BOSSES = addon.DUNGEON_DEBUG_BOSSES

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00"
}

local STATE_INACTIVE = "inactive"
local STATE_ACTIVE = "active"
local STATE_PAUSED = "paused"
local STATE_IGNORED_IN_PROGRESS = "ignored-in-progress"
local RECENT_GROUP_REASON_WINDOW = 5
local RECENT_LFG_INSTANCE_WINDOW = 300
local KILL_XP_MATCH_WINDOW = vars.KILL_XP_MATCH_WINDOW
local AUTO_START_DELAY = vars.AUTO_START_DELAY
local COMPLETION_XP_SETTLE_DELAY = vars.COMPLETION_XP_SETTLE_DELAY
local ACTIVE_RUN_RESTORE_WINDOW = vars.ACTIVE_RUN_RESTORE_WINDOW
local COMPLETION_DEATH_DEDUPE_WINDOW = 2
local MAX_PLAYER_LEVEL_FALLBACK = 80

-- Initialize instance tracking state variables
local state = STATE_INACTIVE
local instanceName = ""
local startTime = 0
local pausedDuration = 0
local pauseStartedAt = 0
local xpGained = 0
local levelProgressGained = 0
local levelXPByLevel = {}
local initialLevel = 0
local xpCheckpoint = 0
local xpCheckpointMax = 0
local levelCheckpoint = 0
local mobsKilled = 0
local isCorpseRunning = false
local isInsideTrackedInstance = false
local pendingKillCount = 0
local lastKillEventAt = 0
local completionKillCounts = {}
local completionDeathGUIDs = {}
local countedDeathGUIDs = {}
local runHadGroup = false
local ignoredInstanceName = ""
local ignoredMessagePrinted = false
local pendingInProgressName = nil
local pendingInProgressAt = 0
local pendingStartInstanceName = nil
local pendingStartAt = 0
local pendingStartWallTime = 0
local pendingCompletionSaveRun = false
local pendingCompletionSendPartySummary = false
local pendingCompletionAt = 0
local recentGroupLossReason = nil
local recentGroupLossAt = 0
local recentLFGInstanceName = nil
local recentLFGInstanceAt = 0
local instanceTrackingEnabled = true
local partyMessageEnabled = true
local debugMode = false
local debugLoggingEnabled = false
local callbacks = {}

local runTracker = {}

local ClearPersistedActiveRun
local PersistActiveRun
local TryRestoreActiveRun

-- Ask the bootstrap frame to enable or disable scheduled tracker updates
local function SetAutoStartUpdateEnabled(enabled)
    callbacks.setAutoStartUpdateEnabled(enabled)
end

-- Return whether a delayed automatic start is waiting for an OnUpdate tick
local function HasPendingStart()
    return pendingStartInstanceName ~= nil and pendingStartAt > 0
end

-- Return whether a final-boss completion is waiting for XP events to settle
local function HasPendingCompletion()
    return pendingCompletionAt > 0
end

-- Use the 3.3.5 max-level global when it exists, with the cap of the client as fallback
local function GetMaxPlayerLevel()
    if type(MAX_PLAYER_LEVEL) == "number" and MAX_PLAYER_LEVEL > 0 then
        return MAX_PLAYER_LEVEL
    end

    return MAX_PLAYER_LEVEL_FALLBACK
end

-- Mark only true XP-bearing runs for XP averages at max level or locked XP
local function IsCurrentRunXPEligible(currentLevel, runXP)
    local effectiveXP = type(runXP) == "number" and runXP or xpGained

    if effectiveXP > 0 then
        return true
    end

    if safe.IsXPUserDisabled() then
        return false
    end

    return type(currentLevel) == "number" and currentLevel < GetMaxPlayerLevel()
end

-- Store the XP bar size for each non-max level touched by a run
local function CaptureLevelXP(level, maxXP)
    if type(level) ~= "number" or type(maxXP) ~= "number" or maxXP <= 0 then
        return
    end

    local normalizedLevel = math_floor(level)
    if normalizedLevel <= 0 or normalizedLevel >= GetMaxPlayerLevel() then
        return
    end

    levelXPByLevel[normalizedLevel] = math_floor(maxXP + 0.5)
end

-- Copy level XP metadata so SavedVariables do not keep the mutable live table
local function CopyLevelXPByLevel()
    local copy = {}
    local copied = false

    for level, maxXP in pairs(levelXPByLevel) do
        if type(level) == "number" and type(maxXP) == "number" and maxXP > 0 then
            copy[level] = math_floor(maxXP + 0.5)
            copied = true
        end
    end

    return copied and copy or nil
end

-- Restore level XP metadata from an active-run snapshot after /reload
local function RestoreLevelXPByLevel(savedLevels)
    levelXPByLevel = {}

    if type(savedLevels) ~= "table" then
        return
    end

    for level, maxXP in pairs(savedLevels) do
        CaptureLevelXP(level, maxXP)
    end
end

-- Copy partial final-encounter kills so reloads do not lose multi-boss progress
local function CopyCompletionKillCounts()
    local copy = {}
    local copied = false

    for npcId, count in pairs(completionKillCounts) do
        if type(npcId) == "number" and type(count) == "number" and count > 0 then
            copy[npcId] = math_floor(count)
            copied = true
        end
    end

    return copied and copy or nil
end

-- Restore partial final-encounter kill counts from an active-run snapshot
local function RestoreCompletionKillCounts(savedCounts)
    completionKillCounts = {}

    if type(savedCounts) ~= "table" then
        return
    end

    for npcId, count in pairs(savedCounts) do
        local normalizedNpcId = tonumber(npcId)
        local normalizedCount = tonumber(count)
        if type(normalizedNpcId) == "number" and type(normalizedCount) == "number" and
            normalizedNpcId > 0 and normalizedCount > 0 then
            completionKillCounts[math_floor(normalizedNpcId)] = math_floor(normalizedCount)
        end
    end
end

-- Keep normalized level values precise to two decimals in saved data
local function RoundLevelProgress(value)
    if type(value) ~= "number" or value < 0 then
        return 0
    end

    return math_floor((value * 100) + 0.5) / 100
end

-- Calculate a level-progress rate for one completed run
local function CalculateLevelsPerMinute(levelsGained, duration)
    if type(levelsGained) ~= "number" or type(duration) ~= "number" or duration <= 0 then
        return nil
    end

    return RoundLevelProgress(levelsGained / (duration / 60))
end

-- Keep the single OnUpdate script active while any scheduled work is pending
local function RefreshScheduledUpdateEnabled()
    SetAutoStartUpdateEnabled(HasPendingStart() or HasPendingCompletion())
end

-- Clear delayed automatic start state
local function ClearPendingStart()
    pendingStartInstanceName = nil
    pendingStartAt = 0
    pendingStartWallTime = 0
    RefreshScheduledUpdateEnabled()
end

-- Clear delayed completion state after it fires or the active run is aborted
local function ClearPendingCompletion()
    pendingCompletionSaveRun = false
    pendingCompletionSendPartySummary = false
    pendingCompletionAt = 0
    RefreshScheduledUpdateEnabled()
end

-- Print a debug chat line only when debug mode is enabled
local function DebugMessage(label, value)
    if not debugMode then
        return
    end
    print(common.Message("WIT", "Debug - " .. label, value, true))
end

-- Return whether all required death counts for a scripted final encounter are met
local function AreCompletionRequirementsMet(rawInstanceName)
    local requirements = instanceNames.GetCompletionRequirements(rawInstanceName)
    if type(requirements) ~= "table" then
        return true
    end

    for requiredNpcId, requiredCount in pairs(requirements) do
        if type(requiredNpcId) == "number" and type(requiredCount) == "number" and requiredCount > 0 then
            if (completionKillCounts[requiredNpcId] or 0) < requiredCount then
                return false
            end
        end
    end

    return true
end

-- Count one dead enemy for the XP per mob. The combat log reports the same death as PARTY_KILL and as UNIT_DIED,
-- and it also reports dead players, pets and friendly NPCs.
local function RecordMobKill(dstGUID, dstFlags, eventTime)
    if type(dstGUID) ~= "string" or type(dstFlags) ~= "number" or countedDeathGUIDs[dstGUID] then
        return
    end

    local isNPC = bit_band(dstFlags, COMBATLOG_OBJECT_TYPE_MASK) == COMBATLOG_OBJECT_TYPE_NPC
    local isFriendly = bit_band(dstFlags, COMBATLOG_OBJECT_REACTION_MASK) == COMBATLOG_OBJECT_REACTION_FRIENDLY
    if not isNPC or isFriendly then
        return
    end

    countedDeathGUIDs[dstGUID] = true
    pendingKillCount = pendingKillCount + 1
    lastKillEventAt = eventTime
end

-- Count one completion-relevant death while ignoring duplicate combat-log subevents
local function RecordCompletionKill(npcId, dstGUID, eventTime)
    if type(npcId) ~= "number" then
        return false
    end

    if type(dstGUID) == "string" and dstGUID ~= "" then
        local lastRecordedAt = completionDeathGUIDs[dstGUID]
        if type(lastRecordedAt) == "number" and (eventTime - lastRecordedAt) <= COMPLETION_DEATH_DEDUPE_WINDOW then
            return false
        end
        completionDeathGUIDs[dstGUID] = eventTime
    end

    completionKillCounts[npcId] = (completionKillCounts[npcId] or 0) + 1
    return true
end

-- Remember the exact LFG proposal name so winged dungeons are tracked precisely
local function SetRecentLFGInstanceName(name)
    if type(name) ~= "string" or name == "" then
        return
    end

    recentLFGInstanceName = name
    recentLFGInstanceAt = GetTime()
end

-- Resolve the precise proposal dungeon name from its LFG dungeon ID
local function ResolveLFGProposalInstanceName(proposalId, proposedName)
    if type(proposalId) == "number" and type(GetLFGDungeonInfo) == "function" then
        local success, dungeonName = pcall(GetLFGDungeonInfo, proposalId)
        if success and type(dungeonName) == "string" and dungeonName ~= "" then
            return dungeonName
        end
    end

    return proposedName
end

-- Clear stale LFG proposal context after it has served the current run
local function ClearRecentLFGInstanceName()
    recentLFGInstanceName = nil
    recentLFGInstanceAt = 0
end

-- Prefer a recent exact LFG wing name when the live zone is only a parent name
local function ResolveRecentLFGInstanceName(resolvedInstanceName)
    if type(recentLFGInstanceName) ~= "string" or recentLFGInstanceName == "" then
        return resolvedInstanceName
    end

    if (GetTime() - recentLFGInstanceAt) > RECENT_LFG_INSTANCE_WINDOW then
        ClearRecentLFGInstanceName()
        return resolvedInstanceName
    end

    if instanceNames.AreEquivalent(resolvedInstanceName, recentLFGInstanceName) then
        return recentLFGInstanceName
    end

    return resolvedInstanceName
end

-- Return whether a normal active or paused run exists
local function HasTrackedRun()
    return state == STATE_ACTIVE or state == STATE_PAUSED
end

-- Return whether the player still belongs to a party, raid, or LFG dungeon group
local function HasActiveInstanceGroup()
    if type(IsPartyLFG) == "function" and IsPartyLFG() then
        return true
    end

    if type(GetNumRaidMembers) == "function" and GetNumRaidMembers() > 0 then
        return true
    end

    if type(GetNumPartyMembers) == "function" and GetNumPartyMembers() > 0 then
        return true
    end

    if type(UnitName) == "function" and UnitName("party1") then
        return true
    end

    return false
end

-- Resolve current party-instance name using instance info and zone fallback
local function ResolveCurrentPartyInstanceName()
    local success, isInstance, instanceType = pcall(IsInInstance)
    if not success then
        return nil, false, false
    end

    if not isInstance or instanceType ~= "party" then
        return nil, false, true
    end

    local resolvedInstanceName = nil
    if type(GetInstanceInfo) == "function" then
        local infoSuccess, infoName = pcall(GetInstanceInfo)
        if infoSuccess and type(infoName) == "string" and infoName ~= "" then
            resolvedInstanceName = infoName
        end
    end

    if type(resolvedInstanceName) ~= "string" or resolvedInstanceName == "" then
        resolvedInstanceName = safe.GetRealZoneText()
    end

    if type(resolvedInstanceName) ~= "string" or resolvedInstanceName == "" then
        resolvedInstanceName = "Unknown Zone"
    end

    resolvedInstanceName = ResolveRecentLFGInstanceName(resolvedInstanceName)

    return resolvedInstanceName, true, true
end

-- Clear the saved active run snapshot once it is no longer resumable
ClearPersistedActiveRun = function()
    utils.ClearActiveRun()
end

-- Capture current XP baseline for incremental XP tracking
local function CaptureXPCheckpoint()
    levelCheckpoint = safe.UnitLevel("player") or 1
    xpCheckpoint = safe.UnitXP("player") or 0
    xpCheckpointMax = safe.UnitXPMax("player") or 1
    CaptureLevelXP(levelCheckpoint, xpCheckpointMax)
end

-- Reset active tracking values so failed completion never keeps stale state
local function ResetInstanceTrackingState()
    ClearPendingStart()
    state = STATE_INACTIVE
    instanceName = ""
    startTime = 0
    pausedDuration = 0
    pauseStartedAt = 0
    xpGained = 0
    levelProgressGained = 0
    levelXPByLevel = {}
    initialLevel = 0
    xpCheckpoint = 0
    xpCheckpointMax = 0
    levelCheckpoint = 0
    mobsKilled = 0
    isCorpseRunning = false
    isInsideTrackedInstance = false
    pendingKillCount = 0
    lastKillEventAt = 0
    completionKillCounts = {}
    completionDeathGUIDs = {}
    countedDeathGUIDs = {}
    runHadGroup = false
    ClearRecentLFGInstanceName()
    ClearPendingCompletion()
    ClearPersistedActiveRun()
end

-- Clear ignored-in-progress state after leaving that dungeon/group
local function ClearIgnoredInProgressState()
    ClearPendingStart()
    if state == STATE_IGNORED_IN_PROGRESS then
        DebugMessage("ignored-in-progress", "cleared")
    end
    state = STATE_INACTIVE
    ignoredInstanceName = ""
    ignoredMessagePrinted = false
end

-- Refresh the saved UI table when a run is saved
local function RefreshStatsTableIfOpen()
    callbacks.refreshStatsTable()
end

-- Format a chat line with one highlighted instance name
local function InstanceActionMessage(textBefore, highlightedValue, textAfter)
    return string_format("%s[WIT] %s%s%s%s%s%s|r",
        COLOR.ORANGE,
        COLOR.YELLOW,
        textBefore or "",
        COLOR.ORANGE,
        highlightedValue or "",
        COLOR.YELLOW,
        textAfter or "")
end

-- Print a no-save abort reason and discard the active run
local function AbortCurrentRun(reason)
    if not HasTrackedRun() then
        ResetInstanceTrackingState()
        return
    end

    if reason == "removed" then
        print(common.Message("WIT", "You were removed from the instance group. This run will not count towards statistics."))
    elseif reason == "left" then
        print(common.Message("WIT", "You left the instance group early. This run will not count towards statistics."))
    elseif reason == "disabled" then
        print(common.Message("WIT", "Instance tracking was disabled. This run will not count towards statistics."))
    elseif reason == "switched" then
        print(common.Message("WIT",
            "You entered a different instance before completion. The previous run will not count towards statistics."))
    else
        print(common.Message("WIT", "Your instance group ended before completion. This run will not count towards statistics."))
    end

    DebugMessage("abort-reason", reason or "group-ended")
    ResetInstanceTrackingState()
end

-- Start tracking for the provided party-instance name
local function StartInstanceTracking(resolvedInstanceName, source, startedAt)
    ClearPendingStart()

    if type(resolvedInstanceName) ~= "string" or resolvedInstanceName == "" then
        resolvedInstanceName = "Unknown Zone"
    end

    state = STATE_ACTIVE
    instanceName = resolvedInstanceName
    startTime = type(startedAt) == "number" and startedAt > 0 and startedAt or time()
    pausedDuration = 0
    pauseStartedAt = 0
    xpGained = 0
    levelProgressGained = 0
    levelXPByLevel = {}
    initialLevel = safe.UnitLevel("player") or 1
    mobsKilled = 0
    pendingKillCount = 0
    lastKillEventAt = 0
    completionKillCounts = {}
    completionDeathGUIDs = {}
    countedDeathGUIDs = {}
    isCorpseRunning = false
    isInsideTrackedInstance = true
    runHadGroup = HasActiveInstanceGroup()
    CaptureXPCheckpoint()
    PersistActiveRun(false)

    if source == "manual" then
        print(InstanceActionMessage("Started a fresh tracking of ", instanceName, "."))
        return
    end

    local stats = utils.GetInstanceStats(instanceName)
    local fastestTime = stats and stats.fastestTime
    local timeMsg = fastestTime and format.Time(fastestTime) or "not recorded"
    print(format.EnteringMessage(instanceName, timeMsg))
end

-- Forget the in-progress mark of the last Dungeon Finder proposal
local function ClearPendingInProgress()
    pendingInProgressName = nil
    pendingInProgressAt = 0
end

-- Return whether the last accepted proposal was a dungeon somebody else had already started
local function IsPendingInProgress()
    if pendingInProgressName and (GetTime() - pendingInProgressAt) > RECENT_LFG_INSTANCE_WINDOW then
        ClearPendingInProgress()
    end
    return pendingInProgressName ~= nil
end

-- Print in-progress message once and ignore the current run
local function MarkIgnoredInProgress(resolvedInstanceName)
    ClearPendingStart()

    if type(resolvedInstanceName) ~= "string" or resolvedInstanceName == "" then
        resolvedInstanceName = pendingInProgressName or "Unknown Zone"
    end

    if HasTrackedRun() then
        ResetInstanceTrackingState()
    end

    state = STATE_IGNORED_IN_PROGRESS
    ignoredInstanceName = resolvedInstanceName
    ClearPendingInProgress()
    ClearPersistedActiveRun()

    if not ignoredMessagePrinted then
        print(common.Message("WIT", "You joined an instance in progress. This run will not count towards statistics."))
        ignoredMessagePrinted = true
    end
end

-- Return elapsed run time with paused time excluded
local function GetElapsedSeconds()
    if not HasTrackedRun() or startTime == 0 then
        return 0
    end

    local excludedPausedTime = pausedDuration
    if state == STATE_PAUSED and pauseStartedAt > 0 then
        excludedPausedTime = excludedPausedTime + (time() - pauseStartedAt)
    end

    local elapsed = time() - startTime - excludedPausedTime
    if elapsed < 0 then
        return 0
    end

    return elapsed
end

-- Recalculate tracked XP using incremental checkpoints so paused XP is ignored
local function UpdateTrackedXP()
    local currentLevel = safe.UnitLevel("player") or levelCheckpoint or 1
    local maxPlayerLevel = GetMaxPlayerLevel()
    local isMaxLevel = currentLevel == maxPlayerLevel
    local reachedMaxLevel = isMaxLevel and initialLevel == maxPlayerLevel - 1

    if not HasTrackedRun() then
        xpGained = 0
        return 0, currentLevel, isMaxLevel, reachedMaxLevel
    end

    if state ~= STATE_ACTIVE or not isInsideTrackedInstance then
        return xpGained, currentLevel, isMaxLevel, reachedMaxLevel
    end

    if levelCheckpoint == maxPlayerLevel then
        return xpGained, currentLevel, isMaxLevel, reachedMaxLevel
    end

    local currentXP = safe.UnitXP("player")
    if type(currentXP) ~= "number" or currentXP < 0 then
        currentXP = 0
    end

    local currentXPMax = safe.UnitXPMax("player") or 1
    CaptureLevelXP(currentLevel, currentXPMax)

    local gainedSinceCheckpoint = 0
    local levelProgressSinceCheckpoint = 0
    if currentLevel > levelCheckpoint then
        gainedSinceCheckpoint = (xpCheckpointMax - xpCheckpoint) + currentXP

        if type(xpCheckpointMax) == "number" and xpCheckpointMax > 0 then
            levelProgressSinceCheckpoint = levelProgressSinceCheckpoint + ((xpCheckpointMax - xpCheckpoint) / xpCheckpointMax)
        end

        local crossedLevel = levelCheckpoint + 1
        while crossedLevel < currentLevel and crossedLevel < maxPlayerLevel do
            local crossedLevelXP = levelXPByLevel[crossedLevel]
            if type(crossedLevelXP) == "number" and crossedLevelXP > 0 then
                gainedSinceCheckpoint = gainedSinceCheckpoint + crossedLevelXP
            end
            levelProgressSinceCheckpoint = levelProgressSinceCheckpoint + 1
            crossedLevel = crossedLevel + 1
        end

        if currentLevel < maxPlayerLevel and type(currentXPMax) == "number" and currentXPMax > 0 then
            levelProgressSinceCheckpoint = levelProgressSinceCheckpoint + (currentXP / currentXPMax)
        end
    elseif currentLevel == levelCheckpoint then
        gainedSinceCheckpoint = currentXP - xpCheckpoint
        if type(xpCheckpointMax) == "number" and xpCheckpointMax > 0 then
            levelProgressSinceCheckpoint = gainedSinceCheckpoint / xpCheckpointMax
        end
    end

    if type(gainedSinceCheckpoint) ~= "number" or gainedSinceCheckpoint < 0 then
        gainedSinceCheckpoint = 0
    end
    if type(levelProgressSinceCheckpoint) ~= "number" or levelProgressSinceCheckpoint < 0 then
        levelProgressSinceCheckpoint = 0
    end

    xpGained = xpGained + gainedSinceCheckpoint
    levelProgressGained = levelProgressGained + levelProgressSinceCheckpoint
    CaptureXPCheckpoint()

    return xpGained, currentLevel, isMaxLevel, reachedMaxLevel
end

-- Persist active run state so /reload can resume duration and XP counters
PersistActiveRun = function(updateXP)
    if not HasTrackedRun() then
        ClearPersistedActiveRun()
        return
    end

    if updateXP ~= false then
        UpdateTrackedXP()
    end

    local currentCharacter = UnitName("player")
    if type(currentCharacter) ~= "string" or currentCharacter == "" then
        return
    end

    utils.SaveActiveRun({
        character = currentCharacter,
        instanceName = instanceName,
        state = state,
        startTime = startTime,
        pausedDuration = pausedDuration,
        pauseStartedAt = pauseStartedAt,
        xpGained = xpGained,
        levelsGained = RoundLevelProgress(levelProgressGained),
        levels = CopyLevelXPByLevel(),
        initialLevel = initialLevel,
        xpCheckpoint = xpCheckpoint,
        xpCheckpointMax = xpCheckpointMax,
        levelCheckpoint = levelCheckpoint,
        mobsKilled = mobsKilled,
        completionKills = CopyCompletionKillCounts(),
        runHadGroup = runHadGroup,
        savedAt = time()
    })
end

-- A number from the saved snapshot, nil when it is missing or below the minimum
local function GetSnapshotNumber(value, minimum)
    if type(value) == "number" and value >= minimum then
        return value
    end
    return nil
end

-- Restore an active run snapshot when a /reload returns to the same instance
TryRestoreActiveRun = function()
    if HasTrackedRun() or not instanceTrackingEnabled then
        return false
    end

    local snapshot = utils.GetActiveRun()
    if type(snapshot) ~= "table" then
        return false
    end

    local currentCharacter = UnitName("player")
    if type(currentCharacter) ~= "string" or currentCharacter == "" or snapshot.character ~= currentCharacter then
        ClearPersistedActiveRun()
        return false
    end

    if type(snapshot.savedAt) ~= "number" or (time() - snapshot.savedAt) > ACTIVE_RUN_RESTORE_WINDOW then
        ClearPersistedActiveRun()
        return false
    end

    if type(snapshot.instanceName) ~= "string" or snapshot.instanceName == "" then
        ClearPersistedActiveRun()
        return false
    end

    local resolvedInstanceName, isPartyInstance, hasValidStatus = ResolveCurrentPartyInstanceName()
    if not hasValidStatus then
        return false
    end

    if not isPartyInstance or not instanceNames.AreEquivalent(snapshot.instanceName, resolvedInstanceName) then
        ClearPersistedActiveRun()
        return false
    end

    ClearPendingStart()
    ClearPendingCompletion()
    state = snapshot.state == STATE_PAUSED and STATE_PAUSED or STATE_ACTIVE
    instanceName = snapshot.instanceName
    startTime = GetSnapshotNumber(snapshot.startTime, 1) or time()
    pausedDuration = GetSnapshotNumber(snapshot.pausedDuration, 0) or 0
    pauseStartedAt = GetSnapshotNumber(snapshot.pauseStartedAt, 0) or 0
    xpGained = GetSnapshotNumber(snapshot.xpGained, 0) or 0
    levelProgressGained = GetSnapshotNumber(snapshot.levelsGained, 0) or 0
    RestoreLevelXPByLevel(snapshot.levels)
    initialLevel = GetSnapshotNumber(snapshot.initialLevel, 1) or safe.UnitLevel("player")
    xpCheckpoint = GetSnapshotNumber(snapshot.xpCheckpoint, 0) or safe.UnitXP("player") or 0
    xpCheckpointMax = GetSnapshotNumber(snapshot.xpCheckpointMax, 1) or safe.UnitXPMax("player")
    levelCheckpoint = GetSnapshotNumber(snapshot.levelCheckpoint, 1) or safe.UnitLevel("player")
    CaptureLevelXP(levelCheckpoint, xpCheckpointMax)
    mobsKilled = GetSnapshotNumber(snapshot.mobsKilled, 0) or 0
    RestoreCompletionKillCounts(snapshot.completionKills)
    isCorpseRunning = false
    isInsideTrackedInstance = true
    pendingKillCount = 0
    lastKillEventAt = 0
    completionDeathGUIDs = {}
    countedDeathGUIDs = {}
    runHadGroup = snapshot.runHadGroup == true or HasActiveInstanceGroup()
    ClearRecentLFGInstanceName()

    PersistActiveRun(false)
    print(InstanceActionMessage("Resumed tracking of ", instanceName, " after reload."))
    return true
end

-- Return current XP remaining only when the XP bar data is ready and useful
local function GetXPToNextLevel()
    local currentXP = safe.UnitXP("player")
    local maxXP = safe.UnitXPMax("player")

    if type(currentXP) ~= "number" or type(maxXP) ~= "number" then
        return nil
    end

    if maxXP <= 0 or currentXP < 0 or currentXP >= maxXP then
        return nil
    end

    return maxXP - currentXP
end

-- Format positive run counts without rounding small values down to 0.0
local function FormatRunsUntilNextLevel(runsNeeded)
    if type(runsNeeded) ~= "number" or runsNeeded <= 0 then
        return nil
    end

    if runsNeeded < 0.1 then
        return "0.1"
    end

    return string_format("%.1f", runsNeeded)
end

-- Delay completion briefly so PLAYER_XP_UPDATE/PLAYER_LEVEL_UP can update XP state
local function ScheduleInstanceCompletion(saveRun, sendPartySummary)
    if HasPendingCompletion() then
        return
    end

    pendingCompletionSaveRun = saveRun == true
    pendingCompletionSendPartySummary = sendPartySummary == true
    pendingCompletionAt = GetTime()
    RefreshScheduledUpdateEnabled()
end

-- Persist one death event for offline inspection in SavedVariables
local function AppendDebugDeathLog(eventTime, subevent, dstGUID, dstName, npcId, matchedBossInstance, isKnownBoss, isFinalBossMatch)
    if not debugLoggingEnabled then
        return
    end

    local entry = {
        timestamp = eventTime,
        timestampText = date("%Y-%m-%d %H:%M:%S", eventTime),
        instanceName = instanceName ~= "" and instanceName or ignoredInstanceName ~= "" and ignoredInstanceName or "Unknown Zone",
        subevent = subevent or "UNKNOWN",
        npcId = npcId or 0,
        unitName = dstName or "Unknown",
        rawGUID = dstGUID or "nil",
        matchedBossInstance = matchedBossInstance or nil,
        isKnownBoss = isKnownBoss and true or false,
        isFinalBossMatch = isFinalBossMatch and true or false
    }

    utils.AppendDebugDeathLog(entry)
end

-- Print death debug lines only for known boss IDs
local function ShouldPrintCombatDebug(isKnownBoss, isFinalBossMatch)
    if not debugMode then
        return false
    end
    if isFinalBossMatch then
        return true
    end
    return isKnownBoss
end

-- Escape outbound chat control characters so plain text cannot fail to send
local function EscapeOutboundChatMessage(message)
    return string_gsub(message, "|", "||")
end

-- Resolve the best group chat channel available in 3.3.5a
local function GetGroupCompletionChannel()
    if type(GetNumRaidMembers) == "function" and GetNumRaidMembers() > 0 then
        return "RAID"
    end

    if type(GetNumPartyMembers) == "function" and GetNumPartyMembers() > 0 then
        return "PARTY"
    end

    if type(UnitName) == "function" and UnitName("party1") then
        return "PARTY"
    end

    return nil
end

-- Send one plain-text completion summary to group chat
local function SendPartyCompletionSummary(message)
    if type(message) ~= "string" or message == "" then
        return
    end

    local channel = GetGroupCompletionChannel()
    if not channel then
        DebugMessage("party-summary", "skipped (not in group)")
        return
    end

    if type(SendChatMessage) ~= "function" then
        return
    end

    local success, errorMessage = pcall(SendChatMessage, EscapeOutboundChatMessage(message), channel)
    if not success then
        print(common.ErrorMessage("WIT", "send party completion summary"))
        DebugMessage("party-summary-error", tostring(errorMessage))
    end
end

-- Process and display instance completion statistics
local function ProcessInstanceCompletion(saveRun, sendPartySummary)
    if not HasTrackedRun() or startTime == 0 then
        print(common.ErrorMessage("WIT", "process completion (invalid state)"))
        DebugMessage("state", state)
        DebugMessage("startTime", tostring(startTime))
        DebugMessage("instanceName", instanceName ~= "" and instanceName or "nil")
        ResetInstanceTrackingState()
        return
    end

    UpdateTrackedXP()

    local duration = GetElapsedSeconds()
    if not instanceName or instanceName == "" or duration <= 0 then
        print(common.ErrorMessage("WIT", "save instance data (invalid essentials)"))
        DebugMessage("instanceName", instanceName ~= "" and instanceName or "nil")
        DebugMessage("duration", tostring(duration))
        ResetInstanceTrackingState()
        return
    end

    local currentCharacter = UnitName("player")
    if not currentCharacter or currentCharacter == "" then
        print(common.ErrorMessage("WIT", "retrieve current character name"))
        ResetInstanceTrackingState()
        return
    end

    local currentLevel = safe.UnitLevel("player") or initialLevel
    local maxPlayerLevel = GetMaxPlayerLevel()
    local isMaxLevel = currentLevel == maxPlayerLevel
    local reachedMaxLevel = isMaxLevel and initialLevel == maxPlayerLevel - 1
    local xpEligible = IsCurrentRunXPEligible(currentLevel, xpGained)
    local runLevelsGained = RoundLevelProgress(levelProgressGained)
    local runLevelsPerMinute = CalculateLevelsPerMinute(runLevelsGained, duration)

    if saveRun then
        local instanceData = {
            name = instanceName,
            duration = duration,
            xpGained = xpGained,
            timestamp = time(),
            character = currentCharacter,
            initialLevel = initialLevel,
            level = currentLevel,
            xpEligible = xpEligible,
            levelsGained = runLevelsGained,
            levels = CopyLevelXPByLevel(),
        }

        local saved = utils.SaveInstanceRun(instanceData)
        if not saved then
            print(common.ErrorMessage("WIT", "access saved data (corrupted or not initialized)"))
            ResetInstanceTrackingState()
            return
        end
    end

    local stats = utils.GetInstanceStats(instanceName)
    if not stats then
        if saveRun then
            print(common.ErrorMessage("WIT", "retrieve instance statistics"))
        end
        stats = {
            averageTime = duration,
            fastestTime = duration,
            averageXP = xpGained > 0 and xpGained or nil,
            averageLevelsPerRun = runLevelsGained,
            averageLevelsPerMinute = runLevelsPerMinute,
            totalRuns = saveRun and 1 or 0
        }
    end

    print(common.Message("WIT", instanceName .. " completed in", format.Time(duration), false))
    if duration ~= stats.averageTime then
        print(common.Message("WIT", "Average time", format.Time(stats.averageTime) ..
            format.TimeDifference(duration, stats.averageTime), true))
    end
    if duration ~= stats.fastestTime then
        print(common.Message("WIT", "Fastest time", format.Time(stats.fastestTime) ..
            format.TimeDifference(duration, stats.fastestTime), true))
    end

    if not isMaxLevel then
        print(common.Message("WIT", "Mobs killed", format.Number(mobsKilled), true))
        if mobsKilled > 0 then
            local xpPerMob = math_floor(xpGained / mobsKilled)
            print(common.Message("WIT", "Average XP per mob", format.Number(xpPerMob), true))
        else
            print(common.Message("WIT", "Average XP per mob", "n/a (0 mobs counted)", true))
        end

        print(common.Message("WIT", "XP received", format.Number(xpGained), true))
        print(common.Message("WIT", "Levels per run", format.LevelProgress(runLevelsGained), true))
        print(common.Message("WIT", "Levels per minute", runLevelsPerMinute and format.LevelProgress(runLevelsPerMinute) or "-", true))
        if stats.averageXP and xpGained ~= stats.averageXP then
            print(common.Message("WIT", "Average XP received", format.Number(stats.averageXP) ..
                format.XPDifference(xpGained, stats.averageXP), true))
        end
    end

    if not isMaxLevel and instanceName == "Unknown Zone" then
        local xpToLevel = GetXPToNextLevel()
        local runsNeededText = nil
        if xpToLevel and xpGained > 0 then
            runsNeededText = FormatRunsUntilNextLevel(xpToLevel / xpGained)
        end

        if runsNeededText then
            print(common.Message("WIT", "Runs until next level", runsNeededText, true))
        elseif not xpToLevel then
            print(common.Message("WIT", "Runs until next level", "n/a (level data updating)", true))
        else
            print(common.Message("WIT", "Runs until next level", "n/a (0 XP run)", true))
        end
    end

    if not isMaxLevel and instanceName ~= "Unknown Zone" and not reachedMaxLevel then
        local xpToLevel = GetXPToNextLevel()
        local runsNeeded = xpToLevel and stats.averageXP and (xpToLevel / stats.averageXP) or nil
        local runsNeededText = FormatRunsUntilNextLevel(runsNeeded)

        print(common.Message("WIT", "XP until next level", xpToLevel and format.Number(xpToLevel) or "n/a (level data updating)", true))
        if runsNeededText and stats.averageXP and stats.averageXP > 0 then
            print(common.Message("WIT", "Runs until next level", "~" .. runsNeededText, true))
        elseif not xpToLevel then
            print(common.Message("WIT", "Runs until next level", "n/a (level data updating)", true))
        else
            print(common.Message("WIT", "Runs until next level", "n/a (average XP is 0)", true))
        end
    end

    -- Never send the completion party summary for max-level characters.
    if sendPartySummary and partyMessageEnabled and not isMaxLevel then
        local levelsPerMinuteText = runLevelsPerMinute and format.LevelProgress(runLevelsPerMinute) or "n/a"
        local levelsPerRunText = format.LevelProgress(runLevelsGained)
        local partySummary = string_format(
            "[WIT] %s completed in %s. Levels per minute: %s. Levels per run: %s.",
            instanceName,
            format.Time(duration),
            levelsPerMinuteText,
            levelsPerRunText
        )
        SendPartyCompletionSummary(partySummary)
    end

    if saveRun then
        RefreshStatsTableIfOpen()
    end

    ResetInstanceTrackingState()
end

-- Resolve a recent system-message reason for group loss
local function GetRecentGroupLossReason()
    if recentGroupLossReason and (GetTime() - recentGroupLossAt) <= RECENT_GROUP_REASON_WINDOW then
        return recentGroupLossReason
    end

    if type(GetLFGDeserterExpiration) == "function" and GetLFGDeserterExpiration() then
        return "left"
    end

    return "group-ended"
end

-- Remember a nearby system-message reason for the next roster update
local function SetRecentGroupLossReason(reason)
    recentGroupLossReason = reason
    recentGroupLossAt = GetTime()
end

-- Delay automatic starts briefly so in-progress system messages can arrive first
local function ScheduleAutoStart(resolvedInstanceName)
    if pendingStartInstanceName and
        instanceNames.AreEquivalent(pendingStartInstanceName, resolvedInstanceName) then
        return
    end

    pendingStartInstanceName = resolvedInstanceName
    pendingStartAt = GetTime()
    pendingStartWallTime = time()
    RefreshScheduledUpdateEnabled()
end

-- Keep instance state in sync on zone/world transitions
local function RefreshInstanceTrackingContext(eventSource)
    if not instanceTrackingEnabled then
        if HasTrackedRun() then
            DebugMessage("context-reset", "tracking disabled")
            DebugMessage("context-source", eventSource or "unknown")
        end
        ResetInstanceTrackingState()
        ClearIgnoredInProgressState()
        return
    end

    local resolvedInstanceName, isPartyInstance, hasValidStatus = ResolveCurrentPartyInstanceName()
    if not hasValidStatus then
        print(common.ErrorMessage("WIT", "check instance status"))
        return
    end

    if state == STATE_IGNORED_IN_PROGRESS then
        if isPartyInstance then
            if ignoredInstanceName == "" or instanceNames.AreEquivalent(ignoredInstanceName, resolvedInstanceName) then
                ignoredInstanceName = ignoredInstanceName ~= "" and ignoredInstanceName or resolvedInstanceName
                return
            end

            ClearIgnoredInProgressState()
        elseif HasActiveInstanceGroup() then
            return
        else
            ClearIgnoredInProgressState()
            return
        end
    end

    if not isPartyInstance then
        if HasTrackedRun() then
            -- PLAYER_ENTERING_WORLD can briefly report a non-instance state during /reload.
            if eventSource == "PLAYER_ENTERING_WORLD" then
                DebugMessage("context-pending-world", "preserving tracked instance state")
                return
            end

            if runHadGroup and not HasActiveInstanceGroup() then
                AbortCurrentRun(GetRecentGroupLossReason())
                return
            end

            isInsideTrackedInstance = false
            DebugMessage("context-outside", eventSource or "unknown")
        end
        return
    end

    if IsPendingInProgress() then
        MarkIgnoredInProgress(resolvedInstanceName)
        return
    end

    if HasTrackedRun() then
        if instanceNames.AreEquivalent(instanceName, resolvedInstanceName) then
            isInsideTrackedInstance = true
            if isCorpseRunning then
                DebugMessage("corpse-run", "resumed same instance")
                isCorpseRunning = false
            end
            if HasActiveInstanceGroup() then
                runHadGroup = true
            end
            CaptureXPCheckpoint()
            PersistActiveRun(false)
            return
        end

        DebugMessage("instance-switch-from", instanceName ~= "" and instanceName or "nil")
        DebugMessage("instance-switch-to", resolvedInstanceName)
        AbortCurrentRun("switched")
    end

    ScheduleAutoStart(resolvedInstanceName)
end

-- Detect reliable Dungeon Finder proposals that already have killed encounters
local function CaptureLFGProposalProgress()
    if type(GetLFGProposal) ~= "function" then
        return
    end

    local success, proposalExists, _, proposalId, proposedName, _, _, _, totalEncounters, completedEncounters =
        pcall(GetLFGProposal)
    if not success or not proposalExists then
        return
    end

    -- Every proposal replaces the one before it
    ClearPendingInProgress()

    local proposalInstanceName = ResolveLFGProposalInstanceName(proposalId, proposedName)
    SetRecentLFGInstanceName(proposalInstanceName)

    if type(completedEncounters) == "number" and completedEncounters > 0 then
        pendingInProgressName = proposalInstanceName
        pendingInProgressAt = GetTime()
        DebugMessage("proposal-in-progress", string_format("%d/%s", completedEncounters, tostring(totalEncounters)))

        local resolvedInstanceName, isPartyInstance = ResolveCurrentPartyInstanceName()
        if isPartyInstance then
            MarkIgnoredInProgress(resolvedInstanceName)
        end
    end
end

-- Return the stable literal prefix before the first format marker
local function GetFormattedMessagePrefix(formatText)
    if type(formatText) ~= "string" or formatText == "" then
        return nil
    end

    local prefix = string_match(formatText, "^(.-)%%")
    if type(prefix) == "string" and prefix ~= "" then
        return prefix
    end

    return formatText
end

-- Match system messages whose globals are format strings
local function MessageStartsWithFormatted(message, formatText)
    local prefix = GetFormattedMessagePrefix(formatText)
    if not prefix or prefix == "" then
        return false
    end

    return string_sub(message or "", 1, #prefix) == prefix
end

-- Handle system chat messages that classify run lifecycle transitions
local function HandleSystemMessage(message)
    if type(message) ~= "string" or message == "" then
        return
    end

    if MessageStartsWithFormatted(message, INSTANCE_LOCK_TIMER) or
        MessageStartsWithFormatted(message, INSTANCE_LOCK_TIMER_PREVIOUSLY_SAVED) then
        local resolvedInstanceName = select(1, ResolveCurrentPartyInstanceName())
        MarkIgnoredInProgress(resolvedInstanceName)
        return
    end

    if MessageStartsWithFormatted(message, INSTANCE_BOOT_TIMER) or message == ERR_UNINVITE_YOU then
        SetRecentGroupLossReason("removed")
        if HasTrackedRun() then
            AbortCurrentRun("removed")
        end
        return
    end

    if message == ERR_LEFT_GROUP_YOU then
        SetRecentGroupLossReason("left")
        if HasTrackedRun() then
            AbortCurrentRun("left")
        end
        return
    end

    if message == ERR_GROUP_DISBANDED or message == NOT_IN_GROUP then
        SetRecentGroupLossReason("group-ended")
        if HasTrackedRun() then
            AbortCurrentRun("group-ended")
        end
    end
end

-- Handle party roster updates that happen without a clear system message
local function HandleGroupChanged()
    if HasTrackedRun() and HasActiveInstanceGroup() then
        runHadGroup = true
        PersistActiveRun(false)
        return
    end

    if HasTrackedRun() and runHadGroup and not HasActiveInstanceGroup() then
        AbortCurrentRun(GetRecentGroupLossReason())
        return
    end

    if state == STATE_IGNORED_IN_PROGRESS and not HasActiveInstanceGroup() then
        ClearIgnoredInProgressState()
    end
end

-- Handle all tracked combat-log deaths
local function HandleCombatLogEvent(...)
    if state ~= STATE_ACTIVE or not instanceTrackingEnabled or not isInsideTrackedInstance then
        return
    end

    local _, subevent, _, _, _, dstGUID, dstName, dstFlags = ...
    if subevent ~= "UNIT_DIED" and subevent ~= "UNIT_DESTROYED" and subevent ~= "PARTY_KILL" then
        return
    end

    local eventTime = GetTime()
    local eventTimestamp = time()
    RecordMobKill(dstGUID, dstFlags, eventTime)

    local npcId = utils.GetNPCId(dstGUID)
    local matchedBossInstance = npcId and DUNGEON_FINAL_BOSSES[npcId] or nil
    local isKnownBoss = npcId and DUNGEON_DEBUG_BOSSES[npcId] or false
    local isMappedFinalBoss = matchedBossInstance ~= nil
    local isFinalBossMatch = isMappedFinalBoss and instanceNames.AreEquivalent(matchedBossInstance, instanceName)

    AppendDebugDeathLog(eventTimestamp, subevent, dstGUID, dstName, npcId, matchedBossInstance, isKnownBoss, isFinalBossMatch)

    if ShouldPrintCombatDebug(isKnownBoss, isFinalBossMatch) then
        DebugMessage("combat-subevent", subevent)
        DebugMessage("combat-instanceName", instanceName ~= "" and instanceName or "nil")
        DebugMessage("combat-unitName", dstName or "Unknown")
        DebugMessage("combat-rawGUID", dstGUID or "nil")
        DebugMessage("combat-parsedNpcId", npcId and tostring(npcId) or "nil")
        DebugMessage("combat-isKnownBoss", isKnownBoss and "true" or "false")
        DebugMessage("combat-matchedInstance", matchedBossInstance or "nil")
    end

    if debugMode and isMappedFinalBoss and not isFinalBossMatch then
        DebugMessage("final-boss-name-mismatch", "mapped to different instance")
        DebugMessage("mismatch-trackedInstance", instanceName ~= "" and instanceName or "nil")
        DebugMessage("mismatch-mappedInstance", matchedBossInstance)
        DebugMessage("mismatch-trackedNormalized", instanceNames.Normalize(instanceName) or "nil")
        DebugMessage("mismatch-mappedNormalized", instanceNames.Normalize(matchedBossInstance) or "nil")
    end

    if isFinalBossMatch then
        local recordedCompletionKill = RecordCompletionKill(npcId, dstGUID, eventTime)
        DebugMessage("completion-kill-counted", recordedCompletionKill and "true" or "duplicate")

        if not AreCompletionRequirementsMet(matchedBossInstance) then
            DebugMessage("completion-trigger", "waiting for required encounter kills")
            PersistActiveRun(false)
            return
        end

        DebugMessage("completion-trigger", "matched final encounter")
        instanceName = matchedBossInstance
        PersistActiveRun(true)
        ScheduleInstanceCompletion(true, true)
    end
end

-- Treat Blizzard's RDF completion reward as authoritative for scripted non-death endings
local function HandleLFGCompletionReward()
    if state ~= STATE_ACTIVE or not instanceTrackingEnabled or not HasTrackedRun() then
        return
    end

    local completionInstanceName = instanceName
    local rewardInstanceName = nil
    if type(GetLFGCompletionReward) == "function" then
        local success, rewardName = pcall(GetLFGCompletionReward)
        if success and type(rewardName) == "string" and rewardName ~= "" then
            rewardInstanceName = rewardName
        end
    end

    local resolvedInstanceName, isPartyInstance, hasValidStatus = ResolveCurrentPartyInstanceName()
    if hasValidStatus then
        if not isPartyInstance or not instanceNames.AreEquivalent(instanceName, resolvedInstanceName) then
            DebugMessage("lfg-completion", "skipped (tracked instance mismatch)")
            return
        end
        completionInstanceName = resolvedInstanceName
    end

    if rewardInstanceName and instanceNames.AreEquivalent(rewardInstanceName, completionInstanceName) then
        completionInstanceName = instanceNames.GetCanonical(rewardInstanceName)
    elseif rewardInstanceName then
        DebugMessage("lfg-completion-reward-name", rewardInstanceName)
    end

    DebugMessage("completion-trigger", "lfg completion reward")
    instanceName = completionInstanceName
    PersistActiveRun(true)
    ScheduleInstanceCompletion(true, true)
end

-- Handle one XP/level update and correlate nearby death events with mob kills
local function HandleXPUpdate()
    if not instanceTrackingEnabled or state ~= STATE_ACTIVE then
        return
    end

    UpdateTrackedXP()

    if pendingKillCount > 0 and lastKillEventAt > 0 and isInsideTrackedInstance then
        local elapsedSinceKill = GetTime() - lastKillEventAt
        if elapsedSinceKill <= KILL_XP_MATCH_WINDOW then
            mobsKilled = mobsKilled + pendingKillCount
            pendingKillCount = 0
            lastKillEventAt = 0
        elseif elapsedSinceKill > (KILL_XP_MATCH_WINDOW * 2) then
            pendingKillCount = 0
            lastKillEventAt = 0
        end
    end

    PersistActiveRun(false)
end

-- Load current settings from split SavedVariables
function runTracker.LoadSettingsFromSavedData()
    instanceTrackingEnabled = utils.IsInstanceTrackingEnabled()
    partyMessageEnabled = utils.IsPartyMessageEnabled()
    debugMode = utils.IsDebugPrintingEnabled()
    debugLoggingEnabled = utils.IsDebugLoggingEnabled()
end

-- Install callbacks owned by the bootstrap/UI module
function runTracker.SetCallbacks(nextCallbacks)
    callbacks = nextCallbacks
end

-- Return current run state for Interface Options controls
function runTracker.GetRunControlState()
    local hasRun = HasTrackedRun()
    return {
        hasRun = hasRun,
        isPaused = state == STATE_PAUSED,
        instanceName = hasRun and instanceName or "",
        elapsedSeconds = hasRun and GetElapsedSeconds() or 0
    }
end

-- Toggle automatic tracking and abort active runs if disabled
function runTracker.SetInstanceTrackingEnabled(enabled)
    instanceTrackingEnabled = enabled and true or false
    utils.SetInstanceTrackingEnabled(instanceTrackingEnabled)

    if not instanceTrackingEnabled then
        if HasTrackedRun() then
            AbortCurrentRun("disabled")
        else
            ResetInstanceTrackingState()
        end
        ClearIgnoredInProgressState()
    end
end

-- Return whether automatic instance tracking is enabled
function runTracker.IsInstanceTrackingEnabled()
    return instanceTrackingEnabled
end

-- Toggle party completion messages
function runTracker.SetPartyMessageEnabled(enabled)
    partyMessageEnabled = enabled and true or false
    utils.SetPartyMessageEnabled(partyMessageEnabled)
end

-- Set the default table character scope
function runTracker.SetStatsCharacterFilterMode(mode)
    utils.SetStatsCharacterFilterMode(mode)
    RefreshStatsTableIfOpen()
end

-- Set the table level-range filter
function runTracker.SetStatsLevelRange(levelRange)
    utils.SetStatsLevelRange(levelRange)
    RefreshStatsTableIfOpen()
end

-- Set the run statistics table scale percentage
function runTracker.SetStatsTableScale(scalePercent)
    utils.SetStatsTableScale(scalePercent)
    RefreshStatsTableIfOpen()
end

-- Toggle boss/combat debug printing
function runTracker.SetDebugPrintingEnabled(enabled)
    debugMode = enabled and true or false
    utils.SetDebugPrintingEnabled(debugMode)
end

-- Toggle persisted death-log capture
function runTracker.SetDebugLoggingEnabled(enabled)
    debugLoggingEnabled = enabled and true or false
    utils.SetDebugLoggingEnabled(debugLoggingEnabled)
end

-- Print user-facing status for active or paused runs
function runTracker.PrintStatus()
    if not HasTrackedRun() then
        print(common.Message("WIT", "No active instance run was detected."))
        return
    end

    local displayState = state == STATE_PAUSED and "paused" or "active"
    print(string_format("%s[WIT] %sState: %s%s%s. Instance: %s%s%s. Time passed: %s%s%s.|r",
        COLOR.ORANGE,
        COLOR.YELLOW,
        COLOR.ORANGE, displayState, COLOR.YELLOW,
        COLOR.ORANGE, instanceName, COLOR.YELLOW,
        COLOR.ORANGE, format.TableTime(GetElapsedSeconds()), COLOR.YELLOW))
end

-- Update the saved level of the current character
local function UpdateCurrentCharacterLevel()
    local character = UnitName("player")
    if character and utils.UpdateCharacterLevel(character, safe.UnitLevel("player")) > 0 then
        RefreshStatsTableIfOpen()
    end
end

-- Start tracking manually from the current party instance
function runTracker.StartManual()
    if not instanceTrackingEnabled then
        print(common.Message("WIT", "Instance tracking is disabled. Run /wit on first."))
        return
    end

    if HasTrackedRun() then
        print(common.Message("WIT", "Existing instance run was detected, no action was done."))
        return
    end

    if state == STATE_IGNORED_IN_PROGRESS then
        print(common.Message("WIT", "This instance was marked as in progress. This run will not count towards statistics."))
        return
    end

    local resolvedInstanceName, isPartyInstance, hasValidStatus = ResolveCurrentPartyInstanceName()
    if not hasValidStatus then
        print(common.ErrorMessage("WIT", "check instance status"))
        return
    end

    if not isPartyInstance then
        print(common.Message("WIT", "No party instance was detected."))
        return
    end

    StartInstanceTracking(resolvedInstanceName, "manual")
end

-- End current run, optionally saving it to persistent stats
function runTracker.EndManual(saveRun)
    if not HasTrackedRun() then
        print(common.Message("WIT", "No active instance tracking was detected."))
        return
    end

    ProcessInstanceCompletion(saveRun == true, false)
end

-- Reset current run and start fresh for the same/current instance
function runTracker.ResetManual()
    if not HasTrackedRun() then
        print(common.Message("WIT", "No active instance tracking was detected."))
        return
    end

    local resolvedInstanceName = instanceName
    local currentInstanceName, isPartyInstance = ResolveCurrentPartyInstanceName()
    if isPartyInstance and type(currentInstanceName) == "string" and currentInstanceName ~= "" then
        resolvedInstanceName = currentInstanceName
    end

    ResetInstanceTrackingState()
    StartInstanceTracking(resolvedInstanceName, "manual")
end

-- Pause current run and freeze all tracked counters
function runTracker.PauseManual()
    if state == STATE_PAUSED then
        print(common.Message("WIT", "The instance run is already paused. Use the Interface Options run controls to continue tracking."))
        return
    end

    if state ~= STATE_ACTIVE then
        print(common.Message("WIT", "No active instance tracking was detected."))
        return
    end

    UpdateTrackedXP()
    state = STATE_PAUSED
    pauseStartedAt = time()
    pendingKillCount = 0
    lastKillEventAt = 0
    PersistActiveRun(false)
    print(InstanceActionMessage("Paused tracking of ", instanceName, "."))
end

-- Resume a paused run without counting XP earned while paused
function runTracker.ContinueManual()
    if state ~= STATE_PAUSED then
        print(common.Message("WIT", "No paused tracking to continue with was detected."))
        return
    end

    if pauseStartedAt > 0 then
        pausedDuration = pausedDuration + (time() - pauseStartedAt)
    end
    pauseStartedAt = 0
    state = STATE_ACTIVE
    CaptureXPCheckpoint()
    PersistActiveRun(false)
    print(InstanceActionMessage("Continued tracking of ", instanceName, "."))
end

-- Complete delayed automatic starts after reliable in-progress signals had a chance to arrive
function runTracker.HandleUpdate()
    if HasPendingStart() and (GetTime() - pendingStartAt) >= AUTO_START_DELAY then
        local scheduledInstanceName = pendingStartInstanceName
        local scheduledStartTime = pendingStartWallTime
        ClearPendingStart()

        if state == STATE_INACTIVE and instanceTrackingEnabled then
            local resolvedInstanceName, isPartyInstance, hasValidStatus = ResolveCurrentPartyInstanceName()
            if not hasValidStatus then
                print(common.ErrorMessage("WIT", "check instance status"))
            elseif isPartyInstance and instanceNames.AreEquivalent(scheduledInstanceName, resolvedInstanceName) then
                if IsPendingInProgress() then
                    MarkIgnoredInProgress(resolvedInstanceName)
                else
                    StartInstanceTracking(resolvedInstanceName, "auto", scheduledStartTime)
                end
            end
        end
    end

    if HasPendingCompletion() and (GetTime() - pendingCompletionAt) >= COMPLETION_XP_SETTLE_DELAY then
        local saveRun = pendingCompletionSaveRun
        local sendPartySummary = pendingCompletionSendPartySummary
        ClearPendingCompletion()
        ProcessInstanceCompletion(saveRun, sendPartySummary)
    end

    RefreshScheduledUpdateEnabled()
end

-- Route supported game events into the run tracker
function runTracker.HandleEvent(event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        HandleCombatLogEvent(...)
    elseif event == "LFG_COMPLETION_REWARD" then
        HandleLFGCompletionReward()
    elseif event == "PLAYER_XP_UPDATE" then
        HandleXPUpdate()
    elseif event == "PLAYER_LEVEL_UP" then
        HandleXPUpdate()
        UpdateCurrentCharacterLevel()
    elseif event == "PLAYER_DEAD" then
        if HasTrackedRun() and instanceTrackingEnabled then
            isCorpseRunning = true
        end
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        if HasTrackedRun() then
            isCorpseRunning = false
            CaptureXPCheckpoint()
            PersistActiveRun(false)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
        if event == "PLAYER_ENTERING_WORLD" then
            TryRestoreActiveRun()
        end
        RefreshInstanceTrackingContext(event)
        if event == "PLAYER_ENTERING_WORLD" then
            UpdateCurrentCharacterLevel()
        end
    elseif event == "PLAYER_LOGOUT" then
        PersistActiveRun(true)
    elseif event == "PARTY_MEMBERS_CHANGED" then
        HandleGroupChanged()
    elseif event == "UNIT_AURA" then
        local unit = ...
        if unit == "player" and HasTrackedRun() and runHadGroup and not HasActiveInstanceGroup() then
            AbortCurrentRun(GetRecentGroupLossReason())
        end
    elseif event == "CHAT_MSG_SYSTEM" then
        HandleSystemMessage(...)
    elseif event == "LFG_PROPOSAL_SHOW" or event == "LFG_PROPOSAL_UPDATE" then
        CaptureLFGProposalProgress()
    elseif event == "LFG_PROPOSAL_FAILED" then
        -- Somebody declined or did not answer
        ClearPendingInProgress()
        ClearRecentLFGInstanceName()
    end
end

addon.runTracker = runTracker

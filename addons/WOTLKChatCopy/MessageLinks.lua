-- Turns chat messages into copy links and links back into plain text. No game API: tested in tests/chatcopy_test.lua.
local _, addon = ...

local gsub = string.gsub
local strfind = string.find
local strmatch = string.match
local strsub = string.sub
local table_concat = table.concat

local LINK_TYPE = "wcc"
-- Messages kept for each chat window, so a busy one does not push out those of a quiet one.
-- A window itself remembers 128 lines unless another AddOn raises that
local MAX_MESSAGES = 1000

local messageLinks = { LINK_TYPE = LINK_TYPE }
addon.messageLinks = messageLinks

-- [ID] = message
local messages = {}
local lastId = 0
-- [window] = { its last IDs, last = index of the newest }, overwritten in a circle
local windowIds = {}

-- Remember a message of a window and return the ID its copy link carries
local function Remember(message, window)
    lastId = lastId + 1
    messages[lastId] = message

    local ids = windowIds[window]
    if not ids then
        ids = { last = 0 }
        windowIds[window] = ids
    end
    ids.last = ids.last % MAX_MESSAGES + 1
    if ids[ids.last] then
        messages[ids[ids.last]] = nil
    end
    ids[ids.last] = lastId

    return lastId
end

-- The end of the escape sequence that starts at this position, nil for plain text.
-- Plain text also covers "||" (an escaped pipe) and "|4second:seconds;" (a plural).
local function FindEscapeEnd(message, position)
    local kind = strsub(message, position + 1, position + 1)
    if kind == "H" then
        local _, linkEnd = strfind(message, "^|H.-|h.-|h", position)
        return linkEnd
    elseif kind == "T" then
        local _, textureEnd = strfind(message, "^|T.-|t", position)
        return textureEnd
    elseif kind == "K" then
        local _, nameEnd = strfind(message, "^|K.-|k.-|k", position)
        return nameEnd
    elseif kind == "c" or kind == "C" then
        return position + 9
    elseif kind == "r" or kind == "R" or kind == "n" then
        return position + 1
    end
    return nil
end

-- Make every plain part of a message clickable; links of players, items and quests stay as they are
local function LinkPlainText(message, id)
    local parts = {}
    local plainStart = 1
    local position = 1

    local function AddPlainText(plainEnd)
        local text = strsub(message, plainStart, plainEnd)
        if strfind(text, "%S") then
            parts[#parts + 1] = "|H" .. LINK_TYPE .. ":" .. id .. "|h" .. text .. "|h"
        else
            parts[#parts + 1] = text
        end
    end

    while true do
        local pipe = strfind(message, "|", position, true)
        if not pipe then
            break
        end

        local escapeEnd = FindEscapeEnd(message, pipe)
        if escapeEnd then
            AddPlainText(pipe - 1)
            parts[#parts + 1] = strsub(message, pipe, escapeEnd)
            plainStart = escapeEnd + 1
            position = plainStart
        elseif pipe == #message then
            -- A single pipe at the end would swallow the end of the link
            AddPlainText(pipe - 1)
            parts[#parts + 1] = "|"
            plainStart = pipe + 1
            break
        else
            -- Skip the character after the pipe too, it can be the second pipe of "||"
            position = pipe + 2
        end
    end

    AddPlainText(#message)
    return table_concat(parts)
end

-- Return the message with its copy links: on the channel name when it has one, otherwise (linkText) on its text.
-- window: any value that stands for the chat window, its messages are kept together
function messageLinks.AddCopyLinks(message, linkText, window)
    if type(message) ~= "string" or message == "" then
        return message
    end

    -- A new whisper window gets its first messages from another window, with the links of that one
    if strfind(message, "|H" .. LINK_TYPE .. ":", 1, true) then
        message = gsub(message, "|H" .. LINK_TYPE .. ":%d+|h(.-)|h", "%1")
    end

    local before, channelName, after = strmatch(message, "^(.-)|Hchannel:[^|]+|h(.-)|h(.*)$")
    if before then
        return before .. "|H" .. LINK_TYPE .. ":" .. Remember(message, window) .. "|h" .. channelName .. "|h" .. after
    end

    if linkText then
        return LinkPlainText(message, Remember(message, window))
    end
    return message
end

-- "1 |4second:seconds;" -> "1 second"
local function ResolvePlural(number, singular, plural)
    return number .. " " .. (number == "1" and singular or plural)
end

-- Return the message as it reads in the chat, without colors, links and textures
function messageLinks.ToPlainText(message)
    -- Hide escaped pipes, so "||cff" is not taken for a color
    local text = gsub(message, "||", "\1")
    text = gsub(text, "(%d+) |4(.-):(.-);", ResolvePlural)
    text = gsub(text, "|T.-|t", "")
    text = gsub(text, "|H.-|h(.-)|h", "%1")
    text = gsub(text, "|K.-|k(.-)|k", "%1")
    text = gsub(text, "|[cC]%x%x%x%x%x%x%x%x", "")
    text = gsub(text, "|[rR]", "")
    text = gsub(text, "|n", "\n")
    text = gsub(text, "\1", "||")
    return text
end

-- Return the text of a clicked copy link; nil for any other link or a message that is no longer kept
function messageLinks.GetText(link)
    local id = strmatch(link, "^" .. LINK_TYPE .. ":(%d+)$")
    local message = id and messages[tonumber(id)]
    return message and messageLinks.ToPlainText(message) or nil
end

-- Whether a clicked link is one of ours
function messageLinks.IsCopyLink(link)
    return strfind(link, "^" .. LINK_TYPE .. ":") ~= nil
end

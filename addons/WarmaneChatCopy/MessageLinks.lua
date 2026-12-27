-- Turns chat messages into copy links and links back into plain text. No game API: tested in tests/chatcopy_test.lua.
local _, addon = ...

local gsub = string.gsub
local strfind = string.find
local strmatch = string.match
local strsub = string.sub
local table_concat = table.concat

local LINK_TYPE = "wcc"
-- Messages kept for copying; a chat window itself remembers 128 lines by default
local MAX_MESSAGES = 2000

local messageLinks = { LINK_TYPE = LINK_TYPE }
addon.messageLinks = messageLinks

local messages = {}
local lastId = 0

-- Remember a message and return the ID its copy link carries
local function Remember(message)
    lastId = lastId + 1
    messages[lastId] = message
    messages[lastId - MAX_MESSAGES] = nil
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
        else
            -- Skip the character after the pipe too, it can be the second pipe of "||"
            position = pipe + 2
        end
    end

    AddPlainText(#message)
    return table_concat(parts)
end

-- Return the message with its copy links: on the channel name when it has one, otherwise (linkText) on its text
function messageLinks.AddCopyLinks(message, linkText)
    if type(message) ~= "string" or message == "" then
        return message
    end

    local before, channelName, after = strmatch(message, "^(.-)|Hchannel:[^|]+|h(.-)|h(.*)$")
    if before then
        return before .. "|H" .. LINK_TYPE .. ":" .. Remember(message) .. "|h" .. channelName .. "|h" .. after
    end

    if linkText then
        return LinkPlainText(message, Remember(message))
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

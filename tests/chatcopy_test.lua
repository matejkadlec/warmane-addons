local tests = {}

local CHANNEL = "|Hchannel:channel:4|h[4. Global]|h |Hplayer:Dieter:12|h[Dieter]|h: WTS |cffa335ee|Hitem:49908:0|h[Primordial Saronite]|h|r x4"
local WHISPER = "|Hplayer:Dieter:12:WHISPER|h[Dieter]|h whispers: hello |cffa335ee|Hitem:49908:0|h[Saronite]|h|r there"

-- Print a message into the first chat window and return what it shows
local function Show(message)
    ChatFrame1:AddMessage(message, 1, 1, 1)
    return ChatFrame1.messages[#ChatFrame1.messages]
end

-- The first copy link in a shown message
local function FindLink(shown)
    return shown:match("|H(wcc:%d+)|h")
end

tests["a click on the channel name copies the whole message as plain text"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    local shown = Show(CHANNEL)
    expect(shown:match("^|Hwcc:%d+|h%[4%. Global%]|h |Hplayer:Dieter:12|h") ~= nil, true, "link on the channel name only")

    SetItemRef(FindLink(shown), "[4. Global]", "LeftButton", ChatFrame1)
    expect(WOTLKChatCopyEditBox:GetText(), "[4. Global] [Dieter]: WTS [Primordial Saronite] x4", "copied text")
end

tests["messages without a channel are copied by their text, links in them keep working"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    local shown = Show(WHISPER)
    expect(shown:find("|Hplayer:Dieter:12:WHISPER|h[Dieter]|h", 1, true) ~= nil, true, "player link")
    expect(shown:find("|Hitem:49908:0|h[Saronite]|h", 1, true) ~= nil, true, "item link")

    SetItemRef(FindLink(shown), "", "LeftButton", ChatFrame1)
    expect(WOTLKChatCopyEditBox:GetText(), "[Dieter] whispers: hello [Saronite] there", "copied text")
end

tests["system messages of AddOns are copyable too"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    SetItemRef(FindLink(Show("|cFFFF8000[GTFO] |cFFFFFF00v2.5.3 loaded.|r")), "", "LeftButton", ChatFrame1)
    expect(WOTLKChatCopyEditBox:GetText(), "[GTFO] v2.5.3 loaded.", "copied text")
end

tests["copies are listed below each other"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    SetItemRef(FindLink(Show("first")), "", "LeftButton", ChatFrame1)
    SetItemRef(FindLink(Show("second")), "", "LeftButton", ChatFrame1)
    expect(WOTLKChatCopyEditBox:GetText(), "first\nsecond", "copied text")
end

tests["plurals, escaped pipes and textures read like in the chat"] = function(wow, expect)
    local toPlainText = wow.Load("WOTLKChatCopy").messageLinks.ToPlainText
    expect(toPlainText("1 |4second:seconds; left"), "1 second left", "singular")
    expect(toPlainText("5 |4second:seconds; left"), "5 seconds left", "plural")
    expect(toPlainText("a||cffffffffb"), "a||cffffffffb", "escaped pipe")
    expect(toPlainText("|TInterface\\Icon:0|t gold"), " gold", "texture")
end

tests["a busy window does not push out the messages of a quiet one"] = function(wow, expect)
    CHAT_FRAMES[3] = "ChatFrame3"
    CreateFrame("ScrollingMessageFrame", "ChatFrame3").messages = {}
    wow.Load("WOTLKChatCopy")
    local link = FindLink(Show("|Hchannel:GUILD|h[Guild]|h [Bob]: invite code is 1234"))
    for index = 1, 3000 do
        ChatFrame3:AddMessage("|Hchannel:channel:4|h[4. Global]|h spam " .. index)
    end
    SetItemRef(link, "", "LeftButton", ChatFrame1)
    expect(WOTLKChatCopyEditBox:GetText(), "[Guild] [Bob]: invite code is 1234", "copied text")
end

tests["a message moved into a whisper window gets links of its own"] = function(wow, expect)
    CHAT_FRAMES[3] = "ChatFrame3"
    CreateFrame("ScrollingMessageFrame", "ChatFrame3").messages = {}
    wow.Load("WOTLKChatCopy")
    local shown = Show(WHISPER)
    ChatFrame3:AddMessage(shown)
    local moved = ChatFrame3.messages[1]
    expect(FindLink(moved) ~= FindLink(shown), true, "new link")
    SetItemRef(FindLink(moved), "", "LeftButton", ChatFrame3)
    expect(WOTLKChatCopyEditBox:GetText(), "[Dieter] whispers: hello [Saronite] there", "copied text")
end

tests["a single pipe at the end stays outside of the link"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    expect(Show("trail |"):match("^|Hwcc:%d+|htrail |h|$") ~= nil, true, "shown message")
end

tests["other links go on to the game"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    SetItemRef("item:49908:0", "", "LeftButton", ChatFrame1)
    expect(wow.gameLink, "item:49908:0", "link")
end

tests["the text option and /wcc off leave the messages as they are"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    WCCInterfaceOptionsPanel:Show()
    WCCInterfaceOptionsLinkText:Click()
    expect(Show(WHISPER), WHISPER, "whisper without the text option")
    expect(FindLink(Show(CHANNEL)) ~= nil, true, "channel link without the text option")
    wow.Slash("WCC", "off")
    expect(Show(CHANNEL), CHANNEL, "channel message while disabled")
end

tests["the combat log is not touched"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    ChatFrame2:AddMessage("Your Arcane Shot hits")
    expect(ChatFrame2.messages[1], "Your Arcane Shot hits", "combat log line")
end

tests["no generic global names"] = function(wow, expect)
    wow.Load("WOTLKChatCopy")
    for _, name in ipairs({ "copyFrame", "closeButton", "clearButton", "scrollFrame", "messageText", "Initialize", "HandleMessage" }) do
        expect(_G[name], nil, name)
    end
end

return tests

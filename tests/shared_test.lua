-- shared/Shared.lua, tested through the smallest AddOn that uses it
local tests = {}

tests["bare command and help list the subcommands"] = function(wow, expect)
    wow.Load("WarmaneNotAway")
    wow.Slash("WNA", "")
    expect(wow.CountPrinted("/wna on"), 1, "help lines")
    wow.Slash("WNA", "  HELP ")
    expect(wow.CountPrinted("/wna on"), 2, "help lines")
end

tests["wrong subcommands and arguments are errors"] = function(wow, expect)
    wow.Load("WarmaneNotAway")
    wow.Slash("WNA", "abc")
    expect(wow.CountPrinted("Failed to find subcommand 'abc'"), 1, "unknown subcommand")
    wow.Slash("WNA", "on now")
    expect(wow.CountPrinted("Wrong number of arguments for 'on'"), 1, "too many arguments")
end

tests["on and off report the change only once"] = function(wow, expect)
    wow.Load("WarmaneNotAway")
    wow.Slash("WNA", "on")
    expect(wow.CountPrinted("WarmaneNotAway is already enabled."), 1, "already enabled")
    wow.Slash("WNA", "off")
    expect(wow.CountPrinted("WarmaneNotAway disabled."), 1, "disabled")
end

tests["every AddOn shares one parent category and the Instance Tracker is its default"] = function(wow, expect)
    for _, name in ipairs({
        "WarmaneChatCopy", "WarmaneHealerMana", "WarmaneHealerProtection", "WarmaneInstanceTracker", "WarmaneNotAway",
        "WarmaneTrackingAid", "WarmaneWGReminder"
    }) do
        wow.Load(name)
    end
    local parents, children = 0, 0
    for _, panel in ipairs(wow.categories) do
        if panel.parent == "Warmane AddOns" then children = children + 1 else parents = parents + 1 end
    end
    expect(parents, 1, "parent categories")
    expect(children, 7, "child panels")

    WarmaneAddOnsInterfaceOptionsPanel:Show()
    expect(wow.openedPanel.name, "Instance Tracker", "default panel")
end

tests["a command updates the open settings"] = function(wow, expect)
    wow.Load("WarmaneNotAway")
    WNAInterfaceOptionsPanel:Show()
    expect(WNAInterfaceOptionsEnabled:GetChecked(), 1, "checked")
    wow.Slash("WNA", "off")
    expect(WNAInterfaceOptionsEnabled:GetChecked(), nil, "checked after /wna off")
end

return tests

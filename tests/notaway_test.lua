local tests = {}

tests["the game's option is on while the AddOn is enabled"] = function(wow, expect)
    wow.Load("WOTLKNotAway")
    expect(wow.cvars.autoClearAFK, "1", "autoClearAFK")
end

tests["turning it off restores what the player had"] = function(wow, expect)
    wow.Load("WOTLKNotAway")
    wow.Slash("WNA", "off")
    expect(wow.cvars.autoClearAFK, "0", "autoClearAFK of a player who had it off")

    wow.Reset()
    WOTLKNotAwaySettings = nil
    wow.cvars.autoClearAFK = "1"
    wow.Load("WOTLKNotAway")
    wow.Slash("WNA", "off")
    expect(wow.cvars.autoClearAFK, "1", "autoClearAFK of a player who had it on")
end

tests["a disabled AddOn leaves the option alone"] = function(wow, expect)
    WOTLKNotAwaySettings = { enabled = false }
    wow.Load("WOTLKNotAway")
    expect(wow.cvars.autoClearAFK, "0", "autoClearAFK")
end

return tests

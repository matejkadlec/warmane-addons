local tests = {}

local function LoadHunter(wow)
    wow.units.player.class = "HUNTER"
    wow.tracking = { "Find Fish", "Track Beasts", "Track Undead" }
    wow.activeTracking = 1
    wow.Load("WarmaneTrackingAid")
end

local function Target(wow, creatureType, reaction)
    wow.units.target = { name = "Target", creatureType = creatureType, reaction = reaction or 2 }
    wow.Fire("PLAYER_TARGET_CHANGED")
end

tests["a hostile or neutral target switches the tracking"] = function(wow, expect)
    LoadHunter(wow)
    Target(wow, "Undead")
    expect(wow.activeTracking, 3, "tracking")
    expect(wow.CountPrinted("Switched to: Track Undead"), 1, "message")
end

tests["friendly targets and unknown types change nothing"] = function(wow, expect)
    LoadHunter(wow)
    Target(wow, "Beast", 5)
    Target(wow, "Mechanical")
    expect(wow.activeTracking, 1, "tracking")
end

tests["a tracking the Hunter has not learned is not reported"] = function(wow, expect)
    LoadHunter(wow)
    Target(wow, "Giant")
    expect(wow.activeTracking, 1, "tracking")
    expect(wow.CountPrinted("Switched"), 0, "message")
    Target(wow, "Beast")
    expect(wow.activeTracking, 2, "the next target is not blocked")
end

tests["the global cooldown is respected"] = function(wow, expect)
    LoadHunter(wow)
    Target(wow, "Undead")
    wow.time = wow.time + 0.5
    Target(wow, "Beast")
    expect(wow.activeTracking, 3, "tracking after the own change")
    expect(wow.CountPrinted("You need to wait 1.0 seconds"), 1, "message")

    wow.time = wow.time + 10
    wow.spellCooldown = { wow.time - 1, 1.5 }
    Target(wow, "Beast")
    expect(wow.activeTracking, 3, "tracking right after another spell")
    expect(wow.CountPrinted("You need to wait 0.5 seconds"), 1, "message of the other spell")
end

tests["changing the tracking by hand starts the wait but prints nothing"] = function(wow, expect)
    LoadHunter(wow)
    wow.time = wow.time + 10
    SetTracking(2)
    expect(wow.CountPrinted("Switched"), 0, "message")
    Target(wow, "Undead")
    expect(wow.activeTracking, 2, "tracking")
end

tests["other classes and /wta off do nothing"] = function(wow, expect)
    wow.tracking = { "Track Undead" }
    wow.Load("WarmaneTrackingAid")
    expect(#wow.printed, 0, "no message on other classes")
    Target(wow, "Undead")
    expect(wow.activeTracking, nil, "tracking of a priest")

    wow.Reset()
    LoadHunter(wow)
    wow.Slash("WTA", "off")
    Target(wow, "Undead")
    expect(wow.activeTracking, 1, "tracking while disabled")
end

return tests

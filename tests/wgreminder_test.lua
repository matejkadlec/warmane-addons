local tests = {}

-- Let time pass with the battle countdown running
local function Wait(wow, seconds)
    for _ = 1, seconds / 5 do
        wow.wintergrasp = wow.wintergrasp and wow.wintergrasp - 5
        if wow.wintergrasp and wow.wintergrasp <= 0 then
            wow.wintergrasp = nil
        end
        wow.Wait(5)
    end
end

tests["reminders at 30, 15 and 5 minutes, start and end"] = function(wow, expect)
    wow.wintergrasp = 31 * 60
    wow.Load("WarmaneWGReminder")
    expect(wow.CountPrinted("starts in"), 0, "nothing at login")
    Wait(wow, 2 * 60)
    expect(wow.CountPrinted("starts in 30 minutes"), 1, "30 minutes")
    Wait(wow, 26 * 60)
    expect(wow.CountPrinted("starts in 15 minutes"), 1, "15 minutes")
    expect(wow.CountPrinted("starts in 5 minutes"), 1, "5 minutes")
    expect(wow.CountPrinted("starts in"), 3, "all reminders")
    Wait(wow, 4 * 60)
    expect(wow.CountPrinted("has started!"), 1, "start")
    wow.wintergrasp = 2 * 3600
    Wait(wow, 10)
    expect(wow.CountPrinted("has ended"), 1, "end")
end

tests["a login shortly before the battle shows the exact time once"] = function(wow, expect)
    wow.wintergrasp = 4 * 60 + 30
    wow.Load("WarmaneWGReminder")
    expect(wow.CountPrinted("starts in 4 minutes 30 seconds"), 1, "login notice")
    -- Loading screens
    for _ = 1, 3 do
        wow.Fire("PLAYER_LEAVING_WORLD")
        wow.Fire("PLAYER_ENTERING_WORLD")
        Wait(wow, 10)
    end
    expect(wow.CountPrinted("starts in"), 1, "no repetition after loading screens")
end

tests["a missing timer far from the battle is not its start"] = function(wow, expect)
    wow.wintergrasp = 3600
    wow.Load("WarmaneWGReminder")
    wow.wintergrasp = nil
    wow.Wait(10)
    expect(wow.CountPrinted("has started!"), 0, "start")
end

tests["only level 80, also when it is reached later"] = function(wow, expect)
    wow.units.player.level = 79
    wow.wintergrasp = 10 * 60
    wow.Load("WarmaneWGReminder")
    expect(#wow.printed, 0, "level 79")
    wow.Fire("PLAYER_LEVEL_UP", 80)
    expect(wow.CountPrinted("starts in 10 minutes"), 1, "level 80")
end

tests["/wwr prints the next battle"] = function(wow, expect)
    wow.Load("WarmaneWGReminder")
    wow.wintergrasp = 3660
    wow.Slash("WWR", "")
    expect(wow.CountPrinted("Next battle for Wintergrasp starts in 1 hour 1 minute"), 1, "time")
    wow.wintergrasp = nil
    wow.Slash("WWR", "")
    expect(wow.CountPrinted("active right now"), 1, "during a battle")
end

return tests

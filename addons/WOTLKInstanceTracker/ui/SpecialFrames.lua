local _, addon = ...

local tinsert = table.insert
local tremove = table.remove

local frameNames = addon.vars.FRAME_NAMES

-- Close with Esc only the topmost window: the export dialog before the stats table
addon.uiSpecialFrames = {
    UpdateEscOrder = function(statsShown, exportShown)
        -- Backwards and with tremove: a hole in the list would hide the frames of other AddOns behind it
        for index = #UISpecialFrames, 1, -1 do
            if UISpecialFrames[index] == frameNames.stats or UISpecialFrames[index] == frameNames.export then
                tremove(UISpecialFrames, index)
            end
        end

        if exportShown then
            tinsert(UISpecialFrames, frameNames.export)
        elseif statsShown then
            tinsert(UISpecialFrames, frameNames.stats)
        end
    end
}

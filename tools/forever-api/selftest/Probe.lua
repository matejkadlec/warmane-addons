-- Valid Forever code: must produce no warnings.
local f = CreateFrame("Frame")
f:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:SetScript("OnEvent", function(_, event, ...)
	if event ~= "TRADE_SKILL_LIST_UPDATE" then return end
	for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs()) do
		local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
		local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
		if info and schematic and info.relativeDifficulty == Enum.TradeskillRelativeDifficulty.Optimal then
			print(info.name, #schematic.reagentSlotSchematics, ...)
		end
	end
	for bag = Enum.BagIndex.Backpack, NUM_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local item = C_Container.GetContainerItemInfo(bag, slot)
			if item then print(C_Item.GetItemInfo(item.itemID), ITEM_QUALITY_COLORS[item.quality]) end
		end
	end
end)
hooksecurefunc("ContainerFrame_GenerateFrame", function() end)
SLASH_LINTPROBE1 = "/lintprobe" -- luacheck: ignore 111
SlashCmdList.LINTPROBE = function() print(_G.UNKNOWN) end

-- Deliberate mistakes: each must be reported.
local _ = GetTradeSkillInfo(1)                              -- expect luacheck: 3.3.5-only global
local _ = C_TradeSkillUI.GetRecipeReagents(1)               -- expect luacheck: no such C_ function
local _ = Enum.BagIndex.Bank                                -- expect luacheck: enum value gone
f:RegisterEvent("TRADE_SKILL_UPDATE")                       -- expect names: 3.3.5 event
hooksecurefunc("ContainerFrame_Update", print)              -- expect names: removed FrameXML func
local _ = C_Container.GetContainerNumSlots("backpack", 1)   -- expect LuaLS: wrong type + extra arg
local _ = C_TradeSkillUI.GetRecipeInfo()                    -- expect LuaLS: missing argument

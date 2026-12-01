--[[
ObsoleteMats -- Bagnon support.

Bagnon replaces the default bags outright, so the ContainerFrame hooks in
Bags.lua never fire for it. Every slot it draws comes from one ItemSlot class
and refreshes through ItemSlot:Update, which makes that the single place worth
hooking.
--]]

-- Weak keys: Bagnon pools and recycles its slots, and a marked slot should
-- never be what keeps a freed one alive.
local Slots = setmetatable({}, {__mode = 'k'})

local function MarkSlot(slot)
	Slots[slot] = true
	ObsoleteMats:MarkButton(slot, ObsoleteMats:ItemIDFromLink(slot:GetItem()))
end

local function Hook()
	local ItemSlot = Bagnon and Bagnon.ItemSlot
	if not ItemSlot or ItemSlot.obsoleteMatsHooked then
		return
	end

	ItemSlot.obsoleteMatsHooked = true

	local Update = ItemSlot.Update
	function ItemSlot:Update()
		Update(self)
		MarkSlot(self)
	end

	-- Toggling the marking has to reach Bagnon's slots, not just Blizzard's.
	ObsoleteMats:RegisterBagUpdater(function()
		for slot in pairs(Slots) do
			MarkSlot(slot)
		end
	end)
end


--[[ Load ]]--

-- OptionalDeps should have brought Bagnon in first, but load order is not
-- worth trusting when the fallback costs one event.
if Bagnon and Bagnon.ItemSlot then
	Hook()
else
	local loader = CreateFrame('Frame')
	loader:RegisterEvent('ADDON_LOADED')
	loader:SetScript('OnEvent', function()
		if Bagnon and Bagnon.ItemSlot then
			Hook()
			loader:UnregisterEvent('ADDON_LOADED')
		end
	end)
end

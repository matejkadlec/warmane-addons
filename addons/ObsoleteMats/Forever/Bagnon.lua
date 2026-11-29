--[[
ObsoleteMats -- Bagnon support (WoW Forever).

Bagnon replaces the default bags outright, so the container hooks in Bags.lua
never fire for it. Current Bagnon draws through BagBrother, its shared engine,
and every slot comes from BagBrother's Item class. The old Bagnon.ItemSlot is
gone. Item:UpdateBorder is the last thing each refresh does to a slot, so that
is the single place worth hooking, and the slot's own info record already holds
the item ID, for offline characters too.
--]]

-- Weak keys: Bagnon pools and recycles its slots, and a marked slot should
-- never be what keeps a freed one alive.
local Slots = setmetatable({}, {__mode = 'k'})
local Hooked

local function MarkSlot(slot)
	Slots[slot] = true
	ObsoleteMats:MarkButton(slot, slot.info and slot.info.itemID)
end

local function Hook()
	local Item = BagBrother and BagBrother.Item
	if Hooked or not Item then
		return
	end

	Hooked = true
	hooksecurefunc(Item, 'UpdateBorder', MarkSlot)

	-- Subclasses usually reach UpdateBorder through Item, and so through the hook
	-- above. A subclass that carries its own copy needs its own hook. Marking is
	-- idempotent, so being reached twice would only cost time.
	local ContainerItem = BagBrother.ContainerItem
	if ContainerItem and rawget(ContainerItem, 'UpdateBorder') then
		hooksecurefunc(ContainerItem, 'UpdateBorder', MarkSlot)
	end

	-- Toggling the marking has to reach Bagnon's slots, not just Blizzard's.
	ObsoleteMats:RegisterBagUpdater(function()
		for slot in pairs(Slots) do
			MarkSlot(slot)
		end
	end)
end


--[[ Load ]]--

-- OptionalDeps should have brought BagBrother in first, but load order is not
-- worth trusting when the fallback costs one event.
if BagBrother and BagBrother.Item then
	Hook()
else
	local loader = CreateFrame('Frame')
	loader:RegisterEvent('ADDON_LOADED')
	loader:SetScript('OnEvent', function()
		if BagBrother and BagBrother.Item then
			Hook()
			loader:UnregisterEvent('ADDON_LOADED')
		end
	end)
end

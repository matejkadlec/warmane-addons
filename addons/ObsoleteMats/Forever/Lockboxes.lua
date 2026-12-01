--[[
ObsoleteMats -- lockpicking leftovers.

Practice Lock is a pure training item: it holds nothing and exists only to be
picked. The junkboxes and world lockboxes are what levelling Lockpicking
actually leaves behind, and unlike a practice lock they still hold loot, so
they are flagged with a warning rather than quietly retired.

The named lockboxes handed out by quests are left out on purpose, and anything
the client reports as a quest item is skipped besides.
--]]

-- Compared by class ID, which holds in every locale and needs no item cache.
local QUEST = Enum.ItemClass.Questitem

-- [itemID] = does it still hold loot
local LOCK_ITEMS = {
	[6712] = false, -- Practice Lock

	-- Junkboxes, pickpocketed off humanoids while levelling.
	[16882] = true, -- Battered Junkbox
	[16883] = true, -- Worn Junkbox
	[16884] = true, -- Sturdy Junkbox
	[16885] = true, -- Heavy Junkbox
	[29569] = true, -- Strong Junkbox
	[43575] = true, -- Reinforced Junkbox

	-- World lockboxes.
	[4632]  = true, -- Ornate Bronze Lockbox
	[4633]  = true, -- Heavy Bronze Lockbox
	[4634]  = true, -- Iron Lockbox
	[4636]  = true, -- Strong Iron Lockbox
	[4637]  = true, -- Steel Lockbox
	[4638]  = true, -- Reinforced Steel Lockbox
	[5758]  = true, -- Mithril Lockbox
	[5759]  = true, -- Thorium Lockbox
	[5760]  = true, -- Eternium Lockbox
	[31952] = true, -- Khorium Lockbox
	[43622] = true, -- Froststeel Lockbox
	[43624] = true, -- Titanium Lockbox
	[45986] = true, -- Tiny Titanium Lockbox

	-- Locked chests and the like.
	[6354]  = true, -- Small Locked Chest
	[6355]  = true, -- Sturdy Locked Chest
	[13875] = true, -- Ironbound Locked Chest
	[13918] = true, -- Reinforced Locked Chest
	[9276]  = true, -- Pirate's Footlocker
}

function ObsoleteMats:IsLockLeftover(itemID)
	if LOCK_ITEMS[itemID] == nil then
		return
	end

	-- A quest may hand out something that looks just like one of these.
	if select(6, C_Item.GetItemInfoInstant(itemID)) == QUEST then
		return
	end

	return true
end

function ObsoleteMats:LockHoldsLoot(itemID)
	return LOCK_ITEMS[itemID] == true
end

function ObsoleteMats:DescribeLock(itemID)
	if self:LockHoldsLoot(itemID) then
		return 'lockpicking leftover -- unopened'
	end

	return 'lockpicking practice item'
end

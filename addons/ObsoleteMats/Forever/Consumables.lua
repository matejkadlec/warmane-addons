--[[
ObsoleteMats -- consumables your character has outgrown.

Levelling cooking hands you food far faster than you can eat it, and a stack of
Tough Jerky is still Tough Jerky at 80. Unlike a reagent this is not a
profession question at all: food stops being worth its bag slot when the
character outgrows it, no matter who cooked it or how grey the recipe went.

Ale, wine and spirits are the same class of item to the client -- Rumsey Rum
reports as Food & Drink just as jerky does -- so outgrown drink falls out of
the same rule rather than needing a list of its own.
--]]

-- Food is tiered a little above the level it is meant for, so leaving a margin
-- keeps the current tier while retiring everything behind it.
local OUTGROWN_BY = 10

-- The 3.3.5a build matched the English type names. Here the class and subclass
-- IDs are compared instead: they hold in every locale, and GetItemInfoInstant
-- answers them without waiting on the item cache.
local CONSUMABLE = Enum.ItemClass.Consumable
local SUBCLASS = Enum.ItemConsumableSubclass
local FOOD_AND_DRINK = SUBCLASS.Fooddrink

--[[
Things you drink, and never build with.

Twenty-five of them are reagents as well: Runic Healing Potion, Flask of the
Titans, Scroll of Strength V and the rest of that family all feed some recipe
or other. Judged as reagents they are damning -- at Alchemy 450 every recipe
eating them is grey, so a raid's worth of potions reads as finished with and
goes to the vendor.

The reagent rule is simply the wrong question for them. You keep a Runic
Healing Potion for the fight, not for the recipe, and no skill you reach ever
changes that. So they are never judged at all, whatever wants them.

Food is not in here on purpose. It really does get outgrown, which is what
IsOutgrownFood is for, and it goes by character level rather than by any
recipe.
--]]
local DRUNK_NOT_SPENT = {
	[SUBCLASS.Potion] = true,
	[SUBCLASS.Elixir] = true,
	[SUBCLASS.Flasksphials] = true,
	[SUBCLASS.Scroll] = true,
}

local function Class(itemID)
	local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)

	return classID, subclassID
end

function ObsoleteMats:IsBuffConsumable(itemID)
	local classID, subclassID = Class(itemID)

	return classID == CONSUMABLE and DRUNK_NOT_SPENT[subclassID] or false
end

function ObsoleteMats:IsOutgrownFood(itemID)
	local classID, subclassID = Class(itemID)

	if classID ~= CONSUMABLE or subclassID ~= FOOD_AND_DRINK then
		return
	end

	-- Quality and item level still need the full item record, which may not be
	-- cached yet. Until it is, nothing is said.
	local _, _, quality, itemLevel = C_Item.GetItemInfo(itemID)

	-- Anything above common is a buff food or a novelty someone chose to keep,
	-- not something levelling left behind.
	if not quality or quality > Enum.ItemQuality.Common then
		return
	end

	-- Some consumables carry no item level at all; say nothing rather than
	-- guess from a zero.
	if not itemLevel or itemLevel == 0 then
		return
	end

	return (itemLevel + OUTGROWN_BY) <= UnitLevel('player')
end

function ObsoleteMats:DescribeFood(itemID)
	local itemLevel = select(4, C_Item.GetItemInfo(itemID))

	return format('outgrown: level %d food, you are %d', itemLevel or 0, UnitLevel('player'))
end

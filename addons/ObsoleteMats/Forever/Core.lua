--[[
ObsoleteMats -- what your professions have finished with.

Levelling guides only describe one route through a profession, so a reagent
they drop at 205 may still feed a recipe that is yellow at 229. Rather than
guess from a route, this reads the trade skill window itself: the client
already knows every recipe you have learned and what colour it is right now,
which is the only answer that is true for your character on your server.

	ObsoleteMats:GetStatus(itemID)
		nil       still wanted, or nothing you know uses it
		'DONE'    finished with -- nothing is left to gain from it
		'ALMOST'  the last recipe is green and pays out only now and then

Whether the leftovers go to a merchant or the auction house is a fact about
the item rather than the profession, and IsVendorable answers it.

This is the WoW Forever (interface 16001) build. The reckoning is the same as
the 3.3.5a Core.lua one directory up; what changed is how the client is asked.
Forever runs the modern client, so recipes come from C_TradeSkillUI, bags from
C_Container and items from C_Item.
--]]

ObsoleteMats = {}

local DIFFICULTY = {trivial = 1, easy = 2, medium = 3, optimal = 4}
local COLOUR_NAME = {'grey', 'green', 'yellow', 'orange'}

-- The client reports a recipe's colour as an enum rather than the old
-- 'optimal'/'medium'/'easy'/'trivial' strings. Mapped onto the same ranks, since
-- saved readings and the recipe table both speak in them.
local RELATIVE = Enum.TradeskillRelativeDifficulty
local RANK_OF = {
	[RELATIVE.Optimal] = DIFFICULTY.optimal,
	[RELATIVE.Medium]  = DIFFICULTY.medium,
	[RELATIVE.Easy]    = DIFFICULTY.easy,
	[RELATIVE.Trivial] = DIFFICULTY.trivial,
}

-- A reagent has done its job once its best recipe fades to green. Green still
-- pays out the occasional point, but not often enough to be worth the bag slot.
local STILL_WANTED = DIFFICULTY.medium

--[[
Professions are identified by skill line ID, which is the same in every client
and every locale. The recipe table is filed under English window names, so each
crafting line maps onto its key there.

That mapping is also where the old Smelting kludge went. The 3.3.5a client had a
separate Smelting window whose name matched no skill line; on Forever the Mining
profession window lists the smelting recipes itself, under Mining's own skill
line, so 186 simply files under the table's Smelting entry.
--]]
local TABLE_KEY = {
	[171] = 'Alchemy',
	[164] = 'Blacksmithing',
	[185] = 'Cooking',
	[333] = 'Enchanting',
	[202] = 'Engineering',
	[129] = 'First Aid',
	[773] = 'Inscription',
	[755] = 'Jewelcrafting',
	[165] = 'Leatherworking',
	[186] = 'Smelting',
	[197] = 'Tailoring',
}

-- Professions with no recipe list: Herbalism, Skinning, Fishing, Archaeology.
-- There would be nothing to read, so they are never judged.
local NO_RECIPES = {[182] = true, [393] = true, [356] = true, [794] = true}

-- A crafting line this build does not know, such as one a later patch adds, is
-- still read from its window, filed under the name the client gives it.
local function ProfessionKey(skillLine, name)
	return TABLE_KEY[skillLine] or name
end


--[[ Optional modules ]]--

--[[
Consumables.lua and Lockboxes.lua each replace one of these as they load. They
are answered here too so a half-loaded addon says nothing rather than throwing,
because WoW reads an addon's file list only when the client starts: adding a
file to the .toc and reloading leaves the new file unread while Core.lua runs
on regardless.
--]]

function ObsoleteMats:IsOutgrownFood() end
function ObsoleteMats:IsBuffConsumable() end
function ObsoleteMats:IsLockLeftover() end
function ObsoleteMats:LockHoldsLoot() end
function ObsoleteMats:DescribeFood() end
function ObsoleteMats:DescribeLock() end

--[[
Refreshing marks is a seam rather than a stub: Blizzard's frames and Bagnon's
slots both mark, and for a while each file took its turn overwriting or
wrapping this one method, which held only as long as the .toc listed the files
in the right order. A list has no order to get wrong, and with nothing
registered it keeps the same promise the stubs above make to a half-loaded
addon: silence.
--]]

local BagUpdaters = {}

function ObsoleteMats:RegisterBagUpdater(updater)
	BagUpdaters[#BagUpdaters + 1] = updater
end

function ObsoleteMats:UpdateAllBags()
	for _, updater in ipairs(BagUpdaters) do
		updater()
	end
end

function ObsoleteMats:ItemIDFromLink(link)
	return link and tonumber(strmatch(link, 'item:(%d+)'))
end


--[[ Scanning ]]--

--[[
The 3.3.5a window could only be read through what it was showing, so a collapsed
group or a Have Materials tick hid recipes, and the scan had to unhide everything
and put it back. The modern client hands over every recipe ID of the open
profession as a flat list, with no headers and no filters applied, so none of
that is needed. Recipes not yet learned are in that list too, and are skipped
here: Recipes.lua already speaks for them.

Only your own window is worth reading. A linked or guild profession, or an NPC
crafting for you, shows someone else's recipes at someone else's skill.
--]]
local function ReadableWindow()
	local T = C_TradeSkillUI

	return T.IsTradeSkillReady() and not T.IsDataSourceChanging()
		and not T.IsTradeSkillLinked() and not T.IsTradeSkillGuild()
		and not T.IsNPCCrafting() and not T.IsRuneforging()
end

-- Only the basic reagents a recipe consumes. Optional and finishing slots are
-- extras the player chooses, and a currency slot holds no item at all. Several
-- items in one slot are alternatives, and each of them is wanted.
--
-- Alongside the flat list the reckoning reads, each slot is also kept whole, as
-- {quantity, itemID, alternative...}. Market.lua prices a craft from those: a slot
-- costs its quantity times its cheapest alternative.
local function Eats(recipeID)
	local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
	local reagents, parts = {}, {}

	for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
		if slot.reagentType == Enum.CraftingReagentType.Basic
			and slot.dataSlotType == Enum.TradeskillSlotDataType.Reagent then
			local part = {slot.quantityRequired or 1}

			for _, reagent in ipairs(slot.reagents) do
				if reagent.itemID then
					reagents[#reagents + 1] = reagent.itemID
					part[#part + 1] = reagent.itemID
				end
			end

			if #part > 1 then
				parts[#parts + 1] = part
			end
		end
	end

	return reagents, schematic and schematic.outputItemID, parts, schematic
end

function ObsoleteMats:Scan()
	if not ReadableWindow() then
		return
	end

	local info = C_TradeSkillUI.GetBaseProfessionInfo()
	local skillLine = info and info.professionID

	if not skillLine or skillLine == 0 or NO_RECIPES[skillLine] then
		return
	end

	local profession = ProfessionKey(skillLine, info.professionName)

	-- skillLevel is the base rank, without the bonus gear adds: the same
	-- number the skill list gives, for the reason GetCraftingProfessions explains.
	local rank, maxRank = info.skillLevel, info.maxSkillLevel

	-- What each recipe makes is recorded alongside what it eats, because a
	-- recipe's own colour says nothing about whether its reagents are still
	-- wanted: a tailor at 325 goes on making Bolt of Netherweave long after
	-- that recipe stops paying skill, because the bags eat the bolts.
	--
	-- The {rank, makes, eats} record is a shape shared three ways: Reckon
	-- reads it interchangeably with the one it derives from the recipe table,
	-- and every window a character ever saved holds it in ObsoleteMats_Crafts.
	-- The field names are pinned by that saved data -- rename one and every
	-- old reading goes quietly blind.
	local recipes, found = {}, nil
	for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs()) do
		local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
		local difficulty = recipe and recipe.learned and not recipe.isDummyRecipe
			and recipe.relativeDifficulty and RANK_OF[recipe.relativeDifficulty]

		if recipe and difficulty then
			found = true

			-- The schematic carries item IDs directly, so unlike the old item
			-- links nothing here waits on the item cache.
			local reagents, makes, parts, schematic = Eats(recipeID)
			local made = 1

			if schematic then
				local least = schematic.quantityMin or 1
				made = (least + (schematic.quantityMax or least)) / 2
			end

			-- rank, makes and eats are the pinned shape above. The rest is what
			-- Market.lua prices crafts and skill-ups from: the recipe, how many
			-- it makes on average, its slots with quantities, the points an
			-- orange craft gives, and the skill at which it turns grey.
			recipes[#recipes + 1] = {
				rank = difficulty,
				makes = makes,
				eats = reagents,
				id = recipeID,
				made = made,
				parts = parts,
				ups = recipe.numSkillUps,
				grey = recipe.maxTrivialLevel,
			}
		end
	end

	if found then
		ObsoleteMats_Crafts = ObsoleteMats_Crafts or {}

		-- The skill it was read at, kept beside the reading. Nothing here uses
		-- it; it is what lets the saved file be checked against an offline
		-- recipe table afterwards, since a colour only means something next to
		-- the rank that produced it.
		recipes.at, recipes.cap = rank, maxRank

		ObsoleteMats_Crafts[profession] = recipes
		self:Forget()
		self:UpdateAllBags()
	end
end


--[[ Reagents ]]--

--[[
How much each reagent is still wanted, reckoned over every profession at once.

A recipe's colour says whether making it still pays skill. That is the wrong
question to ask about its reagents, because a recipe you have outgrown can still
be one you run constantly to feed a recipe you have not. At Tailoring 325 the
Bolt of Netherweave recipe is green, but Netherweave Bag is orange and eats
bolts, so the cloth underneath is wanted exactly as much as the bag is.

So want flows backwards along the chain: a recipe is worth the skill it still
gives, or as much as whatever still wants what it makes -- whichever is more --
and its reagents inherit that. Repeated until nothing moves, which carries want
down a chain of any depth and across professions, since a bar from a grey
Smelting recipe is still wanted by an orange Blacksmithing one.
--]]
--[[
The recipes nobody has taught you yet.

Everything above works off the recipe list the client hands over, which is only
what the character has already learned. That leaves a gap nothing in the game
can close: Knothide Leather read as nearly finished with, one trainer visit
later a newly learned recipe wanted it again. The window had been telling the
truth and still gave the wrong answer.

Recipes.lua carries every recipe in the game, learned or not, with the skill at
which each turns green and grey. So a profession is judged at the skill it sits
at rather than at the recipes it happens to know, and a reagent is kept while
anything in the whole profession still wants it.

Both offline sources were checked against a real character's windows -- 207 of
208 recipes covered, every one of them the colour the client showed. The one
left over is the reason live recipes are still read and still count: the table
is a floor under the answer, never a ceiling on it.

On Forever the table is the same Wrath-era one, laid over vanilla-era content.
Recipes this world does not have can only ever keep a reagent wanted, never
retire one, so the error points the safe way: now and then a vendor thread or
vial is held on to longer than it needs to be.
--]]
local Unpacked = {}

local function Unpack(profession)
	local packed = ObsoleteMats_RecipeTable and ObsoleteMats_RecipeTable[profession]

	if not packed then
		return
	end

	if not Unpacked[profession] then
		local recipes = {}

		for makes, green, grey, eats in gmatch(packed, '(%d*):(%d+):(%d+):([^;]*)') do
			local recipe = {
				makes = tonumber(makes),
				green = tonumber(green),
				grey = tonumber(grey),
				eats = {},
			}

			for itemID in gmatch(eats, '%d+') do
				recipe.eats[#recipe.eats + 1] = tonumber(itemID)
			end

			recipes[#recipes + 1] = recipe
		end

		Unpacked[profession] = recipes
	end

	return Unpacked[profession]
end

-- Exposed so the report can say whether a profession is spoken for at all.
function ObsoleteMats:Known(profession)
	return Unpack(profession)
end

-- Orange and yellow both simply mean the reagent is kept, so the table records
-- only the two thresholds that change an answer.
local function Difficulty(recipe, rank)
	if rank < recipe.green then
		return STILL_WANTED
	end

	return rank < recipe.grey and DIFFICULTY.easy or DIFFICULTY.trivial
end

--[[
A window with nothing but grey in it cannot tell being finished apart from being
untrained: at 350/375 with the next tier not yet trained, everything you know
reads grey too. Taken literally that retires the whole profession at once.

Knowing the recipes past your training settles it, so this only has to be asked
where the table has nothing to say -- a profession some server invented. There
the old rule still stands: say nothing until something is worth skill.
--]]
local function Believable(recipes)
	for _, recipe in ipairs(recipes) do
		if recipe.rank >= STILL_WANTED then
			return true
		end
	end

	return false
end

local function Reckon()
	local want, owner, live = {}, {}, {}
	local held = ObsoleteMats_Held or {}
	local ranks = ObsoleteMats:GetCraftingProfessions()

	for profession, rank in pairs(ranks) do
		local recipes = Unpack(profession)

		if recipes and not held[profession] then
			local at = {}

			for i, recipe in ipairs(recipes) do
				-- The same {rank, makes, eats} record Scan saves, so the loop
				-- below reads both sources without knowing which is which.
				at[i] = {rank = Difficulty(recipe, rank), makes = recipe.makes, eats = recipe.eats}
			end

			live[#live + 1] = {name = profession, recipes = at, seeds = true}
		end
	end

	-- What a window showed is merged in as further recipes. It can only ever
	-- raise the answer, so a window left filtered, or one read before the client
	-- had cached every reagent, simply contributes less -- there is nothing to
	-- retry and nothing to distrust.
	for profession, recipes in pairs(ObsoleteMats_Crafts or {}) do
		if not held[profession] then
			live[#live + 1] = {
				name = profession,
				recipes = recipes,
				seeds = Unpack(profession) ~= nil or Believable(recipes),
			}
		end
	end

	-- Every move strictly raises an item's rank, which can only rise from zero
	-- to four. That guarantees convergence even when recipes form a cycle.
	while true do
		local moved

		for _, profession in ipairs(live) do
			for _, recipe in ipairs(profession.recipes) do
				local worth = profession.seeds and recipe.rank or 0
				local wanted = recipe.makes and want[recipe.makes]

				if wanted and wanted > worth then
					worth = wanted
				end

				for _, itemID in ipairs(recipe.eats) do
					if worth > (want[itemID] or 0) then
						want[itemID], owner[itemID] = worth, profession.name
						moved = true
					end
				end
			end
		end

		if not moved then
			break
		end
	end

	return want, owner
end

local Want, Owner

-- Called whenever anything the reckoning was built from changes.
function ObsoleteMats:Forget()
	Want, Owner = nil, nil
end

-- The hardest colour anything still wants this reagent for, and which
-- profession said so.
function ObsoleteMats:GetBestUse(itemID)
	if not Want then
		Want, Owner = Reckon()
	end

	return Want[itemID], Owner[itemID]
end

-- Nothing the game knows can rule out a recipe you have not learned yet, so
-- there has to be a way to say "I am keeping this" and be believed. Set by
-- hand, and it outranks every other rule here.
function ObsoleteMats:IsKept(itemID)
	return (ObsoleteMats_Keep or {})[itemID] and true or false
end

-- 'DONE' when nothing is left to gain, 'ALMOST' when the last recipe is green
-- and only pays out now and then. The two are coloured differently; what to do
-- with the item is a separate question, answered by IsVendorable.
function ObsoleteMats:GetStatus(itemID)
	-- Both of these outrank every recipe: one because you said so, the other
	-- because a potion is not a leftover however grey the recipe that eats it.
	if self:IsKept(itemID) or self:IsBuffConsumable(itemID) then
		return
	end

	local best = self:GetBestUse(itemID)

	if best then
		if best >= STILL_WANTED then
			return
		end

		return best == DIFFICULTY.trivial and 'DONE' or 'ALMOST'
	end

	if self:IsOutgrownFood(itemID) or self:IsLockLeftover(itemID) then
		return 'DONE'
	end
end

-- Whether a merchant pays for it is a fact about the item, not something worth
-- hardcoding: enchanting output has no vendor price at all.
function ObsoleteMats:IsVendorable(itemID)
	local sellPrice = select(11, C_Item.GetItemInfo(itemID))

	return sellPrice and sellPrice > 0
end

function ObsoleteMats:Describe(itemID)
	local best, owner = self:GetBestUse(itemID)

	if best then
		return format('%s: best remaining recipe is %s', owner, COLOUR_NAME[best])
	end

	if self:IsOutgrownFood(itemID) then
		return self:DescribeFood(itemID)
	end

	if self:IsLockLeftover(itemID) then
		return self:DescribeLock(itemID)
	end
end


--[[ Skills ]]--

--[[
The crafting professions the character has, and the rank each sits at, filed
under the same key Scan and the recipe table use.

The rank asked for is the base one, without the bonus an equipped item adds.
That distinction is load-bearing: a recipe turns green and grey at a fixed base
skill, and the bonus does not move those thresholds. Reading the inflated
number instead retires a reagent early -- on the character this was worked out
against, Engineering read 358 with its bonus and 343 without, and it was 343
that every recipe colour agreed with. GetProfessionInfo reports the two apart:
rank is the base, rankModifier the bonus.

GetProfessions hands back one index per profession slot, with nil for an empty
slot, so it is walked by position rather than with ipairs, which would stop at
the first gap. It has no collapsible headers, so the 3.3.5a retry for a
collapsed skill pane is gone too.
--]]
function ObsoleteMats:GetCraftingProfessions()
	local professions = {}
	local slots = {GetProfessions()}

	for i = 1, select('#', GetProfessions()) do
		local index = slots[i]

		if index then
			local name, _, rank, _, _, _, skillLine = GetProfessionInfo(index)

			if skillLine and not NO_RECIPES[skillLine] then
				professions[ProfessionKey(skillLine, name)] = rank or 0
			end
		end
	end

	return professions
end


--[[ Report ]]--

function ObsoleteMats:Report()
	local out = DEFAULT_CHAT_FRAME
	local scanned = ObsoleteMats_Crafts or {}

	out:AddMessage('|cffffd200Obsolete Mats|r')

	for profession, rank in pairs(self:GetCraftingProfessions()) do
		local recipes = ObsoleteMats:Known(profession)
		local seen = scanned[profession] and format(', %d seen in the window', #scanned[profession]) or ''

		if (ObsoleteMats_Held or {})[profession] then
			out:AddMessage(format('  |cff00ff00%s %d: on hold|r -- /obsolete hold %s to listen to it again', profession, rank, profession))
		elseif recipes then
			out:AddMessage(format('  %s %d: %d recipes%s', profession, rank, #recipes, seen))
		else
			-- No table entry, so this profession is judged only by what its
			-- window has shown, and only once something in it is worth skill.
			out:AddMessage(format('  |cffff8800%s %d: not in the recipe table|r -- going on the window alone%s', profession, rank, seen))
		end
	end

	for itemID in pairs(ObsoleteMats_Keep or {}) do
		out:AddMessage(format('  |cff00ff00kept on purpose:|r %s', (select(2, C_Item.GetItemInfo(itemID))) or itemID))
	end

	-- The backpack, the four bags and the reagent bag.
	local found
	for bag = Enum.BagIndex.Backpack, NUM_TOTAL_BAG_FRAMES do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local itemID = info and info.itemID
			local status = itemID and self:GetStatus(itemID)

			if status then
				local itemLink = info.hyperlink or select(2, C_Item.GetItemInfo(itemID))
				local stack = info.stackCount or 1
				local done = status == 'DONE' and '|cffff5555done|r' or '|cffffd200nearly|r'
				local where = self:IsVendorable(itemID) and 'vendor' or '|cffffaa00auction|r'

				found = true
				out:AddMessage(format('  %s x%d  %s, %s  |cff808080(%s)|r',
					itemLink, stack, done, where, self:Describe(itemID)))
			end
		end
	end

	if not found then
		out:AddMessage('  |cff808080nothing your professions have finished with.|r')
	end
end


--[[ Load ]]--

-- Throws away everything read from a window. The recipe table is untouched, so
-- this costs nothing but a stale reading.
function ObsoleteMats:Relearn()
	ObsoleteMats_Crafts = nil
	self:Forget()
	self:UpdateAllBags()
end

--[[
Every skill point moves the answer now. A profession is judged at the skill it
sits at, so the point that takes a recipe from green to grey is the point that
retires its reagents -- and that happens while you craft, at a trainer, or from
a book, none of which the crafting window is necessarily open for.

SKILL_LINES_CHANGED covers all of them. It fires for things that have nothing to
do with professions too, but the reckoning is only rebuilt when something asks
for it, so a spare firing costs one table lookup.

The window's own events replace 3.3.5a's TRADE_SKILL_UPDATE, which no longer
exists. Registering it would raise an error. TRADE_SKILL_LIST_UPDATE fires
whenever the recipe list changes, including once per craft, and
TRADE_SKILL_DATA_SOURCE_CHANGED fires when the window switches profession. Each
of them only marks a scan as due, and the scan runs once on the next frame, so
a burst of firings costs one read.
--]]
local ScanDue

local function ScanSoon()
	if not ScanDue then
		ScanDue = true
		C_Timer.After(0, function()
			ScanDue = nil
			ObsoleteMats:Scan()
		end)
	end
end

local Watcher = CreateFrame('Frame')
Watcher:RegisterEvent('TRADE_SKILL_SHOW')
Watcher:RegisterEvent('TRADE_SKILL_LIST_UPDATE')
Watcher:RegisterEvent('TRADE_SKILL_DATA_SOURCE_CHANGED')
Watcher:RegisterEvent('PLAYER_LEVEL_UP')
Watcher:RegisterEvent('SKILL_LINES_CHANGED')
Watcher:SetScript('OnEvent', function(_, event)
	-- Levelling changes which food is worth carrying without touching a recipe.
	if event == 'PLAYER_LEVEL_UP' then
		ObsoleteMats:UpdateAllBags()
	elseif event == 'SKILL_LINES_CHANGED' then
		ObsoleteMats:Forget()
		ObsoleteMats:UpdateAllBags()
	else
		ScanSoon()
	end
end)

-- Shift-clicking an item drops its link into the command, which is the only
-- way to name an item that survives a locale change.
function ObsoleteMats:Keep(input)
	local out = DEFAULT_CHAT_FRAME
	local itemID = self:ItemIDFromLink(input)

	if not itemID then
		local kept = ObsoleteMats_Keep or {}
		local any

		for id in pairs(kept) do
			any = true
			out:AddMessage(format('  %s |cff808080kept on purpose|r', (select(2, C_Item.GetItemInfo(id))) or id))
		end

		if not any then
			out:AddMessage('|cffffd200Obsolete Mats|r nothing is being kept. Shift-click an item into |cffffd200/obsolete keep|r to hold on to it.')
		end

		return
	end

	ObsoleteMats_Keep = ObsoleteMats_Keep or {}
	ObsoleteMats_Keep[itemID] = not ObsoleteMats_Keep[itemID] or nil

	local link = (select(2, C_Item.GetItemInfo(itemID))) or itemID
	out:AddMessage(format('|cffffd200Obsolete Mats|r %s %s.', link,
		ObsoleteMats_Keep[itemID] and 'will be left alone from now on' or 'is back to being judged normally'))

	self:UpdateAllBags()
end

-- The whole-profession version, for when it is not one reagent you want back
-- but every reagent a profession touches.
function ObsoleteMats:Hold(name)
	local out = DEFAULT_CHAT_FRAME

	if name == '' then
		out:AddMessage('|cffffd200Obsolete Mats|r name a profession, as in |cffffd200/obsolete hold Tailoring|r.')

		return
	end

	for profession in pairs(ObsoleteMats_Crafts or {}) do
		if strlower(profession) == strlower(name) then
			ObsoleteMats_Held = ObsoleteMats_Held or {}
			ObsoleteMats_Held[profession] = not ObsoleteMats_Held[profession] or nil

			out:AddMessage(format('|cffffd200Obsolete Mats|r %s %s.', profession,
				ObsoleteMats_Held[profession] and 'is on hold -- nothing will be retired on its say-so'
				or 'is being listened to again'))
			self:Forget()
			self:UpdateAllBags()

			return
		end
	end

	out:AddMessage(format('|cffffd200Obsolete Mats|r no profession called %s has been read yet.', name))
end

--[[
Verbs other files add: Advisor.lua and Auction.lua bring the market commands.
They are looked up before the built-in ones, so a half-loaded addon simply has
fewer verbs, never a broken one.
--]]
local Commands = {}

function ObsoleteMats:RegisterCommand(verb, handler)
	Commands[verb] = handler
end

SLASH_OBSOLETEMATS1 = '/obsolete'
SlashCmdList.OBSOLETEMATS = function(input)
	local command = strtrim(input or '')
	local verb, rest = strmatch(command, '^(%a+)%s*(.*)$')

	if verb and Commands[strlower(verb)] then
		Commands[strlower(verb)](rest or '')
	elseif command == 'reread' then
		ObsoleteMats:Relearn()
		DEFAULT_CHAT_FRAME:AddMessage('|cffffd200Obsolete Mats|r forgotten what your windows showed. The recipe table still answers.')
	elseif verb == 'keep' then
		ObsoleteMats:Keep(rest)
	elseif verb == 'hold' then
		ObsoleteMats:Hold(rest or '')
	elseif command == 'scrap' then
		-- Upstream Scrap has no option for this, so the switch lives here.
		ObsoleteMats_NoScrap = not ObsoleteMats_NoScrap or nil
		DEFAULT_CHAT_FRAME:AddMessage(format('|cffffd200Obsolete Mats|r finished-with reagents %s Scrap.',
			ObsoleteMats_NoScrap and 'are no longer handed to' or 'are handed to'))
		ObsoleteMats:UpdateAllBags()
	elseif command == 'off' then
		ObsoleteMats_Disabled = not ObsoleteMats_Disabled or nil
		DEFAULT_CHAT_FRAME:AddMessage(format('|cffffd200Obsolete Mats|r bag marking %s.',
			ObsoleteMats_Disabled and 'off' or 'on'))
		ObsoleteMats:UpdateAllBags()
	else
		ObsoleteMats:Report()
	end
end

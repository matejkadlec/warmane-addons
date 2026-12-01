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
--]]

ObsoleteMats = {}

local DIFFICULTY = {trivial = 1, easy = 2, medium = 3, optimal = 4}
local COLOUR_NAME = {'grey', 'green', 'yellow', 'orange'}

-- A reagent has done its job once its best recipe fades to green. Green still
-- pays out the occasional point, but not often enough to be worth the bag slot.
local STILL_WANTED = DIFFICULTY.medium

-- Professions with a recipe list worth scanning. Named through spell IDs so
-- the lookup matches whatever locale the client runs. Poisons, Fishing,
-- Herbalism, Skinning and Runeforging are deliberately absent: none of them has
-- a recipe list, so there would be nothing to read.
local CRAFTING_SPELLS = {2259, 2018, 7411, 4036, 45357, 25229, 2108, 3908, 3273, 2550, 2656}

-- Mining is the one profession whose skill line and recipe window disagree. The
-- window is Smelting; the skill line is Mining. Looking the window's name up in
-- the skill list therefore never matched, so Mining was silently skipped and no
-- ore or bar was ever judged. AckisRecipeList carries the same alias for the
-- same reason, calling it the Smelting kludge.
local SKILL_NAMED_BY = {[2656] = 32606}

local Scanning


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
The window answers about what it is showing, not about what you know. A group
left collapsed, the Have Materials tick, a subclass or slot dropdown -- each
hides recipes from the count, and reading a hidden recipe's absence as "nothing
wants this" retires the reagents it eats. That matters most when the read is
automatic, because whatever the player last left set is still set.

So everything is unhidden first and put back afterwards, the way AckisRecipeList
does it. Guarded throughout: a replacement window like Skillet or ATSW may have
taken any of these away.
--]]
function ObsoleteMats:ShowEverything()
	local showing = {collapsed = {}}
	local tick = TradeSkillFrameAvailableFilterCheckButton

	if tick and tick:GetChecked() and TradeSkillOnlyShowMakeable then
		showing.makeable = true
		tick:SetChecked(false)
		TradeSkillOnlyShowMakeable(false)
	end

	-- No getter exists for either dropdown, so these can only be reset to All,
	-- not restored. AckisRecipeList settles for the same.
	if SetTradeSkillInvSlotFilter then
		SetTradeSkillInvSlotFilter(0, 1, 1)
	end

	if SetTradeSkillSubClassFilter then
		SetTradeSkillSubClassFilter(0, 1, 1)
	end

	-- Backwards, because expanding one shifts every index after it.
	for i = GetNumTradeSkills(), 1, -1 do
		local name, skillType, _, isExpanded = GetTradeSkillInfo(i)

		if skillType == 'header' and not isExpanded then
			showing.collapsed[name] = true
			ExpandTradeSkillSubClass(i)
		end
	end

	return showing
end

function ObsoleteMats:RestoreWindow(showing)
	for i = GetNumTradeSkills(), 1, -1 do
		local name, skillType = GetTradeSkillInfo(i)

		if skillType == 'header' and showing.collapsed[name] and CollapseTradeSkillSubClass then
			CollapseTradeSkillSubClass(i)
		end
	end

	if showing.makeable and TradeSkillOnlyShowMakeable then
		local tick = TradeSkillFrameAvailableFilterCheckButton

		if tick then
			tick:SetChecked(true)
		end

		TradeSkillOnlyShowMakeable(true)
	end
end

function ObsoleteMats:Scan()
	local profession, rank, maxRank = GetTradeSkillLine()
	local total = GetNumTradeSkills()

	if Scanning or not profession or profession == UNKNOWN or total == 0 then
		return
	end

	Scanning = true

	local showing = self:ShowEverything()
	total = GetNumTradeSkills()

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
	for i = 1, total do
		local _, skillType = GetTradeSkillInfo(i)
		local difficulty = skillType and DIFFICULTY[skillType]

		if difficulty then
			found = true

			-- A reagent link comes back empty until the client has that item
			-- cached. Nothing is done about it: what is read here only ever
			-- raises the answer, so a reagent that did not come through is one
			-- the recipe table is already speaking for.
			local reagents = {}

			for j = 1, GetTradeSkillNumReagents(i) do
				local itemID = self:ItemIDFromLink(GetTradeSkillReagentItemLink(i, j))
				if itemID then
					reagents[#reagents + 1] = itemID
				end
			end

			recipes[#recipes + 1] = {
				rank = difficulty,
				makes = self:ItemIDFromLink(GetTradeSkillItemLink(i)),
				eats = reagents,
			}
		end
	end

	self:RestoreWindow(showing)
	Scanning = nil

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
	local sellPrice = select(11, GetItemInfo(itemID))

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
Every skill the character has, and the rank each sits at.

The rank asked for is the base one, without the bonus an equipped item adds.
That distinction is load-bearing: a recipe turns green and grey at a fixed base
skill, and the bonus does not move those thresholds. Reading the inflated
number instead retires a reagent early -- on the character this was worked out
against, Engineering read 358 in the trade skill window and 343 in the skill
list, and it was 343 that every recipe colour agreed with. TradeskillInfo reads
the same field for the same reason.
--]]
function ObsoleteMats:GetLearnedProfessions(retried)
	local learned, any = {}, nil

	for i = 1, GetNumSkillLines() do
		local name, isHeader, _, rank = GetSkillLineInfo(i)
		if name and not isHeader then
			learned[name], any = rank or 0, true
		end
	end

	-- A collapsed header hides its skills from the API entirely. Every
	-- character carries at least one skill, so an empty scan means the pane is
	-- collapsed rather than bare.
	if not any and not retried then
		ExpandSkillHeader(0)

		return self:GetLearnedProfessions(true)
	end

	return learned
end


-- The crafting professions the character has, filed under the name their recipe
-- window uses rather than the name the skill list uses -- the two differ only
-- for Mining, whose window is called Smelting, hence the alias.
function ObsoleteMats:GetCraftingProfessions()
	local learned, professions = self:GetLearnedProfessions(), {}

	for _, spellID in ipairs(CRAFTING_SPELLS) do
		local window = GetSpellInfo(spellID)
		local skill = GetSpellInfo(SKILL_NAMED_BY[spellID] or spellID)

		if window and skill and learned[skill] then
			professions[window] = learned[skill]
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
		out:AddMessage(format('  |cff00ff00kept on purpose:|r %s', (select(2, GetItemInfo(itemID))) or itemID))
	end

	local found
	for bag = BACKPACK_CONTAINER, NUM_BAG_FRAMES do
		for slot = 1, GetContainerNumSlots(bag) do
			local itemID = GetContainerItemID(bag, slot)
			local status = itemID and self:GetStatus(itemID)

			if status then
				local itemLink = select(2, GetItemInfo(itemID))
				local stack = select(2, GetContainerItemInfo(bag, slot)) or 1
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
--]]
local Watcher = CreateFrame('Frame')
Watcher:RegisterEvent('TRADE_SKILL_SHOW')
Watcher:RegisterEvent('TRADE_SKILL_UPDATE')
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
		ObsoleteMats:Scan()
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
			out:AddMessage(format('  %s |cff808080kept on purpose|r', (select(2, GetItemInfo(id))) or id))
		end

		if not any then
			out:AddMessage('|cffffd200Obsolete Mats|r nothing is being kept. Shift-click an item into |cffffd200/obsolete keep|r to hold on to it.')
		end

		return
	end

	ObsoleteMats_Keep = ObsoleteMats_Keep or {}
	ObsoleteMats_Keep[itemID] = not ObsoleteMats_Keep[itemID] or nil

	local link = (select(2, GetItemInfo(itemID))) or itemID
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

SLASH_OBSOLETEMATS1 = '/obsolete'
SlashCmdList.OBSOLETEMATS = function(input)
	local command = strtrim(input or '')
	local verb, rest = strmatch(command, '^(%a+)%s*(.*)$')

	if command == 'reread' then
		ObsoleteMats:Relearn()
		DEFAULT_CHAT_FRAME:AddMessage('|cffffd200Obsolete Mats|r forgotten what your windows showed. The recipe table still answers.')
	elseif verb == 'keep' then
		ObsoleteMats:Keep(rest)
	elseif verb == 'hold' then
		ObsoleteMats:Hold(rest or '')
	elseif command == 'off' then
		ObsoleteMats_Disabled = not ObsoleteMats_Disabled or nil
		DEFAULT_CHAT_FRAME:AddMessage(format('|cffffd200Obsolete Mats|r bag marking %s.',
			ObsoleteMats_Disabled and 'off' or 'on'))
		ObsoleteMats:UpdateAllBags()
	else
		ObsoleteMats:Report()
	end
end

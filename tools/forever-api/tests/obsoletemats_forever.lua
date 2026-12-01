--[[
Runtime test for the WoW Forever build of ObsoleteMats.

Loads the files from ObsoleteMats_Camelot.toc, in order, against a mock of the
Forever client API, then drives the scenarios the addon exists for. The mock's
shapes (struct fields, enum values, hook points) are copied from Blizzard's UI
source for client 1.60.1 -- see docs/forever-port.md for where each comes from.

Run from the repo root with any Lua 5.1+ interpreter, e.g. the one LuaLS ships:
	lua-language-server.exe tools/forever-api/tests/obsoletemats_forever.lua
--]]

local ADDON = os.getenv('OBSOLETEMATS_DIR') or 'addons/ObsoleteMats/'

--[[ Lua 5.1 / WoW standard library ]]--

unpack = unpack or table.unpack
strmatch, strlower, strupper, gmatch, format = string.match, string.lower, string.upper, string.gmatch, string.format
tinsert, tremove = table.insert, table.remove
function strtrim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end

function hooksecurefunc(a, b, c)
	local tbl, name, fn = a, b, c
	if type(a) == 'string' then tbl, name, fn = _G, a, b end
	local orig = tbl[name]
	assert(orig, 'hooksecurefunc: no ' .. tostring(name))
	tbl[name] = function(...) local r = {orig(...)}; fn(...); return unpack(r) end
end

--[[ Enums (values from LuaEnum.lua of the Forever dump) ]]--

Enum = {
	TradeskillRelativeDifficulty = {Optimal = 0, Medium = 1, Easy = 2, Trivial = 3},
	CraftingReagentType = {Modifying = 0, Basic = 1, Finishing = 2, Automatic = 3},
	TradeskillSlotDataType = {Reagent = 1, ModifiedReagent = 2, Currency = 3},
	ItemClass = {Consumable = 0, Tradegoods = 7, Questitem = 12, Miscellaneous = 15},
	ItemConsumableSubclass = {Generic = 0, Potion = 1, Elixir = 2, Flasksphials = 3, Scroll = 4, Fooddrink = 5},
	ItemQuality = {Poor = 0, Common = 1, Uncommon = 2},
	BagIndex = {Keyring = -1, Backpack = 0, ReagentBag = 5, CharacterBankTab_1 = 6},
	TooltipDataType = {Item = 0},
	AuctionHouseSortOrder = {Price = 0, Name = 1},
}
NUM_TOTAL_BAG_FRAMES = 5
NUM_CONTAINER_FRAMES = 7

--[[ World state the mocks read ]]--

local World = {
	level = 60,
	professions = {},   -- {skillLine, name, rank}
	window = nil,       -- {skillLine, name, rank, max, linked, recipes = {...}}
	items = {},         -- [itemID] = {class, subclass, quality, level, price}
	bags = {},          -- [bag] = {[slot] = itemID}
	now = 1800000000,   -- server time
	auctionator = {},   -- [itemID] = lowest price in Auctionator's database
	merchant = {},      -- [itemID] = what a merchant charges (Auctionator's cache)
	ah = {},            -- [itemID] = {{unitPrice, quantity, secondsLeft, ownUnits}, ...}
	mail = {},          -- {subject, money}
	counts = {},        -- [itemID] = units held, overriding what the bags hold
}

local function Item(id) return World.items[id] or {class = Enum.ItemClass.Tradegoods, subclass = 0, quality = 1, level = 1, price = 5} end

--[[ C API ]]--

C_Item = {
	GetItemInfo = function(id)
		local i = Item(id)
		return 'item' .. id, '|cffffffff|Hitem:' .. id .. '::::::::60:::::|h[item' .. id .. ']|h|r', i.quality, i.level,
			1, 'type', 'subtype', i.stack or 20, '', 0, i.price, i.class, i.subclass
	end,
	GetItemInfoInstant = function(id)
		local i = Item(id)
		return id, 'type', 'subtype', '', 0, i.class, i.subclass
	end,
	GetItemNameByID = function(id) return 'item' .. id end,
	GetItemID = function(location) return location.itemID end,
	GetItemCount = function(id)
		if World.counts[id] then return World.counts[id] end
		local n = 0
		for _, bag in pairs(World.bags) do for _, held in pairs(bag) do if held == id then n = n + 3 end end end
		return n
	end,
}

C_CurrencyInfo = {GetCoinTextureString = function(c) return tostring(c) .. 'c' end}

function GetServerTime() return World.now end
function GetNormalizedRealmName() return 'PvE' end
function UnitFactionGroup() return 'Alliance' end

-- The auction house: commodity books per item, searched by SendSearchQuery.
local Queries, Deposits = {}, {}
C_AuctionHouse = {
	GetNumCommoditySearchResults = function(id) return #(World.ah[id] or {}) end,
	GetCommoditySearchResultInfo = function(id, i)
		local r = World.ah[id][i]
		return {itemID = id, unitPrice = r[1], quantity = r[2], timeLeftSeconds = r[3], numOwnerItems = r[4] or 0}
	end,
	HasFullCommoditySearchResults = function() return true end,
	IsThrottledMessageSystemReady = function() return true end,
	MakeItemKey = function(id) return {itemID = id} end,
	SendSearchQuery = function(key, sorts, separate)
		Queries[#Queries + 1] = {key.itemID, sorts[1].sortOrder, separate}
	end,
	CalculateCommodityDeposit = function(id, duration, qty)
		Deposits[#Deposits + 1] = duration
		return math.floor(Item(id).price * qty * 0.10 * duration)
	end,
	PostCommodity = function() return false end,
	ConfirmPostCommodity = function() end,
}

-- Auctionator's public API. A wrong caller ID makes it throw, as the real one does.
Auctionator = {API = {v1 = {
	GetAuctionPriceByItemID = function(caller, id) assert(caller == 'ObsoleteMats'); return World.auctionator[id] end,
	GetAuctionAgeByItemID = function(caller) assert(caller == 'ObsoleteMats'); return 0 end,
	GetVendorPriceByItemID = function(caller, id) assert(caller == 'ObsoleteMats'); return World.merchant[id] end,
}}}

AUCTION_SOLD_MAIL_SUBJECT = 'Auction successful: %s'
AUCTION_EXPIRED_MAIL_SUBJECT = 'Auction expired: %s'
ERR_AUCTION_STARTED = 'Auction created.'
function GetInboxNumItems() return #World.mail end
function GetInboxHeaderInfo(i)
	local m = World.mail[i]
	return nil, nil, 'Auction House', m[1], m[2], 0, 30
end

C_Container = {
	GetContainerNumSlots = function(bag) local b = World.bags[bag]; return b and #b or 0 end,
	GetContainerItemID = function(bag, slot) return World.bags[bag] and World.bags[bag][slot] end,
	GetContainerItemInfo = function(bag, slot)
		local id = World.bags[bag] and World.bags[bag][slot]
		return id and {itemID = id, stackCount = 3, isBound = Item(id).bound or false, hyperlink = select(2, C_Item.GetItemInfo(id))}
	end,
}

C_TradeSkillUI = {
	IsTradeSkillReady = function() return World.window ~= nil end,
	IsDataSourceChanging = function() return false end,
	IsTradeSkillLinked = function() return World.window and World.window.linked or false end,
	IsTradeSkillGuild = function() return false end,
	IsNPCCrafting = function() return false end,
	IsRuneforging = function() return false end,
	GetBaseProfessionInfo = function()
		local w = World.window
		return {professionID = w.skillLine, professionName = w.name, skillLevel = w.rank, maxSkillLevel = w.max, skillModifier = 15}
	end,
	GetAllRecipeIDs = function()
		local ids = {}
		for id in pairs(World.window.recipes) do ids[#ids + 1] = id end
		table.sort(ids)
		return ids
	end,
	GetRecipeInfo = function(id)
		local r = World.window.recipes[id]
		return {recipeID = id, name = 'recipe' .. id, learned = r.learned ~= false, relativeDifficulty = r.difficulty,
			isDummyRecipe = false, numSkillUps = r.ups or 1, maxTrivialLevel = r.grey or 0}
	end,
	GetRecipeSchematic = function(id)
		local r = World.window.recipes[id]
		local slots = {}
		for i, itemID in ipairs(r.eats) do
			slots[#slots + 1] = {reagentType = Enum.CraftingReagentType.Basic, dataSlotType = Enum.TradeskillSlotDataType.Reagent,
				quantityRequired = r.counts and r.counts[i] or 1, reagents = {{itemID = itemID}}}
		end
		for _, itemID in ipairs(r.optional or {}) do
			slots[#slots + 1] = {reagentType = Enum.CraftingReagentType.Modifying, dataSlotType = Enum.TradeskillSlotDataType.ModifiedReagent,
				quantityRequired = 1, reagents = {{itemID = itemID}}}
		end
		-- A finishing slot whose data type reads as a plain reagent: only the
		-- reagentType check can keep it out.
		for _, itemID in ipairs(r.finishing or {}) do
			slots[#slots + 1] = {reagentType = Enum.CraftingReagentType.Finishing, dataSlotType = Enum.TradeskillSlotDataType.Reagent,
				quantityRequired = 1, reagents = {{itemID = itemID}}}
		end
		slots[#slots + 1] = {reagentType = Enum.CraftingReagentType.Basic, dataSlotType = Enum.TradeskillSlotDataType.Currency,
			quantityRequired = 1, reagents = {{currencyID = 1}}}
		return {recipeID = id, outputItemID = r.makes, reagentSlotSchematics = slots,
			quantityMin = r.made or 1, quantityMax = r.madeMax or r.made or 1}
	end,
}

function GetProfessions()
	local p = World.professions
	-- prof1, prof2, then a nil slot, like a character with no secondary skills
	return p[1] and 1, p[2] and 2, nil, p[3] and 3
end

function GetProfessionInfo(index)
	local p = World.professions[index]
	return p[2], 0, p[3], 300, 0, 0, p[1], 15
end

function UnitLevel() return World.level end

local Timers, Tickers = {}, {}
C_Timer = {
	After = function(_, fn) Timers[#Timers + 1] = fn end,
	NewTicker = function(_, fn)
		local t = {fn = fn, Cancel = function(self) self.cancelled = true end}
		Tickers[#Tickers + 1] = t
		return t
	end,
}
local function RunTimers() local t = Timers; Timers = {}; for _, fn in ipairs(t) do fn() end end
local function Tick(times)
	for _ = 1, times do
		for _, t in ipairs(Tickers) do if not t.cancelled then t.fn() end end
	end
end

--[[ Frames ]]--

local Frames = {}

local function NewTexture()
	return {shown = false, SetPoint = function() end, SetHeight = function() end, SetWidth = function() end,
		SetColorTexture = function(self, r, g, b) self.color = {r, g, b} end,
		Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end}
end

function CreateFrame()
	local f = {events = {}, scripts = {}, textures = {}}
	function f:RegisterEvent(e) self.events[e] = true end
	function f:UnregisterEvent(e) self.events[e] = nil end
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:CreateTexture() local t = NewTexture(); self.textures[#self.textures + 1] = t; return t end
	function f:IsShown() return true end
	function f:IsVisible() return true end
	Frames[#Frames + 1] = f
	return f
end

local function Fire(event, ...)
	for _, f in ipairs(Frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

local function Button(bag, slot)
	local b = CreateFrame()
	b.bag, b.slot = bag, slot
	function b:GetBagID() return self.bag end
	function b:GetID() return self.slot end
	return b
end

local function Marked(button)
	local t = button.textures[1]
	if not (t and t.shown) then return nil end
	return t.color[1] > 0.95 and 'ALMOST' or 'DONE'
end

-- Bag frames: methods copied onto each frame, as XML mixins do.
local function NewContainer(bag, slots)
	local f = CreateFrame()
	f.buttons = {}
	for s = 1, slots do f.buttons[s] = Button(bag, s) end
	function f:EnumerateValidItems() return ipairs(self.buttons) end
	function f:UpdateItems() self.drawn = true end
	return f
end
for i = 1, NUM_CONTAINER_FRAMES do _G['ContainerFrame' .. i] = NewContainer(i - 1, 4) end
ContainerFrameCombinedBags = NewContainer(0, 4)

-- Bank: buttons are built from the mixin when the bank first opens.
CamelotBankPanelItemButtonMixin = {Refresh = function(self) self.itemInfo = C_Container.GetContainerItemInfo(self.bankTabID, self.containerSlotID) end}
local BankButtons = {}
BankPanel = CreateFrame()
function BankPanel:EnumerateValidItems() local i = 0; return function() i = i + 1; return BankButtons[i] end end
local function OpenBank()
	for s = 1, 2 do
		local b = CreateFrame()
		for k, v in pairs(CamelotBankPanelItemButtonMixin) do b[k] = v end
		b.bankTabID, b.containerSlotID = Enum.BagIndex.CharacterBankTab_1, s
		BankButtons[s] = b
		b:Refresh()
	end
end

-- Tooltips
local PostCalls = {}
TooltipDataProcessor = {AddTooltipPostCall = function(kind, fn) PostCalls[kind] = fn end}
local function NewTooltip() return {lines = {}, AddLine = function(self, l) self.lines[#self.lines + 1] = l end} end
GameTooltip, ItemRefTooltip = NewTooltip(), NewTooltip()

EventUtil = {ContinueOnPlayerLogin = function(fn) fn() end}

local Chat = {}
DEFAULT_CHAT_FRAME = {AddMessage = function(_, m) Chat[#Chat + 1] = m end}
SlashCmdList = {}

-- Third-party addons that load before ObsoleteMats (OptionalDeps).
local Signals = {}
local ItemClass = {UpdateBorder = function() end}
BagBrother = {Item = ItemClass, ContainerItem = setmetatable({}, {__index = ItemClass})}
Scrap = {
	IsFiltered = function(_, id) return id == 4 end, -- Scrap's own rules call item 4 junk
	SendSignal = function(_, s) Signals[#Signals + 1] = s end,
}

--[[ Load the addon as the Forever client would ]]--

local toc = assert(io.open(ADDON .. 'ObsoleteMats_Camelot.toc')):read('a')
local loaded = {}
for line in toc:gmatch('[^\r\n]+') do
	if not line:match('^#') and line:match('%S') then
		local path = ADDON .. line:gsub('\\', '/')
		assert(loadfile(path))('ObsoleteMats', {})
		loaded[#loaded + 1] = line
	end
end

--[[ Tests ]]--

local passed, failed = 0, 0
local function check(name, got, want)
	if got == want then
		passed = passed + 1
	else
		failed = failed + 1
		print(format('FAIL %s: got %s, want %s', name, tostring(got), tostring(want)))
	end
end

check('all TOC files load', #loaded, 10)
local registers335
for _, f in ipairs(Frames) do registers335 = registers335 or f.events.TRADE_SKILL_UPDATE end
check('3.3.5 event not registered', registers335, nil)

local OM = ObsoleteMats
local D = Enum.TradeskillRelativeDifficulty

-- Fake item IDs keep the shipped recipe table out of the reckoning.
local CLOTH, BOLT, THREAD, DYE, GEM, UNLEARNED_ONLY, BAG, OPTIONAL, FINISHING = 900001, 900002, 900003, 900004, 900005, 900006, 900007, 900008, 900009

World.professions = {{197, 'Tailoring', 150}}
World.window = {skillLine = 197, name = 'Tailoring', rank = 150, max = 225, recipes = {
	[1] = {difficulty = D.Trivial, makes = BOLT, eats = {CLOTH}},          -- grey, but its bolt feeds an orange bag
	[2] = {difficulty = D.Optimal, makes = BAG, eats = {BOLT, THREAD}},
	[3] = {difficulty = D.Easy, eats = {DYE}},                             -- green only
	[4] = {difficulty = D.Trivial, eats = {GEM}, optional = {OPTIONAL}, finishing = {FINISHING}}, -- grey only
	[5] = {difficulty = D.Optimal, learned = false, eats = {UNLEARNED_ONLY}},
}}

for _, event in ipairs({'TRADE_SKILL_SHOW', 'TRADE_SKILL_LIST_UPDATE', 'TRADE_SKILL_DATA_SOURCE_CHANGED'}) do
	Fire(event)
	check(event .. ' schedules a scan', #Timers, 1)
	RunTimers()
end
Fire('TRADE_SKILL_LIST_UPDATE'); Fire('TRADE_SKILL_LIST_UPDATE'); Fire('TRADE_SKILL_DATA_SOURCE_CHANGED')
check('burst of window events schedules one scan', #Timers, 1)
RunTimers()

check('scan stored under table key', ObsoleteMats_Crafts and ObsoleteMats_Crafts.Tailoring and #ObsoleteMats_Crafts.Tailoring, 4)
check('base skill stored, not skill + bonus', ObsoleteMats_Crafts.Tailoring.at, 150)
check('want flows back up a chain: cloth for an orange bag', OM:GetStatus(CLOTH), nil)
check('reagent of an orange recipe', OM:GetStatus(THREAD), nil)
check('reagent of a green recipe', OM:GetStatus(DYE), 'ALMOST')
check('reagent of a grey recipe', OM:GetStatus(GEM), 'DONE')
check('optional reagent is not judged', OM:GetStatus(OPTIONAL), nil)
check('finishing reagent is not judged', OM:GetStatus(FINISHING), nil)
check('unlearned recipe is not read from the window', OM:GetStatus(UNLEARNED_ONLY), nil)

-- A linked window must not overwrite what was read from your own.
World.window = {skillLine = 197, name = 'Tailoring', rank = 300, max = 300, linked = true, recipes = {
	[9] = {difficulty = D.Trivial, eats = {THREAD}}}}
OM:Scan()
check('linked window ignored', #ObsoleteMats_Crafts.Tailoring, 4)
World.window = nil

-- The shipped recipe table, under the skill-line mapping. Linen Cloth (2589) is
-- grey for every Tailoring recipe at 300 and orange at 1. Copper Ore (2770) is
-- only Smelting's, which Forever shows under Mining (186).
ObsoleteMats_Crafts = nil
World.professions = {{197, 'Tailoring', 1}, {186, 'Mining', 300}}
OM:Forget()
check('recipe table: linen wanted at Tailoring 1', OM:GetStatus(2589), nil)
World.professions[1][3] = 300
OM:Forget()
check('recipe table: linen done at Tailoring 300', OM:GetStatus(2589), 'DONE')
check('Mining files under the Smelting table', OM:GetStatus(2770), 'DONE')
World.professions = {{186, 'Mining', 1}}
OM:Forget()
check('Smelting table at Mining 1', OM:GetStatus(2770), nil)

-- Gathering lines are never judged; an unknown crafting line keeps its own name.
World.professions = {{182, 'Herbalism', 300}, {999, 'Brewing', 50}}
local profs = OM:GetCraftingProfessions()
check('Herbalism skipped', profs.Herbalism, nil)
check('unknown crafting line kept by name', profs.Brewing, 50)
World.professions = {{197, 'Tailoring', 300}}
OM:Forget()

-- Consumables, by class and subclass ID.
World.items[910001] = {class = 0, subclass = Enum.ItemConsumableSubclass.Potion, quality = 1, level = 40, price = 10}
World.items[910002] = {class = 0, subclass = Enum.ItemConsumableSubclass.Fooddrink, quality = 1, level = 5, price = 1}
World.items[910003] = {class = 0, subclass = Enum.ItemConsumableSubclass.Fooddrink, quality = 1, level = 55, price = 1}
World.items[910004] = {class = 0, subclass = Enum.ItemConsumableSubclass.Fooddrink, quality = 2, level = 5, price = 1}
check('potion is never judged', OM:IsBuffConsumable(910001), true)
check('outgrown food', OM:GetStatus(910002), 'DONE')
check('current food', OM:GetStatus(910003), nil)
check('uncommon food is kept', OM:GetStatus(910004), nil)

-- Lockboxes, with the quest-item exception.
check('junkbox is a lock leftover', OM:GetStatus(16882), 'DONE')
check('junkbox still holds loot', OM:LockHoldsLoot(16882), true)
World.items[6712] = {class = Enum.ItemClass.Questitem, subclass = 0, quality = 1, level = 1, price = 0}
check('quest item that looks like a lock is skipped', OM:GetStatus(6712), nil)

-- Bag marking through the UpdateItems hook.
World.bags[0] = {2589, 910003, nil, 16882}
ContainerFrame1:UpdateItems()
check('original UpdateItems still runs', ContainerFrame1.drawn, true)
check('done reagent outlined red', Marked(ContainerFrame1.buttons[1]), 'DONE')
check('wanted item not outlined', Marked(ContainerFrame1.buttons[2]), nil)
check('empty slot not outlined', Marked(ContainerFrame1.buttons[3]), nil)
ContainerFrameCombinedBags:UpdateItems()
check('combined bags marked too', Marked(ContainerFrameCombinedBags.buttons[1]), 'DONE')

SlashCmdList.OBSOLETEMATS('off')
check('/obsolete off clears outlines', Marked(ContainerFrame1.buttons[1]), nil)
SlashCmdList.OBSOLETEMATS('off')
check('/obsolete off again restores them', Marked(ContainerFrame1.buttons[1]), 'DONE')

-- Bank buttons are created after the hook, from the hooked mixin.
World.bags[Enum.BagIndex.CharacterBankTab_1] = {2589, 910003}
OpenBank()
check('bank tab slot marked', Marked(BankButtons[1]), 'DONE')
check('bank tab slot left alone', Marked(BankButtons[2]), nil)

-- Tooltip post-call.
PostCalls[Enum.TooltipDataType.Item](GameTooltip, {id = 16882})
check('tooltip status line', GameTooltip.lines[1] and GameTooltip.lines[1]:match('Finished with') ~= nil, true)
check('tooltip loot warning', GameTooltip.lines[3] and GameTooltip.lines[3]:match('Still holds loot') ~= nil, true)
PostCalls[Enum.TooltipDataType.Item](ItemRefTooltip, {id = 16882})
check('link tooltip left clean', #ItemRefTooltip.lines, 0)
SlashCmdList.OBSOLETEMATS('keep |cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r')
GameTooltip.lines = {}
PostCalls[Enum.TooltipDataType.Item](GameTooltip, {id = 2589})
check('kept item says so on the tooltip', GameTooltip.lines[1] and GameTooltip.lines[1]:match('Kept on purpose') ~= nil, true)
check('kept item is not judged', OM:GetStatus(2589), nil)
SlashCmdList.OBSOLETEMATS('keep |cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r')
check('released item is judged again', OM:GetStatus(2589), 'DONE')

-- Bagnon (BagBrother) slots.
local slot = setmetatable({info = {itemID = 2589}, textures = {}}, {__index = BagBrother.ContainerItem})
slot.CreateTexture = function(self) local t = NewTexture(); self.textures[#self.textures + 1] = t; return t end
slot:UpdateBorder()
check('Bagnon slot marked through inherited hook', Marked(slot), 'DONE')

-- Scrap bridge.
-- A finished-with junkbox nobody buys, like enchanting output: marked, not sold.
World.items[16883] = {class = 15, subclass = 0, quality = 1, level = 1, price = 0}
check('Scrap keeps its own verdicts', Scrap:IsFiltered(4), true)
check('vendorable finished reagent goes to Scrap', Scrap:IsFiltered(2589), true)
check('wanted reagent stays out of Scrap', Scrap:IsFiltered(910003), nil)
check('unsellable leftover is still finished with', OM:GetStatus(16883), 'DONE')
check('unsellable leftover stays out of Scrap', Scrap:IsFiltered(16883), nil)
local before = #Signals
SlashCmdList.OBSOLETEMATS('scrap')
check('/obsolete scrap turns the bridge off', Scrap:IsFiltered(2589), nil)
check('Scrap told its list changed', #Signals > before, true)
SlashCmdList.OBSOLETEMATS('scrap')

-- The report walks the bags without erroring and names what it found.
Chat = {}
SlashCmdList.OBSOLETEMATS('')
local report = table.concat(Chat, '\n')
check('report lists Tailoring', report:match('Tailoring 300') ~= nil, true)
check('report lists a finished bag item', report:match('item2589') ~= nil, true)

-- Learning a skill point invalidates the reckoning.
World.professions = {{197, 'Tailoring', 1}}
Fire('SKILL_LINES_CHANGED')
check('SKILL_LINES_CHANGED re-reckons', OM:GetStatus(2589), nil)


--[[ Market ]]--

local M = OM.Market
local HOUR = 3600
local function Advance(seconds) World.now = World.now + seconds end
local function Search(id) Fire('COMMODITY_SEARCH_RESULTS_UPDATED', id); RunTimers() end
local function Close(a, b) return math.abs(a - b) < 1e-6 end

local ORE, BAR, FLUX, SWORD = 930001, 930002, 930003, 930004
World.items[ORE] = {class = 7, subclass = 0, quality = 1, level = 1, price = 10}
World.items[BAR] = {class = 7, subclass = 0, quality = 1, level = 1, price = 25}
World.items[FLUX] = {class = 7, subclass = 0, quality = 1, level = 1, price = 2}
World.auctionator[ORE], World.auctionator[BAR] = 100, 400
World.merchant[FLUX] = 15

-- Prices and reagent cost.
check('AH price from Auctionator', (M:AuctionPrice(ORE)), 100)
check('reagent cost: AH when no merchant sells it', (M:Cost(ORE)), 100)
check('reagent cost: merchant when not on the AH', (M:Cost(FLUX)), 15)
World.auctionator[FLUX] = 9
check('reagent cost: the AH when it undercuts the merchant', (M:Cost(FLUX)), 9)
World.auctionator[FLUX] = 30
check('reagent cost: the merchant when the AH charges more', (M:Cost(FLUX)), 15)
World.auctionator[FLUX] = nil

-- Deposits: estimated while closed, quoted while open, and the quote's ratio kept.
check('deposit estimated while the house is closed', (M:Deposit(ORE, 10, 2)), 30)
Fire('AUCTION_HOUSE_SHOW')
check('deposit quoted while open', (M:Deposit(ORE, 10, 2)), 20)
Fire('AUCTION_HOUSE_CLOSED')
check('quoted ratio used once closed again', (M:Deposit(ORE, 10, 2)), 20)
Fire('AUCTION_HOUSE_SHOW')

-- Order books and demand.
World.ah[ORE] = {{100, 10, 40 * HOUR}, {105, 7, 0.5 * HOUR}, {110, 20, 40 * HOUR, 5}, {150, 50, 40 * HOUR}}
Search(ORE)
local book = M:Book(ORE)
check('book cheapest first', book.rows[1][1], 100)
check('your own units are left out of the book', book.rows[3][2], 15)
check('one snapshot measures no demand', M:Demand(ORE), nil)
check('lowest listing comes from the fresh scan', select(3, M:AuctionPrice(ORE)), 'scan')

Advance(60)
World.ah[ORE] = {{150, 50, 40 * HOUR}}
Search(ORE)
check('snapshots a minute apart are not compared', M:Demand(ORE), nil)

-- Two hours on: the 10 at 100 sold, the 7 at 105 ran out of time, and 5 of
-- the 15 others had at 110 sold.
Advance(2 * HOUR - 60)
World.ah[ORE] = {{110, 10, 38 * HOUR}, {150, 50, 38 * HOUR}}
Search(ORE)
local rate, intervals = M:Demand(ORE)
check('demand: sold below the new lowest plus the drop at it, expiries set aside', rate, 15 / 2)
check('one interval observed', intervals, 1)

-- Units ahead and sell chance.
check('listings at the same price count ahead', (M:Ahead(ORE, 150)), 60)
check('undercutting everything leaves nothing ahead', (M:Ahead(ORE, 109)), 0)
check('little ahead of a small stack: sells almost surely', M:SellChance(ORE, 110, 5, 1) > 0.99, true)
check('a stack far beyond demand barely sells', M:SellChance(ORE, 150, 200, 1) < 0.01, true)
check('Poisson exact: P(N>=1 | mean 2)', Close(M.PoissonAtLeast(1, 2), 1 - math.exp(-2)), true)
check('Poisson normal approximation near the mean', math.abs(M.PoissonAtLeast(100, 100) - 0.5) < 0.03, true)
check('Poisson: needing nothing is certain', M.PoissonAtLeast(0, 5), 1)

local ladder = M:Ladder(ORE, 60, 1)
check('ladder has four rungs', #ladder, 4)
check('first rung undercuts by one copper', ladder[1].price, 109)
check('undercut sells near surely', ladder[1].chance > 0.99, true)
check('+50% behind 60 units barely sells in 12h', ladder[4].chance < 0.01, true)
check('chance falls as the price rises', ladder[1].chance >= ladder[2].chance and ladder[2].chance >= ladder[4].chance, true)

local value, chance, deposit = M:ListingValue(ORE, 165, 60, 1)
check('listing value: chance x price x 95% less deposit at risk',
	Close(value, chance * 165 * 60 * 0.95 - (1 - chance) * deposit), true)

-- Verdicts: posting against a merchant.
check('ore sells and pays well over vendor: auction it', (M:Verdict(ORE, 5)), 'AUCTION')
local barVerdict, _, _, _, guessed = M:Verdict(BAR, 1)
check('no demand measured: even odds assumed', guessed, true)
check('even odds at 400 still beat a 25c vendor price', barVerdict, 'AUCTION')
local CHEAP = 930005
World.items[CHEAP] = {class = 7, subclass = 0, quality = 1, level = 1, price = 90}
World.auctionator[CHEAP] = 120
check('posting loses to the vendor: vendor it', (M:Verdict(CHEAP, 1)), 'VENDOR')
-- Even odds at 260 come to 113.5 after cut and deposit: more than the 100 a
-- vendor pays, but not by the 50c it takes to be worth the trip.
local CLOSE = 930010
World.items[CLOSE] = {class = 7, subclass = 0, quality = 1, level = 1, price = 100}
World.auctionator[CLOSE] = 260
local closeVerdict, closeAuction = M:Verdict(CLOSE, 1)
check('posting worth a little more than the vendor', Close(closeAuction, 0.5 * 260 * 0.95 - 0.5 * 20), true)
check('a small edge over the vendor is not worth the trip', closeVerdict, 'VENDOR')
check('no price at all: no verdict', M:Verdict(930099, 1), nil)

-- Scrap leaves alone what the house would pay clearly more for.
World.auctionator[16884] = 500
check('finished but worth posting: kept from Scrap', Scrap:IsFiltered(16884), nil)
World.auctionator[16884] = nil
check('finished and no price: Scrap sells it', Scrap:IsFiltered(16884), true)

-- Your own posts: pending until the house creates the auction.
local realm = M.Store()
local before = #realm.posts
C_AuctionHouse.PostCommodity({itemID = ORE}, 2, 5, 132)
check('post waits for the house to confirm', #realm.posts, before)
Fire('AUCTION_HOUSE_AUCTION_CREATED', 1)
check('post recorded once created', #realm.posts, before + 1)
local post = realm.posts[#realm.posts]
check('premium measured against the lowest listing', Close(post.premium, 132 / 110 - 1), true)
C_AuctionHouse.PostCommodity({itemID = ORE}, 2, 5, 132)
Fire('AUCTION_HOUSE_CLOSED')
Fire('AUCTION_HOUSE_AUCTION_CREATED', 2)
check('a post abandoned at the closing house is never recorded', #realm.posts, before + 1)
C_AuctionHouse.ConfirmPostCommodity({itemID = BAR}, 1, 1, 400)
Fire('CHAT_MSG_SYSTEM', 'Auction created.')
check('a confirmed post is recorded from the system message', realm.posts[#realm.posts].id, BAR)

-- Outcomes from mail.
World.mail = {{'Auction successful: item' .. ORE, math.floor(3 * 132 * 0.95 + 0.5)}}
Fire('MAIL_INBOX_UPDATE')
check('sale mail adds the units it paid for', post.sold, 3)
Fire('MAIL_INBOX_UPDATE')
check('the same mail is counted once', post.sold, 3)
World.mail[2] = {'Auction expired: item' .. ORE, 0}
Fire('MAIL_INBOX_UPDATE')
check('expiry mail closes the post', post.closed, true)
local band = M:History(ORE)[3]
check('history: sold/posted units in the post\'s premium band', band.sold .. '/' .. band.posted, '3/5')

-- /obsolete scan.
Chat = {}
Fire('AUCTION_HOUSE_CLOSED')
SlashCmdList.OBSOLETEMATS('scan')
check('scan needs the auction house open', Chat[#Chat]:match('open the auction house') ~= nil, true)
Fire('AUCTION_HOUSE_SHOW')
for i = #Queries, 1, -1 do Queries[i] = nil end
World.items[930006] = {class = 4, subclass = 0, quality = 1, level = 1, price = 5, stack = 1}
World.items[930007] = {class = 7, subclass = 0, quality = 1, level = 1, price = 5, bound = true}
World.bags[1] = {ORE, 930006, 930007}
SlashCmdList.OBSOLETEMATS('scan')
Tick(300)
local searched = {}
for _, q in ipairs(Queries) do searched[q[1]] = true end
check('scan searches what is in your bags', searched[ORE], true)
check('scan skips unstackable items', searched[930006], nil)
check('scan skips soulbound items', searched[930007], nil)
check('scan sorts by price', Queries[1][2], Enum.AuctionHouseSortOrder.Price)
check('scan keeps your own units apart', Queries[1][3], true)
check('scan reports when done', Chat[#Chat]:match('scanned') ~= nil, true)

-- Recipes read with quantities.
local SMITH = 164
World.items[SWORD] = {class = 2, subclass = 0, quality = 1, level = 10, price = 100, stack = 1}
World.auctionator[SWORD] = 2000
World.professions = {{SMITH, 'Blacksmithing', 100}}
World.window = {skillLine = SMITH, name = 'Blacksmithing', rank = 100, max = 150, recipes = {
	[21] = {difficulty = D.Optimal, makes = BAR, eats = {ORE}, counts = {2}, ups = 2, grey = 130},
	[22] = {difficulty = D.Medium, makes = SWORD, eats = {BAR, FLUX}, counts = {3, 1}, grey = 140},
	[23] = {difficulty = D.Optimal, makes = 930008, eats = {930009}, counts = {1}}, -- reagent nobody prices
}}
Fire('TRADE_SKILL_LIST_UPDATE'); RunTimers()
local bar
for _, r in ipairs(ObsoleteMats_Crafts.Blacksmithing) do if r.makes == BAR then bar = r end end
check('scan keeps slot quantities', bar.parts[1][1], 2)
check('scan keeps the reagent in its slot', bar.parts[1][2], ORE)
check('scan keeps skill-ups', bar.ups, 2)
check('scan keeps the grey skill', bar.grey, 130)
check('scan keeps the pinned fields', bar.eats[1], ORE)

-- /obsolete profit
local profits = OM.Advisor:Profits()
check('profit: best craft first', profits[1].recipe.makes, SWORD)
check('profit: output after the cut less reagent cost', Close(profits[1].profit, 2000 * 0.95 - (3 * 400 + 15)), true)
check('profit: a craft with an unpriced reagent is left out', #profits, 2)

-- /obsolete level
local plan = OM.Advisor:LevelPlan().Blacksmithing
check('level: cheapest per point first', plan[1].recipe.makes, BAR)
check('level: orange pays its skill-ups', plan[1].points, 2)
check('level: cost per point after vendor resale', plan[1].perPoint, (2 * 110 - 25) / 2)
check('level: yellow odds without a table entry are guessed', plan[2].guessed, true)

local row
for _, known in ipairs(OM:Known('Tailoring')) do if known.makes == 2996 then row = known end end
check('recipe table has Bolt of Linen Cloth', row ~= nil, true)
local yellowAt = 2 * row.green - row.grey
local function Odds(skill) return (OM.Advisor:ExpectedPoints({rank = 3, makes = 2996}, skill, 'Tailoring')) end
check('yellow odds: certain at the yellow skill', Odds(yellowAt), 1)
check('yellow odds: none at the grey skill', Odds(row.grey), 0)
check('yellow odds: half way between', Odds((yellowAt + row.grey) / 2), 0.5)
check('green recipes give no expected points', (OM.Advisor:ExpectedPoints({rank = 2}, 1, 'Tailoring')), 0)

-- /obsolete process
World.counts[ORE] = 5
local processed
for _, r in ipairs(OM.Advisor:Processing()) do if r.recipe.makes == BAR then processed = r end end
check('process: five ore you hold make two bars', processed and processed.times, 2)
check('process: gain is the bar less the ore it eats',
	processed and Close(processed.gain, M:SaleValue(BAR) - 2 * M:SaleValue(ORE)), true)
World.counts[ORE] = nil

-- The commands print, and the market report says what it knows.
Chat = {}
for _, verb in ipairs({'profit', 'level', 'process', 'market ' .. select(2, C_Item.GetItemInfo(ORE))}) do
	SlashCmdList.OBSOLETEMATS(verb)
end
local text = table.concat(Chat, '\n')
check('profit prints', text:match('crafts worth making') ~= nil, true)
check('level prints', text:match('cheapest skill points') ~= nil, true)
check('process prints', text:match('worth more crafted') ~= nil, true)
check('market shows the lowest listing', text:match('lowest listing 110c') ~= nil, true)
check('market shows demand', text:match('demand about 7.5 per hour') ~= nil, true)
check('market shows the verdict', text:match('auction it') ~= nil, true)
check('market shows your sales', text:match('3/5') ~= nil, true)

-- Tooltip.
GameTooltip.lines = {}
PostCalls[Enum.TooltipDataType.Item](GameTooltip, {id = ORE})
local tip = table.concat(GameTooltip.lines, '\n')
check('tooltip: AH against vendor price', tip:match('AH') ~= nil and tip:match('vendor') ~= nil, true)
check('tooltip: sell chances by price', tip:match('sell in 24h') ~= nil, true)
GameTooltip.lines = {}
World.auctionator[16884] = 500
PostCalls[Enum.TooltipDataType.Item](GameTooltip, {id = 16884})
check('tooltip: a finished item worth posting says so', table.concat(GameTooltip.lines, '\n'):match('Auction it') ~= nil, true)
GameTooltip.lines = {}
PostCalls[Enum.TooltipDataType.Item](GameTooltip, {id = 930099})
check('tooltip: no price, no market lines', #GameTooltip.lines, 0)

print(format('%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)

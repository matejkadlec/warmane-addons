--[[
ObsoleteMats -- money advice (WoW Forever).

Everything here reads two things: the recipes Scan read from your windows (with
the quantities each slot takes), and the prices and chances in Market.lua.

	/obsolete profit         crafts that sell for more than their reagents cost
	/obsolete level          the cheapest gold per skill point, per profession
	/obsolete process        reagents you hold that are worth more crafted
	/obsolete market <item>  the order book, demand, a price ladder and your
	                         own history for one item
	/obsolete scan           (Auction.lua) search everything at the house

Recipes read before this file existed carry no quantities, so they are left
out until the profession window is opened again.
--]]

local Market = ObsoleteMats.Market
local Money, Percent, Age = Market.Money, Market.Percent, Market.Age

local Advisor = {}
ObsoleteMats.Advisor = Advisor

local TOP = 10
local TOP_PER_PROFESSION = 5

local function Say(text)
	DEFAULT_CHAT_FRAME:AddMessage(text)
end

local function Title(text)
	Say('|cffffd200Obsolete Mats|r ' .. text)
end

local function Link(itemID)
	return select(2, C_Item.GetItemInfo(itemID)) or ('item ' .. itemID)
end

-- Every recipe read with quantities, with its profession and the skill it was
-- read at.
function Advisor:Recipes()
	local list = {}

	for profession, recipes in pairs(ObsoleteMats_Crafts or {}) do
		for _, recipe in ipairs(recipes) do
			if recipe.parts then
				list[#list + 1] = {profession = profession, recipe = recipe, skill = recipes.at}
			end
		end
	end

	return list
end


--[[ Valuing a craft ]]--

-- What a craft's reagents cost to buy. Nil, with the item lacking a price, when
-- any slot cannot be priced: a partial sum would flatter the craft.
function Advisor:CraftCost(recipe)
	local total = 0

	for _, part in ipairs(recipe.parts) do
		local cheapest

		for i = 2, #part do
			local cost = Market:Cost(part[i])

			if cost and (not cheapest or cost < cheapest) then
				cheapest = cost
			end
		end

		if not cheapest then
			return nil, part[2]
		end

		total = total + part[1] * cheapest
	end

	return total
end

-- What the craft's output fetches per craft, and whether that rests on a
-- measured chance ('AH'), an unmeasured one ('AH~') or a vendor.
function Advisor:OutputValue(recipe)
	if not recipe.makes then
		return
	end

	local value, source = Market:SaleValue(recipe.makes)

	return value * (recipe.made or 1), source
end

-- What the reagents would fetch if sold as they are, valuing each slot at the
-- alternative you hold the most of.
function Advisor:RawValue(recipe)
	local total = 0

	for _, part in ipairs(recipe.parts) do
		local held, pick = -1, part[2]

		for i = 2, #part do
			local count = C_Item.GetItemCount(part[i])

			if count > held then
				held, pick = count, part[i]
			end
		end

		total = total + part[1] * Market:SaleValue(pick)
	end

	return total
end

-- How many times the reagents in your bags make the recipe.
function Advisor:Craftable(recipe)
	local times

	for _, part in ipairs(recipe.parts) do
		local held = 0

		for i = 2, #part do
			held = held + C_Item.GetItemCount(part[i])
		end

		local fits = math.floor(held / part[1])
		times = times and math.min(times, fits) or fits
	end

	return times or 0
end


--[[ Skill-ups ]]--

local DIFFICULTY_ORANGE, DIFFICULTY_YELLOW = 4, 3

--[[
Points a craft is expected to give at a skill. Orange always pays, as many
points as the recipe says. Yellow pays with the classic odds,
(grey - skill) / (grey - yellow). The client gives the grey skill but not the
yellow one, so yellow is taken as the same distance below green as green is
below grey, which holds for most recipes in the recipe table. Without a table
entry the odds are put at one in two, and the second return says so.
--]]
function Advisor:ExpectedPoints(recipe, skill, profession)
	if recipe.rank >= DIFFICULTY_ORANGE then
		return recipe.ups or 1, false
	elseif recipe.rank ~= DIFFICULTY_YELLOW then
		return 0, false
	end

	local row

	for _, known in ipairs(ObsoleteMats:Known(profession) or {}) do
		if recipe.makes and known.makes == recipe.makes then
			row = known
			break
		end
	end

	local grey = recipe.grey or row and row.grey
	local green = row and row.green

	if not (grey and green and skill) then
		return 0.5, true
	end

	local yellow = 2 * green - grey

	if grey <= yellow then
		return 0.5, true
	end

	return math.max(0, math.min(1, (grey - skill) / (grey - yellow))), false
end


--[[ /obsolete profit ]]--

function Advisor:Profits()
	local rows = {}

	for _, entry in ipairs(self:Recipes()) do
		local recipe = entry.recipe
		local cost = self:CraftCost(recipe)
		local value, source = self:OutputValue(recipe)

		if cost and value then
			rows[#rows + 1] = {
				recipe = recipe,
				profession = entry.profession,
				cost = cost,
				value = value,
				source = source,
				profit = value - cost,
			}
		end
	end

	table.sort(rows, function(a, b) return a.profit > b.profit end)

	return rows
end

local function NoPrices()
	Say('  |cff808080no prices yet. Install Auctionator and scan the auction house, or run |cffffd200/obsolete scan|r there.|r')
end

ObsoleteMats:RegisterCommand('profit', function()
	Title('crafts worth making, per craft, after the house\'s cut')

	local shown, rows = 0, Advisor:Profits()

	for _, row in ipairs(rows) do
		if row.profit > 0 and shown < TOP then
			shown = shown + 1
			Say(format('  %s |cff808080(%s)|r costs %s, fetches %s%s = |cff00ff00+%s|r',
				Link(row.recipe.makes), row.profession, Money(row.cost), Money(row.value),
				row.source == 'AH~' and ' |cff808080(no demand measured)|r' or '',
				Money(row.profit)))
		end
	end

	if shown == 0 then
		if #Advisor:Recipes() == 0 then
			Say('  |cff808080open your profession windows once so their recipes and quantities are known.|r')
		elseif #rows == 0 then
			NoPrices()
		else
			Say('  |cff808080nothing you can make sells for more than it costs at current prices.|r')
		end
	end
end)


--[[ /obsolete level ]]--

function Advisor:LevelPlan()
	local plans = {}

	for _, entry in ipairs(self:Recipes()) do
		local recipe = entry.recipe
		local points, guessed = self:ExpectedPoints(recipe, entry.skill, entry.profession)
		local cost = points > 0 and self:CraftCost(recipe)

		if cost then
			-- What the product is sure to fetch from a vendor comes off the cost.
			-- The house might pay more, but levelling should not bank on it.
			local resale = recipe.makes and (Market:VendorSell(recipe.makes) or 0) * (recipe.made or 1) or 0
			local net = cost - resale

			plans[entry.profession] = plans[entry.profession] or {}
			tinsert(plans[entry.profession], {
				recipe = recipe,
				points = points,
				guessed = guessed,
				cost = cost,
				net = net,
				perPoint = net / points,
				skill = entry.skill,
			})
		end
	end

	for _, list in pairs(plans) do
		table.sort(list, function(a, b) return a.perPoint < b.perPoint end)
	end

	return plans
end

local function RecipeName(recipe)
	if recipe.makes then
		return Link(recipe.makes)
	end

	local info = recipe.id and C_TradeSkillUI.GetRecipeInfo(recipe.id)

	return info and info.name or ('recipe ' .. tostring(recipe.id))
end

ObsoleteMats:RegisterCommand('level', function()
	Title('cheapest skill points, reagent cost less what a vendor pays for the product')

	local any

	for profession, list in pairs(Advisor:LevelPlan()) do
		any = true
		Say(format('  |cffffd200%s|r at %s:', profession, tostring(list[1] and list[1].skill or '?')))

		for i = 1, math.min(TOP_PER_PROFESSION, #list) do
			local plan = list[i]
			local verb = plan.perPoint <= 0 and '|cff00ff00earns|r' or 'costs'

			Say(format('    %s %s %s per point |cff808080(%.1f points per craft%s)|r',
				RecipeName(plan.recipe), verb, Money(math.abs(plan.perPoint)),
				plan.points, plan.guessed and ', odds guessed' or ''))
		end
	end

	if not any then
		Say('  |cff808080no orange or yellow recipe could be priced. Open your profession windows, and scan the auction house.|r')
	end
end)


--[[ /obsolete process ]]--

function Advisor:Processing()
	local rows = {}

	for _, entry in ipairs(self:Recipes()) do
		local recipe = entry.recipe
		local times = recipe.makes and self:Craftable(recipe) or 0

		if times > 0 then
			local output = self:OutputValue(recipe)
			local raw = self:RawValue(recipe)
			local gain = output - raw

			if gain > 0 then
				rows[#rows + 1] = {recipe = recipe, profession = entry.profession, times = times, gain = gain, raw = raw, output = output}
			end
		end
	end

	table.sort(rows, function(a, b) return a.gain * a.times > b.gain * b.times end)

	return rows
end

ObsoleteMats:RegisterCommand('process', function()
	Title('what you hold is worth more crafted than sold as it is')

	local rows = Advisor:Processing()

	for i = 1, math.min(TOP, #rows) do
		local row = rows[i]
		Say(format('  %s x%d |cff808080(%s)|r: reagents fetch %s, the craft %s = |cff00ff00+%s|r each',
			Link(row.recipe.makes), row.times, row.profession, Money(row.raw), Money(row.output), Money(row.gain)))
	end

	if #rows == 0 then
		Say('  |cff808080nothing in your bags gains from being crafted first. Recipes can share a reagent, so each line counts it in full.|r')
	end
end)


--[[ /obsolete market ]]--

local function ItemFrom(input)
	return ObsoleteMats:ItemIDFromLink(input) or tonumber(input)
end

local function LadderLine(itemID, qty, duration)
	local parts = {}

	for _, step in ipairs(Market:Ladder(itemID, qty, duration) or {}) do
		if step.chance then
			local label = step.step < 0 and 'undercut' or format('+%d%%', math.floor(step.step * 100 + 0.5))
			parts[#parts + 1] = format('%s %s', label, Percent(step.chance))
		end
	end

	return #parts > 0 and table.concat(parts, ' · ') or nil
end

ObsoleteMats:RegisterCommand('market', function(input)
	local itemID = ItemFrom(input)

	if not itemID then
		Title('shift-click an item into |cffffd200/obsolete market|r.')

		return
	end

	local qty = math.max(1, C_Item.GetItemCount(itemID))
	Title(format('%s, %d held', Link(itemID), C_Item.GetItemCount(itemID)))

	local low, age, source = Market:AuctionPrice(itemID)
	local sell, buy = Market:VendorSell(itemID), Market:VendorBuy(itemID)
	Say(format('  lowest listing %s |cff808080(%s, %s)|r · vendor pays %s%s',
		low and Money(low) or 'unknown', source or 'no data', Age(age), sell and Money(sell) or 'nothing',
		buy and (' · vendor sells for ' .. Money(buy)) or ''))

	local book = Market:Book(itemID)
	if book and book.rows[1] then
		local within10, within25, total = 0, 0, 0
		for _, row in ipairs(book.rows) do
			total = total + row[2]
			if row[1] <= book.rows[1][1] * 1.10 then within10 = within10 + row[2] end
			if row[1] <= book.rows[1][1] * 1.25 then within25 = within25 + row[2] end
		end
		Say(format('  book %s: %d listed%s, %d within +10%%, %d within +25%%',
			Age((GetServerTime() - book.at) / 3600), total, book.partial and '+' or '', within10, within25))
	else
		Say('  |cff808080no order book yet: search it at the auction house, or run /obsolete scan there.|r')
	end

	local rate, n, hours = Market:Demand(itemID)
	if rate then
		Say(format('  demand about %.1f per hour |cff808080(%d intervals over %d hours)|r', rate, n, math.floor(hours + 0.5)))

		for duration, hoursLong in ipairs(Market.HOURS) do
			local line = LadderLine(itemID, qty, duration)
			if line then
				Say(format('  %d sell within %dh: %s', qty, hoursLong, line))
			end
		end
	else
		Say('  |cff808080demand not measured yet: needs two scans at least a few minutes apart, better hours apart.|r')
	end

	local verdict, auction, vendor, best, guessed = Market:Verdict(itemID, qty)
	if verdict then
		Say(format('  %s: posting is worth %s%s, a vendor pays %s',
			verdict == 'AUCTION' and '|cff00ff00auction it|r' or '|cffffd200vendor it|r',
			Money(auction), guessed and ' |cff808080(even odds assumed)|r'
				or best and format(' at %s for %dh', Money(best.price), Market.HOURS[best.duration]) or '',
			Money(vendor)))
	end

	for _, scope in ipairs({{'this item', Market:History(itemID)}, {'all items', Market:History()}}) do
		local label, history = scope[1], scope[2]
		local parts = {}
		for i, band in ipairs(history) do
			if band.posted > 0 then
				parts[#parts + 1] = format('%s %d/%d', Market.BANDS[i].label, band.sold, band.posted)
			end
		end
		if #parts > 0 then
			Say(format('  your sales, %s (sold/posted units): %s', label, table.concat(parts, ' · ')))
		end
	end
end)


--[[ Tooltip ]]--

-- Whether a stack in your bags is better posted than sold to a merchant.
function ObsoleteMats:BetterAtAuction(itemID)
	return Market:Verdict(itemID, math.max(1, C_Item.GetItemCount(itemID))) == 'AUCTION'
end

-- Called from the item tooltip in Bags.lua. Says nothing when no price is known.
function ObsoleteMats:AddMarketLines(tooltip, itemID, status)
	local low, age = Market:AuctionPrice(itemID)

	if not low then
		return
	end

	local sell = Market:VendorSell(itemID)
	tooltip:AddLine(format('|cff808080AH|r %s |cff808080(%s) · vendor|r %s', Money(low), Age(age), sell and Money(sell) or '-'))

	local qty = math.max(1, C_Item.GetItemCount(itemID))
	local line = LadderLine(itemID, qty, Market.DEFAULT_DURATION)

	if line then
		tooltip:AddLine(format('|cff808080%d sell in 24h:|r %s', qty, line))
	end

	if status then
		local verdict, auction, vendor, _, guessed = Market:Verdict(itemID, qty)

		if verdict == 'AUCTION' then
			tooltip:AddLine(format('|cff00ff00Auction it|r |cff808080-- worth ~%s against %s from a vendor%s|r',
				Money(auction), Money(vendor), guessed and ', even odds assumed' or ''))
		elseif verdict == 'VENDOR' then
			tooltip:AddLine('|cffffd200Vendor it|r |cff808080-- posting would not beat the merchant|r')
		end
	end
end

--[[
ObsoleteMats -- the market (WoW Forever).

What an item is worth and how likely it is to sell, which turns "finished with"
into "and here is what to do with it".

Prices come from Auctionator when it is installed: its scan database for the
auction house, and its merchant cache for what a vendor charges. Everything else
here is measured by ObsoleteMats itself, from order books captured whenever an
item is searched at the auction house (Auction.lua).

The model, in one place:

	Forever's auction house sells stackable goods as commodities. A buyer never
	picks a seller; a purchase always takes the cheapest units first. So a
	listing sells once buyers have bought every unit priced at or below it, and
	the chance of that within the listing's duration depends on two numbers:
	how many units sit ahead of it, read off one order book, and how many units
	buyers take per hour, read off how fast the cheap end of the book empties
	between two snapshots.

	Purchases are treated as a Poisson stream at the measured rate. Real buyers
	come in lumps and other sellers undercut after you post, so the chances
	here lean optimistic. Your own sold and expired mail keeps a record of how
	listings at each price premium actually did, for comparison.

	A listing's worth is the chance it sells, times what it pays after the
	house's cut, less the deposit lost when it does not. The deposit comes
	back when a listing sells.
--]]

local Market = {}
ObsoleteMats.Market = Market

local CALLER = 'ObsoleteMats'

-- The house keeps this share of every sale. No API reports it, so it is a
-- setting rather than a measurement.
Market.CUT = 0.05

-- Listing durations, indexed the way C_AuctionHouse takes them.
Market.HOURS = {12, 24, 48}
Market.DEFAULT_DURATION = 2

-- Until the house has quoted a deposit, one is estimated as this share of the
-- vendor price per unit. Each quote replaces the estimate for its duration.
local DEPOSIT_GUESS = {0.15, 0.30, 0.60}

-- Two snapshots closer than this say nothing about demand, and two further
-- apart than the longest listing cannot be compared at all.
local BASELINE_MIN_SECONDS = 180
local BASELINE_MAX_SECONDS = 48 * 3600

-- Demand is pooled over this many observed hours; older hours fade out.
local DEMAND_WINDOW_HOURS = 240

local MAX_ROWS = 60
local BOOK_MAX_AGE = 14 * 86400
local MAX_POSTS = 300

-- Auctionator's price stands in for the lowest listing once our own book is
-- older than this.
local BOOK_FRESH = 6 * 3600

-- Premium bands for your own history, by how far above the lowest listing a
-- post went up.
Market.BANDS = {
	{limit = 0.0001, label = 'at or below lowest'},
	{limit = 0.10, label = 'up to +10%'},
	{limit = 0.25, label = '+10 to 25%'},
	{limit = 0.50, label = '+25 to 50%'},
	{limit = math.huge, label = 'over +50%'},
}

-- The prices a listing is weighed at: undercut by one copper, or a premium
-- over the lowest listing.
Market.LADDER = {-1, 0.10, 0.25, 0.50}

local function Now()
	return GetServerTime()
end


--[[ Storage ]]--

-- Account-wide, one market per realm and faction, as Auctionator files them.
local function Store()
	ObsoleteMats_Market = ObsoleteMats_Market or {}
	local db = ObsoleteMats_Market
	db.deposit = db.deposit or {}
	db.realms = db.realms or {}

	local key = (GetNormalizedRealmName() or '?') .. ' ' .. (UnitFactionGroup('player') or '?')
	local realm = db.realms[key]

	if not realm then
		realm = {books = {}, demand = {}, posts = {}, mail = {}}
		db.realms[key] = realm
	end

	return realm, db
end

Market.Store = Store


--[[ Prices ]]--

-- Auctionator's public API, when Auctionator is loaded.
local function AuctionatorAPI()
	local addon = Auctionator

	return addon and addon.API and addon.API.v1
end

-- Lowest listing: our own book while it is fresh, Auctionator's after that.
-- Returns the price, its age in hours (nil if unknown), and where it came from.
function Market:AuctionPrice(itemID)
	local book = self:Book(itemID)

	if book and book.rows[1] and Now() - book.at < BOOK_FRESH then
		return book.rows[1][1], (Now() - book.at) / 3600, 'scan'
	end

	local api = AuctionatorAPI()
	local price = api and api.GetAuctionPriceByItemID(CALLER, itemID)

	if price and price > 0 then
		local days = api.GetAuctionAgeByItemID(CALLER, itemID)
		return price, days and days * 24, 'Auctionator'
	end
end

-- What a merchant pays you.
function Market:VendorSell(itemID)
	local price = select(11, C_Item.GetItemInfo(itemID))

	return price and price > 0 and price or nil
end

-- What a merchant charges, as Auctionator saw it. Only items a merchant stocks
-- without limit are recorded there, which is exactly the thread and vials a
-- recipe buys.
function Market:VendorBuy(itemID)
	local api = AuctionatorAPI()

	return api and api.GetVendorPriceByItemID(CALLER, itemID)
end

-- What a reagent costs you: the cheaper of buying it out or buying it in.
function Market:Cost(itemID)
	local ah, buy = self:AuctionPrice(itemID), self:VendorBuy(itemID)

	if ah and buy then
		return math.min(ah, buy), ah <= buy and 'AH' or 'vendor'
	end

	return ah or buy, ah and 'AH' or buy and 'vendor' or nil
end

-- What one unit you hold is worth if sold: the better of a vendor or the house
-- after its cut, weighted by the chance it sells when that is known.
function Market:SaleValue(itemID)
	local vendor = self:VendorSell(itemID) or 0
	local low = self:AuctionPrice(itemID)

	if not low then
		return vendor, 'vendor'
	end

	local chance = self:SellChance(itemID, low, 1, self.DEFAULT_DURATION)
	local auction = low * (1 - self.CUT) * (chance or 1)

	if auction > vendor then
		return auction, chance and 'AH' or 'AH~'
	end

	return vendor, 'vendor'
end


--[[ Deposit ]]--

local AuctionOpen

function Market:SetAuctionOpen(open)
	AuctionOpen = open and true or nil
end

function Market:IsAuctionOpen()
	return AuctionOpen
end

-- The deposit for listing a quantity for a duration. Exact while the house is
-- open; otherwise estimated from the last quote's ratio to the vendor price.
-- The second return says whether the figure came from the house.
function Market:Deposit(itemID, quantity, duration)
	local _, db = Store()
	local vendor = self:VendorSell(itemID) or 0

	if AuctionOpen then
		local quoted = C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)

		if quoted then
			if vendor > 0 then
				db.deposit[duration] = quoted / (vendor * quantity)
			end

			return quoted, true
		end
	end

	local share = db.deposit[duration] or DEPOSIT_GUESS[duration]

	return math.floor(vendor * quantity * share + 0.5), false
end


--[[ Order books and demand ]]--

--[[
A snapshot is {at, rows, partial}. Each row is {unitPrice, quantity, secondsLeft},
cheapest first, with your own units already taken out: buying or cancelling your
own listings is not market demand.

Between two snapshots, the units buyers took are the ones that were cheaper
than anything left, plus whatever the new cheapest price lost. A row that would
have run out of time in between is set aside rather than counted, because it
expired rather than sold. Cancellations by other sellers still read as sales,
and a cheaper listing that arrived and sold between snapshots is never seen, so
the two errors pull in opposite directions.
--]]
local function Consumed(old, new, elapsed)
	local newMin = new.rows[1] and new.rows[1][1]
	local consumed, oldAtMin, newAtMin = 0, 0, 0

	for _, row in ipairs(old.rows) do
		if (row[3] or math.huge) > elapsed then
			if not newMin or row[1] < newMin then
				consumed = consumed + row[2]
			elseif row[1] == newMin then
				oldAtMin = oldAtMin + row[2]
			end
		end
	end

	for _, row in ipairs(new.rows) do
		if row[1] == newMin then
			newAtMin = newAtMin + row[2]
		end
	end

	return consumed + math.max(0, oldAtMin - newAtMin)
end

Market.Consumed = Consumed

function Market:RecordBook(itemID, rows, partial, at)
	at = at or Now()
	local realm = Store()

	table.sort(rows, function(a, b) return a[1] < b[1] end)
	while #rows > MAX_ROWS do
		tremove(rows)
	end

	local snap = {at = at, rows = rows, partial = partial and true or nil}
	local book = realm.books[itemID]

	if not book then
		realm.books[itemID] = {base = snap, latest = snap}

		return
	end

	local elapsed = at - book.base.at

	if elapsed < 0 or elapsed > BASELINE_MAX_SECONDS then
		book.base = snap
	elseif elapsed >= BASELINE_MIN_SECONDS then
		local demand = realm.demand[itemID] or {units = 0, hours = 0, n = 0}

		demand.units = demand.units + Consumed(book.base, snap, elapsed)
		demand.hours = demand.hours + elapsed / 3600
		demand.n = demand.n + 1
		demand.at = at

		if demand.hours > DEMAND_WINDOW_HOURS then
			local keep = DEMAND_WINDOW_HOURS / demand.hours
			demand.units, demand.hours = demand.units * keep, DEMAND_WINDOW_HOURS
		end

		realm.demand[itemID] = demand
		book.base = snap
	end

	book.latest = snap
end

function Market:Book(itemID)
	local book = Store().books[itemID]
	local latest = book and book.latest

	if latest and Now() - latest.at <= BOOK_MAX_AGE then
		return latest
	end
end

-- Units per hour buyers take, how many intervals that rests on, and how many
-- hours. Nothing until at least one interval has been observed.
function Market:Demand(itemID)
	local demand = Store().demand[itemID]

	if demand and demand.n > 0 and demand.hours > 0 then
		return demand.units / demand.hours, demand.n, demand.hours
	end
end

-- Units that would sell before yours at this price. Listings at the same price
-- count as ahead, since they were there first. The second return is true when
-- the book was only partly loaded and the price lies past what was seen, so the
-- count is a floor.
function Market:Ahead(itemID, price)
	local book = self:Book(itemID)

	if not book then
		return
	end

	local ahead, last = 0, nil

	for _, row in ipairs(book.rows) do
		if row[1] <= price then
			ahead = ahead + row[2]
		end

		last = row[1]
	end

	return ahead, book.partial and last ~= nil and price > last or false
end


--[[ Sell chance ]]--

-- Standard normal CDF, from the Abramowitz and Stegun erf approximation.
local function Phi(z)
	local x = math.abs(z) / math.sqrt(2)
	local t = 1 / (1 + 0.3275911 * x)
	local erf = 1 - ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * math.exp(-x * x)

	return z >= 0 and (1 + erf) / 2 or (1 - erf) / 2
end

-- P(N >= k) for N ~ Poisson(mean): exact for small means, the normal
-- approximation with continuity correction for large ones.
function Market.PoissonAtLeast(k, mean)
	if k <= 0 then
		return 1
	elseif mean <= 0 then
		return 0
	elseif mean >= 50 then
		return math.max(0, math.min(1, 1 - Phi((k - 0.5 - mean) / math.sqrt(mean))))
	end

	local term, below = math.exp(-mean), 0

	for i = 0, k - 1 do
		below = below + term
		term = term * mean / (i + 1)

		if i > mean and term < 1e-12 then
			break
		end
	end

	return math.max(0, math.min(1, 1 - below))
end

-- The chance a listing of qty at price sells out within the duration, the
-- floor flag from Ahead, and how many demand intervals it rests on.
function Market:SellChance(itemID, price, qty, duration)
	local rate, n = self:Demand(itemID)
	local ahead, floor = self:Ahead(itemID, price)

	if not rate or not ahead then
		return
	end

	return Market.PoissonAtLeast(ahead + qty, rate * self.HOURS[duration]), floor, n
end

-- What posting is worth on average: paid in full when it sells, less the
-- house's cut, and the deposit lost when it does not.
function Market:ListingValue(itemID, price, qty, duration)
	local deposit = self:Deposit(itemID, qty, duration)
	local chance, floor = self:SellChance(itemID, price, qty, duration)

	if not chance then
		return nil, nil, deposit
	end

	return chance * price * qty * (1 - self.CUT) - (1 - chance) * deposit, chance, deposit, floor
end

-- The prices of the ladder, each with its chance and worth.
function Market:Ladder(itemID, qty, duration)
	local low = self:AuctionPrice(itemID)

	if not low then
		return
	end

	local steps = {}

	for _, step in ipairs(self.LADDER) do
		local price = step < 0 and math.max(1, low - 1) or math.floor(low * (1 + step) + 0.5)
		local value, chance = self:ListingValue(itemID, price, qty, duration)

		steps[#steps + 1] = {step = step, price = price, chance = chance, value = value}
	end

	return steps
end

-- The best listing over every rung and duration, once demand is known.
function Market:BestListing(itemID, qty)
	local best

	for duration = 1, #self.HOURS do
		for _, step in ipairs(self:Ladder(itemID, qty, duration) or {}) do
			if step.value and (not best or step.value > best.value) then
				best = step
				best.duration = duration
			end
		end
	end

	return best
end

--[[
Whether a stack is better sold to a merchant or posted. Until demand has been
measured, the house is given an even chance at its lowest price, and the fifth
return says the verdict rests on that guess. A post has to beat the vendor by a
tenth, and by at least 50 copper, to be worth the trip.

Returns 'AUCTION' or 'VENDOR', the posted worth, the vendor worth, the best
listing (when demand is known) and whether the auction side was guessed.
--]]
function Market:Verdict(itemID, qty)
	qty = qty or 1
	local vendor = (self:VendorSell(itemID) or 0) * qty
	local low = self:AuctionPrice(itemID)

	if not low then
		return
	end

	local best = self:BestListing(itemID, qty)
	local auction, guessed

	if best then
		auction = best.value
	else
		local deposit = self:Deposit(itemID, qty, self.DEFAULT_DURATION)
		auction, guessed = 0.5 * low * qty * (1 - self.CUT) - 0.5 * deposit, true
	end

	local margin = math.max(vendor * 0.10, 50)

	return auction > vendor + margin and 'AUCTION' or 'VENDOR', auction, vendor, best, guessed
end


--[[ Your own listings ]]--

local function Band(premium)
	for i, band in ipairs(Market.BANDS) do
		if premium <= band.limit then
			return i
		end
	end
end

function Market:RecordPost(itemID, qty, price, duration)
	local realm = Store()
	local low = self:AuctionPrice(itemID)

	realm.posts[#realm.posts + 1] = {
		id = itemID,
		name = C_Item.GetItemNameByID(itemID),
		qty = qty,
		price = price,
		dur = duration,
		at = Now(),
		premium = low and low > 0 and price / low - 1 or nil,
		ahead = (self:Ahead(itemID, price - 1)),
		sold = 0,
	}

	while #realm.posts > MAX_POSTS do
		tremove(realm.posts, 1)
	end
end

--[[
Outcomes come from the mailbox, which hears about every sale and expiry, even
those that happened while you were offline. A commodity post can sell in pieces,
one mail per buyer, so a sale mail is matched to the oldest open post of that
item whose price it divides into, and adds the units it paid for. An expiry
mail closes the oldest open post of that item.
--]]
function Market:RecordSaleMail(name, money)
	local realm = Store()
	local fallback

	for _, post in ipairs(realm.posts) do
		if not post.closed and post.name == name then
			local net = post.price * (1 - self.CUT)
			local units = net > 0 and money / net or 0
			local whole = math.floor(units + 0.5)

			fallback = fallback or post

			if whole >= 1 and whole <= post.qty - post.sold and math.abs(units - whole) <= 0.02 * whole + 0.01 then
				post.sold = post.sold + whole
				post.closed = post.sold >= post.qty or nil

				return post
			end
		end
	end

	if fallback then
		fallback.sold = fallback.qty
		fallback.closed = true
	end

	return fallback
end

function Market:RecordExpiryMail(name)
	for _, post in ipairs(Store().posts) do
		if not post.closed and post.name == name then
			post.closed = true

			return post
		end
	end
end

-- Units posted and sold in each premium band, over closed posts. For one item,
-- or for everything when itemID is nil.
function Market:History(itemID)
	local bands = {}

	for i = 1, #self.BANDS do
		bands[i] = {posted = 0, sold = 0}
	end

	for _, post in ipairs(Store().posts) do
		if post.closed and post.premium and (not itemID or post.id == itemID) then
			local band = bands[Band(post.premium)]
			band.posted = band.posted + post.qty
			band.sold = band.sold + post.sold
		end
	end

	return bands
end


--[[ Display ]]--

function Market.Money(copper)
	copper = math.floor((copper or 0) + 0.5)

	if copper < 0 then
		return '-' .. C_CurrencyInfo.GetCoinTextureString(-copper)
	end

	return C_CurrencyInfo.GetCoinTextureString(copper)
end

function Market.Age(hours)
	if not hours then
		return 'age unknown'
	elseif hours < 1 then
		return 'just now'
	elseif hours < 48 then
		return format('%dh ago', math.floor(hours))
	end

	return format('%dd ago', math.floor(hours / 24))
end

function Market.Percent(chance)
	return chance and format('%d%%', math.floor(chance * 100 + 0.5)) or '?'
end

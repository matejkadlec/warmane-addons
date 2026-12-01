--[[
ObsoleteMats -- the auction house side (WoW Forever).

Three things happen here, all of them passively except /obsolete scan:

	Order books. Whenever anything searches a commodity -- the Blizzard sell
	frame, Auctionator, or /obsolete scan -- the results are read and handed to
	Market.lua, which keeps the book and measures demand between snapshots.

	Your posts. Each listing you make is recorded with its price, its premium
	over the lowest listing, and how much stood ahead of it.

	Outcomes. Sale and expiry mail closes those records, so the history of how
	your own listings did builds up without any effort.
--]]

local Market = ObsoleteMats.Market
local PREFIX = '|cffffd200Obsolete Mats|r '

local function Say(text)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. text)
end


--[[ Order books ]]--

-- A search loads in pages and reports each one, so a book is read once, a
-- frame after its last page arrived.
local Pending = {}

local function ReadBook(itemID)
	Pending[itemID] = nil

	local rows = {}

	for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)

		if result then
			local others = result.quantity - (result.numOwnerItems or 0)

			if others > 0 then
				rows[#rows + 1] = {result.unitPrice, others, result.timeLeftSeconds}
			end
		end
	end

	Market:RecordBook(itemID, rows, not C_AuctionHouse.HasFullCommoditySearchResults(itemID))
end

local function BookChanged(itemID)
	if itemID and not Pending[itemID] then
		Pending[itemID] = true
		C_Timer.After(0, function()
			ReadBook(itemID)
		end)
	end
end


--[[ /obsolete scan ]]--

--[[
Searches every item the advice could use, one at a time, as fast as the house's
own throttle allows. Run it once when you arrive and again on a later visit: one
pass gives books, and the gap between two passes is what demand is measured
from.

What is searched: stackable items in your bags first, then every reagent and
product of the recipes read from your windows. Soulbound items cannot be
listed and are skipped.
--]]
local SORTS = {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}}
local MAX_SCAN = 200

local Queue, Ticker, Total = {}, nil, 0

local function StopScan(message)
	if Ticker then
		Ticker:Cancel()
		Ticker = nil
	end

	Queue = {}

	if message then
		Say(message)
	end
end

local function Stackable(itemID)
	local stack = select(8, C_Item.GetItemInfo(itemID))

	return not stack or stack > 1
end

function ObsoleteMats:ScanList()
	local list, seen = {}, {}

	local function Add(itemID)
		if itemID and not seen[itemID] and #list < MAX_SCAN then
			seen[itemID] = true

			if Stackable(itemID) then
				list[#list + 1] = itemID
			end
		end
	end

	for bag = Enum.BagIndex.Backpack, NUM_TOTAL_BAG_FRAMES do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)

			if info and info.itemID and not info.isBound then
				Add(info.itemID)
			end
		end
	end

	for _, recipes in pairs(ObsoleteMats_Crafts or {}) do
		for _, recipe in ipairs(recipes) do
			Add(recipe.makes)

			for _, itemID in ipairs(recipe.eats) do
				Add(itemID)
			end
		end
	end

	return list
end

local function Step()
	if not Market:IsAuctionOpen() then
		return StopScan(format('scan stopped at %d of %d: the auction house closed.', Total - #Queue, Total))
	end

	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		return
	end

	local itemID = tremove(Queue, 1)

	if not itemID then
		return StopScan(format('scanned %d items. Scan again on a later visit and demand can be measured.', Total))
	end

	C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID), SORTS, true)

	local done = Total - #Queue
	if done % 25 == 0 then
		Say(format('scanning... %d of %d', done, Total))
	end
end

ObsoleteMats:RegisterCommand('scan', function()
	if not Market:IsAuctionOpen() then
		Say('open the auction house first, then |cffffd200/obsolete scan|r.')

		return
	end

	if Ticker then
		return StopScan('scan cancelled.')
	end

	Queue = ObsoleteMats:ScanList()
	Total = #Queue

	if Total == 0 then
		Say('nothing to scan yet: open your profession windows once so their recipes are known.')

		return
	end

	Say(format('scanning %d items, about %d seconds. |cffffd200/obsolete scan|r again cancels.', Total, math.ceil(Total * 1.5)))
	Ticker = C_Timer.NewTicker(1.5, Step)
end)


--[[ Your posts ]]--

--[[
A post goes through PostCommodity, and through ConfirmPostCommodity as well
when the house asks for confirmation (an unusual price, say). A hook cannot see
which of them actually listed it, so each records the post as pending, and only
the house's own word that an auction was created commits it.
--]]
local PendingPost

local function Pend(location, duration, quantity, price)
	local itemID = location and C_Item.GetItemID(location)

	if itemID then
		PendingPost = {itemID, quantity, price, duration}
	end
end

hooksecurefunc(C_AuctionHouse, 'PostCommodity', Pend)
hooksecurefunc(C_AuctionHouse, 'ConfirmPostCommodity', Pend)

local function Commit()
	if PendingPost then
		Market:RecordPost(unpack(PendingPost))
		PendingPost = nil
	end
end


--[[ Outcomes from mail ]]--

-- A format string such as 'Auction successful: %s' as a pattern capturing the
-- item name.
local function Pattern(formatString)
	return '^' .. formatString:gsub('([%(%)%.%%%+%-%*%?%[%]%^%$])', '%%%1'):gsub('%%%%s', '(.+)') .. '$'
end

local SOLD = Pattern(AUCTION_SOLD_MAIL_SUBJECT)
local EXPIRED = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT)
local CREATED = ERR_AUCTION_STARTED

ObsoleteMats.MailPatterns = {sold = SOLD, expired = EXPIRED}

-- A mail is read every time the inbox is, so each is counted once. Subject and
-- money together tell mails apart well enough; two sales of the same item for
-- exactly the same money would count as one.
local function ReadMail()
	local realm = Market.Store()
	local now = GetServerTime()

	for index = 1, GetInboxNumItems() do
		local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
		local key = subject and (subject .. '|' .. (money or 0))

		if key and not realm.mail[key] then
			local sold, expired = strmatch(subject, SOLD), strmatch(subject, EXPIRED)

			if sold or expired then
				-- Remembered until the mail itself would have gone.
				realm.mail[key] = now + (daysLeft or 30) * 86400

				if sold then
					Market:RecordSaleMail(sold, money or 0)
				else
					Market:RecordExpiryMail(expired)
				end
			end
		end
	end

	for key, until_ in pairs(realm.mail) do
		if until_ < now then
			realm.mail[key] = nil
		end
	end
end


--[[ Events ]]--

local Watcher = CreateFrame('Frame')
Watcher:RegisterEvent('AUCTION_HOUSE_SHOW')
Watcher:RegisterEvent('AUCTION_HOUSE_CLOSED')
Watcher:RegisterEvent('COMMODITY_SEARCH_RESULTS_UPDATED')
Watcher:RegisterEvent('COMMODITY_SEARCH_RESULTS_ADDED')
Watcher:RegisterEvent('AUCTION_HOUSE_AUCTION_CREATED')
Watcher:RegisterEvent('CHAT_MSG_SYSTEM')
Watcher:RegisterEvent('MAIL_INBOX_UPDATE')
Watcher:SetScript('OnEvent', function(_, event, ...)
	if event == 'AUCTION_HOUSE_SHOW' then
		Market:SetAuctionOpen(true)
	elseif event == 'AUCTION_HOUSE_CLOSED' then
		Market:SetAuctionOpen(false)
		PendingPost = nil
	elseif event == 'COMMODITY_SEARCH_RESULTS_UPDATED' or event == 'COMMODITY_SEARCH_RESULTS_ADDED' then
		BookChanged(...)
	elseif event == 'AUCTION_HOUSE_AUCTION_CREATED' then
		Commit()
	elseif event == 'CHAT_MSG_SYSTEM' then
		if ... == CREATED then
			Commit()
		end
	elseif event == 'MAIL_INBOX_UPDATE' then
		ReadMail()
	end
end)

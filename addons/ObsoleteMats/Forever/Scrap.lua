--[[
ObsoleteMats -- Scrap support (WoW Forever).

On Warmane this bridge lived inside a backported Scrap. Current upstream Scrap
already runs on Forever, so this side does the bridging instead, and Scrap
itself is left as its author ships it.

Scrap asks IsFiltered whenever an item is neither on the player's list nor
explicitly taken off it. So adding the answer there keeps the player's own say
over Scrap's: anything they unmarked by hand stays unmarked, however finished
with it is.

Only reagents a merchant actually buys, and that the auction house would not
clearly pay more for, are handed over. Enchanting output
carries no vendor price, and Scrap destroys junk nobody will pay for, so it is
flagged in the bags and left there. /obsolete scrap turns the bridge off, which
on Warmane was an option in Scrap's own menu.
--]]

local Hooked

-- Nor is anything the auction house would clearly pay more for: Scrap sells at
-- the merchant, so a stack worth posting is left for you to post. Without
-- prices there is no such verdict and the merchant gets it, as before.
function ObsoleteMats:IsScrap(itemID)
	if ObsoleteMats_NoScrap or not itemID then
		return
	end

	if not (self:GetStatus(itemID) and self:IsVendorable(itemID)) then
		return
	end

	if self.BetterAtAuction and self:BetterAtAuction(itemID) then
		return
	end

	return true
end

local function Hook()
	if Hooked or not (Scrap and Scrap.IsFiltered and Scrap.SendSignal) then
		return
	end

	Hooked = true

	local IsFiltered = Scrap.IsFiltered
	function Scrap:IsFiltered(id, ...)
		return IsFiltered(self, id, ...) or ObsoleteMats:IsScrap(id)
	end

	-- Whatever moves an answer here moves Scrap's list too: its merchant button
	-- and bag highlights redraw on this signal.
	ObsoleteMats:RegisterBagUpdater(function()
		Scrap:SendSignal('LIST_CHANGED')
	end)
end


--[[ Load ]]--

if Scrap and Scrap.IsFiltered then
	Hook()
else
	local loader = CreateFrame('Frame')
	loader:RegisterEvent('ADDON_LOADED')
	loader:SetScript('OnEvent', function()
		if Scrap and Scrap.IsFiltered then
			Hook()
			loader:UnregisterEvent('ADDON_LOADED')
		end
	end)
end

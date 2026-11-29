--[[
ObsoleteMats -- bag marking (WoW Forever).

Outlines finished-with reagents in the bag and bank frames, and explains itself
on the item tooltip.

The outline is four solid-colour textures rather than a glow. A glow texture
blends with whatever icon sits beneath it, so one red came out orange over a
bright icon and near-white over a pale one; a flat fill is the colour it was
given, over anything. Anchoring each side to the button's own corners also
means the outline tracks the slot's size instead of a size captured once.

It is drawn on textures of its own rather than on Blizzard's IconBorder or
IconOverlay. The client clears and recolours those on every update, so marking
them would be a fight that ObsoleteMats loses every time a bag refreshes.
--]]

local BORDER_THICKNESS = 2

-- The outline says how done the item is, matching the recipe colour it came
-- from: red once nothing is left to gain, yellow while the last recipe is
-- still green and paying out the odd point. What to do with it afterwards is
-- on the tooltip, since it is a different question.
local COLORS = {
	DONE   = {0.90, 0.15, 0.15}, -- red:    best remaining recipe is grey
	ALMOST = {1.00, 0.82, 0.00}, -- yellow: best remaining recipe is green
}

local LABELS = {
	DONE   = '|cffff5555Finished with|r',
	ALMOST = '|cffffd200Nearly finished with|r',
}

local DISPOSAL = {
	[true]  = 'a merchant will buy it',
	[false] = 'auction house only -- no vendor buys it',
}

local Borders = {}


--[[ Marking ]]--

local function CreateBorder(button)
	local border = {}

	for i = 1, 4 do
		border[i] = button:CreateTexture(nil, 'OVERLAY', nil, 7)
	end

	local top, bottom, left, right = unpack(border)

	top:SetPoint('TOPLEFT', button, 'TOPLEFT')
	top:SetPoint('TOPRIGHT', button, 'TOPRIGHT')
	top:SetHeight(BORDER_THICKNESS)

	bottom:SetPoint('BOTTOMLEFT', button, 'BOTTOMLEFT')
	bottom:SetPoint('BOTTOMRIGHT', button, 'BOTTOMRIGHT')
	bottom:SetHeight(BORDER_THICKNESS)

	left:SetPoint('TOPLEFT', button, 'TOPLEFT')
	left:SetPoint('BOTTOMLEFT', button, 'BOTTOMLEFT')
	left:SetWidth(BORDER_THICKNESS)

	right:SetPoint('TOPRIGHT', button, 'TOPRIGHT')
	right:SetPoint('BOTTOMRIGHT', button, 'BOTTOMRIGHT')
	right:SetWidth(BORDER_THICKNESS)

	return border
end

-- Item IDs arrive already resolved: replacement bag addons can show another
-- character's cached bags, where the container API would answer for the wrong
-- one, and what the slot itself holds is the only honest source.
function ObsoleteMats:MarkButton(button, itemID)
	local border = Borders[button]
	local status = not ObsoleteMats_Disabled and itemID and self:GetStatus(itemID)

	if not status then
		if border then
			for i = 1, 4 do
				border[i]:Hide()
			end
		end

		return
	end

	if not border then
		border = CreateBorder(button)
		Borders[button] = border
	end

	local r, g, b = unpack(COLORS[status])
	for i = 1, 4 do
		border[i]:SetColorTexture(r, g, b)
		border[i]:Show()
	end
end


--[[ Bags ]]--

--[[
Every bag frame draws its slots in UpdateItems, and so does the combined
backpack, which shows all five bags in one frame. Each slot knows its own bag,
so in the combined frame a single pass covers buttons from different bags.

The frames are hooked one by one rather than through ContainerFrameMixin. Their
XML copies the mixin's methods onto each frame when it is built, so by the time
any addon loads, replacing the method on the mixin would reach no frame at all.
--]]
local Containers = {}

local function MarkContainer(frame)
	for _, button in frame:EnumerateValidItems() do
		ObsoleteMats:MarkButton(button, C_Container.GetContainerItemID(button:GetBagID(), button:GetID()))
	end
end

local function HookContainers()
	if #Containers > 0 then
		return
	end

	for i = 1, NUM_CONTAINER_FRAMES do
		Containers[#Containers + 1] = _G['ContainerFrame' .. i]
	end

	Containers[#Containers + 1] = ContainerFrameCombinedBags

	for _, frame in ipairs(Containers) do
		hooksecurefunc(frame, 'UpdateItems', MarkContainer)
	end
end

ObsoleteMats:RegisterBagUpdater(function()
	for _, frame in ipairs(Containers) do
		if frame:IsShown() then
			MarkContainer(frame)
		end
	end
end)


--[[ Bank ]]--

--[[
Forever's bank is a single panel of pooled buttons, one per slot of whichever
bank tab is selected. The bank tabs are ordinary containers with bag IDs of
their own, Enum.BagIndex.CharacterBankTab_1 onwards. There is no main bank
container any more, and the -1 that used to mean the bank now means the
keyring.

The pool builds its buttons from CamelotBankItemButtonTemplate the first time
the bank opens, which is long after addons load. So hooking the template's
mixin here does reach every bank button. Each button caches its slot in
itemInfo on every Refresh.
--]]
if CamelotBankPanelItemButtonMixin then
	hooksecurefunc(CamelotBankPanelItemButtonMixin, 'Refresh', function(button)
		ObsoleteMats:MarkButton(button, button.itemInfo and button.itemInfo.itemID)
	end)

	ObsoleteMats:RegisterBagUpdater(function()
		if BankPanel and BankPanel:IsVisible() then
			for button in BankPanel:EnumerateValidItems() do
				ObsoleteMats:MarkButton(button, button.itemInfo and button.itemInfo.itemID)
			end
		end
	end)
end


--[[ Tooltip ]]--

--[[
OnTooltipSetItem is gone. The client builds item tooltips from data and offers a
post-call for each tooltip type, which runs after the lines are in and before
the tooltip is shown, so nothing here needs to call Show itself. Only the main
tooltip is annotated, as before: comparison and link tooltips are left clean.
--]]
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
	local itemID = tooltip == GameTooltip and data and data.id

	if not itemID then
		return
	end

	-- Worth saying out loud, or a kept item looks like one nothing knows about.
	if ObsoleteMats:IsKept(itemID) then
		tooltip:AddLine('|cff00ff00Kept on purpose|r |cff808080-- /obsolete keep to release it|r')

		return
	end

	local status = ObsoleteMats:GetStatus(itemID)

	if status then
		local vendorable = ObsoleteMats:IsVendorable(itemID) and true or false

		tooltip:AddLine(LABELS[status] .. ' -- ' .. DISPOSAL[vendorable])
		tooltip:AddLine('|cff808080' .. ObsoleteMats:Describe(itemID) .. '|r')

		-- Selling one of these takes whatever is inside with it.
		if ObsoleteMats:LockHoldsLoot(itemID) then
			tooltip:AddLine('|cffff2020Still holds loot -- open it before selling|r')
		end
	end

	-- Prices, sell chances and, for finished items, whether to post or vendor:
	-- Advisor.lua. Any item with a known price gets the first two.
	if ObsoleteMats.AddMarketLines then
		ObsoleteMats:AddMarketLines(tooltip, itemID, status)
	end
end)


--[[ Load ]]--

-- The bag frames are built with the rest of Blizzard's UI, before any addon
-- loads. Should one ever arrive late, the hooks wait for login instead.
if ContainerFrame1 and ContainerFrameCombinedBags then
	HookContainers()
else
	EventUtil.ContinueOnPlayerLogin(HookContainers)
end

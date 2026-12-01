--[[
ObsoleteMats -- bag marking.

Outlines finished-with reagents in the bag and bank frames, and explains itself
on the item tooltip.

The outline is four solid-colour textures rather than a glow. A glow texture
blends with whatever icon sits beneath it, so one red came out orange over a
bright icon and near-white over a pale one; a flat fill is the colour it was
given, over anything. Anchoring each side to the button's own corners also
means the outline tracks the slot's size instead of a size captured once.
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
		border[i] = button:CreateTexture(nil, 'OVERLAY')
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
-- one, and the item link on the slot is the only honest source.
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
		border[i]:SetTexture(r, g, b)
		border[i]:Show()
	end
end

function ObsoleteMats:UpdateButton(button, bag, slot)
	self:MarkButton(button, GetContainerItemID(bag, slot))
end

ObsoleteMats:RegisterBagUpdater(function()
	for i = 1, NUM_CONTAINER_FRAMES do
		local frame = _G['ContainerFrame' .. i]
		if frame and frame:IsShown() then
			ContainerFrame_Update(frame)
		end
	end
end)


--[[ Hooks ]]--

hooksecurefunc('ContainerFrame_Update', function(frame)
	local bag, name = frame:GetID(), frame:GetName()

	for i = 1, frame.size do
		local button = _G[name .. 'Item' .. i]
		if button then
			ObsoleteMats:UpdateButton(button, bag, button:GetID())
		end
	end
end)

-- Guarded: a replacement bag addon may have taken the bank frame away with it,
-- and hooking a function that is not there would take the whole file down.
if BankFrameItemButton_Update then
	hooksecurefunc('BankFrameItemButton_Update', function(button)
		if not button.isBag then
			ObsoleteMats:UpdateButton(button, BANK_CONTAINER, button:GetID())
		end
	end)
end

GameTooltip:HookScript('OnTooltipSetItem', function(tooltip)
	local itemID = ObsoleteMats:ItemIDFromLink(select(2, tooltip:GetItem()))

	-- Worth saying out loud, or a kept item looks like one nothing knows about.
	if itemID and ObsoleteMats:IsKept(itemID) then
		tooltip:AddLine('|cff00ff00Kept on purpose|r |cff808080-- /obsolete keep to release it|r')
		tooltip:Show()

		return
	end

	local status = itemID and ObsoleteMats:GetStatus(itemID)

	if status then
		local vendorable = ObsoleteMats:IsVendorable(itemID) and true or false

		tooltip:AddLine(LABELS[status] .. ' -- ' .. DISPOSAL[vendorable])
		tooltip:AddLine('|cff808080' .. ObsoleteMats:Describe(itemID) .. '|r')

		-- Selling one of these takes whatever is inside with it.
		if ObsoleteMats:LockHoldsLoot(itemID) then
			tooltip:AddLine('|cffff2020Still holds loot -- open it before selling|r')
		end

		tooltip:Show()
	end
end)

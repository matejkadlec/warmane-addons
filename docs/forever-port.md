# Porting ObsoleteMats to WoW Forever: API research

Researched 2026-11-29 against client **1.60.1.71139** (product `wowf`, interface `16001`,
codename *Camelot*), using Blizzard's UI source for that exact build and the in-game API
dump. Lint with `tools/forever-api/lint.sh` (see `tools/forever-api/README.md`).

## Status

**Ported** (`ObsoleteMats_Camelot.toc` + `addons/ObsoleteMats/Forever/`).
- Lint is clean on all three checks.
- `tools/forever-api/tests/obsoletemats_forever.lua` passes 138 checks against a mocked Forever API.
  - It fails on each of 12 deliberate breakages of the port.
  - It also fails on each of 18 deliberate breakages of the money features.
- **Not yet run in the real client.** Check these first:

1. `/reload` with no Lua errors (`/console scriptErrors 1`).
2. Open each profession, then `/obsolete`: every crafting profession is listed at its base skill, and Mining appears as **Smelting** with a recipe count.
3. A known-grey reagent (e.g. Linen Cloth at Tailoring 300) gets a red outline in separate bags, in combined bags and in a bank tab, plus the tooltip line.
4. With Scrap installed, that reagent shows in Scrap's junk; `/obsolete scrap` takes it back out.
5. With Bagnon installed, the same outline appears on Bagnon's slots.
6. At the auction house:
   - `/obsolete scan` runs to "scanned N items" without errors.
   - `/obsolete market <item>` then shows an order book.
   - A second scan hours later shows "demand about … per hour".
7. Post a stack, then check your mail after it sells or expires. `/obsolete market <item>` lists it under "your sales".
8. `/obsolete profit`, `/obsolete level` and `/obsolete process` print sensible lines. Open each profession once first: older readings carry no reagent quantities.

## Money features

Files: `Forever/Market.lua`, `Forever/Auction.lua` and `Forever/Advisor.lua`. Data lives in the account-wide `ObsoleteMats_Market`, keyed by realm and faction like Auctionator.

| Need | Source (Forever 1.60.1) |
|---|---|
| Lowest price, price age, merchant buy price | Auctionator `API.v1.GetAuctionPriceByItemID`, `GetAuctionAgeByItemID` (days, nil past 21), `GetVendorPriceByItemID` (per-unit buy price, unlimited-stock items only) |
| Vendor sell price | `C_Item.GetItemInfo` 11th return |
| Deposit | `C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)`; duration is a luaIndex 1/2/3 = 12/24/48 h. It is only asked while the AH is open; otherwise the last quote's ratio to the vendor price is used (first guess 15/30/60%). |
| AH cut | No API reports it, so it is the constant `Market.CUT = 0.05`. The neutral AH may differ: check in game. |
| Order book | `COMMODITY_SEARCH_RESULTS_UPDATED` / `_ADDED` (itemID), then `GetNumCommoditySearchResults` and `GetCommoditySearchResultInfo`. Rows carry `unitPrice`, `quantity`, `timeLeftSeconds` and `numOwnerItems`, and your own units are subtracted. `HasFullCommoditySearchResults` tells whether the book is complete. |
| Scanning | `SendSearchQuery(MakeItemKey(id), {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}}, true)`. It runs every 1.5 s while `IsThrottledMessageSystemReady()`. |
| Your posts | Hooks on `PostCommodity` and `ConfirmPostCommodity` hold the post as pending (`PostCommodity` returns `needsConfirmation`). It is committed on `AUCTION_HOUSE_AUCTION_CREATED` or the `ERR_AUCTION_STARTED` system message. |
| Outcomes | `MAIL_INBOX_UPDATE`, matching subjects against `AUCTION_SOLD_MAIL_SUBJECT` and `AUCTION_EXPIRED_MAIL_SUBJECT`. A sale mail's money divided by price × 0.95 gives the units sold. |

The model:
- **How commodities sell:** buyers always take the cheapest units first. Demand between two snapshots counts the units priced below the new lowest listing, plus whatever the new lowest price lost.
  - Snapshots must be 3 minutes to 48 hours apart.
  - Rows that would have run out of time in between are set aside as expiries.
  - Demand is pooled as units per hour over the last 240 observed hours.
- **Sell chance:** P(Poisson(rate × hours) ≥ units ahead + your quantity). Listings at the same price count as ahead of yours.
- **Listing worth:** chance × price × quantity × 0.95 − (1 − chance) × deposit.
- **Verdict:** auction when that beats the vendor price by 10% and at least 50c. Until demand is measured, even odds at the lowest price are assumed, and the verdict says so.

Known limits:
- Buyers come in lumps, and other sellers undercut after you post, so chances lean optimistic.
- Another seller cancelling a listing reads as a sale.
- A cheap listing that appeared and sold between two snapshots is never seen.
- Two sale mails for the same item with exactly the same money count once.
- Yellow skill-up odds use yellow ≈ 2 × green − grey from the recipe table. Recipes without a table entry get even odds, marked as guessed.

## The one-line summary

Forever runs the **modern retail codebase**, not Classic Era, even though its version is 1.x. The
recipe scanner in `Core.lua` has to be rewritten against `C_TradeSkillUI`. Bags, bank and items
move to `C_Container` / `C_Item`. **Scrap should not be ported**: upstream Scrap already
supports Forever, and ObsoleteMats can hook into it.

The lint of the current code reports 67 missing globals, 1 removed event
(`TRADE_SKILL_UPDATE`), and 1 removed hook target (`ContainerFrame_Update`).

## Strategy

| Piece | Plan |
|---|---|
| `addons/ObsoleteMats` | Port it. Rewrite the scanner and the bag/bank tinting, and swap item calls. Ship `ObsoleteMats_Camelot.toc` (`## Interface: 16001`) next to the 3.3.5 `ObsoleteMats.toc`, or as a separate copy. |
| `backports/Scrap*` | Retire for Forever. Use upstream [Jaliborc/Scrap](https://github.com/Jaliborc/Scrap) 12.1.11 (TOC lists 16001). Add an ObsoleteMats → Scrap hook (below). Upstream is *All Rights Reserved*, so depend on it but don't fork it. |
| Bagnon integration | Upstream Bagnon 12.1.14 supports 16001. Its item class is now `BagBrother.Item`; `Bagnon.ItemSlot` is gone. |

## Professions (Core.lua): the rewrite

| 3.3.5a | Forever |
|---|---|
| `GetTradeSkillLine()` | `C_TradeSkillUI.GetBaseProfessionInfo()` → `.professionID` (skill line), `.professionName`, `.skillLevel` (base), `.maxSkillLevel`, `.skillModifier` |
| `GetNumTradeSkills` / `GetTradeSkillInfo(i)` | `C_TradeSkillUI.GetAllRecipeIDs()` + `GetRecipeInfo(recipeID)` → `.learned`, `.relativeDifficulty`, `.maxTrivialLevel`, `.isDummyRecipe` |
| `skillType` `"optimal"/"medium"/"easy"/"trivial"` | `Enum.TradeskillRelativeDifficulty` Optimal 0 / Medium 1 / Easy 2 / Trivial 3 (orange / yellow / green / grey) |
| `GetTradeSkillNumReagents` / `GetTradeSkillReagentItemLink` | `GetRecipeSchematic(recipeID, false).reagentSlotSchematics[i]`. Keep slots with `reagentType == Enum.CraftingReagentType.Basic`; take `reagents[j].itemID` (several entries in one slot are alternatives). |
| `GetTradeSkillItemLink(i)` | `schematic.outputItemID` (nil for enchants) |
| Filter/expand dance (`TradeSkillOnlyShowMakeable`, `Set*Filter`, `Expand/CollapseTradeSkillSubClass`) | **Delete.** The list is flat and unfiltered. |
| `GetNumSkillLines` / `GetSkillLineInfo` / `ExpandSkillHeader` | `GetProfessions()` + `GetProfessionInfo(i)` (7th return is the skill line ID), or `C_SkillInfo.GetNumSkillLines/GetSkillLineInfo(i)` |
| `CRAFTING_SPELLS` + `GetSpellInfo` + Mining→Smelting alias | Key everything by skill line ID (`professionID`), which removes the alias. `C_TradeSkillUI.GetProfessionSkillLineID(Enum.Profession.X)`. |
| Event `TRADE_SKILL_UPDATE` | **Gone.** Registering it errors. Use `TRADE_SKILL_LIST_UPDATE` and `TRADE_SKILL_DATA_SOURCE_CHANGED`; `TRADE_SKILL_SHOW` and `SKILL_LINES_CHANGED` remain. |

Scan only when `C_TradeSkillUI.IsTradeSkillReady()` is true and `IsDataSourceChanging()`
is false. Skip it when the window is someone else's or a special one: `IsTradeSkillLinked()`,
`IsTradeSkillGuild()`, `IsNPCCrafting()` or `IsRuneforging()`. There is still no hidden
scan: the player has to open each profession once, as before.

Forever-specific (Camelot overrides in `Blizzard_ProfessionsTemplates/Camelot`):
- Unlearned recipes are **always** hidden in the UI.
- No expansion child skill lines (`GetNewestKnownProfessionInfo` returns the base info).
- No specialisation or crafting-order pages.
- Enchanting is an ordinary trade skill. The Craft API is gone.

Sketch:

```lua
local T, D = C_TradeSkillUI, Enum.TradeskillRelativeDifficulty
local RANK = {[D.Optimal] = 4, [D.Medium] = 3, [D.Easy] = 2, [D.Trivial] = 1}

local function Scan()
	if not T.IsTradeSkillReady() or T.IsDataSourceChanging() or T.IsTradeSkillLinked()
		or T.IsTradeSkillGuild() or T.IsNPCCrafting() or T.IsRuneforging() then return end
	local prof = T.GetBaseProfessionInfo()
	if not (prof and prof.professionID and prof.professionID ~= 0) then return end
	local recipes = {at = prof.skillLevel, cap = prof.maxSkillLevel}
	for _, recipeID in ipairs(T.GetAllRecipeIDs()) do
		local info = T.GetRecipeInfo(recipeID)
		local rank = info and info.learned and not info.isDummyRecipe and RANK[info.relativeDifficulty]
		if rank then
			local schematic, eats = T.GetRecipeSchematic(recipeID, false), {}
			for _, slot in ipairs(schematic.reagentSlotSchematics) do
				if slot.reagentType == Enum.CraftingReagentType.Basic then
					for _, r in ipairs(slot.reagents) do eats[#eats + 1] = r.itemID end
				end
			end
			recipes[#recipes + 1] = {rank = rank, makes = schematic.outputItemID, eats = eats}
		end
	end
	ObsoleteMats_Crafts[prof.professionID] = recipes -- saved data from 3.3.5 used names: reset or migrate
end
```

## Bags, bank and items

| 3.3.5a | Forever |
|---|---|
| `GetContainerNumSlots/ItemID/ItemInfo`, `UseContainerItem`, `PickupContainerItem` | `C_Container.*`. `GetContainerItemInfo` returns a **table** (`itemID, stackCount, quality, hyperlink, isBound, hasNoValue, …`). |
| `GetItemInfo` | `C_Item.GetItemInfo` (same 18 returns, async: `GET_ITEM_INFO_RECEIVED`). For synchronous class/subclass use `C_Item.GetItemInfoInstant`. |
| `ITEM_QUALITY_POOR` / `_COMMON` | `Enum.ItemQuality.Poor` / `.Common` |
| `QUEST` comparison (Lockboxes.lua) | `classID == Enum.ItemClass.Questitem` from `GetItemInfoInstant` |
| `hooksecurefunc("ContainerFrame_Update")` | `hooksecurefunc(frame, "UpdateItems", fn)` on each `ContainerFrame1..N` **and** `ContainerFrameCombinedBags` (hook the instances: mixins are copied onto frames when they are created). In `fn`, loop over `frame:EnumerateValidItems()` and use `button:GetBagID()` and `button:GetID()`. |
| `BANK_CONTAINER` (-1), `BankFrameItemButton_Update` | No main bank container. **-1 is now the Keyring.** The bank is tabs (`Enum.BagIndex.CharacterBankTab_1..9` = 6..14). Hook `CamelotBankPanelItemButtonMixin:Refresh` (`Blizzard_UIPanels_Game/Camelot/BankFrame.lua:253`); the slot is `button:GetBankTabID()` and `button:GetContainerSlotID()`. |
| `GameTooltip:HookScript("OnTooltipSetItem")` | `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)` |
| `tex:SetTexture(r, g, b)` | `tex:SetColorTexture(r, g, b)` |
| Bagnon `ItemSlot` hook | `hooksecurefunc(BagBrother.Item, "UpdateBorder", fn)`, then read `self.info.itemID` |

Draw ObsoleteMats' own border texture. Blizzard clears `IconOverlay*` and recolours
`IconBorder` on every update.

## Scrap hook (replaces the backport's Professions.lua)

In ObsoleteMats (`## OptionalDeps: Scrap`), wrap upstream `Scrap.IsFiltered(self, id, bag, slot)`
so that it also returns true for items where `ObsoleteMats:GetStatus(id)` is set and the vendor
price is above 0. Then call `Scrap:SendSignal("LIST_CHANGED")`. `Scrap:IsJunk` only consults
filters when the player has not explicitly unmarked an item, so manual choices still win.
Scrap_Merchant and Scrap_Options are no longer needed; their 3.3.5-only calls (`EasyMenu`,
`ChatFrame_MessageEventHandler` with `arg1..4`, `MerchantRepairText`) simply go away.

## TOC

Blizzard's own TOCs gate on `[AllowLoadGameType camelot]`. Third-party addons installed on
this machine load from both `_Camelot.toc` (Details, GTFO) and `_Forever.toc` (Questie), each
with `## Interface: 16001`. A plain TOC with a comma list that includes 16001 also works.

## Still to verify in game

- `GetAllRecipeIDs()` returns learned and unlearned recipes regardless of filters. It is in the
  client dump but not in Blizzard's generated docs.
- Mining's `professionName` and where smelting recipes live.
- `relativeDifficulty` is judged at base skill.
- `outputItemID` is nil for enchants.
- Which TOC suffix wins when both `_Camelot` and `_Forever` exist.
- `C_MerchantFrame.IsSellAllJunkEnabled()` on Forever.

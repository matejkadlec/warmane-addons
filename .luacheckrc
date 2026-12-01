-- luacheck config. Run from the repo root (tools/forever-api/lint.sh does).
--
-- WoW runs Lua 5.1. The `forever` std lists every global the WoW Forever client
-- (interface 16001) exposes, generated from the client's own API dump by
-- tools/forever-api/update.sh. C_* namespaces and Enum are strict, so calling a
-- function this client does not have is reported as W113/W143.
--
-- Most of this repo targets 3.3.5a, so `forever` is opt-in:
--     luacheck --std lua51+forever <paths>

std = "lua51"
max_line_length = false
codes = true
ignore = {
	"212/self", -- unused `self` in methods is normal in WoW mixins and handlers
}

local forever = loadfile("tools/forever-api/forever_std.lua")
if forever then
	stds.forever = forever()
end

-- Globals each addon owns: its namespace table and the SavedVariables from its .toc.
files["addons/ObsoleteMats"] = {
	globals = {
		"ObsoleteMats", "ObsoleteMats_RecipeTable", "SLASH_OBSOLETEMATS1",
		"ObsoleteMats_Disabled", "ObsoleteMats_NoScrap", "ObsoleteMats_Market",
		"ObsoleteMats_Crafts", "ObsoleteMats_Keep", "ObsoleteMats_Held",
	},
	read_globals = { "Bagnon", "BagBrother", "Auctionator" }, -- OptionalDeps
}
-- The Forever build wraps one method of upstream Scrap (Forever/Scrap.lua).
files["addons/ObsoleteMats/Forever/Scrap.lua"] = { globals = { "Scrap" } }

-- Scrap, Scrap_Merchant and Scrap_Options share one namespace and its SavedVariables.
local scrap = {
	globals = {
		"Scrap", "Scrap_Unusable", "Scrap_Locals", "ScrapOptions",
		"Scrap_List", "Scrap_AutoSell", "Scrap_Tutorials", "Scrap_Professions",
	},
	read_globals = { "ObsoleteMats", "LibStub" },
}
files["backports/Scrap"] = scrap
files["backports/Scrap_Merchant"] = scrap
files["backports/Scrap_Options"] = scrap

-- Vendored libraries are not ours to lint.
exclude_files = { "**/Libs/**", "3.3.5-interface-files/**", "tools/forever-api/.cache/**", "tools/forever-api/forever_std.lua" }

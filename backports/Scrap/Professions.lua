--[[
Copyright 2008, 2009, 2010 João Cardoso
Scrap is distributed under the terms of the GNU General Public License (or the Lesser GPL).
This file is part of Scrap.

Scrap is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Scrap is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Scrap. If not, see <http://www.gnu.org/licenses/>.
--]]

--[[
Bridges Scrap to the ObsoleteMats addon, which owns the reagent thresholds and
the skill tracking. Without it installed this simply stays quiet.

Only reagents a merchant actually buys are ever handed over. Enchanting output
carries no vendor price in Wrath, and Scrap destroys junk nobody will pay for,
so it is flagged in the bags and left there.
--]]

function Scrap:IsObsoleteReagent(itemID, itemValue)
	if Scrap_Professions == false or not ObsoleteMats then
		return
	end

	-- This is also what keeps enchanting output out of the vendor's hands:
	-- nothing buys dust or shards, so their value is zero and they stay put.
	if not itemValue or itemValue == 0 then
		return
	end

	return ObsoleteMats:GetStatus(itemID) and true or nil
end

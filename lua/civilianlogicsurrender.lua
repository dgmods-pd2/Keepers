local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

local orig_on_tied = CivilianLogicSurrender.on_tied
function CivilianLogicSurrender.on_tied(data, aggressor_unit, not_tied, can_flee, ...)
	if alive(aggressor_unit) and (not aggressor_unit:base() or not aggressor_unit:base().id) then
		local player_unit = managers.player and managers.player:player_unit()
		if alive(player_unit) and player_unit:base() and player_unit:base().id then
			aggressor_unit = player_unit
		end
	end
	return orig_on_tied(data, aggressor_unit, not_tied, can_flee, ...)
end

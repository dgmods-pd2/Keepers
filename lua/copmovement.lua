local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

function CopMovement:tweak_data_clbk_reload(override)
	self._tweak_data = override or tweak_data.character[self._ext_base._tweak_table]
	self._action_common_data = self._action_common_data or {}
	self._action_common_data.char_tweak = self._tweak_data
end

local kpr_original_copmovement_actionrequest = CopMovement.action_request
function CopMovement:action_request(action_desc, ...)
	local res = kpr_original_copmovement_actionrequest(self, action_desc, ...)
	if res and Network and Network:is_server() and self._unit and self._unit:slot() == 16 then
		if action_desc and (action_desc.hurt_type == 'taser_tased' or action_desc.variant == 'taser_tased') then
			if Keepers and Keepers.prioritize_threat_for_player then
				Keepers:prioritize_threat_for_player(self._unit)
			end
		end
	end
	return res
end

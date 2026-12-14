local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

if Network:is_client() then
	return
end

local kpr_original_playermaskoff_enter = PlayerMaskOff.enter
function PlayerMaskOff:enter(...)
	Keepers.casing_ok = not managers.groupai:state():enemy_weapons_hot()
	return kpr_original_playermaskoff_enter(self, ...)
end

local function kpr_find_aimed_bot(player_state)
	local cam = player_state._ext_camera
	if not cam then
		return nil
	end

	local from = cam:position()
	local fwd = cam:forward()
	local criminals = managers.groupai:state():all_AI_criminals()
	if not criminals then
		return nil
	end

	local mask = managers.slot:get_mask('criminals')
	local ray = World:raycast('ray', from, from + fwd * 2500, 'slot_mask', mask)
	if ray and alive(ray.unit) and criminals[ray.unit:key()] then
		return ray.unit
	end

	local best_unit = nil
	local best_dot = 0.96
	local tmp_vec = Vector3()
	for _, u_data in pairs(criminals) do
		local unit = u_data and u_data.unit
		if alive(unit) then
			local target_pos = unit:movement() and unit:movement():m_head_pos() or unit:position()
			mvector3.set(tmp_vec, target_pos)
			mvector3.subtract(tmp_vec, from)
			local dist = mvector3.length(tmp_vec)
			if dist > 0 and dist <= 2500 then
				mvector3.divide(tmp_vec, dist)
				local dot = mvector3.dot(fwd, tmp_vec)
				if dot > best_dot then
					best_dot = dot
					best_unit = unit
				end
			end
		end
	end

	return best_unit
end

local function kpr_command_aimed_bot(player_state, unit, secondary, t)
	local session = managers.network and managers.network:session()
	local local_peer = session and session:local_peer()
	if not local_peer then
		return false
	end

	local my_peer_id = local_peer:id()
	local kpr_mode = Keepers.settings[secondary and 'secondary_mode' or 'primary_mode']
	local wp_position = managers.hud and managers.hud:gcw_get_my_custom_waypoint()

	if kpr_mode == 1 or (unit:base().kpr_is_keeper and not wp_position) then
		Keepers:send_state(unit, Keepers:get_lua_networking_text(my_peer_id, unit, 1), false)
		return true
	end

	player_state._intimidate_t = t - 0.5
	DelayedCalls:Add('DelayedModKPR_bot_ok_' .. unit:id(), 1.0, function()
		if alive(unit) and unit:sound() then
			unit:sound():say('r03x_sin')
		end
	end)
	Keepers:send_state(unit, Keepers:get_lua_networking_text(my_peer_id, unit, kpr_mode), true)
	Keepers:show_covers(unit)
	return true
end

local kpr_original_playermaskoff_checkactioninteract = PlayerMaskOff._check_action_interact
function PlayerMaskOff:_check_action_interact(t, input)
	local secondary_pressed = input.btn_interact_secondary_press or (self._controller and self._controller:get_input_pressed('interact_secondary'))
	local primary_pressed = input.btn_interact_press

	if Keepers and Keepers.enabled and managers.groupai:state():whisper_mode() then
		local action_forbidden = self:chk_action_forbidden('interact')
			or self._unit:base():stats_screen_visible()
			or self:_interacting()
			or self._ext_movement:has_carry_restriction()
			or self:is_deploying()
			or self:_on_zipline()

		if not action_forbidden and (secondary_pressed or (primary_pressed and not managers.interaction:active_unit())) then
			local aimed_bot = kpr_find_aimed_bot(self)
			if alive(aimed_bot) then
				if kpr_command_aimed_bot(self, aimed_bot, secondary_pressed, t) then
					return true
				end
			end
		end
	end

	return kpr_original_playermaskoff_checkactioninteract(self, t, input)
end

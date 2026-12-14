local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

local mvec3_cpy = mvector3.copy
local mvec3_dis = mvector3.distance

local kpr_original_teamailogicidle_enter = TeamAILogicIdle.enter
function TeamAILogicIdle.enter(data, new_logic_name, enter_params)
	local objective = data.objective
	if objective and objective.kpr_colray_body then
		if alive(objective.kpr_colray_body) and objective.kpr_colray_body:enabled() then
			-- qued
		else
			objective.action.variant = 'idle'
			objective.action_duration = 0
		end
	end

	kpr_original_teamailogicidle_enter(data, new_logic_name, enter_params)
end

local kpr_original_teamailogicidle_update = TeamAILogicIdle.update
function TeamAILogicIdle.update(data)
	if data.kpr_keep_position and data.objective and Keepers:can_change_state(data.unit) then
		if data.kpr_mode == 2 or data.kpr_mode == 3 then
			if mvec3_dis(data.kpr_keep_position, data.m_pos) > 50 then
				TeamAILogicBase._exit(data.unit, 'travel')
				return
			end
		elseif data.kpr_mode == 4 then
			local my_data = data.internal_data
			local ub = data.unit:base()
			if not ub.kpr_anchor_position or mvec3_dis(ub.kpr_anchor_position, data.kpr_keep_position) > 700 then
				ub.kpr_anchor_position = mvec3_cpy(data.kpr_keep_position)
			end
			if not my_data.kpr_wait_cover_t then
				my_data.kpr_wait_cover_t = data.t
			elseif data.t - my_data.kpr_wait_cover_t > 4 then
				my_data.kpr_wait_cover_t = data.t
				local anchor = ub.kpr_anchor_position
				local threat_dir = Vector3(math.random(-300, 300), math.random(-300, 300), 0)
				local cover = managers.navigation:find_cover_near_pos_1(anchor, anchor + threat_dir, 600, 0, true)
				local gotopos = cover and cover[1]
				if not gotopos then
					local nav_seg = managers.navigation:get_nav_seg_from_pos(anchor)
					local rnd = nav_seg and managers.navigation:find_random_position_in_segment(nav_seg)
					if rnd and mvec3_dis(rnd, anchor) <= 600 then
						gotopos = rnd
					end
				end
				if gotopos and mvec3_dis(gotopos, data.m_pos) > 80 then
					data.kpr_keep_position = mvec3_cpy(gotopos)
					ub.kpr_keep_position = data.kpr_keep_position
					TeamAILogicBase._exit(data.unit, 'travel')
					return
				elseif mvec3_dis(anchor, data.m_pos) > 650 then
					data.kpr_keep_position = mvec3_cpy(anchor)
					ub.kpr_keep_position = data.kpr_keep_position
					TeamAILogicBase._exit(data.unit, 'travel')
					return
				end
			end
		end
	end

	kpr_original_teamailogicidle_update(data)
end

local kpr_original_teamailogicidle_actioncompleteclbk = TeamAILogicIdle.action_complete_clbk
function TeamAILogicIdle.action_complete_clbk(data, action)
	if action and action._action_desc and action._action_desc.kpr_so_expiration then
		action._expired = true
	end

	return kpr_original_teamailogicidle_actioncompleteclbk(data, action)
end

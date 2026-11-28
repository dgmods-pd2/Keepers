local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

local mvec3_dis_sq = mvector3.distance_sq

local kpr_original_groupaistatebase_clbkminiondies = GroupAIStateBase.clbk_minion_dies
function GroupAIStateBase:clbk_minion_dies(player_key, minion_unit, damage_info)
	if minion_unit:unit_data().name_label_id then
		Keepers:destroy_label(minion_unit)		
	end

	kpr_original_groupaistatebase_clbkminiondies(self, player_key, minion_unit, damage_info)
end

local kpr_original_groupaistatebase_clbkminiondestroyed = GroupAIStateBase.clbk_minion_destroyed
function GroupAIStateBase:clbk_minion_destroyed(player_key, minion_unit)
	if minion_unit:unit_data().name_label_id then
		Keepers:destroy_label(minion_unit)		
	end

	kpr_original_groupaistatebase_clbkminiondestroyed(self, player_key, minion_unit)
end

local kpr_original_groupaistatebase_converthostagetocriminal = GroupAIStateBase.convert_hostage_to_criminal
function GroupAIStateBase:convert_hostage_to_criminal(unit, peer_unit)
	local player_unit = peer_unit or managers.player:player_unit()
	local unit_data = self._police[unit:key()]
	if unit_data and alive(player_unit) then
		unit:base().kpr_minion_owner_peer_id = player_unit:network() and player_unit:network():peer() and player_unit:network():peer():id()
	end

	kpr_original_groupaistatebase_converthostagetocriminal(self, unit, peer_unit)

	if unit_data then
		Keepers:set_joker_label(unit)
	end
end

local kpr_original_groupaistatebase_determineobjectiveforcriminalai = GroupAIStateBase._determine_objective_for_criminal_AI
function GroupAIStateBase:_determine_objective_for_criminal_AI(unit)
	if unit:base().kpr_is_keeper then
		return Keepers:get_stay_objective(unit)
	end

	local owner_id = unit:base().kpr_minion_owner_peer_id
	if owner_id then
		local peer = managers.network:session():peer(owner_id)
		local peer_unit = peer and peer:unit()
		if alive(peer_unit) then
			return {
				type = 'follow',
				follow_unit = peer_unit,
				scan = true,
				nav_seg = peer_unit:movement():nav_tracker():nav_segment(),
				called = true,
				pos = peer_unit:movement():nav_tracker():field_position(),
			}
		end
	end

	local new_objective = kpr_original_groupaistatebase_determineobjectiveforcriminalai(self, unit)

	if new_objective and new_objective.follow_unit and not unit:base().kpr_following_peer_id then
		local peer = managers.network:session():peer_by_unit(new_objective.follow_unit)
		if peer then
			Keepers:send_state(unit, Keepers:get_lua_networking_text(peer:id(), unit, 1), false)
		end
	end

	return new_objective
end

function GroupAIStateBase:upd_team_AI_distance()
	-- yeah, sure
end

function GroupAIStateBase:force_attention_data(unit)
	local force_attention_data = self._force_attention_data
	if not force_attention_data or not alive(unit) then
		return nil
	end
	local u_key = unit:key()
	if self._converted_police[u_key] then
		return nil
	end
	if not alive(force_attention_data.unit) then
		self._force_attention_data = nil
		return nil
	end
	if force_attention_data.include_all_force_spawns and not unit:brain()._logic_data.group and not force_attention_data.excluded_units[u_key] or force_attention_data.included_units[u_key] then
		return force_attention_data
	end
end

local kpr_original_groupaistatebase_removeminion = GroupAIStateBase.remove_minion
function GroupAIStateBase:remove_minion(minion_key, player_key)
	local minion_unit = self._converted_police[minion_key]
	if not minion_unit then
		return
	end

	if not player_key then
		for u_key, u_data in pairs(self._player_criminals or {}) do
			if u_data.minions and u_data.minions[minion_key] then
				player_key = u_key
				break
			end
		end
	end

	if not player_key then
		local owner_id = minion_unit:base().kpr_minion_owner_peer_id
		if not owner_id then
			return
		end
		local peer = managers.network:session():peer(owner_id)
		if not peer then
			return
		end
		local peer_unit = peer:unit()
		if not alive(peer_unit) then
			return
		end
		player_key = peer_unit:key()
		local owner_data = self._player_criminals[player_key]
		if not owner_data.minions then
			owner_data.minions = {}
		end
		owner_data.minions[minion_key] = {}
	end

	if player_key then
		kpr_original_groupaistatebase_removeminion(self, minion_key, player_key)
	end
end

function GroupAIStateBase:kpr_count_teammates_near_pos(pos)
	local result = 0

	local function is_close(unit)
		local kpr_pos = unit:base().kpr_keep_position
		return kpr_pos and mvec3_dis_sq(pos, kpr_pos) < 3600
	end

	for _, record in pairs(self._ai_criminals or {}) do
		if is_close(record.unit) then
			result = result + 1
		end
	end

	for _, unit in pairs(self._converted_police or {}) do
		if is_close(unit) then
			result = result + 1
		end
	end

	return result
end

if Network:is_server() then
	local kpr_original_groupaistatebase_oncriminalrecovered = GroupAIStateBase.on_criminal_recovered
	function GroupAIStateBase:on_criminal_recovered(criminal_unit)
		Keepers:dismiss_revive_assistants(criminal_unit)
		kpr_original_groupaistatebase_oncriminalrecovered(self, criminal_unit)
	end

	local kpr_original_groupaistatebase_unregistercriminal = GroupAIStateBase.unregister_criminal
	function GroupAIStateBase:unregister_criminal(unit)
		Keepers:dismiss_revive_assistants(unit)
		kpr_original_groupaistatebase_unregistercriminal(self, unit)
	end

	local kpr_original_groupaistatebase_addspecialobjective = GroupAIStateBase.add_special_objective
	function GroupAIStateBase:add_special_objective(id, objective_data)
		local obj = objective_data and objective_data.objective
		local patient = obj and obj.type == 'revive' and obj.follow_unit
		if alive(patient) and managers.network and managers.network:session() and managers.network:session():peer_by_unit(patient) then
			objective_data.interval = 0.25
			obj.interrupt_dis = -1
			obj.interrupt_health = 0
			obj.haste = 'run'

			local function ensure_revive_bot()
				local gstate = managers.groupai and managers.groupai:state()
				if not gstate or not alive(patient) then
					return
				end
				local p_dmg = patient:character_damage()
				local p_mov = patient:movement()
				local p_state = p_mov and p_mov.current_state_name and p_mov:current_state_name()
				local needs_help = (p_dmg and ((p_dmg.need_revive and p_dmg:need_revive()) or (p_dmg.arrested and p_dmg:arrested())))
					or (p_mov and p_mov.need_revive and p_mov:need_revive())
					or (p_state == 'bleed_out' or p_state == 'fatal' or p_state == 'arrested' or p_state == 'incapacitated')
				if not needs_help then
					return
				end

				local so = gstate._special_objectives and gstate._special_objectives[id]
				local already_has_rescuer = false
				for _, record in pairs(gstate:all_AI_criminals()) do
					local b = record and record.unit
					local b_obj = alive(b) and b:brain() and b:brain():objective()
					if b_obj and b_obj.type == 'revive' and b_obj.follow_unit == patient then
						already_has_rescuer = true
						break
					end
				end

				if not already_has_rescuer and so and so.data and so.data.objective then
					local best_bot, best_dis
					local p_pos = patient:position()
					for _, record in pairs(gstate:all_AI_criminals()) do
						local b = record and record.unit
						if alive(b) then
							local cd = b:character_damage()
							local b_obj = b:brain() and b:brain():objective()
							local already_reviving = b_obj and b_obj.type == 'revive'
							local is_bot_down = cd and ((cd.need_revive and cd:need_revive()) or (cd.arrested and cd:arrested()) or (cd.dead and cd:dead()))
							if not already_reviving and not is_bot_down then
								local dis = mvector3.distance(b:position(), p_pos)
								if not best_dis or dis < best_dis then
									best_dis = dis
									best_bot = b
								end
							end
						end
					end

					if alive(best_bot) then
						local ub = best_bot:base()
						local brain = best_bot:brain()
						if ub and ub.kpr_is_keeper then
							local p_key = patient:key()
							Keepers.rescuers[p_key] = Keepers.rescuers[p_key] or {}
							if not Keepers.rescuers[p_key][best_bot] then
								Keepers.rescuers[p_key][best_bot] = Keepers:get_special_mode_values(best_bot)
							end
							ub.kpr_is_keeper = false
							ub.kpr_keep_position = nil
							ub.kpr_anchor_position = nil
							ub.kpr_mode = 1
							if brain and brain._logic_data then
								brain._logic_data.kpr_is_keeper = false
								brain._logic_data.kpr_keep_position = nil
							end
						end

						local obj_copy = gstate.clone_objective(so.data.objective)
						obj_copy.interrupt_dis = -1
						obj_copy.interrupt_health = 0
						obj_copy.haste = 'run'
						brain:set_objective(obj_copy)
						if so.data.admin_clbk then
							so.data.admin_clbk(best_bot)
						end
						if so.non_repeatable then
							so.administered[best_bot:key()] = true
						end
						if so.remaining_usage == 1 then
							gstate:remove_special_objective(id)
						end
					end
				end

				DelayedCalls:Add('DelayedModKPR_ForceRevive_' .. tostring(id), 1.0, ensure_revive_bot)
			end

			DelayedCalls:Add('DelayedModKPR_ForceRevive_' .. tostring(id), 0.35, ensure_revive_bot)
		end

		return kpr_original_groupaistatebase_addspecialobjective(self, id, objective_data)
	end
end

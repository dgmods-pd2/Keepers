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
		if alive(patient) then
			objective_data.interval = 0.25
			objective_data.search_dis_sq = nil
			objective_data.base_chance = 1
			objective_data.chance_inc = 0
			obj.interrupt_dis = 0
			obj.interrupt_health = 0
			obj.haste = 'run'
		end

		return kpr_original_groupaistatebase_addspecialobjective(self, id, objective_data)
	end
end

local kpr_mod_path = ModPath
local bb_modules_loaded = false

local function ensure_bb_modules()
	if bb_modules_loaded or not Keepers or not kpr_mod_path then
		return bb_modules_loaded
	end
	bb_modules_loaded = true
	local files = {
		'lua/bb_hungarian.lua',
		'lua/bb_marking.lua',
		'lua/bb_melee.lua',
		'lua/bb_rescue.lua',
		'lua/bb_domination.lua',
		'lua/bb_target_planner.lua',
	}
	for _, rel_path in ipairs(files) do
		local ok, err = pcall(dofile, kpr_mod_path .. rel_path)
		if not ok and log then
			log('[Keepers] Failed to load ' .. rel_path .. ': ' .. tostring(err))
		end
	end
	return true
end

if Keepers then
	ensure_bb_modules()
	function Keepers:on_groupai_update(t, dt)
		if Network and Network:is_server() then
			ensure_bb_modules()
			if self.try_assign_bot_convert_joker then
				self:try_assign_bot_convert_joker(t)
			end
			if self.try_assign_bot_hostage_control then
				self:try_assign_bot_hostage_control(t)
			end
			if self.try_assign_bot_repair_objectives then
				self:try_assign_bot_repair_objectives(t)
			end
			if self.BBMarking then
				self.BBMarking:update(t)
			end
			if self.BBMelee then
				self.BBMelee:update(t)
			end
			if self.BBRescue then
				self.BBRescue:update(t)
			end
			if self.BBDomination then
				self.BBDomination:update(t)
			end
			if self.BBTargetPlanner then
				self.BBTargetPlanner:update(t)
			end
		end
	end
end

local kpr_original_groupaistatebase_update = GroupAIStateBase.update
function GroupAIStateBase:update(t, dt)
	kpr_original_groupaistatebase_update(self, t, dt)
	if Keepers and Keepers.on_groupai_update then
		Keepers:on_groupai_update(t, dt)
	end
end

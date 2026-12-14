_G.Keepers = _G.Keepers or {}

local mvec3_dis_sq = mvector3.distance_sq
local mvec3_set = mvector3.set

local CLOAKER_RANGE_SQ = 700 * 700
local CLOAKER_DISENGAGE_RANGE_SQ = 900 * 900
local UPDATE_INTERVAL = 0.5
local MAX_DEFENSE_DURATION = 8.0
local SHOUT_COOLDOWN = 4.0

local BBRescue = {
	_next_update_t = 0,
	_active_defenses = {},
	_last_shout_t = {},
}

local function _is_bot_healthy(bot)
	if not alive(bot) then
		return false
	end

	local dmg = bot:character_damage()
	if dmg then
		if (dmg.dead and dmg:dead())
			or (dmg.need_revive and dmg:need_revive())
			or (dmg.arrested and dmg:arrested())
		then
			return false
		end
	end

	local anim = bot:anim_data()
	if anim and (anim.tased or anim.hands_tied) then
		return false
	end

	return true
end

local function _target_needs_help(unit)
	if not alive(unit) then
		return false
	end

	local dmg = unit:character_damage()
	if dmg then
		if dmg.dead and dmg:dead() then
			return false
		end
		if (dmg.need_revive and dmg:need_revive()) or (dmg.arrested and dmg:arrested()) then
			return true
		end
	end

	local mov = unit:movement()
	if mov then
		if mov.need_revive and mov:need_revive() then
			return true
		end
		if mov.current_state_name and mov:current_state_name() == "arrested" then
			return true
		end
	end

	return false
end

local function _get_head_pos(unit)
	if not alive(unit) then
		return nil
	end

	local mov = unit:movement()
	if mov then
		if mov.m_head_pos then
			return mov:m_head_pos()
		elseif mov.m_pos then
			return mov:m_pos()
		end
	end

	return unit:position()
end

local function _is_active_cloaker(gstate, enemy, enemy_data)
	if not alive(enemy) then
		return false
	end

	if enemy_data and enemy_data.is_converted then
		return false
	end

	if gstate and gstate.is_enemy_converted_to_criminal and gstate:is_enemy_converted_to_criminal(enemy) then
		return false
	end

	local dmg = enemy:character_damage()
	if dmg and dmg.dead and dmg:dead() then
		return false
	end

	local anim = enemy:anim_data()
	if anim and (anim.hands_back or anim.surrender or anim.hands_tied) then
		return false
	end

	local brain = enemy:brain()
	if brain and brain.is_hostage and brain:is_hostage() then
		return false
	end

	local base = enemy:base()
	if not base then
		return false
	end

	local tweak = base._tweak_table
	if tweak == "spooc" or tweak == "spooc_titan" then
		return true
	end

	if base.has_tag and base:has_tag("spooc") then
		return true
	end

	return false
end

local function _has_los(from_pos, to_pos, target_unit, vis_mask)
	if not (from_pos and to_pos and vis_mask) then
		return false
	end

	local ray = World:raycast("ray", from_pos, to_pos, "slot_mask", vis_mask, "ray_type", "ai_vision")
	if not ray then
		return true
	end

	if ray.unit == target_unit then
		return true
	end

	return ray.position and mvec3_dis_sq(ray.position, to_pos) < 900 or false
end

local function _find_threatening_cloaker(gstate, bot_pos, target_pos, vis_mask, max_range_sq)
	local best_cloaker = nil
	local best_dis_sq = math.huge

	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	for _, enemy_data in pairs(enemies) do
		local enemy = enemy_data and enemy_data.unit
		if _is_active_cloaker(gstate, enemy, enemy_data) then
			local enemy_pos = _get_head_pos(enemy)
			if enemy_pos then
				local dis_bot_sq = mvec3_dis_sq(bot_pos, enemy_pos)
				local dis_target_sq = target_pos and mvec3_dis_sq(target_pos, enemy_pos) or math.huge
				local min_dis_sq = math.min(dis_bot_sq, dis_target_sq)

				if min_dis_sq <= max_range_sq and min_dis_sq < best_dis_sq then
					if _has_los(bot_pos, enemy_pos, enemy, vis_mask) then
						best_cloaker = enemy
						best_dis_sq = min_dis_sq
					end
				end
			end
		end
	end

	return best_cloaker
end

local function _focus_cloaker(bot, cloaker, t)
	if not (alive(bot) and alive(cloaker)) then
		return
	end

	if cloaker:contour() then
		pcall(function()
			cloaker:contour():add("mark_enemy", true)
		end)
	end

	local bot_key = bot:key()
	local last_shout = BBRescue._last_shout_t[bot_key] or 0
	local sound = bot:sound()
	if t - last_shout >= SHOUT_COOLDOWN and sound and sound.say and not (sound.speaking and sound:speaking()) then
		BBRescue._last_shout_t[bot_key] = t
		pcall(function()
			sound:say("f30x_any", true)
		end)
	end

	local brain = bot:brain()
	local data = brain and brain._logic_data
	local mov = cloaker:movement()
	if not (data and mov and CopLogicBase and AIAttentionObject) then
		return
	end

	pcall(function()
		local c_key = cloaker:key()
		local c_pos = mov.m_head_pos and mov:m_head_pos()
		local c_tracker = mov.nav_tracker and mov:nav_tracker()
		if not (c_pos and c_tracker) then
			return
		end
		local att_data = data.detected_attention_objects and data.detected_attention_objects[c_key]
		if not att_data and CopLogicBase._create_detected_attention_object_data then
			att_data = CopLogicBase._create_detected_attention_object_data(
				t,
				bot,
				c_key,
				cloaker,
				c_pos,
				c_tracker
			)
			if att_data and data.detected_attention_objects then
				data.detected_attention_objects[c_key] = att_data
			end
		end

		if att_data then
			att_data.verified = true
			att_data.verified_t = t
			att_data.reaction = AIAttentionObject.REACT_SHOOT
			if att_data.m_pos and c_pos then
				mvec3_set(att_data.m_pos, c_pos)
			end
			local set_fn = (TeamAILogicBase and TeamAILogicBase._set_attention_obj) or CopLogicBase._set_attention_obj
			if set_fn then
				set_fn(data, att_data, AIAttentionObject.REACT_SHOOT)
			end
		end
	end)
end

local function _restore_revive(bot, entry)
	if not alive(bot) then
		return
	end

	local brain = bot:brain()
	if not brain then
		return
	end

	local saved_obj = entry.saved_obj
	if saved_obj and _target_needs_help(saved_obj.follow_unit) then
		local bot_pos = _get_head_pos(bot)
		local target_pos = _get_head_pos(saved_obj.follow_unit)
		if bot_pos and target_pos and mvec3_dis_sq(bot_pos, target_pos) > 40000 then
			saved_obj.in_place = nil
		end
		brain:set_objective(saved_obj)
	elseif brain:objective() == entry.defend_obj then
		if saved_obj and saved_obj.followup_objective and saved_obj.followup_objective.type == "restore_keeper_state" then
			brain:set_objective(saved_obj.followup_objective)
		else
			brain:set_objective(nil)
		end
	end
end

function BBRescue:update(t)
	if not Network or not Network:is_server() then
		return
	end

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() then
		return
	end

	t = t or (TimerManager and TimerManager:game() and TimerManager:game():time()) or 0

	if t < (self._next_update_t - 5) then
		self._next_update_t = 0
		self._active_defenses = {}
		self._last_shout_t = {}
	end

	if t < self._next_update_t then
		return
	end
	self._next_update_t = t + UPDATE_INTERVAL

	local vis_mask = managers.slot and managers.slot:get_mask("AI_visibility")
	if not vis_mask then
		return
	end

	-- 1. Update active anti-Cloaker defenses and restore saved revives when clear.
	for bot_key, entry in pairs(self._active_defenses) do
		local bot = entry.bot
		if not _is_bot_healthy(bot) then
			self._active_defenses[bot_key] = nil
		else
			local brain = bot:brain()
			local cur_obj = brain and brain:objective()
			if cur_obj ~= entry.defend_obj then
				self._active_defenses[bot_key] = nil
			elseif not _target_needs_help(entry.saved_obj and entry.saved_obj.follow_unit) then
				local saved_obj = entry.saved_obj
				if saved_obj and saved_obj.followup_objective and saved_obj.followup_objective.type == "restore_keeper_state" then
					brain:set_objective(saved_obj.followup_objective)
				else
					brain:set_objective(nil)
				end
				self._active_defenses[bot_key] = nil
			elseif (t - entry.started_t) >= MAX_DEFENSE_DURATION then
				_restore_revive(bot, entry)
				self._active_defenses[bot_key] = nil
			else
				local bot_pos = _get_head_pos(bot)
				local target_pos = _get_head_pos(entry.saved_obj.follow_unit)
				local cloaker = _find_threatening_cloaker(
					gstate,
					bot_pos,
					target_pos,
					vis_mask,
					CLOAKER_DISENGAGE_RANGE_SQ
				)

				if cloaker then
					entry.cloaker = cloaker
					_focus_cloaker(bot, cloaker, t)
				else
					_restore_revive(bot, entry)
					self._active_defenses[bot_key] = nil
				end
			end
		end
	end

	-- 2. Check bots currently on a revive objective for nearby Cloaker threats.
	for _, ai_data in pairs(gstate:all_AI_criminals() or {}) do
		local bot = ai_data and ai_data.unit
		if _is_bot_healthy(bot) then
			local bot_key = bot:key()
			if not self._active_defenses[bot_key] then
				local brain = bot:brain()
				local obj = brain and brain:objective()
				if obj and obj.type == "revive" and _target_needs_help(obj.follow_unit) then
					local bot_pos = _get_head_pos(bot)
					local target_pos = _get_head_pos(obj.follow_unit)
					if bot_pos then
						local cloaker = _find_threatening_cloaker(
							gstate,
							bot_pos,
							target_pos,
							vis_mask,
							CLOAKER_RANGE_SQ
						)
						if cloaker then
							local nav_tracker = bot:movement() and bot:movement():nav_tracker()
							local defend_obj = {
								type = "defend_area",
								nav_seg = (nav_tracker and nav_tracker.nav_segment and nav_tracker:nav_segment()) or obj.nav_seg,
								pos = bot:position(),
								attitude = "engage",
								stance = "hos",
								haste = "run",
								scan = true,
								interrupt_dis = 0,
								interrupt_health = 0,
								followup_objective = obj,
								kpr_objective = true,
								_kpr_bb_rescue_defend = true,
							}

							self._active_defenses[bot_key] = {
								bot = bot,
								saved_obj = obj,
								defend_obj = defend_obj,
								cloaker = cloaker,
								started_t = t,
							}

							brain:set_objective(defend_obj)
							_focus_cloaker(bot, cloaker, t)
						end
					end
				end
			end
		end
	end
end

Keepers.BBRescue = BBRescue

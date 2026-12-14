_G.Keepers = _G.Keepers or {}

local mvec3_dis = mvector3.distance
local mvec3_dis_sq = mvector3.distance_sq
local mvec3_dot = mvector3.dot
local mvec3_norm = mvector3.normalize
local mvec3_sub = mvector3.subtract

local UPDATE_INTERVAL = 0.45
local MAX_RANGE = 3500
local MAX_RANGE_SQ = MAX_RANGE * MAX_RANGE
local MELEE_DISTANCE = 220
local CLOAKER_CLOSE_RANGE = 900
local TANK_CLOSE_RANGE = 1000
local REFERENCE_HEALTH = 160
local LOG_TWO = math.log(2)

local URGENCY_BAND = 1000000
local PRIMARY_BAND = 200000
local PREFERRED_FOCUS_BAND = 175000
local PREVIOUS_TARGET_BONUS = 25000
local MAX_EDGE_SCORE = 99999
local FORBIDDEN_COST = 1e12

local ROLE_WEIGHTS = {
	boss = 2.5,
	tank_medic = 2.5,
	spooc = 2.4,
	tank = 2.3,
	taser = 2.2,
	medic = 2.1,
	sniper = 2.0,
	phalanx_minion = 1.75,
	shield = 1.45,
	special = 1.35,
	normal = 1.0,
	captain_suppressed = 0.4,
}

local PHALANX_VIP_SET = {
	phalanx_vip = true,
	phalanx_vip_test = true,
}

local PHALANX_MINION_SET = {
	phalanx_minion = true,
}

local BBTargetPlanner = {
	_next_update_t = 0,
	_last_t = 0,
	_previous_by_bot = {},
}

local function _clamp(value, low, high)
	return math.min(math.max(value, low), high)
end

local function _get_tweak_name(unit)
	local base = alive(unit) and unit:base()
	return base and base._tweak_table or nil
end

local function _has_tag(base, tag)
	return base and base.has_tag and base:has_tag(tag) or false
end

local function _count_alive_phalanx_minions(gstate)
	local count = 0
	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	for _, rec in pairs(enemies) do
		local u = rec and rec.unit
		if alive(u) then
			local tn = _get_tweak_name(u)
			if tn and PHALANX_MINION_SET[tn] then
				local dmg = u:character_damage()
				if dmg and not (dmg.dead and dmg:dead()) then
					count = count + 1
				end
			end
		end
	end
	return count
end

local function _classify_enemy(unit, captain_suppressed)
	local base = unit:base()
	local tn = base and base._tweak_table or ""
	local anim = unit.anim_data and unit:anim_data()
	local brain = unit.brain and unit:brain()
	local ldata = brain and brain._logic_data
	local internal = ldata and ldata.internal_data

	local is_boss = tn == "biker_boss" or tn == "chavez_boss" or tn == "drug_lord_boss"
		or tn == "hector_boss" or tn == "mobster_boss" or tn == "triad_boss"
		or _has_tag(base, "boss")
	local is_spooc = tn == "spooc" or tn == "shadow_spooc" or _has_tag(base, "spooc")
	local is_taser = tn == "taser" or _has_tag(base, "taser")
	local is_medic = tn == "medic" or tn == "medic_m4" or _has_tag(base, "medic")
	local is_sniper = tn == "sniper" or _has_tag(base, "sniper")
	local is_tank = tn == "tank" or tn == "tank_hw" or tn == "tank_medic" or tn == "tank_mini" or _has_tag(base, "tank")
	local is_shield = tn == "shield" or PHALANX_MINION_SET[tn] or PHALANX_VIP_SET[tn] or _has_tag(base, "shield")

	local is_tasing = (anim and anim.tasing == true)
		or (unit:movement() and unit:movement().tasing and unit:movement():tasing())
		or (ldata and ldata.tasing ~= nil)
		or false
	local is_spooc_attack = (anim and (anim.spooc_attack == true or anim.sprint == true))
		or (internal and internal.spooc_attack == true)
		or false
	local is_healing = (anim and anim.heal == true) or false
	local is_firing = (internal and internal.firing == true)
		or (anim and anim.fire == true)
		or (unit.weapon and unit:weapon() and unit:weapon()._shooting == true)
		or false

	local role = "normal"
	local role_mul = ROLE_WEIGHTS.normal
	local focus = nil

	if captain_suppressed and PHALANX_VIP_SET[tn] then
		role = "captain_suppressed"
		role_mul = ROLE_WEIGHTS.captain_suppressed
	elseif is_boss then
		role = "boss"
		role_mul = ROLE_WEIGHTS.boss
		focus = "durable"
	elseif tn == "tank_medic" or (is_tank and is_medic) then
		role = "tank_medic"
		role_mul = ROLE_WEIGHTS.tank_medic
		focus = "durable"
	elseif is_spooc then
		role = "spooc"
		role_mul = ROLE_WEIGHTS.spooc
		focus = "urgent"
	elseif is_tank then
		role = "tank"
		role_mul = ROLE_WEIGHTS.tank
		focus = "durable"
	elseif is_taser then
		role = "taser"
		role_mul = ROLE_WEIGHTS.taser
		focus = "urgent"
	elseif is_medic then
		role = "medic"
		role_mul = ROLE_WEIGHTS.medic
		focus = "urgent"
	elseif is_sniper then
		role = "sniper"
		role_mul = ROLE_WEIGHTS.sniper
	elseif PHALANX_MINION_SET[tn] then
		role = "phalanx_minion"
		role_mul = ROLE_WEIGHTS.phalanx_minion
	elseif is_shield then
		role = "shield"
		role_mul = ROLE_WEIGHTS.shield
	elseif _has_tag(base, "special") then
		role = "special"
		role_mul = ROLE_WEIGHTS.special
	end

	return {
		tweak_name = tn,
		role = role,
		role_mul = role_mul,
		focus = focus,
		is_spooc = is_spooc,
		is_taser = is_taser,
		is_medic = is_medic,
		is_sniper = is_sniper,
		is_tank = is_tank,
		is_shield = is_shield,
		is_boss = is_boss,
		is_tasing = is_tasing,
		is_spooc_attack = is_spooc_attack,
		is_healing = is_healing,
		is_firing = is_firing,
		captain_suppressed = captain_suppressed and PHALANX_VIP_SET[tn] or false,
	}
end

local function _get_bot_weapon_info(bot)
	local inv = bot:inventory()
	local wep_unit = inv and inv:equipped_unit()
	if not alive(wep_unit) then
		return "unknown", false
	end

	local wep_base = wep_unit:base()
	if not wep_base then
		return "unknown", false
	end

	local wep_tweak = wep_base.weapon_tweak_data and wep_base:weapon_tweak_data()
	local has_ap = (wep_base._can_shoot_through_shield == true)
		or (wep_tweak and wep_tweak.can_shoot_through_shield == true)
		or false

	if not wep_base.is_category then
		return "unknown", has_ap
	end

	local category = "rifle"
	if wep_base:is_category("snp") then
		category = "sniper"
	elseif wep_base:is_category("shotgun") then
		category = "shotgun"
	elseif wep_base:is_category("flamethrower") then
		category = "flamethrower"
	elseif wep_base:is_category("smg") then
		category = "smg"
	elseif wep_base:is_category("lmg") then
		category = "lmg"
	elseif wep_base:is_category("assault_rifle") then
		category = "assault_rifle"
	elseif wep_base:is_category("akimbo") then
		category = "akimbo"
	elseif wep_base:is_category("pistol") then
		category = "pistol"
	end

	return category, has_ap
end

local function _range_multiplier_for_weapon(category, dist)
	if category == "sniper" then
		if dist > 1200 then
			return 1.30
		elseif dist < 400 then
			return 0.75
		end
	elseif category == "shotgun" or category == "flamethrower" then
		if dist < 900 then
			return 1.35
		elseif dist > 1800 then
			return 0.55
		end
	elseif category == "smg" or category == "pistol" or category == "akimbo" then
		if dist < 1100 then
			return 1.20
		elseif dist > 2200 then
			return 0.70
		end
	elseif category == "assault_rifle" or category == "lmg" then
		if dist >= 500 and dist <= 2400 then
			return 1.10
		end
	end
	return 1.0
end

local function _is_bot_eligible(bot)
	if not alive(bot) then
		return false
	end

	local mov = bot:movement()
	if not mov or (mov.cool and mov:cool()) then
		return false
	end
	if mov.carrying_bag and mov:carrying_bag() then
		return false
	end

	local dmg = bot:character_damage()
	if not dmg
		or (dmg.need_revive and dmg:need_revive())
		or (dmg.arrested and dmg:arrested())
		or (dmg.dead and dmg:dead())
	then
		return false
	end

	local anim = bot:anim_data()
	if anim and anim.acting then
		return false
	end

	local inter = bot.interaction and bot:interaction()
	if inter and inter.active and inter:active() then
		return false
	end

	local brain = bot:brain()
	local ldata = brain and brain._logic_data
	if not ldata then
		return false
	end

	local obj = brain.objective and brain:objective()
	if obj and (obj.type == "revive" or obj.type == "act" or obj.type == "free" or obj.type == "disabled" or obj.type == "surrender") then
		return false
	end

	return true
end

local function _is_enemy_valid(enemy, gstate)
	if not alive(enemy) then
		return false
	end

	local dmg = enemy:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) then
		return false
	end

	local base = enemy:base()
	if base and base.kpr_minion_owner_peer_id then
		return false
	end

	if gstate.is_enemy_converted_to_criminal and gstate:is_enemy_converted_to_criminal(enemy) then
		return false
	end

	local brain = enemy:brain()
	local ldata = brain and brain._logic_data
	if ldata and (ldata.is_converted or ldata.surrender_window) then
		return false
	end

	local anim = enemy:anim_data()
	if anim and (anim.hands_tied or anim.surrender) then
		return false
	end

	local mov = enemy:movement()
	if not mov or not mov.m_head_pos or not mov:m_head_pos() then
		return false
	end

	return true
end

local function _is_shield_blocked(bot_head, enemy_info)
	if not enemy_info.flags.is_shield or enemy_info.flags.captain_suppressed then
		return false
	end
	local enemy_fwd = enemy_info.fwd
	if not enemy_fwd then
		return false
	end

	local dir = Vector3()
	mvec3_sub(dir, bot_head, enemy_info.head_pos)
	mvec3_norm(dir)
	return mvec3_dot(enemy_fwd, dir) > 0.35
end

local function _score_edge(bot_info, enemy_info)
	local dist = mvec3_dis(bot_info.head_pos, enemy_info.head_pos)
	local flags = enemy_info.flags

	local score = (1000 / math.max(dist, 100)) * 250
	score = score * flags.role_mul

	if not flags.is_sniper then
		if dist > 2500 then
			score = score * 0.55
		elseif dist > 1600 then
			score = score * 0.80
		elseif dist < 500 then
			score = score * 1.25
		end
	elseif dist > 1600 then
		score = score * 1.15
	end

	if not flags.captain_suppressed then
		if enemy_info.max_health and enemy_info.max_health > 0 then
			local hp_scale = 1 + 0.25 * (math.log(enemy_info.max_health / REFERENCE_HEALTH) / LOG_TWO)
			score = score * _clamp(hp_scale, 0.85, 1.50)
		end

		if enemy_info.health_ratio and enemy_info.health_ratio < 0.35 then
			score = score * (flags.focus == "durable" and 1.45 or 1.25)
		end

		if flags.is_spooc_attack then
			score = score * (dist < CLOAKER_CLOSE_RANGE and 1.85 or 1.50)
		elseif flags.is_spooc and dist < CLOAKER_CLOSE_RANGE then
			score = score * 1.45
		end

		if flags.is_tasing then
			score = score * 1.75
		end

		if flags.is_healing then
			score = score * 1.50
		end

		if flags.is_firing then
			score = score * 1.15
		end

		if enemy_info.target_u_key == bot_info.key then
			score = score * 1.25
		elseif enemy_info.targets_team then
			score = score * 1.12
		end
	end

	if flags.is_shield and not bot_info.has_ap and dist > MELEE_DISTANCE then
		if _is_shield_blocked(bot_info.head_pos, enemy_info) then
			score = score * 0.25
		else
			score = score * 1.20
		end
	end

	score = score * _range_multiplier_for_weapon(bot_info.weapon_category, dist)

	if bot_info.head_fwd then
		local dir_to_enemy = Vector3()
		mvec3_sub(dir_to_enemy, enemy_info.head_pos, bot_info.head_pos)
		mvec3_norm(dir_to_enemy)
		local facing_dot = mvec3_dot(bot_info.head_fwd, dir_to_enemy)
		score = score * (1 + 0.15 * facing_dot)
	end

	local urgency = 1
	if flags.is_boss
		or flags.is_tasing
		or flags.is_spooc_attack
		or flags.is_healing
		or (flags.is_spooc and dist < CLOAKER_CLOSE_RANGE)
		or (flags.is_tank and dist < TANK_CLOSE_RANGE)
	then
		urgency = 3
	elseif flags.focus or flags.is_sniper then
		urgency = 2
	end

	return _clamp(score, 1, MAX_EDGE_SCORE), urgency
end

local function _slot_factor(target, slot_index, preferred)
	if slot_index <= 1 then
		return 1
	end
	if preferred and slot_index == 2 then
		if target.focus == "urgent" then
			return 0.85
		elseif target.focus == "durable" then
			return 0.65
		end
	end
	return 0.35 * math.pow(0.5, math.max(slot_index - 2, 0))
end

local function _append_job(jobs, target, slot_index, preferred)
	table.insert(jobs, {
		target_key = target.key,
		slot = slot_index,
		preferred = preferred == true,
		factor = _slot_factor(target, slot_index, preferred),
	})
end

local function _build_jobs(targets, n_workers)
	local jobs = {}
	local next_slot = {}

	for _, target in ipairs(targets) do
		_append_job(jobs, target, 1, false)
		next_slot[target.key] = 2
	end

	for _, target in ipairs(targets) do
		if target.focus then
			_append_job(jobs, target, 2, true)
			next_slot[target.key] = 3
		end
	end

	local cursor = 1
	while #jobs < n_workers and #targets > 0 do
		local target = targets[cursor]
		local slot_index = next_slot[target.key] or 1
		_append_job(jobs, target, slot_index, false)
		next_slot[target.key] = slot_index + 1

		cursor = cursor + 1
		if cursor > #targets then
			cursor = 1
		end
	end

	return jobs, next_slot
end

local function _edge_utility(edge, job, previous_target)
	local urgency = _clamp(edge.urgency or 1, 1, 3)
	local score = _clamp(edge.score or 0, 0, MAX_EDGE_SCORE)
	local coverage_band = job.slot == 1 and PRIMARY_BAND
		or (job.preferred and PREFERRED_FOCUS_BAND or 0)
	local previous_bonus = previous_target and previous_target == job.target_key
		and PREVIOUS_TARGET_BONUS
		or 0

	return urgency * URGENCY_BAND
		+ coverage_band
		+ previous_bonus
		+ score * job.factor
end

local function _solve_jobs(bots, edges, previous_by_bot, jobs)
	local hungarian = Keepers.BBHungarian
	if not hungarian then
		return {}
	end

	local max_utility = 0
	local utilities = {}

	for i, bot_info in ipairs(bots) do
		utilities[i] = {}
		local bot_edges = edges[bot_info.key] or {}
		local prev_target = previous_by_bot[bot_info.key]

		for j, job in ipairs(jobs) do
			local utility = 0
			if not job.dummy then
				local edge = bot_edges[job.target_key]
				if edge then
					utility = _edge_utility(edge, job, prev_target)
				else
					utility = false
				end
			end

			utilities[i][j] = utility
			if utility and utility > max_utility then
				max_utility = utility
			end
		end
	end

	local cost_matrix = {}
	for i = 1, #bots do
		cost_matrix[i] = {}
		for j = 1, #jobs do
			local utility = utilities[i][j]
			cost_matrix[i][j] = utility == false and FORBIDDEN_COST or (max_utility - utility)
		end
	end

	return hungarian.solve(cost_matrix, #bots, #jobs)
end

local function _append_sparse_jobs(jobs, next_slot, targets, bots, edges, assignment)
	local appended = false

	for bot_index, bot_info in ipairs(bots) do
		local bot_edges = edges[bot_info.key] or {}
		local job_index = assignment[bot_index]
		local job = job_index and jobs[job_index]
		local has_reachable_job = job and not job.dummy and bot_edges[job.target_key] ~= nil

		if not has_reachable_job then
			for _, target in ipairs(targets) do
				if bot_edges[target.key] then
					local slot_index = next_slot[target.key] or 1
					local preferred = target.focus ~= nil and slot_index == 2
					_append_job(jobs, target, slot_index, preferred)
					next_slot[target.key] = slot_index + 1
					appended = true
				end
			end
		end
	end

	return appended
end

local function _apply_target(bot, enemy_unit, t)
	local brain = alive(bot) and bot:brain()
	local data = brain and brain._logic_data
	if not data or not alive(enemy_unit) then
		return
	end

	data.kpr_preferred_target = enemy_unit

	local mov = enemy_unit:movement()
	local head_pos = mov and mov:m_head_pos()
	local tracker = mov and mov:nav_tracker()
	if not head_pos or not tracker then
		return
	end

	pcall(function()
		local ekey = enemy_unit:key()
		local detected = data.detected_attention_objects
		if not detected then
			return
		end
		local att_data = detected[ekey]
			or CopLogicBase._create_detected_attention_object_data(t, bot, ekey, enemy_unit, head_pos, tracker)
		if att_data then
			att_data.verified = true
			att_data.verified_t = t
			att_data.reaction = AIAttentionObject.REACT_SHOOT
			detected[ekey] = att_data
			local set_fn = (TeamAILogicBase and TeamAILogicBase._set_attention_obj)
				or CopLogicBase._set_attention_obj
			if set_fn then
				set_fn(data, att_data, AIAttentionObject.REACT_SHOOT)
			end
		end
	end)
end

--- Runs throttled adaptive target assignment for eligible Team AI bots in Loud.
--- @param t number|nil Current game time
function BBTargetPlanner:update(t)
	if not Network or not Network:is_server() then
		return
	end
	if not Keepers.BBHungarian then
		return
	end

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() then
		return
	end

	t = t or (TimerManager and TimerManager:game() and TimerManager:game():time()) or 0
	if t < (self._last_t or 0) then
		self._next_update_t = 0
		self._previous_by_bot = {}
	end
	self._last_t = t

	if t < (self._next_update_t or 0) then
		return
	end
	self._next_update_t = t + UPDATE_INTERVAL

	local vis_mask = managers.slot and managers.slot:get_mask("AI_visibility")
	if not vis_mask then
		return
	end

	local bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if _is_bot_eligible(bot) then
			local mov = bot:movement()
			local head_pos = mov and mov:m_head_pos()
			if head_pos then
				local category, has_ap = _get_bot_weapon_info(bot)
				table.insert(bots, {
					unit = bot,
					key = tostring(bot:key()),
					head_pos = head_pos,
					head_fwd = mov.m_head_fwd and mov:m_head_fwd() or nil,
					weapon_category = category,
					has_ap = has_ap,
				})
			end
		end
	end

	if #bots == 0 then
		return
	end

	local phalanx_minions = _count_alive_phalanx_minions(gstate)
	local captain_suppressed = phalanx_minions > 0

	local edges = {}
	for _, bot_info in ipairs(bots) do
		edges[bot_info.key] = {}
	end

	local targets = {}
	local target_by_key = {}

	local all_enemies = managers.enemy and managers.enemy:all_enemies() or {}
	for _, record in pairs(all_enemies) do
		local enemy = record and record.unit
		if _is_enemy_valid(enemy, gstate) then
			local mov = enemy:movement()
			local head_pos = mov:m_head_pos()
			local dmg = enemy:character_damage()
			local e_brain = enemy:brain()
			local e_att = e_brain and e_brain._logic_data and e_brain._logic_data.attention_obj
			local flags = _classify_enemy(enemy, captain_suppressed)

			local enemy_info = {
				unit = enemy,
				key = tostring(enemy:key()),
				head_pos = head_pos,
				fwd = mov.m_fwd and mov:m_fwd() or nil,
				health_ratio = dmg.health_ratio and dmg:health_ratio() or 1,
				max_health = dmg._HEALTH_INIT or REFERENCE_HEALTH,
				target_u_key = e_att and e_att.u_key and tostring(e_att.u_key) or nil,
				targets_team = e_att and e_att.criminal_record ~= nil or false,
				flags = flags,
			}

			local max_score = 0
			local max_urgency = 1
			local any_edge = false

			for _, bot_info in ipairs(bots) do
				if mvec3_dis_sq(bot_info.head_pos, head_pos) <= MAX_RANGE_SQ then
					if not World:raycast("ray", bot_info.head_pos, head_pos, "slot_mask", vis_mask, "report") then
						local score, urgency = _score_edge(bot_info, enemy_info)
						edges[bot_info.key][enemy_info.key] = {
							score = score,
							urgency = urgency,
						}
						any_edge = true
						if urgency > max_urgency then
							max_urgency = urgency
						end
						if score > max_score then
							max_score = score
						end
					end
				end
			end

			if any_edge then
				local target_entry = {
					key = enemy_info.key,
					unit = enemy,
					focus = flags.focus,
					urgency = max_urgency,
					max_score = max_score,
				}
				table.insert(targets, target_entry)
				target_by_key[enemy_info.key] = target_entry
			end
		end
	end

	if #targets == 0 then
		return
	end

	table.sort(targets, function(a, b)
		if a.urgency ~= b.urgency then
			return a.urgency > b.urgency
		end
		if a.max_score ~= b.max_score then
			return a.max_score > b.max_score
		end
		return a.key < b.key
	end)

	local jobs, next_slot = _build_jobs(targets, #bots)
	for _ = 1, #bots do
		table.insert(jobs, { dummy = true })
	end

	local assignment = _solve_jobs(bots, edges, self._previous_by_bot, jobs)
	if _append_sparse_jobs(jobs, next_slot, targets, bots, edges, assignment) then
		assignment = _solve_jobs(bots, edges, self._previous_by_bot, jobs)
	end

	local new_previous = {}
	for bot_index, bot_info in ipairs(bots) do
		local job_index = assignment[bot_index]
		local job = job_index and jobs[job_index]
		local bot_edges = edges[bot_info.key]
		if job and not job.dummy and bot_edges and bot_edges[job.target_key] then
			local target_entry = target_by_key[job.target_key]
			if target_entry and alive(target_entry.unit) then
				new_previous[bot_info.key] = job.target_key
				_apply_target(bot_info.unit, target_entry.unit, t)
			end
		end
	end

	self._previous_by_bot = new_previous
end

Keepers.BBTargetPlanner = BBTargetPlanner
return BBTargetPlanner

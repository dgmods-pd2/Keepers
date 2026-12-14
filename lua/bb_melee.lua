_G.Keepers = _G.Keepers or {}

local mvec3_dis = mvector3.distance
local mvec3_dir = mvector3.direction
local mvec3_dot = mvector3.dot

local SCAN_INTERVAL = 0.45
local BOT_MELEE_COOLDOWN = 1.8
local MELEE_RANGE = 210
local FRONT_DOT_THRESHOLD = 0.35
local MIN_LOS_DIST = 20
local LOS_RAY_FRACTION = 0.85

local SHIELD_PRIORITY_BONUS = 1000
local FRONT_PRIORITY_BONUS = 400

local tmp_dir = Vector3()

local function _has_world_los(from_pos, to_pos)
	local dist = mvec3_dis(from_pos, to_pos)
	if dist < MIN_LOS_DIST then
		return true
	end
	local mask = managers.slot and managers.slot:get_mask("world_geometry")
	if not mask then
		return true
	end
	local ray = World:raycast("ray", from_pos, to_pos, "slot_mask", mask)
	return not ray or ray.distance >= dist * LOS_RAY_FRACTION
end

local function _is_shield_enemy(enemy_unit)
	local base = enemy_unit:base()
	if not base then
		return false
	end

	local etype = base.get_type and base:get_type() or base._tweak_table
	if etype == "shield" or etype == "phalanx_minion" then
		return true
	end

	if base.has_tag and base:has_tag("shield") then
		return true
	end

	return false
end

local function _is_bot_eligible(bot)
	if not alive(bot) then
		return false
	end

	local dmg = bot:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) or (dmg.need_revive and dmg:need_revive()) or (dmg.arrested and dmg:arrested()) then
		return false
	end

	local mov = bot:movement()
	if not mov or (mov.cool and mov:cool()) or (mov.carrying_bag and mov:carrying_bag()) then
		return false
	end

	if mov.chk_action_forbidden and mov:chk_action_forbidden("melee") then
		return false
	end

	local anim = bot:anim_data()
	if anim and (anim.downed or anim.bleedout or anim.fatal or anim.arrested or anim.melee or anim.reload or anim.equip or anim.act or anim.interact) then
		return false
	end

	local brain = bot:brain()
	local logic_data = brain and brain._logic_data
	local internal_data = logic_data and logic_data.internal_data
	if internal_data and internal_data.acting then
		return false
	end

	return true
end

local function _is_valid_melee_target(enemy_unit)
	if not alive(enemy_unit) then
		return false
	end

	local dmg = enemy_unit:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) or not dmg.damage_melee then
		return false
	end

	local brain = enemy_unit:brain()
	local anim = enemy_unit:anim_data()
	if (brain and brain.is_hostage and brain:is_hostage()) or (anim and (anim.hands_tied or anim.surrender)) then
		return false
	end

	return true
end

local function _execute_melee_strike(bot, enemy_unit, bot_head, enemy_head, is_shield)
	local edmg = enemy_unit:character_damage()
	local unit_body = enemy_unit:body("body") or enemy_unit:body(0)
	if not (edmg and unit_body) then
		return false
	end

	local mov = bot:movement()
	if mov and mov.play_redirect then
		local ok_anim, redirected = pcall(mov.play_redirect, mov, "melee")
		if ok_anim and redirected then
			local sess = managers.network and managers.network:session()
			if sess and sess.send_to_peers_synched then
				pcall(sess.send_to_peers_synched, sess, "play_distance_interact_redirect", bot, "melee")
			end
		end
	end

	local current_wep = bot:inventory() and bot:inventory():equipped_unit()
	local ray_vec = enemy_head - bot_head
	local col_ray = {
		ray = ray_vec,
		body = unit_body,
		position = enemy_head,
	}

	local health_init = edmg._HEALTH_INIT or 40
	local melee_damage = is_shield and 0 or math.max(10, math.ceil(health_init * 0.5))

	local damage_info = {
		attacker_unit = bot,
		weapon_unit = current_wep,
		variant = "melee",
		damage = melee_damage,
		damage_effect = 1,
		col_ray = col_ray,
		origin = bot_head,
	}

	if is_shield then
		damage_info.shield_knock = true
	else
		damage_info.knock_down = true
	end

	local ok_dmg = pcall(edmg.damage_melee, edmg, damage_info)
	return ok_dmg
end

Keepers.BBMelee = {
	_next_scan_t = 0,
	_last_t = 0,
	_bot_melee_t = {},

	_reset = function(self)
		self._next_scan_t = 0
		self._bot_melee_t = {}
	end,

	update = function(self, t)
		if not (Network and Network:is_server()) then
			return
		end

		local gstate = managers.groupai and managers.groupai:state()
		if not gstate or gstate:whisper_mode() then
			return
		end

		t = t or (TimerManager and TimerManager:game() and TimerManager:game():time()) or 0
		if t < self._last_t then
			self:_reset()
		end
		self._last_t = t

		if t < self._next_scan_t then
			return
		end
		self._next_scan_t = t + SCAN_INTERVAL

		local ai_criminals = gstate:all_AI_criminals()
		local enemies = managers.enemy and managers.enemy:all_enemies()
		if not (ai_criminals and enemies) then
			return
		end

		for _, unit_data in pairs(ai_criminals) do
			local bot = unit_data and unit_data.unit
			if _is_bot_eligible(bot) then
				local bkey = tostring(bot:key())
				local last_melee = self._bot_melee_t[bkey]
				if not last_melee or (t - last_melee) >= BOT_MELEE_COOLDOWN then
					local bmov = bot:movement()
					local bhead = (bmov.m_head_pos and bmov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
					local brot = bmov.m_rot and bmov:m_rot()
					local look_vec = brot and brot:y()

					local best_enemy
					local best_head
					local best_is_shield = false
					local best_score = -math.huge

					for _, edata in pairs(enemies) do
						local enemy_unit = edata and edata.unit
						if _is_valid_melee_target(enemy_unit) then
							local emov = enemy_unit:movement()
							local ehead = (emov and emov.m_head_pos and emov:m_head_pos()) or (enemy_unit:position() + Vector3(0, 0, 145))
							local dist = mvec3_dis(bhead, ehead)

							if dist <= MELEE_RANGE and _has_world_los(bhead, ehead) then
								local is_shield = _is_shield_enemy(enemy_unit)
								local in_front = true
								if look_vec then
									mvec3_dir(tmp_dir, bhead, ehead)
									in_front = mvec3_dot(look_vec, tmp_dir) >= FRONT_DOT_THRESHOLD
								end

								local score = (is_shield and SHIELD_PRIORITY_BONUS or 0)
									+ (in_front and FRONT_PRIORITY_BONUS or 0)
									- dist

								if score > best_score then
									best_score = score
									best_enemy = enemy_unit
									best_head = ehead
									best_is_shield = is_shield
								end
							end
						end
					end

					if best_enemy then
						local struck = _execute_melee_strike(bot, best_enemy, bhead, best_head, best_is_shield)
						if struck then
							self._bot_melee_t[bkey] = t
						end
					end
				end
			end
		end
	end,
}

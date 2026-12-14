_G.Keepers = _G.Keepers or {}

local mvec3_dis = mvector3.distance

local SCAN_INTERVAL = 1.0
local MAX_MARK_DISTANCE = 2800
local BOT_CALLOUT_COOLDOWN = 12.0
local GLOBAL_CALLOUT_COOLDOWN = 4.0
local ENEMY_MARK_COOLDOWN = 8.0
local MIN_LOS_DIST = 20
local LOS_RAY_FRACTION = 0.85

local SPECIAL_TYPES = {
	spooc = true,
	taser = true,
	tank = true,
	medic = true,
	sniper = true,
	shield = true,
}

local CALLOUT_BY_TYPE = {
	tank = "f30x_any",
	shield = "f31x_any",
	taser = "f32x_any",
	spooc = "f33x_any",
	sniper = "g90",
	medic = "f47x_any",
}

local MARK_CONTOUR_IDS = {
	"mark_enemy",
	"mark_enemy_damage_bonus",
	"mark_enemy_damage_bonus_distance",
	"mark_unit_dangerous",
	"mark_unit_dangerous_damage_bonus",
	"mark_unit_dangerous_damage_bonus_distance",
}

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

local function _has_mark_contour(contour)
	if not contour or not contour.has_id then
		return false
	end
	for _, contour_id in ipairs(MARK_CONTOUR_IDS) do
		if contour:has_id(contour_id) then
			return true
		end
	end
	return false
end

local function _resolve_contour_id(enemy_type)
	local player_mgr = managers.player
	if not player_mgr then
		return "mark_enemy", 1
	end

	local contour_id
	if player_mgr.get_contour_for_marked_enemy then
		contour_id = player_mgr:get_contour_for_marked_enemy(enemy_type)
	end

	if not contour_id or contour_id == "" then
		if player_mgr.has_category_upgrade and player_mgr:has_category_upgrade("player", "mark_enemy_damage_bonus_distance") then
			contour_id = "mark_enemy_damage_bonus_distance"
		elseif player_mgr.has_category_upgrade and player_mgr:has_category_upgrade("player", "mark_enemy_damage_bonus") then
			contour_id = "mark_enemy_damage_bonus"
		else
			contour_id = "mark_enemy"
		end
	end

	local duration_mul = player_mgr.upgrade_value and player_mgr:upgrade_value("player", "mark_enemy_time_multiplier", 1) or 1
	return contour_id, duration_mul
end

local function _resolve_special_type(enemy_unit)
	local base = enemy_unit:base()
	if not base then
		return nil
	end

	local etype = base.get_type and base:get_type() or base._tweak_table
	if etype and SPECIAL_TYPES[etype] then
		return etype
	end

	if etype == "phalanx_minion" then
		return "shield"
	end

	if base.has_tag then
		for special_type in pairs(SPECIAL_TYPES) do
			if base:has_tag(special_type) then
				return special_type
			end
		end
	end

	return nil
end

local function _resolve_callout(enemy_unit, special_type)
	if special_type == "sniper" then
		return "g90"
	end

	local base = enemy_unit:base()
	local char_tweak = base and base.char_tweak and base:char_tweak()
	local priority_shout = char_tweak and char_tweak.priority_shout
	if priority_shout and priority_shout ~= "" then
		return tostring(priority_shout) .. "x_any"
	end

	return CALLOUT_BY_TYPE[special_type] or "f30x_any"
end

local function _is_bot_ready(bot)
	if not alive(bot) then
		return false
	end

	local dmg = bot:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) or (dmg.need_revive and dmg:need_revive()) or (dmg.arrested and dmg:arrested()) then
		return false
	end

	local mov = bot:movement()
	if not mov or (mov.cool and mov:cool()) then
		return false
	end

	local anim = bot:anim_data()
	if anim and (anim.downed or anim.bleedout or anim.fatal or anim.arrested or anim.act) then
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

local function _is_valid_special_target(enemy_unit)
	if not alive(enemy_unit) then
		return false, nil
	end

	local dmg = enemy_unit:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) then
		return false, nil
	end

	local brain = enemy_unit:brain()
	local anim = enemy_unit:anim_data()
	if (brain and brain.is_hostage and brain:is_hostage()) or (anim and (anim.hands_tied or anim.surrender)) then
		return false, nil
	end

	local special_type = _resolve_special_type(enemy_unit)
	if not special_type then
		return false, nil
	end

	local contour = enemy_unit:contour()
	if not contour or _has_mark_contour(contour) then
		return false, nil
	end

	return true, special_type
end

local function _prune_timestamps(tbl, now, max_age)
	for k, ts in pairs(tbl) do
		if (now - ts) > max_age then
			tbl[k] = nil
		end
	end
end

Keepers.BBMarking = {
	_next_scan_t = 0,
	_last_t = 0,
	_last_callout_t = -100,
	_bot_callout_t = {},
	_enemy_mark_t = {},

	_reset = function(self)
		self._next_scan_t = 0
		self._last_callout_t = -100
		self._bot_callout_t = {}
		self._enemy_mark_t = {}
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

		_prune_timestamps(self._bot_callout_t, t, BOT_CALLOUT_COOLDOWN * 2)
		_prune_timestamps(self._enemy_mark_t, t, ENEMY_MARK_COOLDOWN * 2)

		local ai_criminals = gstate:all_AI_criminals()
		if not ai_criminals then
			return
		end

		local ready_bots = {}
		for _, unit_data in pairs(ai_criminals) do
			local bot = unit_data and unit_data.unit
			if _is_bot_ready(bot) then
				local bmov = bot:movement()
				local bhead = (bmov.m_head_pos and bmov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
				table.insert(ready_bots, {
					unit = bot,
					key = tostring(bot:key()),
					head = bhead,
				})
			end
		end

		if #ready_bots == 0 then
			return
		end

		local enemies = managers.enemy and managers.enemy:all_enemies()
		if not enemies then
			return
		end

		local best_bot
		local best_enemy
		local best_special_type
		local best_dist = MAX_MARK_DISTANCE

		for _, edata in pairs(enemies) do
			local enemy_unit = edata and edata.unit
			local valid, special_type = _is_valid_special_target(enemy_unit)
			if valid then
				local ekey = tostring(enemy_unit:key())
				local last_mark = self._enemy_mark_t[ekey]
				if not last_mark or (t - last_mark) >= ENEMY_MARK_COOLDOWN then
					local emov = enemy_unit:movement()
					local ehead = (emov and emov.m_head_pos and emov:m_head_pos()) or (enemy_unit:position() + Vector3(0, 0, 145))
					for _, bot_entry in ipairs(ready_bots) do
						local dist = mvec3_dis(bot_entry.head, ehead)
						if dist <= best_dist and _has_world_los(bot_entry.head, ehead) then
							best_dist = dist
							best_bot = bot_entry
							best_enemy = enemy_unit
							best_special_type = special_type
						end
					end
				end
			end
		end

		if not (best_enemy and best_bot) then
			return
		end

		local contour = best_enemy:contour()
		local contour_id, duration_mul = _resolve_contour_id(best_special_type)
		local ok, added = pcall(contour.add, contour, contour_id, true, duration_mul)
		if not ok or not added then
			return
		end

		self._enemy_mark_t[tostring(best_enemy:key())] = t

		if (t - self._last_callout_t) < GLOBAL_CALLOUT_COOLDOWN then
			return
		end

		local bot_last_callout = self._bot_callout_t[best_bot.key]
		if bot_last_callout and (t - bot_last_callout) < BOT_CALLOUT_COOLDOWN then
			return
		end

		local sound = best_bot.unit:sound()
		if sound and sound.say and not (sound.speaking and sound:speaking()) then
			local callout = _resolve_callout(best_enemy, best_special_type)
			local said_ok = pcall(sound.say, sound, callout, true, true)
			if said_ok then
				self._bot_callout_t[best_bot.key] = t
				self._last_callout_t = t
			end
		end
	end,
}

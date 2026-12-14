_G.Keepers = _G.Keepers or {}

local mvec3_dir = mvector3.direction
local mvec3_dis_sq = mvector3.distance_sq
local mvec3_dot = mvector3.dot

local INTIMIDATE_RANGE_SQ = 900 * 900
local MIN_LOOK_DOT = 0.5
local UPDATE_INTERVAL = 1.2
local BOT_SHOUT_COOLDOWN = 2.5
local BLACKLIST_TTL = 25.0
local MAX_ATTEMPTS = 2

local SPECIAL_TWEAK_TABLES = {
	tank = true,
	tank_hw = true,
	tank_medic = true,
	tank_mini = true,
	taser = true,
	spooc = true,
	spooc_titan = true,
	medic = true,
	shield = true,
	sniper = true,
	phalanx_minion = true,
	phalanx_vip = true,
	captain = true,
	mobster_boss = true,
	hector_boss = true,
	hector_boss_no_armor = true,
	biker_boss = true,
	chavez_boss = true,
	drug_lord_boss = true,
	drug_lord_boss_stealth = true,
	triad_boss = true,
	triad_boss_no_armor = true,
	ranch_boss = true,
	deep_boss = true,
	turret = true,
	swat_van_turret_module = true,
	ceiling_turret_module = true,
	aa_turret_module = true,
	crate_turret_module = true,
	marshal_marksman = true,
	marshal_shield = true,
	marshal_shield_break = true,
}

local SPECIAL_TAGS = {
	"special",
	"tank",
	"taser",
	"spooc",
	"medic",
	"shield",
	"sniper",
	"phalanx",
	"turret",
	"boss",
}

local BBDomination = {
	_next_update_t = 0,
	_blacklist = {},
	_attempts = {},
	_bot_cooldowns = {},
}

local _tmp_dir = Vector3()

local function _is_bot_eligible(bot, t)
	if not alive(bot) then
		return false
	end

	local bot_key = bot:key()
	if t < (BBDomination._bot_cooldowns[bot_key] or 0) then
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
	if anim and (anim.tased or anim.reload or anim.hands_tied) then
		return false
	end

	local mov = bot:movement()
	if not mov or (mov.carrying_bag and mov:carrying_bag()) then
		return false
	end

	local sound = bot:sound()
	if sound and sound.speaking and sound:speaking() then
		return false
	end

	local inter = bot.interaction and bot:interaction()
	if inter and inter.active and inter:active() then
		return false
	end

	local brain = bot:brain()
	if not brain then
		return false
	end

	local obj = brain.objective and brain:objective()
	if obj and (obj.type == "revive" or obj.type == "interact" or obj.type == "act") then
		return false
	end

	local ldata = brain._logic_data
	if ldata and ldata.internal_data and ldata.internal_data.acting then
		return false
	end

	return true
end

local function _is_special_enemy(enemy)
	local base = enemy:base()
	if not base then
		return true
	end

	local tweak_name = base._tweak_table
	if not tweak_name or SPECIAL_TWEAK_TABLES[tweak_name] then
		return true
	end

	if base.has_tag then
		for _, tag in ipairs(SPECIAL_TAGS) do
			if base:has_tag(tag) then
				return true
			end
		end
	end

	local char_tweak = (base.char_tweak and base:char_tweak()) or (tweak_data and tweak_data.character and tweak_data.character[tweak_name])
	if not char_tweak or not char_tweak.surrender or char_tweak.priority_shout then
		return true
	end

	if char_tweak.tags then
		for _, tag in ipairs(char_tweak.tags) do
			for _, special_tag in ipairs(SPECIAL_TAGS) do
				if tag == special_tag then
					return true
				end
			end
		end
	end

	return false
end

local function _is_enemy_eligible(gstate, enemy, enemy_data, t)
	if not alive(enemy) then
		return false
	end

	local e_key = enemy:key()
	local bl_expire = BBDomination._blacklist[e_key]
	if bl_expire and t < bl_expire then
		return false
	end

	if enemy_data and enemy_data.is_converted then
		return false
	end

	if gstate.is_enemy_converted_to_criminal and gstate:is_enemy_converted_to_criminal(enemy) then
		return false
	end

	local ud = enemy.unit_data and enemy:unit_data()
	if ud and ud.disable_shout then
		return false
	end

	local dmg = enemy:character_damage()
	if dmg and dmg.dead and dmg:dead() then
		return false
	end

	local anim = enemy:anim_data()
	if not anim or anim.hands_tied or anim.long_dis_interact_disabled then
		return false
	end

	local brain = enemy:brain()
	if not brain or not brain.on_intimidated then
		return false
	end

	if brain.is_hostage and brain:is_hostage() then
		return false
	end

	if _is_special_enemy(enemy) then
		return false
	end

	local ldata = brain._logic_data
	local sw = ldata and ldata.surrender_window
	if sw and t > sw.window_expire_t then
		return false
	end

	local is_surrendering = anim.hands_back or anim.surrender
	if not is_surrendering then
		if gstate.has_room_for_police_hostage and not gstate:has_room_for_police_hostage() then
			return false
		end
	end

	return true
end

local function _has_los(from_pos, to_pos, target_unit, vis_mask)
	local ray = World:raycast("ray", from_pos, to_pos, "slot_mask", vis_mask, "ray_type", "ai_vision")
	if not ray then
		return true
	end

	if ray.unit == target_unit then
		return true
	end

	return ray.position and mvec3_dis_sq(ray.position, to_pos) < 900 or false
end

local function _find_candidate(gstate, bot, vis_mask, t)
	local mov = bot:movement()
	local bot_pos = mov.m_head_pos and mov:m_head_pos()
	local rot = mov.m_rot and mov:m_rot()
	local look_vec = rot and rot:y()
	if not (bot_pos and look_vec) then
		return nil
	end

	local best_enemy = nil
	local best_score = math.huge

	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	for _, enemy_data in pairs(enemies) do
		local enemy = enemy_data and enemy_data.unit
		if _is_enemy_eligible(gstate, enemy, enemy_data, t) then
			local e_mov = enemy:movement()
			local e_pos = e_mov and e_mov.m_head_pos and e_mov:m_head_pos()
			if e_pos then
				local dis_sq = mvec3_dis_sq(bot_pos, e_pos)
				if dis_sq <= INTIMIDATE_RANGE_SQ then
					mvec3_dir(_tmp_dir, bot_pos, e_pos)
					if mvec3_dot(look_vec, _tmp_dir) >= MIN_LOOK_DOT then
						if _has_los(bot_pos, e_pos, enemy, vis_mask) then
							local anim = enemy:anim_data()
							local priority = (anim.hands_back and 3) or (anim.surrender and 2) or 1
							local score = dis_sq / priority
							if score < best_score then
								best_score = score
								best_enemy = enemy
							end
						end
					end
				end
			end
		end
	end

	return best_enemy
end

function BBDomination:update(t)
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
		self._blacklist = {}
		self._attempts = {}
		self._bot_cooldowns = {}
	end

	if t < self._next_update_t then
		return
	end
	self._next_update_t = t + UPDATE_INTERVAL

	-- Prune expired blacklist entries.
	for e_key, expire_t in pairs(self._blacklist) do
		if t >= expire_t then
			self._blacklist[e_key] = nil
		end
	end

	local vis_mask = managers.slot and managers.slot:get_mask("AI_visibility")
	if not vis_mask then
		return
	end

	for _, ai_data in pairs(gstate:all_AI_criminals() or {}) do
		local bot = ai_data and ai_data.unit
		if _is_bot_eligible(bot, t) then
			local enemy = _find_candidate(gstate, bot, vis_mask, t)
			if alive(enemy) then
				local e_key = enemy:key()
				local attempts = (self._attempts[e_key] or 0) + 1
				local e_anim = enemy:anim_data()
				local already_surrendering = e_anim and (e_anim.hands_back or e_anim.surrender)

				if not already_surrendering and attempts > MAX_ATTEMPTS then
					self._blacklist[e_key] = t + BLACKLIST_TTL
					self._attempts[e_key] = nil
				else
					self._attempts[e_key] = attempts
					self._bot_cooldowns[bot:key()] = t + BOT_SHOUT_COOLDOWN

					local ok = pcall(function()
						enemy:brain():on_intimidated(1, bot)
					end)

					if ok and bot:sound() then
						pcall(function()
							bot:sound():say("f02x_sin", true)
						end)
					elseif not ok then
						self._blacklist[e_key] = t + BLACKLIST_TTL
						self._attempts[e_key] = nil
					end

					if not already_surrendering and attempts >= MAX_ATTEMPTS then
						self._blacklist[e_key] = t + BLACKLIST_TTL
						self._attempts[e_key] = nil
					end
				end
			end
		end
	end
end

Keepers.BBDomination = BBDomination

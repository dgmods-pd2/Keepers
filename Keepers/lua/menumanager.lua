local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

dofile(ModPath .. 'lua/_hud_icons.lua')
dofile(ModPath .. 'lua/_smu_notif.lua')

local mvec3_add = mvector3.add
local mvec3_cpy = mvector3.copy
local mvec3_dir = mvector3.direction
local mvec3_dis = mvector3.distance
local mvec3_dot = mvector3.dot
local mvec3_mul = mvector3.multiply
local mvec3_norm = mvector3.normalize
local mvec3_set = mvector3.set
local mvec3_set_z = mvector3.set_z
local mvec3_sub = mvector3.subtract
local mvec3_z = mvector3.z
local tmp_vec = Vector3()
local tmp_vec2 = Vector3()
local tmp_vec3 = Vector3()

function json.safe_decode(data)
	local status, result = pcall(json.decode, data)
	return result
end

_G.Keepers = _G.Keepers or {}
-- The pre-hook stub only exists so load-time guards see the global; from here
-- on the table below is the real thing.
Keepers._stub = nil
Keepers.path = ModPath
dofile(Keepers.path .. "lua/hostage_modal.lua")
dofile(Keepers.path .. "lua/debug/hc_debug.lua")
Keepers.data_path = SavePath .. 'keepers.txt'
Keepers.enabled = false
Keepers.clients = {}
Keepers.joker_names = {}
Keepers.joker_name_max_length = 25
Keepers.radial_health = {}
Keepers.wp_to_unit_id = {}
Keepers.unitid_to_SO = {}
Keepers.rescuers = {}
Keepers.interaction_no_dot_value = -0.02
Keepers.interaction_grace_period = 0.05
Keepers.settings = {
	primary_mode = 3,
	secondary_mode = 2,
	keybind_mode = 3,
	hold_primary_interaction_emulates_secondary_interaction = false,
	filter_shout_at_teamai = false,
	filter_shout_at_teamai_key = 'left shift',
	filter_only_stop_calls = false,
	show_joker_health = true,
	show_my_joker_name = true,
	send_my_joker_name = true,
	show_other_jokers_names = true,
	my_joker_name = 'My Joker',
	jokers_run_like_teamais = true,
	interaction_timer_multiplier = 1,
	delayed_awakening_input = true,
	teamais_can_interact = true,
	faster_but_weaker_while_carrying = true,
	hostage_control_mode = false,
	hostage_control_style = 1,
	hostage_control_loud_auto = true,
	hc_debug_enabled = false,
	hc_debug_hud = true,
	hc_debug_file = true,
}
Keepers.icons = {
	mode_1 = nil,
	mode_2 = 'wp_target',
	mode_3 = 'pd2_defend',
	mode_4 = 'kpr_patrol',
	assist = 'kpr_assist',
	revive = 'wp_revive',
	hunt = 'pd2_kill',
}

function Keepers:can_call_jokers(current_state_name)
	return current_state_name == 'standard' or current_state_name == 'carry'
end

function Keepers:can_search_for_cover(unit)
	local kpr_mode = alive(unit) and unit:base().kpr_mode
	return kpr_mode and kpr_mode > 2
end

function Keepers:is_filter_key_pressed()
	local key = self.settings.filter_shout_at_teamai_key
	if key:find('mouse ') then
		return Input:mouse():down(Idstring(key:sub(7)))
	else
		return Input:keyboard():down(Idstring(key))
	end
end

function Keepers:apply_filter_mode()
	local v = self.settings.filter_mode
	if v == 1 then
		self.settings.filter_shout_at_teamai = false
		self.settings.filter_only_stop_calls = false
	elseif v == 2 then
		self.settings.filter_shout_at_teamai = false
		self.settings.filter_only_stop_calls = true
	elseif v == 3 then
		self.settings.filter_shout_at_teamai = true
		self.settings.filter_only_stop_calls = false
	end
end

function Keepers:load_settings()
	local file = io.open(self.data_path, 'r')
	if file then
		for k, v in pairs(json.safe_decode(file:read('*all')) or {}) do
			self.settings[k] = v
		end
		file:close()
	end
	self:apply_filter_mode()
	self:save_settings()

	for i = 1, 4 do
		self.joker_names[i] = ''
	end

	local peer_id = managers.network and managers.network:session() and managers.network:session():local_peer():id() or 1
	self.joker_names[peer_id] = self.settings.show_my_joker_name and self.settings.my_joker_name or ''
end

function Keepers:save_settings()
	local file = io.open(self.data_path, 'w+')
	if file then
		file:write(json.encode(self.settings))
		file:close()
	end
end

function Keepers:get_joker_name_by_peer(peer_id)
	local name = self.joker_names[peer_id]
	if managers.network:session():local_peer():id() == peer_id then
		return name
	elseif not self.settings.show_other_jokers_names then
		return ''
	elseif name == 'My Joker' or name == '' then
		local peer = managers.network:session():peer(peer_id)
		if peer then
			name = tostring(peer:name()) .. "'s joker"
		end
	end
	return name
end

function Keepers:set_joker_label(unit)
	local panel_id = unit:unit_data().name_label_id
	if not panel_id then
		local label_data = { unit = unit, name = self:get_joker_name_by_peer(unit:base().kpr_minion_owner_peer_id) }
		panel_id = managers.hud:_add_name_label(label_data)
		unit:unit_data().name_label_id = panel_id
	end

	local name_label = managers.hud:_get_name_label(panel_id)
	if not name_label then
		return
	end

	local previous_icon = name_label.panel:child('bag')
	if previous_icon then
		name_label.panel:remove(previous_icon)
		previous_icon = nil
	end

	local radial_health = name_label.panel:bitmap({
		name = 'bag',
		texture = 'guis/textures/pd2/hud_health',
		render_template = 'VertexColorTexturedRadial',
		blend_mode = 'add',
		alpha = 1,
		w = 16,
		h = 16,
		layer = 0,
	})
	name_label.bag = radial_health
	local txt = name_label.panel:child('text')
	radial_health:set_center_y(txt:center_y())
	local l, r, w, h = txt:text_rect()
	radial_health:set_left(txt:left() + w + 2)
	radial_health:set_visible(self.settings.show_joker_health)

	self.radial_health[unit:id()] = radial_health
end

function Keepers:is_modded_client(peer_id)
	return not not self.clients[peer_id]
end

function Keepers:get_goonmod_waypoint_position(peer_id)
	local pos = managers.hud and managers.hud:gcw_get_custom_waypoint_by_peer(peer_id)
	if not pos then
		return nil
	end

	local tracker = managers.navigation:create_nav_tracker(pos, false)
	local tracker_pos = tracker:field_position()
	managers.navigation:destroy_nav_tracker(tracker)

	mvec3_set(tmp_vec, pos)
	mvec3_set(tmp_vec2, tracker_pos)
	mvec3_set_z(tmp_vec, 0)
	mvec3_set_z(tmp_vec2, 0)
	if mvec3_dis(tmp_vec, tmp_vec2) < 100 then
		pos = tracker_pos
	end

	mvec3_set(tmp_vec, pos)
	mvec3_set(tmp_vec2, tmp_vec)
	mvec3_set_z(tmp_vec, tmp_vec.z + 10)
	mvec3_set_z(tmp_vec2, tmp_vec.z - 2000)
	local ground_slotmask = managers.slot:get_mask('AI_graph_obstacle_check')
	local ray = World:raycast('ray', tmp_vec, tmp_vec2, 'slot_mask', ground_slotmask, 'ray_type', 'walk')
	return ray and ray.hit_position
end

function Keepers:get_lua_networking_text(peer_id, unit, mode)
	local data = {}
	data.unit_id = unit:id()
	data.peer_id = peer_id or unit:base().kpr_minion_owner_peer_id or unit:base().kpr_following_peer_id
	data.charname = managers.criminals:character_name_by_unit(unit) or 'jokered_cop'
	data.mode = mode
	return json.encode(data)
end

function Keepers:get_minions_by_peer(peer_id)
	local result = {}

	for key, unit in pairs(managers.groupai:state():all_converted_enemies()) do
		if alive(unit) and unit:base().kpr_minion_owner_peer_id == peer_id and not unit:character_damage():dead() then
			table.insert(result, unit)
		end
	end

	return result
end

function Keepers:get_teamAIs_owned_by_peer(peer_id)
	local result = {}

	for _, record in pairs(managers.groupai:state():all_AI_criminals()) do
		local u = record.unit
		if alive(u) and (u:base().kpr_following_peer_id == peer_id or (u:base().kpr_following_peer_id == nil and peer_id == 1 and self.settings.hostage_control_mode)) then
			table.insert(result, u)
		end
	end

	return result
end

function Keepers:get_stopped_AI_criminals(peer_id)
	local result = {}

	for _, record in pairs(managers.groupai:state():all_AI_criminals()) do
		local u = record.unit
		if alive(u) and u:base().kpr_is_keeper then
			if not peer_id or u:base().kpr_following_peer_id == peer_id then
				table.insert(result, u)
			end
		end
	end

	return result
end

function Keepers:get_revive_assistants(player_unit)
	local result = {}
	local seen = {}

	local function is_already_rescuer(u)
		for _, tbl in pairs(self.rescuers) do
			if tbl[u] then
				return true
			end
		end
		return false
	end

	local pos = player_unit:position()
	local peer = managers.network:session():peer_by_unit(player_unit)
	for _, list in ipairs({self:get_stopped_AI_criminals(), peer and self:get_minions_by_peer(peer:id()) or {}}) do
		for _, unit in pairs(list) do
			if alive(unit) and unit:base().kpr_keep_position and self:can_change_state(unit) and not is_already_rescuer(unit) then
				local obj = unit:brain() and unit:brain():objective()
				if not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and not obj.mkp_route and not obj.mkp_bag) then
					local pos2 = unit:position()
					if math.abs(pos.z - pos2.z) < 200 and mvec3_dis(pos, pos2) < 2000 then
						seen[unit:key()] = true
						table.insert(result, unit)
					end
				end
			end
		end
	end

	for _, record in pairs(managers.groupai:state():all_AI_criminals() or {}) do
		local unit = record and record.unit
		if alive(unit) and not seen[unit:key()] and self:can_change_state(unit) and not is_already_rescuer(unit) then
			local obj = unit:brain() and unit:brain():objective()
			if not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and not obj.mkp_route and not obj.mkp_bag) then
				local pos2 = unit:position()
				if math.abs(pos.z - pos2.z) < 250 and mvec3_dis(pos, pos2) < 2000 then
					seen[unit:key()] = true
					table.insert(result, unit)
				end
			end
		end
	end

	return result
end

function Keepers:any_player_needs_revive()
	local session = managers.network and managers.network:session()
	if not session then
		return false
	end
	for _, peer in pairs(session:all_peers()) do
		local u = peer and peer:unit()
		if alive(u) then
			local cd = u:character_damage()
			local mov = u:movement()
			local st = mov and mov.current_state_name and mov:current_state_name()
			if (cd and ((cd.need_revive and cd:need_revive()) or (cd.arrested and cd:arrested())))
				or (mov and mov.need_revive and mov:need_revive())
				or (st == 'bleed_out' or st == 'fatal' or st == 'arrested' or st == 'incapacitated')
			then
				return true
			end
		end
	end
	return false
end

Keepers._reload_cover_t = Keepers._reload_cover_t or {}
function Keepers:cover_reloading_unit(reloader_unit)
	if not Network or not Network:is_server() or not alive(reloader_unit) then
		return
	end
	if self:any_player_needs_revive() then
		return
	end
	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() then
		return
	end

	local now = TimerManager:game():time()
	local ukey = reloader_unit:key()
	if self._reload_cover_t[ukey] and now - self._reload_cover_t[ukey] < 2.5 then
		return
	end

	local rpos = reloader_unit:position()
	local best_bot, best_dis
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and bot ~= reloader_unit and self:can_change_state(bot) and not (CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]) then
			local bkey = bot:key()
			if not (self._reload_cover_t[bkey] and now - self._reload_cover_t[bkey] < 2.5) then
				local mov = bot:movement()
				local carrying = mov and mov.carrying_bag and mov:carrying_bag()
				local obj = bot:brain() and bot:brain():objective()
				if not carrying and (not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_reload_cover and not obj.kpr_threat_help and not obj.kpr_hostage_tie and not obj.kpr_convert_joker)) then
					local is_keeper = bot:base().kpr_is_keeper
					local max_dis = is_keeper and 700 or 900
					local dis = mvec3_dis(bot:position(), rpos)
					if dis < max_dis and (not best_dis or dis < best_dis) then
						best_dis = dis
						best_bot = bot
					end
				end
			end
		end
	end

	if alive(best_bot) and best_dis and best_dis > 150 then
		self._reload_cover_t[ukey] = now
		self._reload_cover_t[best_bot:key()] = now
		local brain = best_bot:brain()
		local cur_obj = brain:objective()
		local ub = best_bot:base()
		local saved_keeper
		if ub and ub.kpr_is_keeper and ub.kpr_keep_position and (ub.kpr_mode or 1) ~= 1 then
			saved_keeper = self:make_restore_keeper_state_objective(best_bot)
			if saved_keeper and saved_keeper.kpr_keep_position then
				saved_keeper.kpr_keep_position = mvec3_cpy(saved_keeper.kpr_keep_position)
			end
			self:send_state(best_bot, self:get_lua_networking_text(ub.kpr_following_peer_id or 1, best_bot, 1), false)
		end

		local cover_pos = brain:kpr_get_position_around(rpos, 220) or rpos
		local nav_seg = managers.navigation:get_nav_seg_from_pos(cover_pos, true)
		local is_player_reloader = managers.network and managers.network:session() and managers.network:session():peer_by_unit(reloader_unit) ~= nil
		local fallback_obj = saved_keeper or ((cur_obj and cur_obj.type == 'follow') and cur_obj or (is_player_reloader and {
			type = 'follow',
			scan = true,
			follow_unit = reloader_unit
		} or nil))
		local cover_obj = {
			type = 'defend_area',
			kpr_reload_cover = true,
			pos = cover_pos,
			nav_seg = nav_seg,
			attitude = 'engage',
			stance = 'hos',
			haste = 'run',
			scan = true,
			interrupt_dis = 0,
			interrupt_health = 0,
			followup_objective = fallback_obj
		}
		brain:set_objective(cover_obj)
		DelayedCalls:Add('DelayedModKPR_EndReloadCover_' .. tostring(best_bot:key()), 2.5, function()
			if alive(best_bot) and best_bot:brain() and best_bot:brain():objective() == cover_obj then
				best_bot:brain():set_objective(cover_obj.followup_objective)
			end
		end)
	end
end

function Keepers:is_baggable_loot_tweak(td)
	if type(td) ~= 'string' or td == '' then
		return false
	end
	if td:match('deposit') or td:match('lock') or td:match('drill') or td:match('safe') or td:match('door') or td:match('window') or td:match('crate_open') or td:match('carry_drop') or td:match('gage') or td:match('equipment') or td == 'revive' or td == 'free' or td == 'intimidate' or td == 'hostage_trade' then
		return false
	end
	return td:match('money') or td:match('gold') or td:match('coke') or td:match('meth') or td:match('weapon') or td:match('jewelry') or td:match('diamond') or td:match('painting') or td:match('artifact') or td:match('server') or td:match('evidence') or td:match('samurai') or td:match('warhead') or td:match('pku_pig') or td:match('^take_') or td:match('^hold_take_') or td:match('^gen_pku_')
end

Keepers._bag_loot_t = Keepers._bag_loot_t or {}
function Keepers:help_bag_nearby_loot(player_unit, origin_pos)
	if not Network or not Network:is_server() or not alive(player_unit) then
		return
	end
	local now = TimerManager:game():time()
	local ukey = player_unit:key()
	if self._bag_loot_t[ukey] and now - self._bag_loot_t[ukey] < 1.5 then
		return
	end
	self._bag_loot_t[ukey] = now

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() or self:any_player_needs_revive() then
		return
	end
	origin_pos = origin_pos or player_unit:position()

	local free_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and not bot:base().kpr_is_keeper and self:can_change_state(bot) and not (CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]) then
			local mov = bot:movement()
			local obj = bot:brain() and bot:brain():objective()
			local carrying = mov and mov.carrying_bag and mov:carrying_bag()
			if not carrying and (not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_reload_cover and not obj.kpr_threat_help and not obj.kpr_hostage_tie and not obj.kpr_convert_joker)) then
				if mvec3_dis(bot:position(), origin_pos) < 1800 then
					table.insert(free_bots, bot)
				end
			end
		end
	end

	if #free_bots == 0 then
		return
	end

	local targets = {}
	for _, int_unit in ipairs(managers.interaction and managers.interaction._interactive_units or {}) do
		if alive(int_unit) and int_unit:slot() ~= 14 and self:is_unit_interactable(int_unit) then
			local inter = int_unit:interaction()
			local td = inter and inter.tweak_data
			if td and self:is_baggable_loot_tweak(td) and not self:is_interactable_unit_assigned(int_unit) then
				local ipos = inter:interact_position()
				if ipos and mvec3_dis(ipos, origin_pos) < 800 then
					table.insert(targets, { unit = int_unit, dis = mvec3_dis(ipos, origin_pos) })
				end
			end
		end
	end

	table.sort(targets, function(a, b) return a.dis < b.dis end)

	local assigned = 0
	for i = 1, math.min(#free_bots, #targets, 2) do
		local bot = free_bots[i]
		local target_unit = targets[i].unit
		local so = self:get_special_objective(bot, false, nil, nil, target_unit)
		if so then
			local peer = managers.network and managers.network:session() and managers.network:session():peer_by_unit(player_unit)
			so.kpr_ordered_by_peer_id = peer and peer:id() or 1
			local tail = so
			while tail.followup_objective do
				tail = tail.followup_objective
			end
			if tail.type ~= 'follow' then
				tail.followup_objective = {
					type = 'follow',
					scan = true,
					follow_unit = player_unit
				}
			end
			bot:brain():set_objective(so)
			assigned = assigned + 1
		end
	end
end

Keepers._hostage_control_t = Keepers._hostage_control_t or 0
Keepers._hostage_shout_t = Keepers._hostage_shout_t or {}

local PLAN_CONTOUR_BY_BOT = {
	'mark_unit_friendly',
	'mark_unit_dangerous',
	'mark_enemy'
}

local PLAN_COLORS = {
	Vector3(0.2, 0.85, 1.0),
	Vector3(1.0, 0.85, 0.15),
	Vector3(1.0, 0.35, 0.85)
}

local function _is_player_unmasked(player_unit)
	local pmov = alive(player_unit) and player_unit:movement()
	if not pmov then
		return false
	end
	local st = pmov.current_state_name and pmov:current_state_name()
	if st == 'mask_off' or st == 'clean' then
		return true
	end
	return pmov.cool and pmov:cool() or false
end

function Keepers:_clear_stealth_plan()
	if not self._stealth_plan then
		return
	end
	for _, entry in pairs(self._stealth_plan) do
		if alive(entry.cam) and entry.cam:contour() and entry.cam:contour().remove then
			pcall(entry.cam:contour().remove, entry.cam:contour(), 'mark_unit')
		end
		for _, u in ipairs({ entry.guard, entry.civ }) do
			if alive(u) and u:contour() and u:contour().remove then
				pcall(u:contour().remove, u:contour(), 'mark_enemy')
			end
		end
	end
	self._stealth_plan = nil
end

function Keepers:on_hostage_control_toggled(enabled)
	if not enabled then
		self:_clear_stealth_plan()
		self._kpr_was_unmasked = false
		local gstate = managers.groupai and managers.groupai:state()
		local p_unit = managers.player and managers.player:player_unit()
		if Network and Network:is_server() and gstate then
			for _, record in pairs(gstate:all_AI_criminals() or {}) do
				local bot = record and record.unit
				local obj = alive(bot) and bot:brain() and bot:brain():objective()
				if obj and (obj.kpr_hostage_tie or obj.kpr_hostage_approach or obj.kpr_escort_hostage) then
					if alive(obj.kpr_escort_civ) and obj.kpr_escort_civ:brain() and obj.kpr_escort_civ:anim_data() and obj.kpr_escort_civ:anim_data().stand then
						pcall(obj.kpr_escort_civ:brain().on_hostage_move_interaction, obj.kpr_escort_civ:brain(), bot, 'stay')
					end
					if alive(p_unit) then
						bot:brain():set_objective({
							type = 'follow',
							scan = true,
							follow_unit = p_unit,
						})
					else
						bot:brain():set_objective(nil)
					end
				end
			end
		end
	end
	local player_unit = managers.player and managers.player:player_unit()
	local unmasked = enabled and _is_player_unmasked(player_unit)
	if managers.hud and Utils and Utils:IsInHeist() then
		local is_pt = SystemInfo and SystemInfo:language():key() == Idstring('portuguese'):key()
		local is_aggr = (self.settings.hostage_control_style or 1) == 2
		local text
		if is_pt then
			local style_lbl = is_aggr and 'Agressivo' or 'Stealth Seguro'
			if not enabled then
				text = 'Controle de Refens: DESATIVADO'
			elseif unmasked then
				text = 'Controle de Refens: PLANEJANDO [' .. style_lbl .. '] (ponha a mascara para agir)'
			else
				text = 'Controle de Refens: ATIVADO [' .. style_lbl .. ']'
			end
		else
			local style_lbl = is_aggr and 'Aggressive' or 'Safe Stealth'
			if not enabled then
				text = 'Hostage Control: OFF'
			elseif unmasked then
				text = 'Hostage Control: PLANNING [' .. style_lbl .. '] (mask up to execute)'
			else
				text = 'Hostage Control: ON [' .. style_lbl .. ']'
			end
		end
		managers.hud:show_hint({ text = text })
	end

	if not enabled or unmasked or not Network or not Network:is_server() or not Utils or not Utils:IsInHeist() then
		return
	end

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or not gstate:whisper_mode() then
		return
	end

	if not alive(player_unit) then
		return
	end

	local peer_id = managers.network and managers.network:session() and managers.network:session():local_peer():id() or 1
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		local ucd = alive(bot) and bot:character_damage()
		if alive(bot) and ucd and not (ucd.need_revive and ucd:need_revive()) and not (ucd.arrested and ucd:arrested()) and not (ucd.dead and ucd:dead()) then
			bot:base().kpr_awaken = 2
			local mov = bot:movement()
			if mov and (not mov.cool or mov:cool()) then
				if mov._switch_to_not_cool then
					mov:_switch_to_not_cool(true)
				elseif mov.set_cool then
					mov:set_cool(false)
				end
			end
			if self:can_change_state(bot) then
				if bot:base().kpr_is_keeper and not (CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]) then
					self:send_state(bot, self:get_lua_networking_text(peer_id, bot, 1), false)
				end
				local obj = bot:brain() and bot:brain():objective()
				if obj and obj.forced then
					obj.forced = nil
				end
				local busy = obj and (obj.type == 'revive' or obj.type == 'act' or obj.type == 'free' or obj.kpr_hostage_tie)
				if not busy and not (CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]) and bot:brain() then
					bot:brain():set_objective({
						type = 'follow',
						scan = true,
						haste = 'run',
						follow_unit = player_unit,
					})
				end
			end
		end
	end
end

Keepers._kpr_titan_cams = Keepers._kpr_titan_cams or {}
Keepers._kpr_titan_warn_t = Keepers._kpr_titan_warn_t or {}
Keepers._kpr_cam_shot_t = Keepers._kpr_cam_shot_t or {}
Keepers._kpr_guard_shot_t = Keepers._kpr_guard_shot_t or {}
Keepers._kpr_target_spot_t = Keepers._kpr_target_spot_t or {}

local function _weapon_unit_is_silenced(wunit)
	local wbase = alive(wunit) and wunit:base()
	if not wbase then
		return false
	end
	if wbase._silencer then
		return true
	end
	if wbase._factory_id and wbase._blueprint and managers.weapon_factory and managers.weapon_factory.has_perk then
		if managers.weapon_factory:has_perk('silencer', wbase._factory_id, wbase._blueprint) then
			return true
		end
	end
	local non_npc_id = wbase.non_npc_name_id and wbase:non_npc_name_id()
	local td = non_npc_id and tweak_data.weapon and tweak_data.weapon[non_npc_id]
	return td and td.has_suppressor == true or false
end

local function _bot_has_silencer(bot)
	local inv = alive(bot) and bot:inventory()
	if not inv then
		return false
	end
	if inv.equipped_unit and _weapon_unit_is_silenced(inv:equipped_unit()) then
		return true
	end
	if inv.available_selections then
		for _, sel in pairs(inv:available_selections() or {}) do
			if sel and _weapon_unit_is_silenced(sel.unit) then
				return true
			end
		end
	end
	return false
end

local function _fire_bot_silenced_shot(bot, target_pos, target_unit, damage)
	local inv = alive(bot) and bot:inventory()
	local wunit = inv and inv.equipped_unit and inv:equipped_unit()
	if not alive(wunit) or not InstantBulletBase then
		return false
	end
	local mov = bot:movement()
	local from = (mov and mov.m_head_pos and mov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
	local delta = target_pos - from
	local dist = delta:length()
	if dist < 20 then
		return false
	end
	local dir = delta:normalized()
	local mask = managers.slot and managers.slot:get_mask('bullet_impact_targets')
	if not mask then
		return false
	end
	local col_ray = World:raycast('ray', from, target_pos + dir * 40, 'slot_mask', mask, 'ignore_unit', { bot })
	if not col_ray or col_ray.unit ~= target_unit then
		return false
	end

	-- Do NOT call fire_blank on NPC weapons in stealth: NPC fire_blank emits loud alert_events!
	local ok = pcall(InstantBulletBase.on_collision, InstantBulletBase, col_ray, wunit, bot, damage or 150, false, true)
	return ok
end

local function _has_world_los(from_pos, to_pos)
	local dist = mvec3_dis(from_pos, to_pos)
	if dist < 20 then
		return true
	end
	local mask = managers.slot and managers.slot:get_mask('world_geometry')
	if not mask then
		return true
	end
	local ray = World:raycast('ray', from_pos, to_pos, 'slot_mask', mask)
	return not ray or ray.distance >= dist * 0.85
end

local function _camera_threatens_tied_civs(cam_unit, cam_base, tied_civs)
	if #tied_civs == 0 then
		return false
	end
	local detected = cam_base._detected_attention_objects
	if type(detected) == 'table' then
		for _, att in pairs(detected) do
			local u = att and att.unit
			local ubrain = alive(u) and u:brain()
			if ubrain and ubrain.is_tied and ubrain:is_tied() then
				return true
			end
		end
	end

	local cam_pos = cam_base._pos or (cam_base.get_mark_check_position and cam_base:get_mark_check_position(Vector3())) or cam_unit:position()
	local cam_fwd = cam_base._look_fwd or cam_unit:rotation():y()
	local max_range = cam_base._range or 1800
	local half_fov = ((cam_base._cone_angle or 60) * 0.5) + 18

	for _, civ in ipairs(tied_civs) do
		if alive(civ) then
			local cpos = civ:position() + Vector3(0, 0, 50)
			local delta = cpos - cam_pos
			local dis = delta:length()
			if dis <= max_range and dis > 10 then
				local ang = mvector3.angle(cam_fwd, delta:normalized())
				if ang <= half_fov and _has_world_los(cam_pos, cpos) then
					return true
				end
			end
		end
	end
	return false
end

function Keepers:_warn_titan_cam_near_hostage(ckey, now)
	local last = self._kpr_titan_warn_t[ckey] or 0
	if now < last then
		last = 0
	end
	if (now - last) < 15 then
		return
	end
	self._kpr_titan_warn_t[ckey] = now
	if managers.hud then
		managers.hud:show_hint({ text = "Camera Titan detectada perto de refem! Use Loop/ECM ou mova o refem." })
	end
end

Keepers._kpr_cam_hits = Keepers._kpr_cam_hits or {}

local function _get_camera_destructible_body(cam)
	if not alive(cam) or not cam.num_bodies then
		return nil
	end
	for i = 0, cam:num_bodies() - 1 do
		local body = cam:body(i)
		local dmg_ext = body and body:extension() and body:extension().damage
		if dmg_ext and dmg_ext.endurance_exists and dmg_ext:endurance_exists('bullet') then
			return body
		end
	end
	return nil
end

local function _find_camera_ray(bot, cam, cam_base, ignore_units)
	local mov = bot:movement()
	local from = (mov and mov.m_head_pos and mov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
	local vis_mask = managers.slot and (managers.slot:get_mask('AI_visibility') or managers.slot:get_mask('world_geometry'))
	if not vis_mask then
		return nil, nil
	end
	local pos = (cam_base.get_mark_check_position and cam_base:get_mark_check_position(Vector3())) or cam_base._pos or cam:position()
	if not pos then
		return nil, nil
	end
	local delta = pos - from
	local dist = delta:length()
	if dist < 20 or dist > 2800 then
		return nil, nil
	end
	local dir = delta:normalized()
	local block_ray = World:raycast('ray', from, pos, 'slot_mask', vis_mask, 'ignore_unit', ignore_units or { bot, cam })
	if block_ray and block_ray.unit ~= cam and block_ray.distance < dist - 40 then
		return nil, nil
	end
	return {
		unit = cam,
		position = pos,
		normal = -dir,
		ray = dir,
		distance = dist
	}, pos
end

local function _bot_can_hit_camera(bot, cam, cam_pos)
	local cbase = alive(cam) and cam:base()
	if not cbase then
		return false
	end
	local ray = _find_camera_ray(bot, cam, cbase, { bot })
	return ray ~= nil
end

function Keepers:_try_bot_shoot_cameras(bots, is_stealth, aggressive, tied_civs, now)
	if not SecurityCamera or not SecurityCamera.cameras then
		return
	end
	local silenced_bots = {}
	for _, bot in ipairs(bots) do
		if alive(bot) and _bot_has_silencer(bot) then
			local mask_t = bot:base() and bot:base()._kpr_mask_up_t
			if mask_t and now < mask_t then
				mask_t = 0
			end
			if not mask_t or (now - mask_t) >= 0.85 then
				local last_t = self._kpr_cam_shot_t[bot:key()] or 0
				if now < last_t then
					last_t = 0
				end
				if (now - last_t) >= 1.25 then
					table.insert(silenced_bots, bot)
				end
			end
		end
	end

	for _, cam in ipairs(SecurityCamera.cameras) do
		local cbase = alive(cam) and cam:base()
		if cbase and not cbase._destroyed and cbase._detection_interval then
			local ckey = cam:key()
			if self._kpr_titan_cams[ckey] then
				if is_stealth and _camera_threatens_tied_civs(cam, cbase, tied_civs) then
					self:_warn_titan_cam_near_hostage(ckey, now)
				end
			elseif #silenced_bots > 0 then
				local destructible_body = _get_camera_destructible_body(cam)
				if not destructible_body then
					self._kpr_titan_cams[ckey] = true
					if cam:contour() then
						cam:contour():add("mark_unit", true)
					end
					if is_stealth and _camera_threatens_tied_civs(cam, cbase, tied_civs) then
						self:_warn_titan_cam_near_hostage(ckey, now)
					end
				else
					local should_shoot = aggressive or (is_stealth and _camera_threatens_tied_civs(cam, cbase, tied_civs))
					if should_shoot then
						local cam_pos = (cbase.get_mark_check_position and cbase:get_mark_check_position(Vector3())) or cbase._pos or cam:position()
						local ignore_all = { }
						for _, b in ipairs(bots) do
							if alive(b) then
								table.insert(ignore_all, b)
							end
						end
						local p_unit = managers.player and managers.player:player_unit()
						if alive(p_unit) then
							table.insert(ignore_all, p_unit)
						end
						local best_bot, best_idx, best_ray
						local best_dis = 2600
						for idx, bot in ipairs(silenced_bots) do
							local mov = bot:movement()
							local bhead = (mov and mov.m_head_pos and mov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
							local dis = mvec3_dis(bhead, cam_pos)
							if dis <= best_dis then
								local ray = _find_camera_ray(bot, cam, cbase, ignore_all)
								if ray then
									best_dis = dis
									best_bot = bot
									best_idx = idx
									best_ray = ray
								end
							end
						end
						if alive(best_bot) and best_ray then
							local spot_key = 'cam_' .. tostring(ckey)
							local spot_t = self._kpr_target_spot_t[spot_key]
							if not spot_t or now < spot_t then
								self._kpr_target_spot_t[spot_key] = now
							elseif (now - spot_t) >= 0.55 then
								self._kpr_cam_shot_t[best_bot:key()] = now
								best_ray.body = destructible_body
								local wunit = best_bot:inventory() and best_bot:inventory():equipped_unit()
								local hit_ok = alive(wunit) and InstantBulletBase and pcall(InstantBulletBase.on_collision, InstantBulletBase, best_ray, wunit, best_bot, 10, false, true)
								if alive(cam) and cbase and not cbase._destroyed and destructible_body:extension() and destructible_body:extension().damage then
									pcall(destructible_body:extension().damage.damage_bullet, destructible_body:extension().damage, best_bot, best_ray.normal, best_ray.position, best_ray.ray, 10)
								end
								if self.HCDebug and self.HCDebug:is_enabled() then
									self.HCDebug:event('EXEC', string.format('Cam shot ok=%s destr=%s', tostring(hit_ok), tostring(cbase._destroyed)), 'cam_' .. tostring(ckey))
								end
								if hit_ok and alive(cam) and cbase and not cbase._destroyed then
									self._kpr_cam_hits[ckey] = (self._kpr_cam_hits[ckey] or 0) + 1
									if self._kpr_cam_hits[ckey] >= 2 then
										self._kpr_titan_cams[ckey] = true
										if cam:contour() then
											cam:contour():add("mark_unit", true)
										end
										if is_stealth and _camera_threatens_tied_civs(cam, cbase, tied_civs) then
											self:_warn_titan_cam_near_hostage(ckey, now)
										end
									end
								end
								table.remove(silenced_bots, best_idx)
							end
						end
					end
				end
			end
		end
	end
end

function Keepers:_try_bot_shoot_guards_aggressive(bots, player_unit, now)
	local silenced_bots = {}
	for _, bot in ipairs(bots) do
		if alive(bot) and _bot_has_silencer(bot) then
			local mask_t = bot:base() and bot:base()._kpr_mask_up_t
			if mask_t and now < mask_t then
				mask_t = 0
			end
			if not mask_t or (now - mask_t) >= 0.85 then
				local last_t = self._kpr_guard_shot_t[bot:key()] or 0
				if now < last_t then
					last_t = 0
				end
				if (now - last_t) >= 1.15 then
					table.insert(silenced_bots, bot)
				end
			end
		end
	end
	if #silenced_bots == 0 then
		return
	end

	local gstate = managers.groupai and managers.groupai:state()
	local bluffs_used = gstate and gstate.get_nr_successful_alarm_pager_bluffs and gstate:get_nr_successful_alarm_pager_bluffs() or 0
	local active_pagers = 0
	for _, int_unit in ipairs(managers.interaction and managers.interaction._interactive_units or {}) do
		local inter = alive(int_unit) and int_unit:interaction()
		if inter and inter.tweak_data == 'corpse_alarm_pager' and inter:active() and not inter:disabled() then
			active_pagers = active_pagers + 1
		end
	end
	local can_kill_unalerted = (bluffs_used + active_pagers) < 4

	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	for _, edata in pairs(enemies) do
		if #silenced_bots == 0 then
			break
		end
		local eu = edata and edata.unit
		if alive(eu) and eu:character_damage() and not eu:character_damage():dead() then
			local ebrain = eu:brain()
			local eanim = eu:anim_data()
			local emov = eu:movement()
			local is_hostage = (ebrain and ebrain.is_hostage and ebrain:is_hostage()) or (eanim and eanim.hands_tied)
			if not is_hostage then
				local alerted = emov and emov.cool and not emov:cool()
				local near_player = alive(player_unit) and mvec3_dis(player_unit:position(), eu:position()) <= 1600
				local near_any_bot = false
				for _, b in ipairs(silenced_bots) do
					if mvec3_dis(b:position(), eu:position()) <= 1400 then
						near_any_bot = true
						break
					end
				end
				if alerted or ((near_player or near_any_bot) and can_kill_unalerted) then
					local epos = (emov and emov.m_head_pos and emov:m_head_pos()) or (eu:position() + Vector3(0, 0, 145))
					local best_bot, best_idx
					local best_dis = 1800
					for idx, bot in ipairs(silenced_bots) do
						local bmov = bot:movement()
						local bhead = (bmov and bmov.m_head_pos and bmov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
						local dis = mvec3_dis(bhead, epos)
						if dis <= best_dis and _has_world_los(bhead, epos) then
							best_dis = dis
							best_bot = bot
							best_idx = idx
						end
					end
					if alive(best_bot) then
						local spot_key = 'grd_' .. tostring(eu:key())
						local spot_t = self._kpr_target_spot_t[spot_key]
						if not spot_t or now < spot_t then
							self._kpr_target_spot_t[spot_key] = now
						elseif (now - spot_t) >= 0.50 then
							self._kpr_guard_shot_t[best_bot:key()] = now
							local wunit = best_bot:inventory() and best_bot:inventory():equipped_unit()
							local wbase = alive(wunit) and wunit:base()
							local dmg = (wbase and wbase._damage) or 150
							local ok_g = _fire_bot_silenced_shot(best_bot, epos, eu, dmg)
							if ok_g and not alerted then
								active_pagers = active_pagers + 1
								can_kill_unalerted = (bluffs_used + active_pagers) < 4
							end
							if self.HCDebug and self.HCDebug:is_enabled() then
								self.HCDebug:event('EXEC', string.format('Guard shot ok=%s', tostring(ok_g)), 'grd_' .. tostring(eu:key()))
							end
							table.remove(silenced_bots, best_idx)
						end
					end
				end
			end
		end
	end
end

function Keepers:_try_bot_answer_pagers(free_bots, player_unit, peer_id)
	if #free_bots == 0 or not managers.interaction then
		return
	end
	for _, int_unit in ipairs(managers.interaction._interactive_units or {}) do
		if #free_bots == 0 then
			break
		end
		if alive(int_unit) then
			local inter = int_unit:interaction()
			if inter and inter.tweak_data == 'corpse_alarm_pager' and inter:active() and not inter:disabled() and not inter._in_progress and not self:is_interactable_unit_assigned(int_unit) then
				local ppos = inter:interact_position() or int_unit:position()
				local best_bot, best_idx
				local best_dis = 2500
				for idx, bot in ipairs(free_bots) do
					local dis = mvec3_dis(bot:position(), ppos)
					if dis <= best_dis then
						best_dis = dis
						best_bot = bot
						best_idx = idx
					end
				end
				if alive(best_bot) then
					local so = self:get_special_objective(best_bot, false, nil, nil, int_unit)
					if so then
						so.kpr_pager_answer = true
						so.kpr_ordered_by_peer_id = peer_id
						so.haste = 'run'
						if alive(player_unit) then
							local tail = so
							while tail.followup_objective do
								tail = tail.followup_objective
							end
							if tail.type ~= 'follow' then
								tail.followup_objective = {
									type = 'follow',
									scan = true,
									follow_unit = player_unit,
								}
							end
						end
						best_bot:brain():set_objective(so)
						table.remove(free_bots, best_idx)
						if self.HCDebug and self.HCDebug:is_enabled() then
							self.HCDebug:event('EXEC', 'Bot indo responder pager: ' .. tostring(int_unit:key()))
						end
					end
				end
			end
		end
	end
end

local function _apply_plan_contour(unit, contour_id, color, now, refresh_map, refresh_interval)
	if not alive(unit) or not unit:contour() then
		return
	end
	local ukey = unit:key()
	local last_t = refresh_map[ukey]
	if last_t and (now - last_t) < refresh_interval then
		return
	end
	refresh_map[ukey] = now
	local ok, err = pcall(unit:contour().add, unit:contour(), contour_id, false, 1, color)
	if not ok and Keepers.HCDebug then
		Keepers.HCDebug:event('ERR', 'contour add failed: ' .. tostring(err), 'cnt_' .. tostring(ukey))
	end
end

local function _remove_plan_contour(unit, contour_id, refresh_map)
	if alive(unit) and refresh_map then
		refresh_map[unit:key()] = nil
	end
	if alive(unit) and unit:contour() and unit:contour().remove then
		pcall(unit:contour().remove, unit:contour(), contour_id)
	end
end

function Keepers:_plan_coordinated_stealth_targets(bots, civilians, aggressive, now)
	local t_now = now or (TimerManager and TimerManager:game():time()) or 0
	self._stealth_plan = self._stealth_plan or {}
	self._plan_contour_t = self._plan_contour_t or {}

	local ignore_all = {}
	for _, b in ipairs(bots) do
		if alive(b) then
			table.insert(ignore_all, b)
		end
	end
	local p_unit = managers.player and managers.player:player_unit()
	if alive(p_unit) then
		table.insert(ignore_all, p_unit)
	end

	local claimed = {}
	local new_plan = {}
	local new_cams, new_chars = {}, {}
	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	local mask = managers.slot and managers.slot:get_mask('bullet_impact_targets')

	local cam_tot, cam_act, cam_titan, cam_los = 0, 0, 0, 0
	if SecurityCamera and SecurityCamera.cameras then
		for _, cam in ipairs(SecurityCamera.cameras) do
			if alive(cam) then
				cam_tot = cam_tot + 1
				local cbase = cam:base()
				if cbase and not cbase._destroyed and cbase._detection_interval then
					cam_act = cam_act + 1
					if self._kpr_titan_cams[cam:key()] or not _get_camera_destructible_body(cam) then
						cam_titan = cam_titan + 1
					end
				end
			end
		end
	end

	local guard_tot, guard_los = 0, 0
	for _, edata in pairs(enemies) do
		if alive(edata and edata.unit) and edata.unit:character_damage() and not edata.unit:character_damage():dead() then
			guard_tot = guard_tot + 1
		end
	end

	local civ_tot, civ_tied, civ_inter = 0, 0, 0
	for _, cdata in pairs(civilians) do
		local civ = cdata and cdata.unit
		if alive(civ) then
			civ_tot = civ_tot + 1
			local cbrain = civ:brain()
			local cinter = civ:interaction()
			if cbrain and cbrain.is_tied and cbrain:is_tied() then
				civ_tied = civ_tied + 1
			elseif cinter and cinter.tweak_data == 'intimidate' and cinter:active() then
				civ_inter = civ_inter + 1
			end
		end
	end

	for idx, bot in ipairs(bots) do
		if alive(bot) then
			local mov = bot:movement()
			local bhead = (mov and mov.m_head_pos and mov:m_head_pos()) or (bot:position() + Vector3(0, 0, 145))
			local has_sil = _bot_has_silencer(bot)
			local p_col = PLAN_COLORS[idx] or PLAN_COLORS[1]
			local plan = { idx = idx, bot = bot }

			-- 1) Planned Camera (if bot has silencer & LOS)
			if has_sil and SecurityCamera and SecurityCamera.cameras then
				local best_cam, best_cam_dis = nil, 2600
				for _, cam in ipairs(SecurityCamera.cameras) do
					local cbase = alive(cam) and cam:base()
					if cbase and not cbase._destroyed and cbase._detection_interval and not self._kpr_titan_cams[cam:key()] and not claimed[cam:key()] then
						if aggressive or mvec3_dis(bhead, cam:position()) <= 2000 then
							local cam_pos = (cbase.get_mark_check_position and cbase:get_mark_check_position(Vector3())) or cbase._pos or cam:position()
							local dis = mvec3_dis(bhead, cam_pos)
							if dis <= best_cam_dis and _find_camera_ray(bot, cam, cbase, ignore_all) then
								cam_los = cam_los + 1
								best_cam_dis = dis
								best_cam = cam
							end
						end
					end
				end
				if alive(best_cam) then
					claimed[best_cam:key()] = true
					plan.cam = best_cam
					new_cams[best_cam:key()] = p_col
				end
			end

			-- 2) Planned Guard (Aggressive mode only, silenced LOS)
			if aggressive and has_sil and mask then
				local best_guard, best_g_dis = nil, 2200
				for _, edata in pairs(enemies) do
					local eu = edata and edata.unit
					if alive(eu) and not claimed[eu:key()] and eu:character_damage() and not eu:character_damage():dead() then
						local ebrain = eu:brain()
						local eanim = eu:anim_data()
						if not (ebrain and ebrain.is_hostage and ebrain:is_hostage()) and not (eanim and eanim.hands_tied) then
							local emov = eu:movement()
							local epos = (emov and emov.m_head_pos and emov:m_head_pos()) or (eu:position() + Vector3(0, 0, 145))
							local dis = mvec3_dis(bhead, epos)
							if dis <= best_g_dis then
								local ray = World:raycast('ray', bhead, epos + (epos - bhead):normalized() * 30, 'slot_mask', mask, 'ignore_unit', ignore_all)
								if ray and ray.unit == eu then
									guard_los = guard_los + 1
									best_g_dis = dis
									best_guard = eu
								end
							end
						end
					end
				end
				if alive(best_guard) then
					claimed[best_guard:key()] = true
					plan.guard = best_guard
					new_chars[best_guard:key()] = p_col
				end
			end

			-- 3) Planned Civilian to intimidate
			local best_civ, best_c_dis = nil, 2500
			for ckey, civ_data in pairs(civilians) do
				local civ = civ_data and civ_data.unit
				if alive(civ) and not claimed[ckey] then
					local cbrain = civ:brain()
					local canim = civ:anim_data()
					local cinter = civ:interaction()
					local already_down = (canim and canim.drop) or (cinter and cinter:active())
					if cbrain and not (cbrain.is_tied and cbrain:is_tied()) and not already_down then
						local dis = mvec3_dis(bot:position(), civ:position())
						if dis <= best_c_dis then
							best_c_dis = dis
							best_civ = civ
						end
					end
				end
			end
			if alive(best_civ) then
				claimed[best_civ:key()] = true
				plan.civ = best_civ
				new_chars[best_civ:key()] = p_col
			end

			new_plan[idx] = plan
			if Keepers.HCDebug then
				Keepers.HCDebug:record_plan({
					idx = idx,
					cam = alive(plan.cam) and tostring(plan.cam:key()) or nil,
					guard = alive(plan.guard) and tostring(plan.guard:key()) or nil,
					civ = alive(plan.civ) and tostring(plan.civ:key()) or nil,
				})
			end
		end
	end

	-- Diff-based contour update: remove ONLY dropped targets, never remove+add in the same frame!
	for _, old_entry in pairs(self._stealth_plan) do
		if alive(old_entry.cam) and not new_cams[old_entry.cam:key()] then
			_remove_plan_contour(old_entry.cam, 'mark_unit', self._plan_contour_t)
		end
		if alive(old_entry.guard) and not new_chars[old_entry.guard:key()] then
			_remove_plan_contour(old_entry.guard, 'mark_enemy', self._plan_contour_t)
		end
		if alive(old_entry.civ) and not new_chars[old_entry.civ:key()] then
			_remove_plan_contour(old_entry.civ, 'mark_enemy', self._plan_contour_t)
		end
	end

	for _, entry in pairs(new_plan) do
		local p_col = PLAN_COLORS[entry.idx] or PLAN_COLORS[1]
		if alive(entry.cam) then
			_apply_plan_contour(entry.cam, 'mark_unit', p_col, t_now, self._plan_contour_t, 3.5)
		end
		if alive(entry.guard) then
			_apply_plan_contour(entry.guard, 'mark_enemy', p_col, t_now, self._plan_contour_t, 10.0)
		end
		if alive(entry.civ) then
			_apply_plan_contour(entry.civ, 'mark_enemy', p_col, t_now, self._plan_contour_t, 10.0)
		end
	end

	self._stealth_plan = new_plan

	if Keepers.HCDebug then
		Keepers.HCDebug:record_scan({
			cams_tot = cam_tot,
			cams_act = cam_act,
			cams_titan = cam_titan,
			cams_los = cam_los,
			guards_tot = guard_tot,
			guards_los = guard_los,
			civs_tot = civ_tot,
			civs_tied = civ_tied,
			civs_inter = civ_inter,
			ties_left = self:_get_cable_ties_left()
		})
	end
end

function Keepers:_execute_stealth_plan(aggressive, now)
	if not self._stealth_plan then
		return
	end
	local plan_list = self._stealth_plan
	self:_clear_stealth_plan()

	local bot_idx = 0
	for _, entry in pairs(plan_list) do
		local bot = entry.bot
		if alive(bot) then
			bot_idx = bot_idx + 1
			local delay = 0.55 + (bot_idx - 1) * 0.45
			local bkey = tostring(bot:key())

			if alive(entry.civ) then
				local civ = entry.civ
				DelayedCalls:Add('DelayedModKPR_StealthCiv_' .. bkey, delay, function()
					local gstate = managers.groupai and managers.groupai:state()
					if not alive(bot) or not (gstate and gstate:whisper_mode()) then
						return
					end
					if alive(civ) and civ:brain() and civ:brain().on_intimidated and not (civ:character_damage() and civ:character_damage():dead()) then
						local t_now = (TimerManager and TimerManager:game():time()) or 0
						self._hostage_shout_t[civ:key()] = t_now
						if bot:sound() then
							bot:sound():say('f02x_sin', true)
						end
						civ:brain():on_intimidated(1, bot)
					end
				end)
			end

			local has_guard = aggressive and alive(entry.guard) and _bot_has_silencer(bot) and entry.guard:character_damage() and not entry.guard:character_damage():dead()
			if has_guard then
				local guard = entry.guard
				DelayedCalls:Add('DelayedModKPR_StealthGuard_' .. bkey, delay + 0.35, function()
					local gstate = managers.groupai and managers.groupai:state()
					if not alive(bot) or not (gstate and gstate:whisper_mode()) or not _bot_has_silencer(bot) then
						return
					end
					if alive(guard) and guard:character_damage() and not guard:character_damage():dead() then
						local t_now = (TimerManager and TimerManager:game():time()) or 0
						local emov = guard:movement()
						local epos = (emov and emov.m_head_pos and emov:m_head_pos()) or (guard:position() + Vector3(0, 0, 145))
						local wunit = bot:inventory() and bot:inventory():equipped_unit()
						local wbase = alive(wunit) and wunit:base()
						local dmg = (wbase and wbase._damage) or 150
						self._kpr_guard_shot_t[bot:key()] = t_now
						_fire_bot_silenced_shot(bot, epos, guard, dmg)
					end
				end)
			end

			if alive(entry.cam) and _bot_has_silencer(bot) then
				local cam = entry.cam
				local cam_delay = delay + (has_guard and 1.15 or 0.35)
				DelayedCalls:Add('DelayedModKPR_StealthCam_' .. bkey, cam_delay, function()
					local gstate = managers.groupai and managers.groupai:state()
					if not alive(bot) or not (gstate and gstate:whisper_mode()) or not _bot_has_silencer(bot) then
						return
					end
					if alive(cam) then
						local cbase = cam:base()
						local dbody = _get_camera_destructible_body(cam)
						if cbase and not cbase._destroyed and dbody then
							local ray = _find_camera_ray(bot, cam, cbase, { bot })
							if ray then
								ray.body = dbody
								local wunit = bot:inventory() and bot:inventory():equipped_unit()
								if alive(wunit) and InstantBulletBase then
									local t_now = (TimerManager and TimerManager:game():time()) or 0
									self._kpr_cam_shot_t[bot:key()] = t_now
									pcall(InstantBulletBase.on_collision, InstantBulletBase, ray, wunit, bot, 10, false, true)
								end
							end
						end
					end
				end)
			end
		end
	end
end

function Keepers:try_assign_bot_hostage_control(t)
	if not Network or not Network:is_server() then
		return
	end
	local now = t or (TimerManager and TimerManager:game():time()) or 0
	if now < self._hostage_control_t then
		self._hostage_control_t = 0
	end
	if now - self._hostage_control_t < 0.8 then
		return
	end
	self._hostage_control_t = now

	for k, ts in pairs(self._hostage_shout_t) do
		if now - ts > 10 then
			self._hostage_shout_t[k] = nil
		end
	end

	local dbg = Keepers.HCDebug
	local dbg_on = dbg and dbg:is_enabled()
	if dbg_on then
		dbg:begin_tick(now)
	end

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or self:any_player_needs_revive() then
		if dbg_on then
			dbg:record_gate({ pass = false, reason = not gstate and 'no_gstate' or 'needs_revive' })
			dbg:end_tick(now)
		end
		return
	end

	local is_stealth = gstate:whisper_mode()
	if is_stealth then
		if not self.settings.hostage_control_mode then
			if dbg_on then
				dbg:record_gate({ whisper = true, mode = false, style = self.settings.hostage_control_style, pass = false, reason = 'hc_mode_off' })
				dbg:end_tick(now)
			end
			return
		end
	else
		if not self.settings.hostage_control_loud_auto and not self.settings.hostage_control_mode then
			if dbg_on then
				dbg:record_gate({ whisper = false, mode = false, style = self.settings.hostage_control_style, pass = false, reason = 'loud_auto_off' })
				dbg:end_tick(now)
			end
			return
		end
	end

	local player_unit = managers.player and managers.player:player_unit()
	local peer_id = managers.network and managers.network:session() and managers.network:session():local_peer():id() or 1
	local player_unmasked = is_stealth and self.settings.hostage_control_mode and _is_player_unmasked(player_unit)
	local can_mask_in_stealth = is_stealth and self.settings.hostage_control_mode and alive(player_unit) and not player_unmasked

	if dbg_on then
		dbg:record_gate({
			whisper = is_stealth,
			mode = self.settings.hostage_control_mode,
			style = self.settings.hostage_control_style or 1,
			unmasked = player_unmasked,
			revive = false,
			pass = true,
			reason = player_unmasked and 'casing_plan' or 'active'
		})
	end

	local civilians = managers.enemy and managers.enemy:all_civilians() or {}
	local aggressive = (self.settings.hostage_control_style or 1) == 2

	-- Casing mode: keep bots unmasked, follow player gently, and highlight coordinated targets per bot
	if player_unmasked then
		self._kpr_was_unmasked = true
		local plan_bots = {}
		for _, record in pairs(gstate:all_AI_criminals() or {}) do
			local bot = record and record.unit
			local ucd = alive(bot) and bot:character_damage()
			if alive(bot) and ucd and not (ucd.need_revive and ucd:need_revive()) and not (ucd.arrested and ucd:arrested()) and not (ucd.dead and ucd:dead()) then
				table.insert(plan_bots, bot)
				if dbg_on then
					local inv = bot:inventory()
					local eq = inv and inv.equipped_unit and inv:equipped_unit()
					local eqb = alive(eq) and eq:base()
					local mov = bot:movement()
					dbg:record_bot({
						name = (managers.criminals and managers.criminals:character_name_by_unit(bot)) or 'bot',
						cool = mov and mov.cool and mov:cool(),
						keeper = bot:base().kpr_is_keeper == true,
						awaken = bot:base().kpr_awaken,
						can_chg = self:can_change_state(bot),
						sil = _bot_has_silencer(bot),
						weapon = eqb and eqb._factory_id or (eqb and eqb._name_id) or 'holstered'
					})
				end
				if alive(player_unit) and not bot:base().kpr_is_keeper and self:can_change_state(bot) then
					local obj = bot:brain() and bot:brain():objective()
					if mvec3_dis(bot:position(), player_unit:position()) > 600 and (not obj or obj.type ~= 'follow' or obj.follow_unit ~= player_unit) then
						bot:brain():set_objective({
							type = 'follow',
							scan = true,
							haste = 'walk',
							follow_unit = player_unit,
						})
					end
				end
			end
		end
		if #plan_bots > 0 then
			self:_plan_coordinated_stealth_targets(plan_bots, civilians, aggressive, now)
		end
		if dbg_on then
			dbg:end_tick(now)
		end
		return
	end

	local just_masked_up = self._kpr_was_unmasked == true
	self._kpr_was_unmasked = false

	local inflight_ties = 0
	local free_bots = {}
	local all_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		local ucd = alive(bot) and bot:character_damage()
		if alive(bot) and ucd and not (ucd.need_revive and ucd:need_revive()) and not (ucd.arrested and ucd:arrested()) and not (ucd.dead and ucd:dead()) then
			table.insert(all_bots, bot)
			local cc_busy = CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]
			if is_stealth and can_mask_in_stealth then
				bot:base().kpr_awaken = 2
				-- Clear Keeper mode BEFORE set_cool(false) so CopBrain:is_available_for_assignment() is not blocked
				if bot:base().kpr_is_keeper and not cc_busy then
					self:send_state(bot, self:get_lua_networking_text(peer_id, bot, 1), false)
				end
				local mov = bot:movement()
				if mov and mov.cool and mov:cool() and not mov._switch_to_not_cool_clbk_id then
					if mov.set_cool then
						mov:set_cool(false)
						bot:base()._kpr_mask_up_t = now
					elseif mov._switch_to_not_cool then
						mov:_switch_to_not_cool(true)
						bot:base()._kpr_mask_up_t = now
					end
				elseif mov and mov.cool and not mov:cool() and not bot:base()._kpr_mask_up_t then
					bot:base()._kpr_mask_up_t = now
				end
				local binv = bot:inventory()
				if binv and binv.set_mask_visibility then
					pcall(binv.set_mask_visibility, binv, true)
				end
				if just_masked_up and not cc_busy and bot:brain() then
					bot:brain():set_objective({
						type = 'follow',
						scan = true,
						haste = 'run',
						follow_unit = player_unit,
					})
				end
			end

			if self:can_change_state(bot) then
				local obj = bot:brain() and bot:brain():objective()
				if obj and obj.type == 'defend_area' and (obj.kpr_hostage_approach or obj.kpr_hostage_tie) then
					local tciv = obj.kpr_target_civ
					local tciv_tied = alive(tciv) and tciv:brain() and tciv:brain().is_tied and tciv:brain():is_tied()
					local arrived_shout = obj.kpr_hostage_approach and alive(tciv) and mvec3_dis(bot:position(), tciv:position()) <= 850
					local expired = not obj.kpr_expire_t or now >= obj.kpr_expire_t or not alive(tciv) or tciv_tied or arrived_shout
					if expired then
						if arrived_shout and alive(tciv) and not tciv_tied and tciv:brain() and tciv:brain().on_intimidated then
							self._hostage_shout_t[tciv:key()] = now
							if bot:sound() then
								bot:sound():say('f02x_sin', true)
							end
							tciv:brain():on_intimidated(1, bot)
						end
						if alive(player_unit) and not bot:base().kpr_is_keeper then
							bot:brain():set_objective({
								type = 'follow',
								scan = true,
								follow_unit = player_unit,
							})
						else
							bot:brain():set_objective(nil)
						end
						obj = bot:brain():objective()
					end
				end
				local scan_obj = obj
				while scan_obj do
					if scan_obj.kpr_hostage_tie then
						inflight_ties = inflight_ties + 1
						break
					end
					scan_obj = scan_obj.followup_objective
				end

				local allow_keeper = is_stealth and can_mask_in_stealth
				if not cc_busy and (allow_keeper or not bot:base().kpr_is_keeper) then
					local mov = bot:movement()
					local carrying = mov and mov.carrying_bag and mov:carrying_bag()
					if not carrying and (not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_reload_cover and not obj.kpr_threat_help and not obj.kpr_convert_joker and not obj.kpr_hostage_tie and not obj.kpr_escort_hostage and not obj.kpr_pager_answer)) then
						table.insert(free_bots, bot)
					end
				end
			end
		end
	end

Keepers.BOT_CABLE_TIES = 4
Keepers._bot_cable_ties = Keepers._bot_cable_ties or {}

function Keepers:get_bot_cable_ties_left(bot_unit)
	if not alive(bot_unit) then
		return 0
	end
	local key = bot_unit:key()
	if self._bot_cable_ties[key] == nil then
		self._bot_cable_ties[key] = self.BOT_CABLE_TIES
	end
	return self._bot_cable_ties[key]
end

function Keepers:consume_bot_cable_tie(bot_unit)
	if not alive(bot_unit) then
		return
	end
	local key = bot_unit:key()
	local cur = self:get_bot_cable_ties_left(bot_unit)
	self._bot_cable_ties[key] = math.max(0, cur - 1)
end

function Keepers:tie_civilian_by_bot(civ, bot)
	if not alive(civ) or not alive(bot) then
		return false
	end
	local inter = civ:interaction()
	local brain = civ:brain()
	if not inter or not brain or (brain.is_tied and brain:is_tied()) then
		return false
	end
	if inter.tweak_data ~= 'intimidate' or not inter:active() or inter:disabled() then
		return false
	end
	if self:get_bot_cable_ties_left(bot) <= 0 then
		return false
	end

	self:consume_bot_cable_tie(bot)
	inter:remove_interact()
	inter:set_active(false)
	if bot:sound() then
		pcall(bot:sound().play, bot:sound(), 'cable_tie_apply')
	end
	local aggressor = (managers.player and managers.player:player_unit()) or bot
	local can_flee = not (managers.player and managers.player:has_category_upgrade('player', 'super_syndrome'))
	if brain.on_tied then
		brain:on_tied(aggressor, false, can_flee)
	end
	if self.HCDebug and self.HCDebug:is_enabled() then
		self.HCDebug:event('EXEC', 'Bot amarrou civil: ' .. tostring(civ:key()))
	end
	return true
end

function Keepers:get_total_bot_cable_ties_left()
	local total = 0
	local gstate = managers.groupai and managers.groupai:state()
	for _, record in pairs(gstate and gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) then
			total = total + self:get_bot_cable_ties_left(bot)
		end
	end
	return total
end

function Keepers:_record_active_debug_bots(all_bots)
	if not self.HCDebug or not self.HCDebug:is_enabled() then
		return
	end
	for _, bot in ipairs(all_bots) do
		if alive(bot) then
			local inv = bot:inventory()
			local eq = inv and inv.equipped_unit and inv:equipped_unit()
			local eqb = alive(eq) and eq:base()
			local mov = bot:movement()
			self.HCDebug:record_bot({
				name = (managers.criminals and managers.criminals:character_name_by_unit(bot)) or 'bot',
				cool = mov and mov.cool and mov:cool(),
				keeper = bot:base().kpr_is_keeper == true,
				awaken = bot:base().kpr_awaken,
				can_chg = self:can_change_state(bot),
				sil = _bot_has_silencer(bot),
				weapon = eqb and eqb._factory_id or (eqb and eqb._name_id) or 'none'
			})
		end
	end
end

function Keepers:_record_active_debug_scan(civilians, ties_left)
	if not self.HCDebug or not self.HCDebug:is_enabled() then
		return
	end
	local cam_tot, cam_act, cam_titan = 0, 0, 0
	if SecurityCamera and SecurityCamera.cameras then
		for _, cam in ipairs(SecurityCamera.cameras) do
			if alive(cam) then
				cam_tot = cam_tot + 1
				local cbase = cam:base()
				if cbase and not cbase._destroyed and cbase._detection_interval then
					cam_act = cam_act + 1
					if self._kpr_titan_cams[cam:key()] or not _get_camera_destructible_body(cam) then
						cam_titan = cam_titan + 1
					end
				end
			end
		end
	end
	local enemies = managers.enemy and managers.enemy:all_enemies() or {}
	local guard_tot = 0
	for _, edata in pairs(enemies) do
		if alive(edata and edata.unit) and edata.unit:character_damage() and not edata.unit:character_damage():dead() then
			guard_tot = guard_tot + 1
		end
	end
	local civ_tot, civ_tied, civ_inter = 0, 0, 0
	for _, cdata in pairs(civilians or {}) do
		local civ = cdata and cdata.unit
		if alive(civ) then
			civ_tot = civ_tot + 1
			local cbrain = civ:brain()
			local cinter = civ:interaction()
			if cbrain and cbrain.is_tied and cbrain:is_tied() then
				civ_tied = civ_tied + 1
			elseif cinter and cinter.tweak_data == 'intimidate' and cinter:active() then
				civ_inter = civ_inter + 1
			end
		end
	end
	self.HCDebug:record_scan({
		cams_tot = cam_tot,
		cams_act = cam_act,
		cams_titan = cam_titan,
		cams_los = 0,
		guards_tot = guard_tot,
		guards_los = 0,
		civs_tot = civ_tot,
		civs_tied = civ_tied,
		civs_inter = civ_inter,
		ties_left = ties_left or 0
	})
end

	if dbg_on then
		self:_record_active_debug_bots(all_bots)
	end

	-- Execute coordinated stealth plan immediately when player masks up
	if self._stealth_plan then
		self:_execute_stealth_plan(aggressive, now)
	end

	local tied_civs = {}
	for _, civ_data in pairs(civilians) do
		local civ = civ_data and civ_data.unit
		local cbrain = alive(civ) and civ:brain()
		if cbrain and cbrain.is_tied and cbrain:is_tied() then
			table.insert(tied_civs, civ)
		end
	end

	-- 0) HIGHEST PRIORITY: Shoot cameras (and aggressive guards) BEFORE tying/intimidating
	local cam_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		local ucd = alive(bot) and bot:character_damage()
		if alive(bot) and ucd and not (ucd.need_revive and ucd:need_revive()) and not (ucd.arrested and ucd:arrested()) and not (ucd.dead and ucd:dead()) then
			table.insert(cam_bots, bot)
		end
	end
	if #cam_bots > 0 then
		-- Priority 1: Cameras FIRST
		self:_try_bot_shoot_cameras(cam_bots, is_stealth, aggressive, tied_civs, now)
		-- Priority 2: Coordinated Pagers (free bots answer active pagers in parallel)
		if is_stealth then
			self:_try_bot_answer_pagers(free_bots, player_unit, peer_id)
		end
		-- Priority 3: Guards in Aggressive mode (alerted, near player, or near bot)
		if is_stealth and aggressive then
			self:_try_bot_shoot_guards_aggressive(cam_bots, player_unit, now)
		end
	end

	if #free_bots == 0 or (is_stealth and not can_mask_in_stealth) then
		if dbg_on then
			dbg:event('INFO', string.format('skip tie: free_bots=%d, can_mask=%s', #free_bots, tostring(can_mask_in_stealth)), 'skip_tie')
			dbg:end_tick(now)
		end
		return
	end

	local ties_left = self:get_total_bot_cable_ties_left()
	local available_ties = math.max(0, ties_left - inflight_ties)
	if dbg_on then
		self:_record_active_debug_scan(civilians, ties_left)
	end

	-- 1) Immediate tie for civilians already within reach of ANY active bot
	for _, bot in ipairs(all_bots) do
		if available_ties <= 0 then
			break
		end
		if self:get_bot_cable_ties_left(bot) > 0 then
			for _, civ_data in pairs(civilians) do
				local civ = civ_data and civ_data.unit
				if alive(civ) then
					local brain = civ:brain()
					local inter = civ:interaction()
					if brain and not (brain.is_tied and brain:is_tied()) and inter and inter.tweak_data == 'intimidate' and inter:active() and not inter:disabled() then
						local cpos = inter:interact_position() or civ:position()
						if mvec3_dis(bot:position(), cpos) <= 260 and self:tie_civilian_by_bot(civ, bot) then
							available_ties = available_ties - 1
							for fidx, fb in ipairs(free_bots) do
								if fb == bot then
									table.remove(free_bots, fidx)
									break
								end
							end
							break
						end
					end
				end
			end
		end
	end

	-- 1b) Tie surrendered civilians on the ground (wide range only in stealth HC mode; local-only when HC off or loud)
	local allow_long_range_hc = is_stealth and self.settings.hostage_control_mode
	local tie_max_dis = allow_long_range_hc and 1400 or 650
	local tie_player_dis = allow_long_range_hc and 1800 or 900
	local assigned_civs = {}
	while available_ties > 0 and #free_bots > 0 do
		local best_civ, best_bot, best_bot_idx
		local best_dis = tie_max_dis
		for ckey, civ_data in pairs(civilians) do
			local civ = civ_data and civ_data.unit
			if alive(civ) and not assigned_civs[ckey] then
				local brain = civ:brain()
				local inter = civ:interaction()
				local cpos = inter and (inter:interact_position() or civ:position()) or civ:position()
				local near_player = not alive(player_unit) or mvec3_dis(player_unit:position(), cpos) <= tie_player_dis
				if near_player and brain and not (brain.is_tied and brain:is_tied()) and inter and inter.tweak_data == 'intimidate' and inter:active() and not inter:disabled() and not self:is_interactable_unit_assigned(civ) then
					for idx, bot in ipairs(free_bots) do
						local dis = mvec3_dis(bot:position(), cpos)
						if dis <= best_dis then
							best_dis = dis
							best_civ = civ
							best_bot = bot
							best_bot_idx = idx
						end
					end
				end
			end
		end

		if not alive(best_civ) or not alive(best_bot) then
			break
		end

		assigned_civs[best_civ:key()] = true
		local so = self:get_special_objective(best_bot, false, nil, nil, best_civ)
		if so then
			so.kpr_hostage_tie = true
			so.kpr_ordered_by_peer_id = peer_id
			so.haste = 'run'
			if alive(player_unit) then
				local tail = so
				while tail.followup_objective do
					tail = tail.followup_objective
				end
				if tail.type ~= 'follow' then
					tail.followup_objective = {
						type = 'follow',
						scan = true,
						follow_unit = player_unit,
					}
				end
			end
			best_bot:brain():set_objective(so)
			table.remove(free_bots, best_bot_idx)
			available_ties = available_ties - 1
		elseif allow_long_range_hc then
			local cpos = best_civ:position()
			local tracker = managers.navigation and managers.navigation:create_nav_tracker(cpos, true)
			local nav_pos = tracker and tracker:field_position() or cpos
			if tracker then
				managers.navigation:destroy_nav_tracker(tracker)
			end
			local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)
			best_bot:brain():set_objective({
				type = 'defend_area',
				kpr_hostage_tie = true,
				kpr_expire_t = now + 4.5,
				kpr_target_civ = best_civ,
				pos = nav_pos,
				nav_seg = nav_seg,
				attitude = 'avoid',
				stance = 'hos',
				haste = 'run',
				scan = true,
				duration = 3.0,
				followup_objective = alive(player_unit) and {
					type = 'follow',
					scan = true,
					follow_unit = player_unit,
				} or nil
			})
			table.remove(free_bots, best_bot_idx)
			available_ties = available_ties - 1
		else
			break
		end
	end

	-- 2) Shout in-place at standing/alerted civilians within range; run to any alerted civilian up to 60m; never chase Elves on Santa's Workshop
	local is_santas_workshop = Global and Global.level_data and Global.level_data.level_id == 'cane'
	local shout_cooldown = is_santas_workshop and 10.0 or 2.0
	local shout_range = is_santas_workshop and 1100 or 900
	local approached_civs = {}
	local shout_bots = is_santas_workshop and all_bots or free_bots
	if #shout_bots > 0 then
		for ckey, civ_data in pairs(civilians) do
			local civ = civ_data and civ_data.unit
			if alive(civ) and not approached_civs[ckey] then
				local brain = civ:brain()
				local char_tweak = civ:base() and civ:base().char_tweak and civ:base():char_tweak()
				local anim = civ:anim_data()
				local inter = civ:interaction()
				local already_down = (anim and anim.drop) or (inter and inter:active())
				local is_alerted = not (civ:movement() and civ:movement():cool())
				if brain and char_tweak and char_tweak.intimidateable and not char_tweak.is_escort and not (brain.is_tied and brain:is_tied()) and not already_down then
					if not self._hostage_shout_t[ckey] or (now - self._hostage_shout_t[ckey]) >= shout_cooldown then
						local cpos = civ:position()
						local can_chase_alerted = allow_long_range_hc and is_alerted
						local near_player = can_chase_alerted or is_santas_workshop or not alive(player_unit) or mvec3_dis(player_unit:position(), cpos) <= 1000
						if near_player then
							local closest_bot, closest_idx
							local closest_dis = is_santas_workshop and shout_range or (can_chase_alerted and 4500 or shout_range)
							for idx, bot in ipairs(shout_bots) do
								local dis = mvec3_dis(bot:position(), cpos)
								if dis <= closest_dis then
									closest_dis = dis
									closest_bot = bot
									closest_idx = idx
								end
							end
							if alive(closest_bot) then
								approached_civs[ckey] = true
								if closest_dis <= shout_range then
									self._hostage_shout_t[ckey] = now
									if closest_bot:sound() then
										closest_bot:sound():say('f02x_sin', true)
									end
									brain:on_intimidated(1, closest_bot)
								elseif can_chase_alerted and not is_santas_workshop and not closest_bot:base().kpr_is_keeper then
									local tracker = managers.navigation and managers.navigation:create_nav_tracker(cpos, true)
									local nav_pos = tracker and tracker:field_position() or cpos
									if tracker then
										managers.navigation:destroy_nav_tracker(tracker)
									end
									local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)
									closest_bot:brain():set_objective({
										type = 'defend_area',
										kpr_hostage_approach = true,
										kpr_expire_t = now + 4.5,
										kpr_target_civ = civ,
										pos = nav_pos,
										nav_seg = nav_seg,
										attitude = 'avoid',
										stance = 'hos',
										haste = 'run',
										scan = true,
										duration = 1.5,
										followup_objective = alive(player_unit) and {
											type = 'follow',
											scan = true,
											follow_unit = player_unit,
										} or nil
									})
									table.remove(shout_bots, closest_idx)
								end
							end
						end
					end
				end
			end
		end
	end

	-- 2b) Prolonged containment & hostage patrol (Stealth HC only; keep at least 1 bot near player for distant patrols)
	if not is_santas_workshop and is_stealth and self.settings.hostage_control_mode and #free_bots > 0 then
		local refresh_cooldown = 6.0
		local patrol_candidates = {}
		for ckey, civ_data in pairs(civilians) do
			local civ = civ_data and civ_data.unit
			if alive(civ) and not approached_civs[ckey] then
				local brain = civ:brain()
				local char_tweak = civ:base() and civ:base().char_tweak and civ:base():char_tweak()
				local anim = civ:anim_data()
				if brain and char_tweak and char_tweak.intimidateable and not char_tweak.is_escort and not (brain.is_tied and brain:is_tied()) and (anim and anim.drop) then
					local last_t = self._hostage_shout_t[ckey] or 0
					if (now - last_t) >= refresh_cooldown then
						table.insert(patrol_candidates, { key = ckey, unit = civ, pos = civ:position(), last_t = last_t })
					end
				end
			end
		end

		table.sort(patrol_candidates, function(a, b)
			return a.last_t < b.last_t
		end)

		for _, cand in ipairs(patrol_candidates) do
			if #free_bots == 0 then
				break
			end
			local best_bot, best_idx
			local best_dis = (#free_bots > 1) and 3500 or 1800
			for idx, bot in ipairs(free_bots) do
				local dis = mvec3_dis(bot:position(), cand.pos)
				if dis <= best_dis then
					best_dis = dis
					best_bot = bot
					best_idx = idx
				end
			end
			if alive(best_bot) then
				if best_dis <= shout_range then
					self._hostage_shout_t[cand.key] = now
					if best_bot:sound() then
						best_bot:sound():say('f02x_sin', true)
					end
					cand.unit:brain():on_intimidated(1, best_bot)
				elseif not best_bot:base().kpr_is_keeper then
					local obj = best_bot:brain() and best_bot:brain():objective()
					if not (obj and obj.kpr_hostage_approach) then
						local tracker = managers.navigation and managers.navigation:create_nav_tracker(cand.pos, true)
						local nav_pos = tracker and tracker:field_position() or cand.pos
						if tracker then
							managers.navigation:destroy_nav_tracker(tracker)
						end
						local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)
						best_bot:brain():set_objective({
							type = 'defend_area',
							kpr_hostage_approach = true,
							kpr_expire_t = now + 4.5,
							kpr_target_civ = cand.unit,
							pos = nav_pos,
							nav_seg = nav_seg,
							attitude = 'avoid',
							stance = 'hos',
							haste = 'run',
							scan = true,
							duration = 2.0,
							followup_objective = alive(player_unit) and {
								type = 'follow',
								scan = true,
								follow_unit = player_unit,
							} or nil
						})
						table.remove(free_bots, best_idx)
					end
				end
			end
		end
	end

	-- 3) In stealth hostage control mode, keep remaining idle bots near the player
	if is_stealth and can_mask_in_stealth and alive(player_unit) then
		local ppos = player_unit:position()
		for _, bot in ipairs(free_bots) do
			local obj = bot:brain() and bot:brain():objective()
			local is_approaching = obj and obj.kpr_hostage_approach
			local needs_run_follow = not obj or obj.type ~= 'follow' or (obj.follow_unit == player_unit and obj.haste ~= 'run')
			if not is_approaching and mvec3_dis(bot:position(), ppos) > 1200 and needs_run_follow then
				bot:brain():set_objective({
					type = 'follow',
					scan = true,
					haste = 'run',
					follow_unit = player_unit,
				})
			end
		end
	end
	if dbg_on then
		dbg:end_tick(now)
	end
end

Keepers._repair_obj_t = Keepers._repair_obj_t or 0
local function _is_repairable_objective_tweak(td)
	if type(td) ~= 'string' or td == '' then
		return false
	end
	return td:match('jammed')
		or td:match('^rewire_')
		or td:match('reboot')
		or td == 'circuit_breaker'
		or td == 'circuit_breaker_off'
		or td == 'hold_hlm_open_circuitbreaker'
		or td == 'cas_fix_bfd_drill'
		or td == 'fex_hold_restart_timer'
end

function Keepers:try_assign_bot_repair_objectives(t)
	if not Network or not Network:is_server() or not self.enabled or not self.settings.teamais_can_interact then
		return
	end
	local now = t or (TimerManager and TimerManager:game():time()) or 0
	if now < self._repair_obj_t then
		self._repair_obj_t = 0
	end
	if now - self._repair_obj_t < 1.2 then
		return
	end
	self._repair_obj_t = now

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or not managers.interaction or self:any_player_needs_revive() then
		return
	end

	local defending_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and self:can_change_state(bot) then
			local ub = bot:base()
			local mov = bot:movement()
			local is_defend_mode = ub and ub.kpr_is_keeper and (ub.kpr_mode == 2 or ub.kpr_mode == 3 or ub.kpr_mode == 4) and ub.kpr_keep_position
			local is_cool = mov and mov.cool and mov:cool()
			local carrying = mov and mov.carrying_bag and mov:carrying_bag()
			local cc_busy = CrewDeployables and CrewDeployables.is_bot_busy and CrewDeployables:is_bot_busy(bot)
			if is_defend_mode and not is_cool and not carrying and not cc_busy then
				local obj = bot:brain() and bot:brain():objective()
				local busy = obj and (
					obj.type == 'revive'
					or obj.type == 'act'
					or obj.type == 'free'
					or obj.mkp_route
					or obj.mkp_bag
					or obj.kpr_reload_cover
					or obj.kpr_threat_help
					or obj.kpr_convert_joker
					or obj.kpr_hostage_tie
					or obj.kpr_escort_hostage
					or obj.kpr_pager_answer
					or obj.kpr_auto_repair
					or (obj.kpr_objective and obj.interactive_unit)
				)
				if not busy then
					table.insert(defending_bots, bot)
				end
			end
		end
	end

	if #defending_bots == 0 then
		return
	end

	for _, int_unit in ipairs(managers.interaction._interactive_units or {}) do
		if #defending_bots == 0 then
			break
		end
		if alive(int_unit) then
			local inter = int_unit:interaction()
			if inter and inter:active() and not inter:disabled() and _is_repairable_objective_tweak(inter.tweak_data) then
				if self:is_unit_interactable(int_unit) and not self:is_interactable_unit_assigned(int_unit) then
					local ipos = inter:interact_position() or int_unit:position()
					local best_bot, best_idx, best_dis
					for idx, bot in ipairs(defending_bots) do
						local ub = bot:base()
						local region_radius = (ub.kpr_mode == 4) and 2400 or 2000
						if mvec3_dis(ub.kpr_keep_position, ipos) <= region_radius then
							local dis = mvec3_dis(bot:position(), ipos)
							if not best_dis or dis < best_dis then
								best_dis = dis
								best_bot = bot
								best_idx = idx
							end
						end
					end

					if alive(best_bot) then
						local ub = best_bot:base()
						local saved_mode = ub.kpr_mode
						local saved_pos = mvec3_cpy(ub.kpr_keep_position)
						local so = self:get_special_objective(best_bot, false, nil, nil, int_unit)
						if so then
							so.kpr_auto_repair = true
							so.kpr_ordered_by_peer_id = ub.kpr_following_peer_id or 1
							so.haste = 'run'
							if not so.followup_objective then
								so.followup_objective = self:make_restore_keeper_state_objective(best_bot, saved_mode, saved_pos)
							end
							-- Clear Keeper lock before assigning SO (just like set_state/revive), so CopBrain allows the interaction and followup restores defense
							ub.kpr_is_keeper = false
							ub.kpr_mode = 1
							ub.kpr_keep_position = nil
							local bbrain = best_bot:brain()
							if bbrain and bbrain._logic_data then
								bbrain._logic_data.kpr_is_keeper = false
								bbrain._logic_data.kpr_mode = 1
								bbrain._logic_data.kpr_keep_position = nil
							end
							bbrain:set_objective(so)
							table.remove(defending_bots, best_idx)
						end
					end
				end
			end
		end
	end
end

Keepers._convert_joker_t = Keepers._convert_joker_t or 0
function Keepers:try_assign_bot_convert_joker(t)
	if not Network or not Network:is_server() then
		return
	end
	local now = t or (TimerManager and TimerManager:game():time()) or 0
	if now < self._convert_joker_t then
		self._convert_joker_t = 0
	end
	if now - self._convert_joker_t < 1.5 then
		return
	end
	self._convert_joker_t = now

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() or self:any_player_needs_revive() then
		return
	end

	local max_jokers = tonumber(managers.player and managers.player:upgrade_value('player', 'convert_enemies_max_minions', 0)) or 0
	local session = managers.network and managers.network:session()
	if session then
		for _, peer in pairs(session:peers() or {}) do
			local pu = peer:unit()
			if alive(pu) and pu:base() and pu:base().upgrade_value then
				local pmax = tonumber(pu:base():upgrade_value('player', 'convert_enemies_max_minions')) or 0
				if pmax > max_jokers then
					max_jokers = pmax
				end
			end
		end
	end
	if max_jokers <= 0 then
		return
	end

	local current_jokers = gstate.get_amount_enemies_converted_to_criminals and gstate:get_amount_enemies_converted_to_criminals() or 0
	if current_jokers >= max_jokers then
		return
	end

	local free_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and not bot:base().kpr_is_keeper and self:can_change_state(bot) and not (CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]) then
			local mov = bot:movement()
			local obj = bot:brain() and bot:brain():objective()
			local carrying = mov and mov.carrying_bag and mov:carrying_bag()
			if not carrying and (not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_reload_cover and not obj.kpr_threat_help and not obj.kpr_convert_joker and not obj.kpr_hostage_tie)) then
				table.insert(free_bots, bot)
			end
		end
	end
	if #free_bots == 0 then
		return
	end

	local best_cop, best_bot
	local best_dis = 1200
	for _, int_unit in ipairs(managers.interaction and managers.interaction._interactive_units or {}) do
		if alive(int_unit) and int_unit:slot() == 22 then
			local inter = int_unit:interaction()
			if inter and inter.tweak_data == 'hostage_convert' and inter:active() and not inter:disabled() then
				if not CopDamage.is_civilian(int_unit:base() and int_unit:base()._tweak_table) and not self:is_interactable_unit_assigned(int_unit) then
					local cpos = inter:interact_position() or int_unit:position()
					for _, bot in ipairs(free_bots) do
						local dis = mvec3_dis(bot:position(), cpos)
						if dis <= best_dis then
							best_dis = dis
							best_cop = int_unit
							best_bot = bot
						end
					end
				end
			end
		end
	end

	if not alive(best_cop) or not alive(best_bot) then
		return
	end

	local peer_id = session and session:local_peer():id() or 1
	local so = self:get_special_objective(best_bot, false, nil, nil, best_cop)
	if so then
		so.kpr_convert_joker = true
		so.kpr_ordered_by_peer_id = peer_id
		so.haste = 'run'
		local player_unit = managers.player and managers.player:player_unit()
		if alive(player_unit) then
			local tail = so
			while tail.followup_objective do
				tail = tail.followup_objective
			end
			if tail.type ~= 'follow' then
				tail.followup_objective = {
					type = 'follow',
					scan = true,
					follow_unit = player_unit
				}
			end
		end
		best_bot:brain():set_objective(so)
	end
end

Keepers._threat_help_t = Keepers._threat_help_t or {}
function Keepers:prioritize_threat_for_player(victim_unit)
	if not Network or not Network:is_server() or not alive(victim_unit) then
		return
	end
	local now = TimerManager:game():time()
	local ukey = victim_unit:key()
	if self._threat_help_t[ukey] and now - self._threat_help_t[ukey] < 1.5 then
		return
	end
	self._threat_help_t[ukey] = now

	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() then
		return
	end

	local vpos = victim_unit:position()

	-- Localiza o Taser ou Cloaker atacante mais proximo da vitima
	local attacker_unit, attacker_dis
	if managers.enemy and managers.enemy.all_enemies then
		for _, edata in pairs(managers.enemy:all_enemies() or {}) do
			local eunit = edata and edata.unit
			if alive(eunit) and eunit:character_damage() and not eunit:character_damage():dead() then
				local tt = eunit:base() and eunit:base()._tweak_table
				if tt == 'taser' or tt == 'spooc' then
					local d = mvec3_dis(eunit:position(), vpos)
					if d < 2500 and (not attacker_dis or d < attacker_dis) then
						attacker_dis = d
						attacker_unit = eunit
					end
				end
			end
		end
	end

	local best_bot, best_dis
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and bot ~= victim_unit and self:can_change_state(bot) then
			local obj = bot:brain() and bot:brain():objective()
			if not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_threat_help) then
				local is_keeper = bot:base().kpr_is_keeper
				local max_dis = is_keeper and 1500 or 2500
				local dis = mvec3_dis(bot:position(), vpos)
				if dis < max_dis and (not best_dis or dis < best_dis) then
					best_dis = dis
					best_bot = bot
				end
			end
		end
	end

	if alive(best_bot) then
		local brain = best_bot:brain()
		local cur_obj = brain:objective()
		local ub = best_bot:base()
		local saved_keeper
		if ub and ub.kpr_is_keeper and ub.kpr_keep_position and (ub.kpr_mode or 1) ~= 1 then
			saved_keeper = self:make_restore_keeper_state_objective(best_bot)
			if saved_keeper and saved_keeper.kpr_keep_position then
				saved_keeper.kpr_keep_position = mvec3_cpy(saved_keeper.kpr_keep_position)
			end
			self:send_state(best_bot, self:get_lua_networking_text(ub.kpr_following_peer_id or 1, best_bot, 1), false)
		end

		local focus_pos = alive(attacker_unit) and attacker_unit:position() or vpos
		local cover_pos = brain:kpr_get_position_around(alive(attacker_unit) and math.lerp(vpos, focus_pos, 0.5) or vpos, 250) or vpos
		local nav_seg = managers.navigation:get_nav_seg_from_pos(cover_pos, true)
		local is_player_victim = managers.network and managers.network:session() and managers.network:session():peer_by_unit(victim_unit) ~= nil
		local fallback_obj = saved_keeper or ((cur_obj and cur_obj.kpr_reload_cover and cur_obj.followup_objective) and cur_obj.followup_objective) or ((cur_obj and cur_obj.type == 'follow') and cur_obj or (is_player_victim and {
			type = 'follow',
			scan = true,
			follow_unit = victim_unit
		} or nil))
		local rescue_obj = {
			type = 'defend_area',
			kpr_threat_help = true,
			pos = cover_pos,
			nav_seg = nav_seg,
			attitude = 'engage',
			stance = 'hos',
			haste = 'run',
			scan = true,
			interrupt_dis = 0,
			interrupt_health = 0,
			followup_objective = fallback_obj
		}
		brain:set_objective(rescue_obj)

		if alive(attacker_unit) and brain._logic_data then
			pcall(function()
				local data = brain._logic_data
				local att_data = CopLogicBase._create_detected_attention_object_data(TimerManager:game():time(), best_bot, attacker_unit:key(), attacker_unit, attacker_unit:movement():m_head_pos(), attacker_unit:movement():nav_tracker())
				if att_data then
					att_data.verified = true
					att_data.reaction = AIAttentionObject.REACT_SHOOT
					data.detected_attention_objects[attacker_unit:key()] = att_data
					CopLogicBase._set_attention_obj(data, att_data, AIAttentionObject.REACT_SHOOT)
				end
			end)
		end

		local ticks = 0
		local function check_end()
			ticks = ticks + 1
			if not alive(best_bot) or not best_bot:brain() or best_bot:brain():objective() ~= rescue_obj then
				return
			end
			local attacker_dead = not alive(attacker_unit) or (attacker_unit:character_damage() and attacker_unit:character_damage():dead())
			if (alive(attacker_unit) and attacker_dead) or ticks >= 8 then
				best_bot:brain():set_objective(rescue_obj.followup_objective)
				return
			end
			DelayedCalls:Add('DelayedModKPR_EndThreatHelp_' .. tostring(best_bot:key()), 0.5, check_end)
		end
		DelayedCalls:Add('DelayedModKPR_EndThreatHelp_' .. tostring(best_bot:key()), 0.5, check_end)
	end
end

function Keepers:focus_marked_enemy(enemy_unit)
	if not Network or not Network:is_server() or not alive(enemy_unit) then
		return
	end
	local dmg = enemy_unit:character_damage()
	if not dmg or (dmg.dead and dmg:dead()) then
		return
	end
	local gstate = managers.groupai and managers.groupai:state()
	if not gstate or gstate:whisper_mode() then
		return
	end

	local vis_mask = managers.slot and managers.slot:get_mask('AI_visibility')
	local e_mov = enemy_unit:movement()
	if not e_mov or not vis_mask then
		return
	end

	local focused_bots = {}
	local e_head = e_mov:m_head_pos()
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) and self:can_change_state(bot) then
			local obj = bot:brain() and bot:brain():objective()
			if not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free') then
				local b_head = bot:movement() and bot:movement():m_head_pos()
				if b_head and not World:raycast('ray', b_head, e_head, 'slot_mask', vis_mask, 'report') then
					table.insert(focused_bots, bot)
				end
			end
		end
	end

	if #focused_bots == 0 then
		return
	end

	local function apply_focus()
		if not alive(enemy_unit) or (enemy_unit:character_damage() and enemy_unit:character_damage():dead()) then
			return false
		end
		local t = TimerManager:game():time()
		local head_pos = enemy_unit:movement():m_head_pos()
		local tracker = enemy_unit:movement():nav_tracker()
		local any_active = false
		for _, bot in ipairs(focused_bots) do
			if alive(bot) and self:can_change_state(bot) then
				local brain = bot:brain()
				local data = brain and brain._logic_data
				if data and not World:raycast('ray', bot:movement():m_head_pos(), head_pos, 'slot_mask', vis_mask, 'report') then
					any_active = true
					pcall(function()
						local ekey = enemy_unit:key()
						local att_data = data.detected_attention_objects[ekey] or CopLogicBase._create_detected_attention_object_data(t, bot, ekey, enemy_unit, head_pos, tracker)
						if att_data then
							att_data.verified = true
							att_data.verified_t = t
							att_data.reaction = AIAttentionObject.REACT_SHOOT
							data.detected_attention_objects[ekey] = att_data
							CopLogicBase._set_attention_obj(data, att_data, AIAttentionObject.REACT_SHOOT)
						end
					end)
				end
			end
		end
		return any_active
	end

	apply_focus()

	local ticks = 0
	local ekey_str = tostring(enemy_unit:key())
	local function maintain_focus()
		ticks = ticks + 1
		if ticks > 16 then
			return
		end
		if apply_focus() then
			DelayedCalls:Add('DelayedModKPR_MarkFocus_' .. ekey_str, 0.25, maintain_focus)
		end
	end
	DelayedCalls:Add('DelayedModKPR_MarkFocus_' .. ekey_str, 0.25, maintain_focus)
end

function Keepers:schedule_coop_escort_balance()
	if not Network or not Network:is_server() then
		return
	end
	DelayedCalls:Add('DelayedModKPR_CoopEscortBalance', 4.0, function()
		Keepers:balance_coop_escort()
		Keepers:schedule_coop_escort_balance()
	end)
end

function Keepers:balance_coop_escort()
	if not Network or not Network:is_server() then
		return
	end
	local session = managers.network and managers.network:session()
	local gstate = managers.groupai and managers.groupai:state()
	if not session or not gstate or gstate:whisper_mode() or self:any_player_needs_revive() then
		return
	end
	if Utils and Utils.IsInHeist and not Utils:IsInHeist() then
		return
	end

	local host_peer = session:local_peer()
	local host_unit = host_peer and host_peer:unit()
	if not alive(host_unit) then
		return
	end

	local host_bots = {}
	local all_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		if alive(bot) then
			table.insert(all_bots, bot)
			if not bot:base().kpr_is_keeper and self:can_change_state(bot) then
				local obj = bot:brain() and bot:brain():objective()
				if obj and obj.type == 'follow' and obj.follow_unit == host_unit and not obj.mkp_route then
					table.insert(host_bots, bot)
				end
			end
		end
	end

	if #host_bots < 2 then
		return
	end

	for peer_id, peer in pairs(session:peers()) do
		if peer_id ~= 1 and #host_bots >= 2 then
			local p_unit = peer and peer:unit()
			if alive(p_unit) and mvec3_dis(p_unit:position(), host_unit:position()) > 1500 then
				local has_escort = false
				for _, bot in ipairs(all_bots) do
					local obj = bot:brain() and bot:brain():objective()
					if (obj and obj.follow_unit == p_unit) or mvec3_dis(bot:position(), p_unit:position()) < 1200 then
						has_escort = true
						break
					end
				end
				if not has_escort then
					local bot = table.remove(host_bots)
					self:send_state(bot, self:get_lua_networking_text(peer_id, bot, 1), false)
				end
			end
		end
	end
end

function Keepers:dismiss_revive_assistants(rescued_unit)
	if type(rescued_unit) == 'userdata' then
		local restore_special_mode_list = self.rescuers[rescued_unit:key()]
		if restore_special_mode_list then
			self.rescuers[rescued_unit:key()] = nil
			for unit, params in pairs(restore_special_mode_list) do
				if alive(unit) then
					local cur_obj = unit:brain() and unit:brain():objective()
					if (not cur_obj or cur_obj.type ~= 'revive') and self:can_change_state(unit) then
						local mode = params.mode or 1
						local is_keeper = mode ~= 1
						self:send_state(unit, self:get_lua_networking_text(params.following_peer_id or 1, unit, mode), is_keeper, params.keep_position)
					end
				end
			end
		end
	end
end

function Keepers:get_regen_ratio(unit)
	if self.settings.faster_but_weaker_while_carrying then
		local carry_id = unit:movement():carry_id()
		if carry_id and tweak_data.carry.types[tweak_data.carry[carry_id].type].move_speed_modifier < 1 then
			return 0.05
		end
	end

	local objective = unit:brain():objective()
	if objective then
		local objective_type = objective.type
		if objective_type == 'revive' or objective_type == 'follow' then
			-- qued
		elseif objective_type == 'defend_area' or objective_type == 'stop' then
			-- qued
		elseif objective_type == 'act' and objective.mkp_route then
			-- qued
		else
			return 0.05
		end
	end

	return 0.1
end

function Keepers:patch_carry_speed(speed_modifier)
	if speed_modifier < 1 and self.settings.teamais_can_interact and self.settings.faster_but_weaker_while_carrying then
		speed_modifier = 1 - (1 - speed_modifier) * 0.5
	end
	return speed_modifier
end

function Keepers:get_special_mode_values(unit)
	local u_base = alive(unit) and unit:base()
	if not u_base then
		return { following_peer_id = 1, mode = 1 }
	end
	return {
		following_peer_id = u_base.kpr_following_peer_id or 1,
		mode = u_base.kpr_mode or 1,
		keep_position = u_base.kpr_keep_position and mvector3.copy(u_base.kpr_keep_position) or nil
	}
end

function Keepers:make_restore_keeper_state_objective(bot_unit, mode, pos)
	local ub = bot_unit:base()
	return {
		type = 'restore_keeper_state',
		kpr_mode = mode or ub.kpr_mode,
		kpr_keep_position = pos or ub.kpr_keep_position,
		kpr_following_peer_id = ub.kpr_following_peer_id,
	}
end

function Keepers:get_stay_objective(unit, drop_carry, icon_override)
	local ub = unit:base()
	local kpr_mode = ub.kpr_mode
	local keep_position = ub.kpr_keep_position or unit:position()
	local keep_unmasked = unit:movement() and unit:movement():cool() and managers.groupai:state():whisper_mode() and _is_player_unmasked(managers.player and managers.player:player_unit())
	if (kpr_mode == 3 or kpr_mode == 4) and not keep_unmasked then
		return {
			type = 'defend_area',
			kpr_drop_carry = drop_carry,
			kpr_icon = icon_override or self.icons['mode_' .. kpr_mode],
			kpr_objective = true,
			kpr_pos = mvec3_cpy(keep_position),
			kpr_mode = kpr_mode,
			nav_seg = managers.navigation:get_nav_seg_from_pos(keep_position, true),
			attitude = 'avoid',
			stance = 'hos',
			scan = true
		}
	else
		return {
			type = 'stop',
			kpr_drop_carry = drop_carry,
			kpr_icon = icon_override or self.icons['mode_' .. kpr_mode],
			kpr_objective = true,
			kpr_pos = mvec3_cpy(keep_position),
			kpr_mode = kpr_mode,
			nav_seg = managers.navigation:get_nav_seg_from_pos(keep_position, true),
			pos = mvec3_cpy(keep_position)
		}
	end
end

local brush = Draw:brush(Color(100, 106, 187, 255) / 255, 2)
function Keepers:show_covers(unit)
	local covers = {}
	local kpr_mode = unit:base().kpr_mode

	local keep_position = unit:base().kpr_keep_position
	if not keep_position then
		return
	end

	if kpr_mode == 3 then
		local i = 1
		for _, cover_pos in ipairs(self._covers) do
			if mvec3_dis(keep_position, cover_pos) < 400 then
				local delta_z = keep_position.z - cover_pos.z
				if delta_z > -100 and delta_z < 100 then
					covers[i] = mvec3_cpy(cover_pos)
					i = i + 1
				end
			end
		end

	elseif kpr_mode == 4 then
		local nav_seg = managers.navigation:get_nav_seg_from_pos(keep_position)
		local i = 1
		for _, cover_pos in ipairs(self._covers) do
			if managers.navigation:get_nav_seg_from_pos(cover_pos) == nav_seg then
				covers[i] = mvec3_cpy(cover_pos)
				i = i + 1
			end
		end
	end

	for _, cover in pairs(covers) do
		mvec3_set_z(cover, cover.z - 3)
		tmp_vec = mvec3_cpy(cover)
		mvec3_set_z(tmp_vec, tmp_vec.z + 20)
		brush:cone(tmp_vec, cover, 30)
	end
end

function Keepers:send_state(unit, unit_text_ref, is_keeper, forced_position)
	local changed = self:set_state(unit_text_ref, is_keeper, forced_position)
	if Network:is_client() then
		LuaNetworking:SendToPeer(1, 'Keeper' .. (is_keeper and 'ON' or 'OFF'), unit_text_ref)
	elseif changed then
		if not Global.game_settings.single_player then
			LuaNetworking:SendToPeers('Keeper' .. (is_keeper and 'ON' or 'OFF'), unit_text_ref)
		end
		if managers.groupai:state()._ai_criminals[unit:key()] then
			for peer_id, peer in pairs(managers.network:session():peers()) do
				if not self:is_modded_client(peer_id) then
					peer:send_queued_sync('sync_team_ai_stopped', unit, is_keeper)
				end
			end
		end
	end
end

function Keepers:recv_state(sender, unit_text_ref, is_keeper)
	if self:set_state(unit_text_ref, is_keeper) then
		if Network:is_server() and not Global.game_settings.single_player then
			LuaNetworking:SendToPeers('Keeper' .. (is_keeper and 'ON' or 'OFF'), unit_text_ref)
		end
	end
end

function Keepers:can_change_state(unit)
	if not alive(unit) then
		return false
	end

	local ucd = unit:character_damage()
	if not ucd or ucd.need_revive and ucd:need_revive() or ucd.arrested and ucd:arrested() or ucd.dead and ucd:dead() then
		return false
	end

	local uad = unit:anim_data()
	if uad and uad.acting then
		return false
	end

	local brain = unit:brain()
	if brain then
		local objective = brain.objective and brain:objective()
		if objective and objective.forced then
			if managers.groupai:state():whisper_mode() and not unit:base().kpr_awaken and not self.settings.hostage_control_mode then
				return false
			end
		end
	end

	return true
end

function Keepers:get_unit(data)
	local is_converted = data.charname == 'jokered_cop'
	if is_converted then
		for _, minion_unit in pairs(self:get_minions_by_peer(data.peer_id)) do
			if minion_unit:id() == data.unit_id then
				return minion_unit
			end
		end
	else
		return managers.criminals and managers.criminals:character_unit_by_name(data.charname)
	end
	return false
end

function Keepers:is_position_ok(pos, threshold)
	if not pos then
		return false
	end

	local result = true
	local closest_navseg = managers.navigation:get_nav_seg_from_pos(pos, false)
	local navseg = managers.navigation:get_nav_seg_from_pos(pos, true)

	if navseg ~= closest_navseg then
		local tracker = managers.navigation:create_nav_tracker(pos, false)
		local tracker_pos = tracker:field_position()
		managers.navigation:destroy_nav_tracker(tracker)
		if mvec3_dis(pos, tracker_pos) > (threshold or 150) then
			result = false
		end
	end

	return result, closest_navseg, navseg
end

function Keepers:set_state(unit_text_ref, is_keeper, forced_position, icon_override)
	local data = json.safe_decode(unit_text_ref)
	local peer_id = data.peer_id

	local unit = self:get_unit(data)
	if not self:can_change_state(unit) then
		return false
	end

	local u_base = unit:base()
	if data.charname == 'jokered_cop' then
		if unit:character_damage():dead() and unit:unit_data().name_label_id then
			self:destroy_label(unit)
		end
	else
		u_base.kpr_following_peer_id = peer_id
	end

	if Network:is_client() then
		u_base.kpr_is_keeper = is_keeper
		u_base.kpr_mode = tonumber(data.mode)
		return
	end

	local previous_keep_position = u_base.kpr_keep_position

	local u_movement = unit:movement()
	local u_brain = u_movement._ext_brain
	local objective = u_brain:objective()
	if objective and objective.type == 'revive' then
		local peer_to_revive = managers.network:session():peer_by_unit(objective.follow_unit)
		if peer_to_revive and peer_to_revive:id() == peer_id then
			if not unit:anim_data().crouch then
				return
			end
		end
	end

	local new_objective
	local previous_kpr_mode = u_base.kpr_mode
	local previous_kpr_is_keeper = u_base.kpr_is_keeper
	if is_keeper then
		local kpr_mode = tonumber(data.mode)
		local can_check_so = true
		if forced_position then
			can_check_so = false
		elseif (u_base.kpr_awaken ~= 2 or _is_player_unmasked(managers.player and managers.player:player_unit())) and managers.groupai:state():whisper_mode() then
			can_check_so = false
			local is_spotter = CrewAbilitySpotter and managers.player:has_category_upgrade('team', CrewAbilitySpotter.ability_name)
			icon_override = is_spotter and 'kpr_look' or 'ai_stopped'
		end
		local secondary = kpr_mode == self.settings.secondary_mode
		local so = can_check_so and self:get_special_objective_from_waypoint(unit, peer_id, secondary)
		if so then
			so.kpr_ordered_by_peer_id = peer_id
			u_base.kpr_is_keeper = false
			u_base.kpr_mode = 1
			u_base.kpr_keep_position = nil

			if so ~= u_brain:objective() then
				new_objective = so
			end
			if u_brain._logic_data and u_brain._logic_data.internal_data and u_brain._logic_data.internal_data.shooting then
				-- qued
			else
				u_movement:set_attention(nil)
			end
		else
			local wp_pos = forced_position or self:get_goonmod_waypoint_position(peer_id)
			local wp_is_ok = self:is_position_ok(wp_pos)
			local dest_pos = wp_is_ok and wp_pos or u_movement:get_walk_to_pos() or u_movement:nav_tracker():field_position()

			u_base.kpr_keep_position = nil
			if managers.groupai:state():kpr_count_teammates_near_pos(dest_pos) > 0 then
				dest_pos = u_brain:kpr_get_position_around(dest_pos, 400)
			end

			u_base.kpr_is_keeper = true
			u_base.kpr_mode = kpr_mode
			u_base.kpr_keep_position = mvec3_cpy(dest_pos)
			local drop_carry = not forced_position and wp_is_ok
			new_objective = self:get_stay_objective(unit, drop_carry, icon_override)
		end

	else
		u_base.kpr_is_keeper = false
		u_base.kpr_mode = 1
		u_base.kpr_keep_position = nil
		if not previous_kpr_is_keeper and not u_base.kpr_awaken and u_movement:cool() then
			-- qued
		else
			local peer = managers.network:session():peer(peer_id)
			local peer_unit = peer and peer:unit()
			if peer_unit then
				new_objective = {
					kpr_icon = nil,
					type = 'follow',
					follow_unit = peer_unit,
					scan = true,
					nav_seg = peer_unit:movement():nav_tracker():nav_segment(),
					called = true,
					pos = peer_unit:movement():nav_tracker():field_position(),
				}
			end
		end
	end

	if u_brain._logic_data then
		u_brain._logic_data.kpr_is_keeper = u_base.kpr_is_keeper
		u_brain._logic_data.kpr_mode = u_base.kpr_mode
		u_brain._logic_data.kpr_keep_position = u_base.kpr_keep_position
	end

	if new_objective then
		u_brain:set_objective(new_objective)
	end

	if previous_keep_position ~= u_base.kpr_keep_position then
		local walk_action = u_movement:_get_latest_walk_action()
		if not walk_action then
			-- qued
		elseif walk_action._nav_link then
			if walk_action._simplified_path then
				walk_action._simplified_path = {
					walk_action._simplified_path[1],
					mvec3_cpy(walk_action._nav_link.element._values.search_position)
				}
			end
		else
			walk_action:stop()
			walk_action._expired = true
		end
	end

	local current_mode = u_base.kpr_mode or 1
	local changed = previous_kpr_mode ~= current_mode or previous_kpr_is_keeper ~= u_base.kpr_is_keeper or previous_following_peer_id ~= u_base.kpr_following_peer_id
	return changed
end

function Keepers:reset_label(unit, is_converted, icon, ext_data)
	if is_converted then
		if unit:character_damage():dead() then
			if unit:unit_data().name_label_id then
				self:destroy_label(unit)
			end
			return
		end

		if not unit:unit_data().name_label_id then
			self:set_joker_label(unit)
		end
	end

	local name_label = managers.hud:_get_name_label(unit:unit_data().name_label_id)
	if not name_label then
		return
	end

	local previous_icon = name_label.panel:child('infamy')
	if previous_icon then
		name_label.panel:remove(previous_icon)
	end

	if icon then
		local icon_color
		if icon == self.icons.revive then
			icon_color = ext_data == managers.network:session():local_peer():id() and Color.red or Color.white
		end
		local color = icon_color or tweak_data.chat_colors[managers.criminals:character_color_id_by_unit(unit)] or Color.white
		local texture, rect = tweak_data.hud_icons:get_icon_data(icon)
		local bmp = name_label.panel:bitmap({
			blend_mode = 'add',
			name = 'infamy',
			texture = texture,
			texture_rect = rect,
			layer = 0,
			color = color:with_alpha(0.9),
			w = 16,
			h = 16,
			visible = true,
		})
		name_label.infamy = bmp
		local txt = name_label.panel:child('text')
		bmp:set_center_y(txt:center_y())
		bmp:set_right(txt:left())
	end

	if icon ~= nil and Network:is_server() and not Global.game_settings.single_player then
		LuaNetworking:SendToPeers('KeepersICON', self:get_lua_networking_text(ext_data, unit, icon))
	end
	unit:base().kpr_icon = icon
end

function Keepers:set_icon(sender, unit_text_ref)
	local data = json.safe_decode(unit_text_ref)
	if not data then
		return
	end

	local unit = self:get_unit(data)
	if alive(unit) then
		self:reset_label(unit, data.charname == 'jokered_cop', data.mode, data.peer_id)
	end
end

function Keepers:destroy_label(unit)
	if alive(unit) then
		managers.hud:_remove_name_label(unit:unit_data().name_label_id)
		unit:base().kpr_is_keeper = nil
		unit:base().kpr_keep_position = nil
		unit:unit_data().name_label_id = nil
		if unit:base().kpr_minion_owner_peer_id then
			self.radial_health[unit:id()] = nil
			unit:base().kpr_minion_owner_peer_id = nil
		end
	end
end

function Keepers:process_message(sender, messageType, data)
	if messageType == 'Keepers?' then
		if data then
			self.joker_names[sender] = data:sub(1, self.joker_name_max_length)
		end
		self.clients[sender] = true
		LuaNetworking:SendToPeer(sender, 'Keepers!', self.settings.send_my_joker_name and self.settings.my_joker_name or '')

	elseif messageType == 'Keepers!' then
		if sender == 1 then
			self.enabled = true
		end
		if data and self.settings.show_other_jokers_names and data ~= '' then
			self.joker_names[sender] = data:sub(1, self.joker_name_max_length)
		end

	elseif not self.enabled then
		-- qued

	elseif messageType == 'KeeperON' then
		self:recv_state(sender, data, true)

	elseif messageType == 'KeeperOFF' then
		self:recv_state(sender, data, false)

	elseif messageType == 'KeepersICON' then
		if Network:is_client() then
			self:set_icon(sender, data)
		end

	elseif messageType == 'KPR_ReloadCover' then
		if Network:is_server() then
			local peer = managers.network and managers.network:session() and managers.network:session():peer(sender)
			local peer_unit = peer and peer:unit()
			if alive(peer_unit) then
				self:cover_reloading_unit(peer_unit)
			end
		end

	elseif messageType == 'KPR_BagLoot' then
		if Network:is_server() then
			local peer = managers.network and managers.network:session() and managers.network:session():peer(sender)
			local peer_unit = peer and peer:unit()
			if alive(peer_unit) then
				local x, y, z = tostring(data):match('([^,]+),([^,]+),([^,]+)')
				x, y, z = tonumber(x), tonumber(y), tonumber(z)
				local pos = (x and y and z) and Vector3(x, y, z) or peer_unit:position()
				self:help_bag_nearby_loot(peer_unit, pos)
			end
		end
	end
end

Hooks:Add('NetworkReceivedData', 'NetworkReceivedData_KPR', function(sender, messageType, data)
	Keepers:process_message(sender, messageType, data)
end)

Hooks:Add('BaseNetworkSessionOnLoadComplete', 'BaseNetworkSessionOnLoadComplete_KPR', function(local_peer, id)
	Keepers:load_settings()
	Keepers.settings.hostage_control_mode = false
	Keepers._kpr_was_unmasked = false
	Keepers._stealth_plan = nil
	Keepers._plan_contour_t = {}
	Keepers._hostage_control_t = 0
	Keepers._convert_joker_t = 0
	Keepers._hostage_shout_t = {}
	Keepers._kpr_titan_cams = {}
	Keepers._kpr_cam_hits = {}
	Keepers._bot_cable_ties = {}
	Keepers._kpr_titan_warn_t = {}
	Keepers._reload_cover_t = {}
	Keepers._bag_loot_t = {}
	Keepers._threat_help_t = {}
	Keepers:save_settings()
	if id == 1 then
		Keepers.enabled = true
		Keepers.clients[1] = true
		Keepers:schedule_coop_escort_balance()
	else
		LuaNetworking:SendToPeers('Keepers?', Keepers.settings.send_my_joker_name and Keepers.settings.my_joker_name or '')
	end
end)

Hooks:Add('LocalizationManagerPostInit', 'LocalizationManagerPostInit_KPR', function(loc)
	local language_filename

	local modname_to_language = {
		['PAYDAY 2 THAI LANGUAGE Mod'] = 'thai.txt',
	}
	for _, mod in pairs(BLT and BLT.Mods:Mods() or {}) do
		language_filename = mod:IsEnabled() and modname_to_language[mod:GetName()]
		if language_filename then
			break
		end
	end

	if not language_filename then
		for _, filename in pairs(file.GetFiles(Keepers.path .. 'loc/')) do
			local str = filename:match('^(.*).txt$')
			if str and Idstring(str) and Idstring(str):key() == SystemInfo:language():key() then
				language_filename = filename
				break
			end
		end
	end

	if not language_filename then
		language_filename = 'portuguese.txt'
	end

	if language_filename then
		loc:load_localization_file(Keepers.path .. 'loc/' .. language_filename)
	end
	loc:load_localization_file(Keepers.path .. 'loc/english.txt', false)
end)

Hooks:Add('MenuManagerInitialize', 'MenuManagerInitialize_KPR', function(menu_manager)
	function MenuCallbackHandler:KeepersMenuCheckboxClbk(item)
		Keepers.settings[item:name()] = item:value() == 'on'
	end

	local function _update_faster_weaker_item(value)
		local menu = MenuHelper:GetMenu('kpr_options_menu')
		local faster_weaker = menu:item('faster_but_weaker_while_carrying')
		faster_weaker:set_enabled(value)
		if not value then
			faster_weaker:set_value('off')
			Keepers.settings.faster_but_weaker_while_carrying = false
		end
	end

	function MenuCallbackHandler:KeepersMenuCheckboxInteractionsClbk(item)
		local value = item:value() == 'on'
		_update_faster_weaker_item(value)
		Keepers.settings[item:name()] = value
	end

	function MenuCallbackHandler:KeepersMenuNumericValue(item)
		Keepers.settings[item:name()] = tonumber(item:value())
	end

	function MenuCallbackHandler:KeepersMenuValue(item)
		Keepers.settings[item:name()] = item:value()
	end

	function MenuCallbackHandler:KeepersFilterMode(item)
		Keepers.settings.filter_mode = tonumber(item:value())
		Keepers:apply_filter_mode()
	end

	function MenuCallbackHandler:KeepersSave(item)
		Keepers:save_settings()
	end

	function MenuCallbackHandler:KeybindFollow(item)
		if Keepers.enabled then
			Keepers:change_state(false)
		end
	end

	function MenuCallbackHandler:KeybindStay(item)
		if Keepers.enabled then
			Keepers:change_state(true)
		end
	end

function Keepers:_get_cable_ties_left()
	local ties_left = 0
	if managers.player then
		local eq = managers.player._equipment and managers.player._equipment.specials and managers.player._equipment.specials.cable_tie
		if type(eq) == 'table' and eq.amount ~= nil then
			local raw = type(eq.amount) == 'table' and eq.amount[1] or eq.amount
			local ok, val = pcall(Application.digest_value, Application, raw, false)
			if ok and tonumber(val) then
				ties_left = tonumber(val)
			elseif tonumber(raw) then
				ties_left = tonumber(raw)
			end
		elseif managers.player:has_special_equipment('cable_tie') then
			ties_left = 1
		end
	end
	return ties_left
end

function Keepers:_get_hostage_counts()
	local free_count = 0
	local tied_count = 0
	local civilians = managers.enemy and managers.enemy:all_civilians() or {}
	for _, civ_data in pairs(civilians) do
		local civ = civ_data and civ_data.unit
		if alive(civ) then
			local cd = civ:character_damage()
			if not (cd and cd.dead and cd:dead()) then
				local brain = civ:brain()
				if brain and brain.is_tied and brain:is_tied() then
					tied_count = tied_count + 1
				else
					local ct = civ:base() and civ:base().char_tweak and civ:base():char_tweak()
					if not (ct and ct.is_escort) then
						free_count = free_count + 1
					end
				end
			end
		end
	end
	return free_count, tied_count
end

function Keepers:escort_exposed_hostage_to_player()
	if not Network or not Network:is_server() or not Utils or not Utils:IsInHeist() then
		return
	end
	local gstate = managers.groupai and managers.groupai:state()
	local player_unit = managers.player and managers.player:player_unit()
	if not gstate or not alive(player_unit) then
		return
	end

	local peer_id = managers.network and managers.network:session() and managers.network:session():local_peer():id() or 1
	local ppos = player_unit:position()

	-- Track civilians already being escorted by a bot
	local busy_civs = {}
	local free_bots = {}
	for _, record in pairs(gstate:all_AI_criminals() or {}) do
		local bot = record and record.unit
		local ucd = alive(bot) and bot:character_damage()
		if alive(bot) and ucd and not (ucd.need_revive and ucd:need_revive()) and not (ucd.arrested and ucd:arrested()) and not (ucd.dead and ucd:dead()) then
			local obj = bot:brain() and bot:brain():objective()
			local scan_obj = obj
			while scan_obj do
				if scan_obj.kpr_escort_civ and alive(scan_obj.kpr_escort_civ) then
					busy_civs[scan_obj.kpr_escort_civ:key()] = true
				end
				scan_obj = scan_obj.followup_objective
			end

			local cc_busy = CrewDeployables and CrewDeployables.bag_collectors and CrewDeployables.bag_collectors[bot:key()]
			if self:can_change_state(bot) and not cc_busy then
				local mov = bot:movement()
				local carrying = mov and mov.carrying_bag and mov:carrying_bag()
				if not carrying and (not obj or (obj.type ~= 'revive' and obj.type ~= 'act' and obj.type ~= 'free' and not obj.mkp_route and not obj.mkp_bag and not obj.kpr_reload_cover and not obj.kpr_threat_help and not obj.kpr_convert_joker and not obj.kpr_hostage_tie and not obj.kpr_escort_hostage)) then
					table.insert(free_bots, bot)
				end
			end
		end
	end

	if #free_bots == 0 then
		if managers.hud then
			managers.hud:show_hint({ text = "Nenhum bot livre para escoltar refem." })
		end
		return
	end

	-- Find tied civilian most in need (preferring one near/threatened by a Titan camera, then farthest from player)
	local best_civ
	local best_titan = false
	local best_dist = -1
	local civilians = managers.enemy and managers.enemy:all_civilians() or {}
	for ckey, civ_data in pairs(civilians) do
		local civ = civ_data and civ_data.unit
		if alive(civ) and not busy_civs[ckey] then
			local cd = civ:character_damage()
			local cbrain = civ:brain()
			local cobj = cbrain and cbrain:objective()
			local already_following = cobj and cobj.type == 'follow'
			if not (cd and cd.dead and cd:dead()) and cbrain and cbrain.is_tied and cbrain:is_tied() and not already_following then
				local cpos = civ:position()
				local near_titan = false
				if SecurityCamera and SecurityCamera.cameras then
					local single = { civ }
					for _, cam in ipairs(SecurityCamera.cameras) do
						local cbase = alive(cam) and cam:base()
						if cbase and not cbase._destroyed and self._kpr_titan_cams[cam:key()] then
							local cam_pos = cbase._pos or cam:position()
							if mvec3_dis(cam_pos, cpos) <= 1200 or _camera_threatens_tied_civs(cam, cbase, single) then
								near_titan = true
								break
							end
						end
					end
				end
				local dist = mvec3_dis(ppos, cpos)
				if (near_titan and not best_titan) or (near_titan == best_titan and dist > best_dist) then
					best_civ = civ
					best_titan = near_titan
					best_dist = dist
				end
			end
		end
	end

	if not alive(best_civ) then
		if managers.hud then
			managers.hud:show_hint({ text = "Nenhum refem amarrado disponivel para escoltar." })
		end
		return
	end

	-- Pick closest free bot to the target civilian
	local target_pos = best_civ:position()
	local best_bot
	local best_bot_dis = math.huge
	for _, bot in ipairs(free_bots) do
		local d = mvec3_dis(bot:position(), target_pos)
		if d < best_bot_dis then
			best_bot_dis = d
			best_bot = bot
		end
	end

	if not alive(best_bot) then
		return
	end

	-- Awaken bot if in stealth
	best_bot:base().kpr_awaken = 2
	local mov = best_bot:movement()
	if mov and (not mov.cool or mov:cool()) then
		if mov._switch_to_not_cool then
			mov:_switch_to_not_cool(true)
		elseif mov.set_cool then
			mov:set_cool(false)
		end
	end
	if best_bot:base().kpr_is_keeper then
		self:send_state(best_bot, self:get_lua_networking_text(peer_id, best_bot, 1), false)
	end

	local tracker = managers.navigation and managers.navigation:create_nav_tracker(target_pos, true)
	local nav_pos = tracker and tracker:field_position() or target_pos
	if tracker then
		managers.navigation:destroy_nav_tracker(tracker)
	end
	local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)

	local escort_data = {
		bot_unit = best_bot,
		civ_unit = best_civ,
		player_unit = player_unit,
		wait_tries = 0
	}

	if managers.hud then
		managers.hud:show_hint({ text = "Bot enviado para escoltar refem ate voce." })
	end

	if best_bot_dis <= 200 then
		self:on_escort_reached_hostage(escort_data)
		return
	end

	best_bot:brain():set_objective({
		kpr_escort_hostage = true,
		kpr_escort_civ = best_civ,
		type = 'defend_area',
		attitude = 'avoid',
		stance = 'hos',
		haste = 'run',
		pose = 'stand',
		interrupt_health = 0.4,
		interrupt_dis = 0,
		duration = 0.2,
		nav_seg = nav_seg,
		pos = nav_pos,
		complete_clbk = callback(self, self, 'on_escort_reached_hostage', escort_data),
		fail_clbk = function()
			if alive(best_bot) and alive(player_unit) and best_bot:brain() then
				best_bot:brain():set_objective({
					type = 'follow',
					scan = true,
					follow_unit = player_unit,
				})
			end
		end
	})
end

function Keepers:on_escort_reached_hostage(data)
	local bot = data and data.bot_unit
	local civ = data and data.civ_unit
	local player_unit = data and data.player_unit
	if not alive(bot) or not bot:brain() then
		return
	end
	if not alive(civ) or not civ:brain() or not (civ:brain().is_tied and civ:brain():is_tied()) then
		if alive(player_unit) then
			bot:brain():set_objective({ type = 'follow', scan = true, follow_unit = player_unit })
		end
		return
	end

	local moved = civ:brain():on_hostage_move_interaction(bot, 'move')
	if not moved then
		if alive(player_unit) then
			bot:brain():set_objective({ type = 'follow', scan = true, follow_unit = player_unit })
		end
		return
	end

	if not alive(player_unit) then
		return
	end

	local ppos = player_unit:position()
	local tracker = managers.navigation and managers.navigation:create_nav_tracker(ppos, true)
	local nav_pos = tracker and tracker:field_position() or ppos
	if tracker then
		managers.navigation:destroy_nav_tracker(tracker)
	end
	local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)

	bot:brain():set_objective({
		kpr_escort_hostage = true,
		kpr_escort_civ = civ,
		type = 'defend_area',
		attitude = 'avoid',
		stance = 'hos',
		haste = 'run',
		pose = 'stand',
		interrupt_health = 0.4,
		interrupt_dis = 0,
		duration = 0.2,
		nav_seg = nav_seg,
		pos = nav_pos,
		complete_clbk = callback(self, self, 'on_escort_reached_player', data),
		fail_clbk = function()
			if alive(civ) and civ:brain() and civ:anim_data() and civ:anim_data().stand then
				civ:brain():on_hostage_move_interaction(bot, 'stay')
			end
			if alive(bot) and alive(player_unit) and bot:brain() then
				bot:brain():set_objective({ type = 'follow', scan = true, follow_unit = player_unit })
			end
		end
	})
end

function Keepers:on_escort_reached_player(data)
	local bot = data and data.bot_unit
	local civ = data and data.civ_unit
	local player_unit = data and data.player_unit
	if not alive(bot) or not bot:brain() then
		return
	end

	if alive(civ) and civ:brain() and civ:brain().is_tied and civ:brain():is_tied() then
		local ppos = alive(player_unit) and player_unit:position() or bot:position()
		local dis = mvec3_dis(civ:position(), ppos)
		if dis > 450 and (data.wait_tries or 0) < 3 then
			data.wait_tries = (data.wait_tries or 0) + 1
			local tracker = managers.navigation and managers.navigation:create_nav_tracker(ppos, true)
			local nav_pos = tracker and tracker:field_position() or ppos
			if tracker then
				managers.navigation:destroy_nav_tracker(tracker)
			end
			local nav_seg = managers.navigation and managers.navigation:get_nav_seg_from_pos(nav_pos, true)
			bot:brain():set_objective({
				kpr_escort_hostage = true,
				kpr_escort_civ = civ,
				type = 'defend_area',
				attitude = 'avoid',
				stance = 'hos',
				pose = 'stand',
				pos = nav_pos,
				nav_seg = nav_seg,
				duration = 1.5,
				complete_clbk = callback(self, self, 'on_escort_reached_player', data),
			})
			return
		end

		if civ:anim_data() and civ:anim_data().stand then
			civ:brain():on_hostage_move_interaction(bot, 'stay')
		end
	end

	if alive(player_unit) then
		bot:brain():set_objective({
			type = 'follow',
			scan = true,
			follow_unit = player_unit,
		})
	end
end

function Keepers:open_hostage_control_modal()
	if KeepersHostageModal and KeepersHostageModal:is_open() then
		KeepersHostageModal:close()
		return
	end
	if managers.system_menu and managers.system_menu:is_active() then
		return
	end

	local is_pt = SystemInfo and SystemInfo:language():key() == Idstring('portuguese'):key()
	local enabled = self.settings.hostage_control_mode == true
	local style = self.settings.hostage_control_style or 1
	local free_civs, tied_civs = self:_get_hostage_counts()
	local ties_left = self:_get_cable_ties_left()

	local function select_mode(new_enabled, new_style)
		self.settings.hostage_control_mode = new_enabled
		if new_style then
			self.settings.hostage_control_style = new_style
		end
		self:save_settings()
		self:on_hostage_control_toggled(new_enabled)
	end

	if KeepersHostageModal and managers.gui_data and managers.mouse_pointer then
		local state_text, state_color
		if not enabled then
			state_text = is_pt and 'Estado: DESATIVADO' or 'State: OFF'
			state_color = Color(0.95, 0.9, 0.55, 0.55)
		elseif style == 2 then
			state_text = is_pt and 'Estado: ATIVADO: Agressivo' or 'State: ON: Aggressive'
			state_color = Color(1, 1, 0.72, 0.35)
		else
			state_text = is_pt and 'Estado: ATIVADO: Stealth Seguro' or 'State: ON: Safe Stealth'
			state_color = Color(1, 0.45, 1, 0.55)
		end

		local stats_text = is_pt
			and string.format('Civis soltos: %d   |   Civis amarrados: %d   |   Abracadeiras restantes: %d', free_civs, tied_civs, ties_left)
			or string.format('Free civilians: %d   |   Tied civilians: %d   |   Cable ties left: %d', free_civs, tied_civs, ties_left)

		local cards = {
			{
				hotkey = '1',
				title = is_pt and 'Stealth Seguro' or 'Safe Stealth',
				line1 = (enabled and style == 1) and (is_pt and 'MODO ATUAL' or 'ACTIVE MODE') or (is_pt and 'Modo Stealth' or 'Stealth Mode'),
				desc = is_pt
					and 'Rende/amarra civis e so atira com silenciador em cameras que ameacem refens.'
					or 'Intimidates/ties civilians and only shoots cameras threatening tied hostages.',
				active = (enabled and style == 1),
				on_click = function() select_mode(true, 1) end
			},
			{
				hotkey = '2',
				title = is_pt and 'Agressivo / Controle Total' or 'Aggressive / Total Control',
				line1 = (enabled and style == 2) and (is_pt and 'MODO ATUAL' or 'ACTIVE MODE') or (is_pt and 'Controle Total' or 'Total Control'),
				desc = is_pt
					and 'Libera tiro com silenciador em cameras e guardas proximos.'
					or 'Bots with silencers freely shoot cameras and nearby guards.',
				active = (enabled and style == 2),
				on_click = function() select_mode(true, 2) end
			}
		}

		if tied_civs > 0 then
			table.insert(cards, {
				hotkey = '3',
				title = is_pt and 'Escoltar Refem para Mim' or 'Escort Hostage to Me',
				line1 = is_pt and (tied_civs .. ' refem(ns) amarrado(s)') or (tied_civs .. ' tied hostage(s)'),
				desc = is_pt
					and 'Envia um bot livre para trazer o refem mais exposto ate a sua posicao.'
					or 'Sends a free bot to bring the most exposed hostage to your position.',
				accent = 'warn',
				on_click = function() Keepers:escort_exposed_hostage_to_player() end
			})
		end

		local actions = {}
		if enabled then
			table.insert(actions, {
				hotkey = '4',
				text = is_pt and '[4] Desligar Controle de Refens' or '[4] Turn Off Hostage Control',
				style = 'danger',
				callback = function() select_mode(false, nil) end
			})
		end
		table.insert(actions, {
			hotkey = 'esc',
			text = is_pt and '[ESC] Cancelar' or '[ESC] Cancel',
			style = 'default',
			callback = function() end
		})

		KeepersHostageModal:show({
			title = is_pt and 'CONTROLE DE REFENS' or 'HOSTAGE CONTROL',
			state_text = state_text,
			state_color = state_color,
			stats_text = stats_text,
			cards = cards,
			actions = actions
		})
		return
	end

	if not QuickMenu then
		self.settings.hostage_control_mode = not self.settings.hostage_control_mode
		self:save_settings()
		self:on_hostage_control_toggled(self.settings.hostage_control_mode)
		return
	end

	local title, msg
	local options = {}

	if is_pt then
		local status_txt = not enabled and 'DESATIVADO' or (style == 2 and 'ATIVADO: Agressivo' or 'ATIVADO: Stealth Seguro')
		title = 'Controle de Refens'
		msg = 'Estado atual: ' .. status_txt .. '\n'
			.. string.format('Civis soltos: %d | Civis amarrados: %d | Abracadeiras: %d\n\n', free_civs, tied_civs, ties_left)
			.. '1. Stealth Seguro: rende/amarra civis e so atira com silenciador em cameras que ameacem refens amarrados.\n'
			.. '2. Agressivo / Controle Total: libera tiro com silenciador em cameras e guardas.'

		local lbl_safe = (enabled and style == 1) and '[ATUAL] Stealth Seguro' or 'Stealth Seguro'
		local lbl_aggr = (enabled and style == 2) and '[ATUAL] Agressivo / Controle Total' or 'Agressivo / Controle Total'

		table.insert(options, { text = lbl_safe, callback = function() select_mode(true, 1) end })
		table.insert(options, { text = lbl_aggr, callback = function() select_mode(true, 2) end })
		if tied_civs > 0 then
			table.insert(options, { text = 'Escoltar Refem para Mim', callback = function() Keepers:escort_exposed_hostage_to_player() end })
		end
		if enabled then
			table.insert(options, { text = 'Desligar Controle de Refens', callback = function() select_mode(false, nil) end })
		end
		table.insert(options, { text = 'Cancelar', is_cancel_button = true })
	else
		local status_txt = not enabled and 'OFF' or (style == 2 and 'ON: Aggressive' or 'ON: Safe Stealth')
		title = 'Hostage Control'
		msg = 'Current state: ' .. status_txt .. '\n'
			.. string.format('Free civs: %d | Tied civs: %d | Cable ties: %d\n\n', free_civs, tied_civs, ties_left)
			.. '1. Safe Stealth: intimidates/ties civilians and only shoots cameras threatening tied hostages (silencer required).\n'
			.. '2. Aggressive / Total Control: bots with silencers freely shoot cameras and guards.'

		local lbl_safe = (enabled and style == 1) and '[ACTIVE] Safe Stealth' or 'Safe Stealth'
		local lbl_aggr = (enabled and style == 2) and '[ACTIVE] Aggressive / Total Control' or 'Aggressive / Total Control'

		table.insert(options, { text = lbl_safe, callback = function() select_mode(true, 1) end })
		table.insert(options, { text = lbl_aggr, callback = function() select_mode(true, 2) end })
		if tied_civs > 0 then
			table.insert(options, { text = 'Escort Hostage to Me', callback = function() Keepers:escort_exposed_hostage_to_player() end })
		end
		if enabled then
			table.insert(options, { text = 'Turn Off Hostage Control', callback = function() select_mode(false, nil) end })
		end
		table.insert(options, { text = 'Cancel', is_cancel_button = true })
	end

	QuickMenu:new(title, msg, options, true)
end

	function MenuCallbackHandler:KeybindHostageControl(item)
		if Keepers.enabled then
			Keepers:open_hostage_control_modal()
		end
	end

	function MenuCallbackHandler:KeybindHostageControlStyle(item)
		if Keepers.enabled then
			Keepers.settings.hostage_control_style = (Keepers.settings.hostage_control_style or 1) == 1 and 2 or 1
			Keepers:save_settings()
			if managers.hud and Utils and Utils:IsInHeist() then
				local is_pt = SystemInfo and SystemInfo:language():key() == Idstring('portuguese'):key()
				local is_aggr = Keepers.settings.hostage_control_style == 2
				local text
				if is_pt then
					text = is_aggr and 'Estilo Controle de Refens: Agressivo (Cameras + Guardas)' or 'Estilo Controle de Refens: Stealth Seguro'
				else
					text = is_aggr and 'Hostage Control Style: Aggressive (Cameras + Guards)' or 'Hostage Control Style: Safe Stealth'
				end
				managers.hud:show_hint({ text = text })
			end
		end
	end

	function MenuCallbackHandler:KeybindHCDebugToggle(item)
		if Keepers.HCDebug then
			Keepers.HCDebug:toggle()
		end
	end

	function MenuCallbackHandler.KeepersChangedFocus(node, focus)
		if focus then
			local menu = MenuHelper:GetMenu('kpr_options_menu')
			local menu_item = menu and menu:item('teamais_can_interact')
			if menu_item then
				if Network:is_server() and game_state_machine:verify_game_state(GameStateFilters.any_ingame_playing) then
					menu_item:set_enabled(false)
				end
				_update_faster_weaker_item(menu_item:value() == 'on')
			end
		end
	end

	Keepers:load_settings()
	MenuHelper:LoadFromJsonFile(Keepers.path .. 'menu/options.txt', Keepers, Keepers.settings)
end)

function Keepers:change_state(new_state)
	if not (managers.network and managers.network:session() and Utils:IsInHeist()) then
		return
	end

	local peer_id = managers.network:session():local_peer():id()
	local refs = {}
	local kpr_mode = new_state and self.settings.keybind_mode or 1

	for _, unit in pairs(self:get_minions_by_peer(peer_id)) do
		refs[unit] = self:get_lua_networking_text(peer_id, unit, kpr_mode)
	end

	for _, unit in pairs(new_state and self:get_teamAIs_owned_by_peer(peer_id) or self:get_stopped_AI_criminals(peer_id)) do
		refs[unit] = self:get_lua_networking_text(peer_id, unit, kpr_mode)
	end

	for unit, unit_text_ref in pairs(refs) do
		if not unit:base().kpr_is_keeper == new_state then
			self:send_state(unit, unit_text_ref, new_state)
		end
	end
end

function Keepers:is_upgrade_forbidden_to_criminal_AI(requires_upgrade)
	local typ = type(requires_upgrade)
	if typ == 'table' then
		local key = tostring(requires_upgrade.category) .. '_' .. tostring(requires_upgrade.upgrade)
		return not table.contains(tweak_data.skilltree.default_upgrades, key)
	elseif typ == 'string' then
		return not table.contains(tweak_data.skilltree.default_upgrades, requires_upgrade)
	end
end

function Keepers:get_covered_interactable_units(refresh)
	if not self.covered_interactable_units or refresh then
		self.covered_interactable_units = {}

		for _, scripts in pairs(managers.mission._scripts) do
			if scripts._element_groups and scripts._element_groups.ElementUnitSequenceTrigger then
				for _, trigger in ipairs(scripts._element_groups.ElementUnitSequenceTrigger) do
					if trigger._values.enabled then
						for _, exec in ipairs(trigger._values.on_executed) do
							local elm = managers.mission:get_element_by_id(exec.id)
							if elm and elm._values.enabled and elm._values.trigger_list then
								for _, item in ipairs(elm._values.trigger_list) do
									if item.notify_unit_sequence == 'enable_interaction' then
										local int_unit = managers.worlddefinition:get_unit(item.notify_unit_id)
										local cd = alive(int_unit) and int_unit:carry_data()
										if cd then
											self.covered_interactable_units[int_unit:key()] = int_unit
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	return self.covered_interactable_units
end

function Keepers:is_interactable_unit_assigned(interactive_unit, instigator)
	if not alive(interactive_unit) then
		return false
	end

	local instigator_key = alive(instigator) and instigator:key()
	local interactive_unit_key = interactive_unit:key()
	local ai_criminals = managers.groupai and managers.groupai:state() and managers.groupai:state()._ai_criminals
	if not ai_criminals then
		return false
	end

	for ukey, record in pairs(ai_criminals) do
		local unit = record and record.unit
		if alive(unit) and unit:key() ~= instigator_key then
			local brain = unit.brain and unit:brain()
			local objective = brain and type(brain.objective) == 'function' and brain:objective()
			while objective do
				if alive(objective.interactive_unit) and objective.interactive_unit:key() == interactive_unit_key then
					return true
				end
				objective = objective.followup_objective
			end
		end
	end

	return false
end

function Keepers:is_unit_interactable(unit, instigator)
	if not alive(unit) then
		return false
	end

	local forbidden_interactions = {
		ammo_bag = true,
		c4_bag = true,
		c4_bag_dynamic = true,
		corpse_dispose = true,
		drill_upgrade = true,
		first_aid_kit = true,
		hold_take_parachute = true,
		hostage_move = true,
		hostage_stay = true,
		hostage_trade = true,
		open_from_inside = true,
		player_zipline = true,
	}
	if CrewAbilityPockets then
		forbidden_interactions[CrewAbilityPockets.interaction_name] = true
	end

	local slot = unit:slot()
	local gstate = managers.groupai and managers.groupai:state()
	local allow_civ_tie = slot == 21 and (self.settings.hostage_control_mode or (self.settings.hostage_control_loud_auto and gstate and not gstate:whisper_mode()))
	if (slot == 1 or slot == 14) and self.settings.teamais_can_interact 
		or slot == 3 or slot == 16 or slot == 17
		or allow_civ_tie
		or slot == 22 and not CopDamage.is_civilian(unit:base()._tweak_table)
	then
		local interaction = unit:interaction()
		local is_civ_tie = allow_civ_tie and interaction and interaction.tweak_data == 'intimidate'
		if slot == 21 and not is_civ_tie then
			return false
		end
		if not interaction
			or (interaction._special_equipment and not is_civ_tie)
			or forbidden_interactions[interaction.tweak_data]
			or interaction.tweak_data:match('^access_camera') and not managers.groupai:state():whisper_mode()
		then
			-- qued
		elseif interaction:active() and not interaction:disabled()
			or self.covered_interactable_units and self.covered_interactable_units[unit:key()]
		then
			local td = interaction._tweak_data
			local tie_ok = is_civ_tie and (self:get_bot_cable_ties_left(instigator) > 0)
			if not td
				or (td.special_equipment and not tie_ok)
				or (td.equipment_consume and not tie_ok)
				or td.special_equipment_block
				or td.required_deployable
				or td.deployable_consume
				or td.contour == 'deployable'
				or (interaction.tweak_data ~= 'hostage_convert' and self:is_upgrade_forbidden_to_criminal_AI(td.requires_upgrade))
			then
				-- qued
			elseif interaction.tweak_data == 'hostage_convert' then
				local gstate = managers.groupai and managers.groupai:state()
				local cur = gstate and gstate.get_amount_enemies_converted_to_criminals and gstate:get_amount_enemies_converted_to_criminals() or 0
				local mx = math.max(1, tonumber(managers.player and managers.player:upgrade_value('player', 'convert_enemies_max_minions', 0)) or 0)
				if cur < mx and not self:is_interactable_unit_assigned(unit, instigator) then
					return true
				end
			elseif not self:is_interactable_unit_assigned(unit, instigator) then
				return true
			end
		end
	end

	return false
end

function Keepers:get_horizontal_distance_from_graph(pos)
	local tracker = managers.navigation:create_nav_tracker(pos, false)
	local tracker_pos = tracker:field_position()
	managers.navigation:destroy_nav_tracker(tracker)
	mvec3_set_z(tracker_pos, mvec3_z(pos))
	return mvec3_dis(tracker_pos, pos)
end

function Keepers:get_yaw(interactive_unit, interact_pos)
	mvec3_set(tmp_vec, interact_pos)
	mvec3_set_z(tmp_vec, 0)
	mvec3_set(tmp_vec2, interactive_unit:interaction():interact_position())
	mvec3_set_z(tmp_vec2, 0)
	mvec3_dir(tmp_vec, tmp_vec, tmp_vec2)
	return Rotation(tmp_vec, math.UP):yaw()
end

function Keepers:find_interaction_position(interactive_unit, delta_yaw)
	local slot_mask = managers.slot:get_mask('AI_graph_obstacle_check')
	local i_pos = interactive_unit:interaction():interact_position()
	local i_pos_z = mvec3_z(i_pos)
	mvec3_set(tmp_vec, i_pos)

	if delta_yaw then
		local fwd = Rotation(((interactive_unit:rotation():yaw() + delta_yaw + 180) % 360) - 180, 0, 0):y()
		mvec3_mul(fwd, 80)
		mvec3_add(tmp_vec, fwd)
	end

	local z = mvec3_z(tmp_vec)
	mvec3_set_z(tmp_vec, z + 20)
	mvec3_set(tmp_vec2, tmp_vec)
	mvec3_set_z(tmp_vec2, z - 10000)
	local col_ray = World:raycast('ray', tmp_vec, tmp_vec2, 'slot_mask', slot_mask)
	if col_ray then
		mvec3_set(tmp_vec, col_ray.position)
	end

	local tracker = managers.navigation:create_nav_tracker(tmp_vec, false)
	local tracker_pos = tracker:field_position()
	local navseg = tracker:nav_segment()
	managers.navigation:destroy_nav_tracker(tracker)

	local tracker_z = mvec3_z(tracker_pos) - 25
	if i_pos_z - tracker_z < -10 then
		mvec3_set_z(tmp_vec, z - 100)
		local col_ray = World:raycast('ray', tmp_vec, tmp_vec2, 'slot_mask', slot_mask)
		if col_ray then
			mvec3_set(tmp_vec, col_ray.position)
		end
	end

	return mvec3_cpy(tmp_vec), i_pos_z - mvec3_z(tmp_vec), navseg
end

function Keepers:get_interactive_unit_dot(unit, camera_pos)
	local interact_axis = unit:interaction():interact_axis()
	if not interact_axis then
		return self.interaction_no_dot_value
	end

	mvec3_set(tmp_vec3, unit:interaction():interact_position())
	mvec3_sub(tmp_vec3, camera_pos)
	mvec3_norm(tmp_vec3)
	return mvec3_dot(tmp_vec3, interact_axis)
end

function Keepers.is_crappy_pos(pos) -- remember scarface painting
	local pos1 = mvec3_cpy(pos) + Vector3(0, 0, 50)

	local tracker = managers.navigation:create_nav_tracker(pos1, false)
	local pos2 = tracker:field_position() + Vector3(0, 0, 50)
	managers.navigation:destroy_nav_tracker(tracker)

	return World:raycast('ray', pos1, pos2, 'slot_mask', managers.interaction._slotmask_interaction_obstruction, 'report')
end

-- vanilla's _execute_coarce_search doesn't provide coarse_dis (Iter's old override added it)
local function _coarse_path_dis(path, from_pos)
	local all_segs = managers.navigation:get_all_nav_segments()
	local dis = 0
	local prev_pos = from_pos
	for _, step in ipairs(path) do
		local seg = all_segs[step[1]]
		local pos = step[2] or seg and seg.pos
		if pos then
			dis = dis + mvec3_dis(prev_pos, pos)
			prev_pos = pos
		end
	end
	return dis
end

function Keepers:calc_distance_to_interaction_possibilities(possibilities, bot_unit)
	if not possibilities[1] or not alive(bot_unit) then
		return
	end

	local multiseg = false
	local navseg = possibilities[1].navseg
	for i = #possibilities, 1, -1 do
		if possibilities[i].navseg ~= navseg then
			multiseg = true
			break
		end
	end

	if multiseg then
		local start_i_seg = bot_unit:movement():nav_tracker():nav_segment()
		local access_pos = bot_unit:brain()._SO_access

		for i = #possibilities, 1, -1 do
			local possibility = possibilities[i]
			if start_i_seg == possibility.navseg then
				possibility.dis = 0
			else
				-- vanilla's search consumes its search data, so each search gets its own
				local search_data = {
					bypass_congestion = true,
					start_i_seg = start_i_seg,
					end_i_seg = possibility.navseg,
					to_pos = possibility.ground_pos,
					seg_searched = {},
					discovered_seg = {[start_i_seg] = true},
					seg_to_search = {{i_seg = start_i_seg}},
					access_pos = access_pos,
					access_neg = 0
				}

				local path = managers.navigation:_execute_coarce_search(search_data)
				if path then
					possibility.dis = path.coarse_dis or _coarse_path_dis(path, bot_unit:position())
				else
					table.remove(possibilities, i)
				end
			end
		end
	end
end

local guessed_head_pos = Vector3()
function Keepers:get_interaction_position_around(interactive_unit, bot_unit)
	local possibilities = {}
	local yaw = interactive_unit:rotation():yaw()

	local interaction = interactive_unit:interaction()
	local i_pos = interaction:interact_position()
	local i_pos_z = mvec3_z(i_pos)
	for delta_yaw = 0, 270, 90 do
		local possibility = {
			delta_yaw = delta_yaw,
			dis = 10000000000
		}

		possibility.ground_pos, possibility.height, possibility.navseg = self:find_interaction_position(interactive_unit, possibility.delta_yaw)
		if math.within(possibility.height, -20, 300) then
			mvec3_set(guessed_head_pos, possibility.ground_pos)
			local pgz = mvec3_z(guessed_head_pos)
			local h = math.clamp(i_pos_z - pgz + 50, 115, 180)
			mvec3_set_z(guessed_head_pos, pgz + h)

			possibility.dot = self:get_interactive_unit_dot(interactive_unit, guessed_head_pos)
			if possibility.dot < -0.01 then
				local blocker_ray = managers.interaction:kpr_get_destructible_obstacle(interactive_unit, guessed_head_pos)
				possibility.ray, possibility.col_dis = managers.interaction:kpr_fat_raycheck_ok(interactive_unit, guessed_head_pos, nil, blocker_ray and blocker_ray.unit)

				mvec3_set(tmp_vec, i_pos)
				local dir = Rotation(((yaw + delta_yaw + 180) % 360) - 180, 0, 0):y()
				mvec3_mul(dir, 100)
				mvec3_add(tmp_vec, dir)
				possibility.gap = self:get_horizontal_distance_from_graph(tmp_vec)

				if possibility.gap == 0 or not self.is_crappy_pos(possibility.ground_pos) then
					if possibility.ray > 0
					or possibility.dot < self.interaction_no_dot_value
					or possibility.col_dis / mvec3_dis(guessed_head_pos, i_pos) > 0.8 -- TODO: redo
					then
						possibility.blocker_ray = blocker_ray
						table.insert(possibilities, possibility)
					end
				end
			end
		end
	end

	self:calc_distance_to_interaction_possibilities(possibilities, bot_unit)

	table.sort(possibilities, function (a, b)
		if a.ray ~= b.ray then return a.ray > b.ray end
		if a.dis ~= b.dis then return a.dis < b.dis end
		if a.dot ~= b.dot then return a.dot < b.dot end
		if a.gap ~= b.gap then return a.gap < b.gap end
		if math.abs(a.height - b.height) > 5 then
			return a.height > b.height
		end
		if a.col_dis ~= b.col_dis then return a.col_dis > b.col_dis end
		return a.delta_yaw < b.delta_yaw
	end)

	local best = possibilities[1]
	if not best then
		return false, nil
	end

	return best.ground_pos, best.blocker_ray
end

function Keepers:get_interaction_animation(interaction, height, action_duration)
	local interaction_name = interaction.tweak_data
	local computer_interactions = {
		big_computer_hackable = 35,
		big_computer_server = 35,
		hold_search_computer = 35,
		hack_suburbia_outline = false,
		security_station_keyboard = false,
	}

	if interaction_name == 'hold_signal_driver' then
		return 'e_so_low_kicks', nil, nil, -130

	elseif interaction_name:match('^access_camera') then
		return 'interact_enter', 'interact_exit'

	elseif height > 130 then
		if action_duration <= 3 then
			return 'e_so_tube_interact'
		else
			return 'interact_enter', 'interact_exit'
		end

	elseif height > 60 then
		if interaction_name == 'drill_jammed' then
			return 'e_so_low_lockpick_enter', 'e_so_low_lockpick_exit', true, 10
		elseif interaction._tweak_data.is_lockpicking then
			return 'e_so_low_lockpick_enter', 'e_so_low_lockpick_exit', true
		elseif computer_interactions[interaction_name] ~= nil then
			return 'e_so_keyboard_type_loop', nil, nil, computer_interactions[interaction_name]
		elseif action_duration <= 3 then
			return 'e_so_interact_mid'
		else
			return 'interact_enter', 'interact_exit'
		end

	elseif height < 5 then
		if action_duration <= 1 then
			return 'e_so_plant_c4_floor'
		end
	end

	return 'untie'
end

function Keepers:get_interaction_icon(interaction, icon)
	if interaction._tweak_data.is_lockpicking then
		return 'wp_key'
	end

	if interaction.tweak_data == 'corpse_alarm_pager' then
		return 'wp_talk'
	end

	if interaction.tweak_data:match('^access_camera') then
		return 'kpr_camera'
	end

	local td_icon = interaction._tweak_data.icon
	if td_icon and td_icon ~= 'develop' then
		return td_icon
	end

	return icon or 'pd2_generic_interact'
end

local function _get_revive_objective(bot_unit, target_unit_id)
	local gstate = managers.groupai:state()
	for so_id, so in pairs(gstate._special_objectives) do
		if so.unit_id == target_unit_id then
			local objective = gstate.clone_objective(so.data.objective)
			bot_unit:brain():set_objective(objective)
			if so.data.admin_clbk then
				so.data.admin_clbk(bot_unit)
			end
			managers.groupai:state():remove_special_objective(so_id)
			return objective
		end
	end
end

function Keepers:get_special_objective_from_waypoint(bot_unit, peer_id, secondary)
	if not CustomWaypoints or not managers.hud then
		return
	end

	local peer = managers.network:session():peer(peer_id)
	if not peer or not alive(peer:unit()) then
		return
	end

	local wp_position, wp_unit = managers.hud:gcw_get_custom_waypoint_by_peer(peer_id)

	return self:get_special_objective(bot_unit, secondary, wp_position, wp_unit)
end

local ids_gen_drill_small_upright = Idstring('units/pd2_dlc_pal/equipment/gen_interactable_drill_small_upright/gen_interactable_drill_small_upright')
local ids_gen_saw_no_jam = Idstring('units/pd2_dlc_glace/equipment/gen_interactable_saw_no_jam/gen_interactable_saw_no_jam')

function Keepers:get_special_objective(bot_unit, secondary, wp_position, retrieve_unit, interactive_unit)
	local bot_brain = alive(bot_unit) and bot_unit:brain()
	if bot_brain and bot_brain._logic_data and bot_brain._logic_data.is_converted then
		return
	end

	local wp_on_ground, unit_id, icon, obj_wp_id

	if interactive_unit then
		if not alive(interactive_unit) or not self:is_unit_interactable(interactive_unit, bot_unit) then
			return
		end

	elseif alive(retrieve_unit) then
		local new_objective = self:make_hunt_stolen_bag_objective(bot_unit, retrieve_unit, secondary)
		if new_objective then
			bot_unit:movement():throw_bag()
		end
		return new_objective

	elseif wp_position then
		obj_wp_id = CustomWaypoints:GetAssociatedObjectiveWaypoint(wp_position)
		if type(obj_wp_id) == 'number' then
			local wp_element = managers.mission:get_element_by_id(obj_wp_id)
			if not wp_element then
				return
			end
			unit_id = self.wp_to_unit_id[wp_element._values.instance_name or obj_wp_id]
			icon = wp_element._values.icon

		elseif type(obj_wp_id) == 'string' then
			local objective
			unit_id = obj_wp_id:match('^ReviveInteractionExt(.*)$')
			if unit_id then
				objective = _get_revive_objective(bot_unit, tonumber(unit_id))
			end
			return objective

		else
			local tracker = managers.navigation:create_nav_tracker(wp_position, true)
			wp_on_ground = math.within(mvec3_z(wp_position) + 22.5 - tracker:field_z(), -10, 20)
			managers.navigation:destroy_nav_tracker(tracker)
		end

		if unit_id then
			interactive_unit = managers.worlddefinition:get_unit(unit_id)
		end

	else
		return
	end

	if not self:is_unit_interactable(interactive_unit, bot_unit) then
		local best_unit
		local best_dis = 100000
		local carrying_bag = bot_unit and bot_unit:movement():carrying_bag()
		for _, int_unit in ipairs(managers.interaction._interactive_units) do
			if self:is_unit_interactable(int_unit) then
				local interaction = int_unit:interaction()
				local ipos = interaction:interact_position()
				local dis = mvec3_dis(wp_position, ipos)
				if wp_on_ground and dis > 75 then
					-- qued
				elseif dis < best_dis and dis < interaction:interact_distance() then
					if interaction._tweak_data
					and interaction._tweak_data.blocked_hint == 'carry_block'
					and (carrying_bag or dis >= 50 and int_unit:slot() == 14)
					then
						-- qued
					elseif not self:is_interactable_unit_assigned(int_unit, bot_unit) then
						best_unit = int_unit
						best_dis = dis
					end
				end
			end
		end

		if not best_unit then
			return
		end

		if secondary and Monkeepers and not carrying_bag then
			local cd = best_unit.carry_data and best_unit:carry_data()
			if cd then
				cd:mkp_register_putbackintoplace_SO()
				local obj = cd:mkp_assign_SO(bot_unit)
				if obj then
					return obj
				end
			end
		end

		unit_id = best_unit and best_unit:unit_data() and best_unit:unit_data().unit_id
		interactive_unit = best_unit

		if not self:is_unit_interactable(interactive_unit) then
			return
		end
	end

	local interaction = interactive_unit:interaction()
	if interaction.tweak_data == 'revive' then
		return _get_revive_objective(bot_unit, interactive_unit:id())
	end

	local action_duration = interaction._tweak_data.timer and interaction._tweak_data.timer * self.settings.interaction_timer_multiplier or 0.5
	local so_values, exit_animation, hidden_weapon

	local so_id = self.unitid_to_SO[unit_id]
	if so_id then
		local so = managers.mission:get_element_by_id(so_id)
		if not so then
			return
		end
		so_values = so._values

		local inappropriate_anim = {
			e_so_balloon = true,
		}
		if inappropriate_anim[so_values.so_action] then
			local height = so_values.position and (mvec3_z(interaction:interact_position()) - mvec3_z(so_values.position)) or 75
			so_values.so_action, exit_animation, hidden_weapon, repos = self:get_interaction_animation(interaction, height, action_duration)
			icon = self:get_interaction_icon(interaction, icon)
		end
	end

	local destructible_blocker_ray
	if not so_values or not so_values.position then
		so_values = {}
		icon = self:get_interaction_icon(interaction, icon)

		local pos, repos
		local ub = interactive_unit:base()
		if ub and ub._sabotage_align_obj_name and (math.within(interactive_unit:rotation():pitch(), -10, 10) and interactive_unit:name() ~= ids_gen_drill_small_upright or interactive_unit:name() == ids_gen_saw_no_jam) then
			local align_obj = interactive_unit:get_object(Idstring(ub._sabotage_align_obj_name))
			pos = mvec3_cpy(align_obj:position())
			mvec3_set_z(pos, mvec3_z(interaction:interact_position())) -- align_obj may be seriously underground crap, cf WH's hack devices
			mvec3_set(tmp_vec, pos)
			mvec3_set_z(tmp_vec, mvec3_z(pos) - 300)
			local col_ray = World:raycast('ray', pos, tmp_vec, 'slot_mask', managers.slot:get_mask('AI_graph_obstacle_check'))
			if col_ray then
				pos = col_ray.position
			else
				mvec3_set_z(pos, mvec3_z(pos) - 25)
			end
		else
			pos, destructible_blocker_ray = self:get_interaction_position_around(interactive_unit, bot_unit)
			if not pos then
				if interaction.tweak_data:sub(-10, -1) == 'carry_drop' then
					pos = interaction:interact_position()
				elseif interaction.tweak_data == 'intimidate' then
					local tracker = managers.navigation and managers.navigation:create_nav_tracker(interaction:interact_position(), true)
					pos = tracker and tracker:field_position() or interaction:interact_position()
					if tracker then
						managers.navigation:destroy_nav_tracker(tracker)
					end
				else
					return
				end
			end
		end

		local height = mvec3_z(interaction:interact_position()) - mvec3_z(pos)
		so_values.so_action, exit_animation, hidden_weapon, repos = self:get_interaction_animation(interaction, height, action_duration)
		so_values.rotation = self:get_yaw(interactive_unit, pos)

		if repos then
			mvec3_set(tmp_vec, interaction:interact_position())
			mvec3_set_z(tmp_vec, mvec3_z(pos))
			mvec3_dir(tmp_vec, pos, tmp_vec)
			mvec3_mul(tmp_vec, repos)
			mvec3_add(pos, tmp_vec)
		end
		so_values.position = pos
	end

	local pos_ok, closest_navseg = self:is_position_ok(so_values.position)
	if not pos_ok then
		return
	end

	local new_objective = {
		bot_unit = bot_unit,
		interactive_unit = interactive_unit,
		interaction_name = interaction.tweak_data,
		duration = action_duration,
		exit_animation = exit_animation,
		hidden_weapon = hidden_weapon,

		kpr_important_location = not not (obj_wp_id or (CustomWaypoints and CustomWaypoints:GetAssociatedObjectiveWaypoint(so_values.position, 200))),
		kpr_icon = icon,
		destroy_clbk_key = false,
		type = 'act',
		pose = 'stand',
		interrupt_health = 0.4,
		interrupt_dis = 0,
		nav_seg = closest_navseg,
		pos = so_values.position,
		rot = so_values.rotation and Rotation(so_values.rotation, 0, 0),
		action = {
			kpr_so_expiration = true,
			variant = so_values.so_action,
			align_sync = true,
			body_part = 1,
			type = 'act',
			blocks = {
				act = -1,
				action = -1,
				aim = -1,
				heavy_hurt = -1,
				hurt = -1,
				light_hurt = -1,
				shoot = -1,
				turn = -1,
				walk = -1
			}
		},
		action_duration = action_duration
	}

	local old_objective = bot_brain and bot_brain:objective()
	if old_objective then
		if old_objective.kpr_pos then
			new_objective.followup_objective = self:make_restore_keeper_state_objective(bot_unit, old_objective.kpr_mode, old_objective.kpr_pos)
		else
			new_objective.followup_objective = old_objective
		end
	end

	new_objective.action_start_clbk = callback(self, self, 'on_action_started_SO', new_objective)
	new_objective.complete_clbk = callback(self, self, 'on_completed_SO', new_objective)
	new_objective.fail_clbk = callback(self, self, 'on_failed_SO', new_objective)

	if destructible_blocker_ray then
		return self:coat_objective_with_melee(new_objective, destructible_blocker_ray)
	else
		return new_objective
	end
end

function Keepers:coat_objective_with_melee(followup_objective, col_ray)
	local melee_objective = {
		followup_objective = followup_objective,

		kpr_icon = followup_objective.kpr_icon,
		destroy_clbk_key = false,
		type = 'act',
		pose = 'stand',
		interrupt_health = 0.4,
		interrupt_dis = 0,
		nav_seg = followup_objective.nav_seg,
		pos = followup_objective.pos,
		rot = followup_objective.rot,
		action_duration = 0.5,
		action = {
			kpr_so_expiration = true,
			variant = 'e_so_weapon_butt',
			align_sync = true,
			body_part = 1,
			type = 'act',
			blocks = {
				act = -1,
				action = -1,
				aim = -1,
				heavy_hurt = -1,
				hurt = -1,
				light_hurt = -1,
				shoot = -1,
				turn = -1,
				walk = -1
			}
		},

		kpr_colray_body = col_ray.body,

		complete_clbk = function(actor)
			followup_objective.bot_unit = actor
			if col_ray.body:enabled() then
				local damage = 1000
				col_ray.body:extension().damage:damage_melee(actor, col_ray.normal, col_ray.position, col_ray.ray, damage)
				managers.network:session():send_to_peers_synched('sync_body_damage_melee', col_ray.body, actor, col_ray.normal, col_ray.position, col_ray.ray, damage)
			end
		end
	}

	return melee_objective
end

function Keepers:on_action_started_SO(objective)
	local bot_name = alive(objective.bot_unit) and managers.criminals:character_name_by_unit(objective.bot_unit)
	if not bot_name then
		return
	end

	local interaction = alive(objective.interactive_unit) and objective.interactive_unit:interaction()
	local ipos = interaction and interaction:interact_position()
	local valid_tweak = interaction and (not objective.interaction_name or interaction.tweak_data == objective.interaction_name)
	local civ_brain = objective.interaction_name == 'intimidate' and alive(objective.interactive_unit) and objective.interactive_unit:brain()
	local already_tied = civ_brain and civ_brain.is_tied and civ_brain:is_tied()
	local in_range = not ipos or mvec3_dis(objective.bot_unit:position(), ipos) <= 250
	if interaction and valid_tweak and not already_tied and in_range and interaction:active() and not interaction:disabled() then
		-- qued
	else
		objective.bot_unit:brain():set_objective(objective.followup_objective)
		return
	end

	local status, timer = interaction:interact_start(objective.bot_unit)
	if status == false and not timer then
		objective.bot_unit:brain():set_objective(objective.followup_objective)
		return
	end

	if objective.interaction_name == 'corpse_alarm_pager' and alive(objective.interactive_unit) then
		if managers.gameinfo and managers.gameinfo.event then
			managers.gameinfo:event('pager', 'set_answered', tostring(objective.interactive_unit:key()))
		end
	end

	local str = 'kpr;' .. bot_name .. ';' .. objective.interaction_name .. (objective.hidden_weapon and ';hw' or '')
	if managers.hud then
		managers.hud:kpr_teammate_progress(str, true, objective.duration, false)
	end

	local session = managers.network:session()
	for peer_id, peer in pairs(session:peers()) do
		if peer_id ~= 1 and self.clients[peer_id] then
			session:send_to_peer_synched(peer, 'sync_teammate_progress', 1, true, str, objective.duration, false)
		end
	end

	objective.kpr_action_started = true
end

function Keepers:finalize_SO(objective, success)
	local bot_name = alive(objective.bot_unit) and managers.criminals:character_name_by_unit(objective.bot_unit)
	if not bot_name then
		return
	end

	objective.bot_unit:movement():action_request({
		body_part = 1,
		type = 'act',
		variant = objective.exit_animation or 'idle',
	})

	if not objective.kpr_action_started then
		return
	end

	local str = 'kpr;' .. bot_name .. ';' .. objective.interaction_name .. (objective.hidden_weapon and ';hw' or '')
	if managers.hud then
		managers.hud:kpr_teammate_progress(str, false, objective.duration, success)
	end

	local session = managers.network:session()
	for peer_id, peer in pairs(session:peers()) do
		if peer_id ~= 1 and self.clients[peer_id] then
			session:send_to_peer_synched(peer, 'sync_teammate_progress', 1, false, str, objective.duration, success)
		end
	end
end

function Keepers:on_failed_SO(objective)
	if objective.kpr_action_started and alive(objective.interactive_unit) then
		local interaction = objective.interactive_unit:interaction()
		if interaction and interaction:active() and not interaction:disabled() then
			local bot_unit = objective.bot_unit
			interaction:interact_interupt(alive(bot_unit) and bot_unit)
			objective.interactive_unit = nil
		end
	end

	self:finalize_SO(objective, false)
end

function Keepers:on_completed_SO(objective)
	if objective.kpr_done then
		return
	end
	objective.kpr_done = true

	local bot_unit = objective.bot_unit
	local interactive_unit = objective.interactive_unit
	if interactive_unit and alive(bot_unit) then
		local interaction = alive(interactive_unit) and interactive_unit:interaction()
		local valid_tweak = interaction and (not objective.interaction_name or interaction.tweak_data == objective.interaction_name)
		local civ_brain = objective.interaction_name == 'intimidate' and alive(interactive_unit) and interactive_unit:brain()
		local already_tied = civ_brain and civ_brain.is_tied and civ_brain:is_tied()
		if interaction and valid_tweak and not already_tied and interaction:active() and not interaction:disabled() then
			interaction:interact(bot_unit)
			objective.interactive_unit = nil
		elseif objective.mkp_route or objective.mkp_bag then
			objective.followup_objective = nil
			bot_unit:brain():set_objective(nil)
			self:finalize_SO(objective, false)
			return
		end

		local followup_objective = objective.followup_objective
		local wp_pos = objective.kpr_ordered_by_peer_id and managers.hud:gcw_get_custom_waypoint_by_peer(objective.kpr_ordered_by_peer_id)
		if not followup_objective or followup_objective.type == 'follow' then
			if wp_pos then
				self:send_state(bot_unit, self:get_lua_networking_text(objective.kpr_ordered_by_peer_id, bot_unit, 3), true)
			else
				self:send_state(bot_unit, self:get_lua_networking_text(objective.kpr_ordered_by_peer_id, bot_unit, 1), false)
			end
		elseif followup_objective.type == 'restore_keeper_state' then
			if wp_pos then
				-- followup_objective is already attributed
				self:send_state(bot_unit, self:get_lua_networking_text(objective.kpr_ordered_by_peer_id, bot_unit, 3), true)
			end
		end
	end

	self:finalize_SO(objective, true)
end

function Keepers:make_hunt_stolen_bag_objective(bot_unit, bag_unit, secondary)
	local thief_unit = alive(bag_unit) and bag_unit:carry_data():is_linked_to_unit()
	if not alive(thief_unit) then
		if secondary then
			return -- let Monkeepers handle the bag return
		else
			return self:get_special_objective(bot_unit, secondary, bag_unit:interaction():interact_position())
		end
	end
	if not thief_unit:in_slot(managers.slot:get_mask('enemies')) then
		return
	end

	local thief_pos = thief_unit:position()
	local pos_ok, thief_closest_navseg = self:is_position_ok(thief_pos)
	if not pos_ok then
		return
	end

	local clbk_data = {
		bot_unit = bot_unit,
		bag_unit = bag_unit,
		secondary = secondary
	}

	local new_objective = {
		kpr_reset_keeper_state = true,
		kpr_icon = self.icons.hunt,
		type = 'free',
		haste = 'run',
		pose = 'stand',
		interrupt_health = 0.4,
		interrupt_dis = 0,
		nav_seg = thief_closest_navseg,
		pos = thief_pos,
		complete_clbk = callback(self, self, 'on_completed_hunt_stolen_bag', clbk_data),
	}

	return new_objective
end

function Keepers:on_completed_hunt_stolen_bag(data)
	if not alive(data.bag_unit) then
		return
	end

	local new_objective = self:make_hunt_stolen_bag_objective(data.bot_unit, data.bag_unit, data.secondary)
	if new_objective or not Monkeepers or Monkeepers.disabled then
		-- thief is still running away, pursue!
		data.bot_unit:brain():set_objective(new_objective)
		return
	end

	local pos = data.bag_unit:position()
	for _, bag in ipairs(Monkeepers:get_bags_around(pos, 2000, false)) do
		bag:carry_data():mkp_register_putbackintoplace_SO()
	end

	data.bag_unit:carry_data():mkp_assign_SO(data.bot_unit)
end

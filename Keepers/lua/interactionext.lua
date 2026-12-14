local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

if Network:is_client() then
	return
end

local function _is_bot(unit)
	return alive(unit) and unit:base() and unit:base()._tweak_table
end

local kpr_original_carryinteractionext_interactblocked = CarryInteractionExt._interact_blocked
function CarryInteractionExt:_interact_blocked(player)
	if _is_bot(player) then
		return player:movement():carrying_bag()
	end

	return kpr_original_carryinteractionext_interactblocked(self, player)
end

local kpr_original_carryinteractionext_interact = CarryInteractionExt.interact
function CarryInteractionExt:interact(player)
	if not _is_bot(player) then
		return kpr_original_carryinteractionext_interact(self, player)
	end

	if not player:movement():carrying_bag() then
		CarryInteractionExt.super.super.interact(self, player)

		local carry_data = self._unit:carry_data()
		local carry_id = carry_data:carry_id()

		managers.network:session():send_to_peers_synched('sync_carry_interacted', self._unit, self._unit:id(), self.tweak_data, carry_id)
		self:sync_interacted(nil, player)

		local unit_name = tweak_data.carry[carry_id].unit or 'units/payday2/pickups/gen_pku_lootbag/gen_pku_lootbag'
		local unit = World:spawn_unit(Idstring(unit_name), self:interact_position(), Rotation())

		managers.network:session():send_to_peers_synched('sync_carry_data', unit, carry_data._carry_id, 1, carry_data._dye_initiated, carry_data._has_dye_pack, carry_data._dye_value_multiplier, self:interact_position(), Vector3(), 0, nil, 0)

		managers.player:sync_carry_data(unit, carry_data._carry_id, 1, carry_data._dye_initiated, carry_data._has_dye_pack, carry_data._dye_value_multiplier, self:interact_position(), Vector3(), 0, nil, 0)

		unit:carry_data():link_to(player, false)
		managers.mission:call_global_event('on_picked_up_carry', self._unit)
	end

	return true
end

local kpr_original_zipLineinteractionext_interactblocked = ZipLineInteractionExt._interact_blocked
function ZipLineInteractionExt:_interact_blocked(player)
	if _is_bot(player) then
		local zipline = self._unit:zipline()
		local is_ok = not zipline:is_interact_blocked() and zipline:is_usage_type_bag() and player:movement():carrying_bag()
		return not is_ok
	end

	return kpr_original_zipLineinteractionext_interactblocked(self, player)
end

local kpr_original_zipLineinteractionext_interact = ZipLineInteractionExt.interact
function ZipLineInteractionExt:interact(player)
	if not _is_bot(player) then
		return kpr_original_zipLineinteractionext_interact(self, player)
	end

	local zipline = self._unit:zipline()
	if zipline:is_usage_type_bag() then
		local bag = player:movement()._carry_unit
		if bag then
			local bcd = bag:carry_data()
			bcd:unlink()
			managers.network:session():send_to_peers_synched('sync_carry_data',
				bag,
				bcd._carry_id,
				bcd._multiplier,
				bcd._dye_initiated,
				bcd._has_dye_pack,
				bcd._dye_value_multiplier,
				self._unit:position(),
				self._unit:rotation(),
				0,
				self._unit,
				0)
			zipline:attach_bag(bag)
			bag:interaction():register_collision_callbacks()
		end
	end
end

local kpr_original_intimitateinteractionext_interactblocked = IntimitateInteractionExt._interact_blocked
function IntimitateInteractionExt:_interact_blocked(player)
	if _is_bot(player) then
		if self.tweak_data == 'intimidate' then
			return not (Keepers and Keepers.get_bot_cable_ties_left and Keepers:get_bot_cable_ties_left(player) > 0)
		elseif self.tweak_data == 'corpse_alarm_pager' then
			return false
		elseif self.tweak_data == 'hostage_convert' then
			return false
		end
		if not (player:movement() and player:movement().zipline_unit) then
			return false
		end
	end

	return kpr_original_intimitateinteractionext_interactblocked(self, player)
end

local kpr_original_intimidateinteractionext_can_interact = IntimitateInteractionExt.can_interact
function IntimitateInteractionExt:can_interact(player, ...)
	if _is_bot(player) and (self.tweak_data == 'intimidate' or self.tweak_data == 'corpse_alarm_pager') then
		return not self._disabled and self:active() and not self:_interact_blocked(player)
	end
	return kpr_original_intimidateinteractionext_can_interact(self, player, ...)
end

local kpr_original_intimidateinteractionext_interact = IntimitateInteractionExt.interact
function IntimitateInteractionExt:interact(player, ...)
	if _is_bot(player) and self.tweak_data == 'intimidate' then
		if not self:can_interact(player) then
			return
		end
		if self._tweak_data and self._tweak_data.equipment_consume and Keepers and Keepers.consume_bot_cable_tie then
			Keepers:consume_bot_cable_tie(player)
		end
		self:remove_interact()
		self:set_active(false)
		if player:sound() then
			pcall(player:sound().play, player:sound(), 'cable_tie_apply')
		end
		local aggressor = (managers.player and managers.player:player_unit()) or player
		local can_flee = not (managers.player and managers.player:has_category_upgrade('player', 'super_syndrome'))
		if self._unit and self._unit:brain() and self._unit:brain().on_tied then
			self._unit:brain():on_tied(aggressor, false, can_flee)
		end
		return
	end
	return kpr_original_intimidateinteractionext_interact(self, player, ...)
end

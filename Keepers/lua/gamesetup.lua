local key = ModPath .. '	' .. RequiredScript
if _G[key] then return else _G[key] = true end

Hooks:PostHook(GameSetup, "update", "KPR_HC_GameSetupUpdate", function(self, t, dt)
	if not Network or not Network:is_server() or not Utils or not Utils:IsInHeist() then
		return
	end
	if Keepers then
		if Keepers.try_assign_bot_convert_joker then
			Keepers:try_assign_bot_convert_joker(t)
		end
		if Keepers.try_assign_bot_hostage_control then
			Keepers:try_assign_bot_hostage_control(t)
		end
	end
end)

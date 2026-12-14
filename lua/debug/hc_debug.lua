Keepers = Keepers or {}
Keepers.HCDebug = Keepers.HCDebug or {}

dofile(Keepers.path .. "lua/debug/hc_debug_state.lua")
dofile(Keepers.path .. "lua/debug/hc_debug_sink_hud.lua")
dofile(Keepers.path .. "lua/debug/hc_debug_sink_log.lua")

local Dbg = Keepers.HCDebug
Dbg._last_hud_t = 0

function Dbg:is_enabled()
	return Keepers.settings and Keepers.settings.hc_debug_enabled == true
end

function Dbg:toggle()
	Keepers.settings.hc_debug_enabled = not (Keepers.settings.hc_debug_enabled == true)
	Keepers:save_settings()
	local on = Keepers.settings.hc_debug_enabled
	if not on then
		if Keepers.HCDebugLog then
			Keepers.HCDebugLog:flush(true)
		end
		if Keepers.HCDebugHud then
			Keepers.HCDebugHud:destroy()
		end
	else
		self:event("INFO", "HCDebug ATIVADO (log: mods/logs/keepers_hostage_debug.log)")
	end
	if managers.hud then
		managers.hud:show_hint({ text = on and "Keepers HC Debug: ON" or "Keepers HC Debug: OFF" })
	end
end

function Dbg:begin_tick(t)
	if not self:is_enabled() then
		return
	end
	Keepers.HCDebugState:begin_tick(t)
end

function Dbg:record_gate(data)
	if not self:is_enabled() then
		return
	end
	Keepers.HCDebugState:record_gate(data)
end

function Dbg:record_bot(info)
	if not self:is_enabled() then
		return
	end
	Keepers.HCDebugState:record_bot(info)
end

function Dbg:record_scan(info)
	if not self:is_enabled() then
		return
	end
	Keepers.HCDebugState:record_scan(info)
end

function Dbg:record_plan(entry)
	if not self:is_enabled() then
		return
	end
	Keepers.HCDebugState:record_plan(entry)
end

function Dbg:event(kind, msg, dedup_key)
	if not self:is_enabled() then
		return
	end
	local now = (TimerManager and TimerManager:game():time()) or 0
	local line = Keepers.HCDebugState:push_event(kind, msg, now, dedup_key)
	if line and Keepers.settings.hc_debug_file ~= false then
		Keepers.HCDebugLog:push(line)
	end
end

function Dbg:end_tick(now)
	if not self:is_enabled() then
		return
	end
	local changed, fp = Keepers.HCDebugState:end_tick()
	local t = now or (TimerManager and TimerManager:game():time()) or 0
	if changed and Keepers.settings.hc_debug_file ~= false then
		Keepers.HCDebugLog:push(string.format("[%.2f][STATE] %s", t, fp))
	end
	if Keepers.settings.hc_debug_file ~= false then
		Keepers.HCDebugLog:flush(false)
	end
	if Keepers.settings.hc_debug_hud ~= false then
		if (t - (self._last_hud_t or 0)) >= 0.25 or Keepers.HCDebugState._dirty_hud then
			self._last_hud_t = t
			Keepers.HCDebugState._dirty_hud = false
			local snap, ev = Keepers.HCDebugState:get_snapshot()
			Keepers.HCDebugHud:render(snap, ev)
		end
	end
end

function Dbg:destroy()
	if Keepers.HCDebugLog then
		Keepers.HCDebugLog:flush(true)
	end
	if Keepers.HCDebugHud then
		Keepers.HCDebugHud:destroy()
	end
end

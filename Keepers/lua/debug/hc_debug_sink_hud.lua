Keepers = Keepers or {}
Keepers.HCDebugHud = Keepers.HCDebugHud or {}

local Hud = Keepers.HCDebugHud

function Hud:_ensure_panel()
	if alive(self._ws) and alive(self._panel) and alive(self._text) then
		return true
	end
	if not Overlay or not Overlay.gui then
		return false
	end
	local gui = Overlay:gui()
	if not gui or not gui.create_screen_workspace then
		return false
	end
	local ok, ws = pcall(gui.create_screen_workspace, gui)
	if not ok or not alive(ws) then
		return false
	end
	local root = ws:panel()
	local pw = 490
	local ph = 290
	local panel = root:panel({
		name = "kpr_hc_debug_panel",
		x = root:w() - pw - 16,
		y = 95,
		w = pw,
		h = ph,
		layer = 1200
	})
	panel:rect({
		color = Color(0.78, 0.04, 0.06, 0.09),
		w = pw,
		h = ph,
		layer = 0
	})
	local bcol = Color(0.85, 0.2, 0.75, 0.95)
	panel:rect({ color = bcol, x = 0, y = 0, w = pw, h = 1, layer = 2 })
	panel:rect({ color = bcol, x = 0, y = ph - 1, w = pw, h = 1, layer = 2 })
	panel:rect({ color = bcol, x = 0, y = 0, w = 1, h = ph, layer = 2 })
	panel:rect({ color = bcol, x = pw - 1, y = 0, w = 1, h = ph, layer = 2 })

	local font = (tweak_data and tweak_data.menu and tweak_data.menu.pd2_small_font) or "fonts/font_small_mf"
	local txt = panel:text({
		name = "kpr_hc_debug_text",
		text = "[Keepers HCDebug] Aguardando tick...",
		font = font,
		font_size = 13,
		color = Color(0.95, 0.88, 0.95, 1),
		x = 8,
		y = 6,
		w = pw - 16,
		h = ph - 12,
		wrap = true,
		word_wrap = true,
		layer = 3
	})

	self._ws = ws
	self._panel = panel
	self._text = txt
	return true
end

function Hud:render(snapshot, events)
	if not self:_ensure_panel() then
		return
	end
	local g = snapshot.gate or {}
	local s = snapshot.scan or {}
	local lines = {
		string.format("[GATE] pass=%s (%s) | wh=%s | mode=%s st=%s | unm=%s | rev=%s",
			tostring(g.pass), tostring(g.reason or "ok"),
			tostring(g.whisper), tostring(g.mode), tostring(g.style),
			tostring(g.unmasked), tostring(g.revive))
	}

	local bots = snapshot.bots or {}
	if #bots == 0 then
		table.insert(lines, "[BOTS] nenhum bot detectado")
	else
		for i, b in ipairs(bots) do
			table.insert(lines, string.format("[B%d:%s] cool=%s kpr=%s awk=%s chg=%s sil=%s (%s)",
				i, tostring(b.name or "?"), tostring(b.cool), tostring(b.keeper),
				tostring(b.awaken), tostring(b.can_chg), tostring(b.sil), tostring(b.weapon or "-")))
		end
	end

	table.insert(lines, string.format("[SCAN] Cam:%d/%d(T:%d,LOS:%d) | Grd:%d(LOS:%d) | Civ:%d(Tied:%d,Act:%d) | Ties:%d",
		s.cams_tot or 0, s.cams_act or 0, s.cams_titan or 0, s.cams_los or 0,
		s.guards_tot or 0, s.guards_los or 0,
		s.civs_tot or 0, s.civs_tied or 0, s.civs_inter or 0,
		s.ties_left or 0))

	for _, p in ipairs(snapshot.plan or {}) do
		table.insert(lines, string.format("[PLAN B%d] cam=%s grd=%s civ=%s",
			p.idx or 0, tostring(p.cam or "-"), tostring(p.guard or "-"), tostring(p.civ or "-")))
	end

	if events and #events > 0 then
		table.insert(lines, "--- EVENTS ---")
		for i = 1, math.min(#events, 5) do
			table.insert(lines, events[i])
		end
	end

	self._text:set_text(table.concat(lines, "\n"))
end

function Hud:destroy()
	if alive(self._ws) and Overlay and Overlay.gui then
		pcall(Overlay:gui().destroy_workspace, Overlay:gui(), self._ws)
	end
	self._ws = nil
	self._panel = nil
	self._text = nil
end

Keepers = Keepers or {}
Keepers.HCDebugState = Keepers.HCDebugState or {}

local State = Keepers.HCDebugState

function State:init()
	self._snapshot = {
		t = 0,
		gate = {},
		bots = {},
		scan = {},
		plan = {}
	}
	self._events = {}
	self._last_fingerprint = nil
	self._dedup = {}
	self._dirty_hud = false
	self._dirty_log = false
end

function State:begin_tick(t)
	self._snapshot.t = t or 0
	self._snapshot.gate = {}
	self._snapshot.bots = {}
	self._snapshot.scan = {}
	self._snapshot.plan = {}
end

function State:record_gate(data)
	self._snapshot.gate = data or {}
end

function State:record_bot(bot_info)
	table.insert(self._snapshot.bots, bot_info)
end

function State:record_scan(scan_info)
	for k, v in pairs(scan_info or {}) do
		self._snapshot.scan[k] = v
	end
end

function State:record_plan(entry)
	table.insert(self._snapshot.plan, entry)
end

function State:push_event(kind, msg, now, dedup_key)
	local t = now or (TimerManager and TimerManager:game():time()) or 0
	if dedup_key then
		local prev = self._dedup[dedup_key]
		if prev and (t - prev.t) < 0.6 then
			prev.suppressed = (prev.suppressed or 0) + 1
			return nil
		end
		if prev and prev.suppressed and prev.suppressed > 0 then
			msg = string.format("%s (x%d)", msg, prev.suppressed + 1)
		end
		self._dedup[dedup_key] = { t = t, suppressed = 0 }
	end

	local line = string.format("[%.2f][%s] %s", t, tostring(kind or "INFO"), tostring(msg or ""))
	table.insert(self._events, 1, line)
	while #self._events > 8 do
		table.remove(self._events)
	end
	self._dirty_hud = true
	return line
end

function State:get_fingerprint()
	local g = self._snapshot.gate or {}
	local s = self._snapshot.scan or {}
	local b_parts = {}
	for _, b in ipairs(self._snapshot.bots or {}) do
		table.insert(b_parts, string.format("%s:%s:%s:%s:%s",
			tostring(b.name or "?"),
			tostring(b.cool),
			tostring(b.keeper),
			tostring(b.can_chg),
			tostring(b.sil)
		))
	end
	local p_parts = {}
	for _, p in ipairs(self._snapshot.plan or {}) do
		table.insert(p_parts, string.format("B%d(c=%s,g=%s,v=%s)",
			p.idx or 0,
			tostring(p.cam ~= nil),
			tostring(p.guard ~= nil),
			tostring(p.civ ~= nil)
		))
	end
	return string.format(
		"wh=%s|m=%s|st=%s|unm=%s|rev=%s|pass=%s:%s|bots=%s|cam=%s/%s/%s|grd=%s|civ=%s/%s/%s|plan=%s",
		tostring(g.whisper), tostring(g.mode), tostring(g.style),
		tostring(g.unmasked), tostring(g.revive), tostring(g.pass), tostring(g.reason or ""),
		table.concat(b_parts, ","),
		tostring(s.cams_tot or 0), tostring(s.cams_act or 0), tostring(s.cams_titan or 0),
		tostring(s.guards_tot or 0),
		tostring(s.civs_tot or 0), tostring(s.civs_tied or 0), tostring(s.ties_left or 0),
		table.concat(p_parts, ",")
	)
end

function State:end_tick()
	local fp = self:get_fingerprint()
	local changed = (fp ~= self._last_fingerprint)
	if changed then
		self._last_fingerprint = fp
		self._dirty_hud = true
		self._dirty_log = true
	end
	return changed, fp
end

function State:get_snapshot()
	return self._snapshot, self._events
end

State:init()

Keepers = Keepers or {}
Keepers.HCDebugLog = Keepers.HCDebugLog or {}

local LogSink = Keepers.HCDebugLog
LogSink._buffer = LogSink._buffer or {}
LogSink._last_flush = LogSink._last_flush or 0

function LogSink:push(line)
	if not line then
		return
	end
	if _G.log then
		_G.log("[KPR_HC] " .. tostring(line))
	end
	table.insert(self._buffer, line)
	if #self._buffer >= 20 then
		self:flush(true)
	end
end

function LogSink:flush(force)
	if #self._buffer == 0 then
		return
	end
	local now = (TimerManager and TimerManager:game() and TimerManager:game():time()) or os.clock()
	if not force and (now - (self._last_flush or 0)) < 1.0 then
		return
	end
	self._last_flush = now

	local path = "mods/logs/keepers_hostage_debug.log"
	local f = io.open(path, "a")
	if f then
		for _, l in ipairs(self._buffer) do
			f:write(l .. "\n")
		end
		f:close()
	end
	self._buffer = {}
end

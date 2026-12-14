local key = ModPath .. '	pre_' .. RequiredScript
if _G[key] then return else _G[key] = true end

-- Keepers' real tables are populated by lua/menumanager.lua; this stub only
-- guarantees the global exists before other mods' load-time guards read it
-- (Useful Bots' `if Keepers then return end`, Monkeepers'
-- `if not Keepers then return end`). `_stub` marks that the table is a
-- load-time marker, not a usable API: those guards run once while hooks are
-- installed, while runtime consumers (Monkeepers' `Keepers:` calls) run after
-- menumanager.lua has populated this same table and cleared `_stub` (it never
-- replaces the table).
_G.Keepers = _G.Keepers or {}
_G.Keepers._stub = true

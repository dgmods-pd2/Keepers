# Maintaining the Keepers 239.x fork

Public-facing documentation is [`README.md`](README.md) and
[`MENU_OPTIONS.md`](MENU_OPTIONS.md). This file is for whoever works on the
fork: upstream provenance, compose rules, gates and the release procedure.

## What this repository is

Community fork of TdlQ's Keepers. Upstream: r239; BangL maintained r237-r239.
First fork release 239.1, current 239.3. Verification so far is static
(248.2 game Lua + suite contract); the in-game smoke card is still pending.

Auto-updates come from this repository's GitHub releases, not from
`pd2mods.z77.fr` (the upstream feed serves the unpatched r239 package and would
overwrite the fork's fixes).

## Load order and composition

Load order is fixed and ships in each `mod.txt`; never change a `priority`, and
never rename the folder — the name is the SuperBLT dependency key and other
mods gate on `_G.Keepers`.

Keepers loads after LIES and Monkeepers, before Useful Bots and The Fixes.

- A `core/lib/utils/corecode` **pre-hook** defines the `Keepers` global before
  any load-time guard reads it. The stub is marked `Keepers._stub = true` and
  carries no methods: only truthiness checks (Useful Bots' `if Keepers then
  return end`, Monkeepers' `if not Keepers then return end`) see it.
  `lua/menumanager.lua` later populates that same table and clears `_stub`; it
  must not replace the table, because Monkeepers calls `Keepers:` methods at
  runtime.
- `CopLogicIdle.queued_update` wraps the function current at load time: the
  keeper order block (stationary stand, patrol distance exit, cover relocation)
  runs before the captured body (LIES' detection/path update in the suite), and
  delegates the rest. The keeper block must stay before the captured call.
- `CopLogicIdle.clbk_action_timeout` keeps a narrow `kpr_done` path: for
  Keepers' special objectives it repeats the pre-239.2 cleanup and skips
  `objective_complete_clbk`; everything else delegates. Keepers supplies the
  guard itself, so there is no minimum LIES version.
- `TeamAIMovement.chk_action_forbidden` chains the function captured at load
  time (not `TeamAIMovement.super`), so LIES' hold guard still runs.
- Dependencies are declared in the modern `dependencies` table with HTTPS
  `download_url` entries (GoonMod's Custom Waypoints, No Duplicated Bullets).
  SuperBLT's dependency manager enforces them; they are a hard requirement
  since 239.2. Never go back to `simple_dependencies` — `BLTMod.lua:44` reads
  only `dependencies`.

## Changes in 239.3

Documentation only: README states the tested AI suite and links the
repositories; shipped docs no longer publish load order or priority numbers.

## Changes in 239.2

- `mod.txt` declares its priority and modern `dependencies` (with
  `download_url`), replacing legacy `simple_dependencies`; both dependencies
  became hard requirements.
- `core/lib/utils/corecode` pre-hook defines the `Keepers` global (stub, see
  above).
- `CopLogicIdle.queued_update` became a wrapper instead of a replacement; on
  the use-cover and patrol-relocation paths the captured body's detection update
  is skipped rather than delayed, elsewhere one tick later. Keeper decisions are
  unchanged.
- `CopLogicIdle.clbk_action_timeout` keeps the `kpr_done` path and delegates
  everything else.
- `TeamAIMovement.chk_action_forbidden` chains the captured function so LIES'
  hold/revive rule still runs.

## Changes in 239.1

Merged from upstream r237-r239 (BangL): Iter no longer required (optional
`itr_direct_to_pos` reuse remains), own coarse-path distance to interaction
positions, no idle-animation restart while already returning, `hostage_trade`
forwards extra parameters.

Fork-only fixes: `PlayerStandard._get_interaction_target` forwards `secondary`
(U240.3), bot bag pickups use `sync_carry_interacted` (U241), and a redundant
`_debug` toggle was removed from the cover-registration wrapper.

## Repository layout

```text
lua/        hooks into game AI, network, HUD and menu code
menu/       SuperBLT options menu definition
loc/        translations
changelog.txt   release notes / player notes
mod.txt     hooks, version, priority, dependencies
```

## Gates

```powershell
tools\luajit\luajit.exe -bl lua\*.lua
```

For files that mirror a game function body, run the workspace free-variable
check (`node tools\lua-freevars.mjs <modfile> --game <gamefile>`) before
committing.

## Release checklist

1. Keep `changelog.txt` newest-first with `Revision <version> — <date>` blocks
   ending in a `Player notes:` line.
2. Bump `version` in `mod.txt` and the version mentions in `README.md`.
3. Run the syntax gate above; for behaviour changes also run the workspace
   `crossmod-check --strict` against the full suite.
4. Build a zip whose single root folder is `Keepers`, containing `mod.txt`,
   `lua/`, `menu/`, `loc/`, `assets/`, `changelog.txt`, `README.md`,
   `MENU_OPTIONS.md`, `LICENSE`, `tdlq.dds` — and **not** `MAINTAINING.md`.
5. Tag `v<version>`, publish the zip plus a `meta.json`
   (`ident` `Keepers`, `version` equal to `mod.txt`, `download_url`, optional
   `patchnotes_url`).
6. The user deploys; agents never copy mods into the install.

## Licensing

Fork changes: Unlicense (see [`LICENSE`](LICENSE)). Original Keepers code,
localization and assets remain credited to TdlQ, BangL and the translators.

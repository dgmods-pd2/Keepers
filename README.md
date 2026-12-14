# Keepers

Issue orders to your AI teammates and jokers — a community-maintained fork of
TdlQ's [Keepers](http://pd2mods.z77.fr/keepers.html), updated for **PAYDAY 2
248.2** (64-bit, SuperBLT). The mod keeps the original name, options,
localization and player-facing behaviour.

Version **239.3** is the current fork release. First fork release was 239.1
(upstream r237-r239, code maintenance by BangL); 239.2 made the mod compose
with the rest of the AI suite; 239.3 was documentation only.

## Part of the AI suite

Tested as one stack and meant to run with it. One download for all four:
[**AI Suite**](https://github.com/met94/payday2-ai-suite/releases).

| Mod | Repo | Role |
| --- | --- | --- |
| **LIES** | [met94/Little-Intelligence-Enhancements-x64](https://github.com/met94/Little-Intelligence-Enhancements-x64) | enemy AI: detection, aim, cover, travel |
| **Iter** | [met94/payday2-mod-Iter](https://github.com/met94/payday2-mod-Iter) | navigation, coarse search, nav-link queue, level nav fixes |
| **Keepers** (this mod) | [met94/payday2-mod-Keepers](https://github.com/met94/payday2-mod-Keepers) | bot orders, revives, jokers |
| **Monkeepers** | [met94/payday2-mod-Monkeepers](https://github.com/met94/payday2-mod-Monkeepers) | bot bag logistics |
| **Useful Bots** 2.6.3 (by Hoppip, not part of this set) | [ModWorkshop #31221](https://modworkshop.net/mod/31221) | bot combat and utility; requires HopLib |
| The Fixes (optional) | [ModWorkshop #23732](https://modworkshop.net/mod/23732) | general game fixes |

## Features

- Order modes with icons next to each bot's name: **Stationary**, **Use cover**
  and **Patrol**, plus follow/hold orders for the whole crew.
- Precise positioning: place a mark with GoonMod's Custom Waypoints, shout at a
  bot, and it moves there.
- Stealth: the host can wake a bot with the secondary "Stop AI" control
  (0.5 s hold by default, configurable).
- Bots can be sent to interact with objects and carry bags, at the cost of a
  slower regeneration model.
- Jokers: custom names, health bars, names shared between players, and TeamAI
  movement/suppression settings.
- Shout filtering, so marking cops does not reassign bots by accident.
- Assist revives, stolen-bag retrieval and medic icon colours.

See [MENU_OPTIONS.md](MENU_OPTIONS.md) for every option and mode.

## Requirements

- PAYDAY 2 248.2, 64-bit.
- [SuperBLT](https://superblt.znix.xyz/).
- [GoonMod's Custom Waypoints](https://pd2mods.z77.fr/goonmodcustomwaypoints.html).
- [No Duplicated Bullets](https://pd2mods.z77.fr/noduplicatedbullets.html).

SuperBLT's dependency manager installs the two dependencies from the
`download_url` entries and prompts for them on first launch. Simple Mod Updater
is optional and only handles version updates.

## Installation

1. Close PAYDAY 2.
2. Remove or rename an older `Keepers` folder in `...\PAYDAY 2\mods\`.
3. Download `Keepers_v239.3.zip` from
   [Releases](https://github.com/met94/payday2-mod-Keepers/releases/latest) and
   extract it so the result is exactly `...\PAYDAY 2\mods\Keepers\mod.txt`.
4. Install GoonMod's Custom Waypoints and No Duplicated Bullets, or accept
   SuperBLT's dependency prompt.
5. Launch the game and open **Mod Options → Keepers**.

If you download the GitHub source ZIP instead, rename the extracted
`payday2-mod-Keepers-master` folder to `Keepers`.

> Do not install two folders with the same `mod.txt` name. SuperBLT treats the
> name as the dependency key and one copy will win unpredictably.

Settings are saved to `...\PAYDAY 2\mods\saves\keepers.txt`.

## Updates

`mod.txt` points SuperBLT's updater at
`releases/latest/download/meta.json` in this repository. Upstream's own update
endpoint is not referenced: it only knows the upstream package and would
overwrite the fork's fixes. Versions are `<upstream revision>.<fork release>`
and tags mirror them (`v239.3`).

## Compatibility

- **Monkeepers** is a separate mod and works alongside Keepers. It requires
  Keepers and uses its special-objective API.
- **LIES** owns the normal bot idle body. Keepers adds the keeper order block
  and a narrow completion path for its own objectives, then delegates the rest —
  so orders, revives and interactions behave as before.
- **Iter** is optional; Keepers only reuses its direct-to-position helper when
  Iter is installed.
- **Useful Bots** is compatible and owns bot cap/intimidation behaviour when
  installed.
- **The Fixes** is optional; it only patches narrow game bugs.

If the suite misbehaves, check `...\PAYDAY 2\mods\logs\` — the expected line is
`Setting up mod 'Keepers'` and there should be no `FATAL ERROR`.

Function-level details: [`MAINTAINING.md`](MAINTAINING.md).

## Credits

- Original mod, design and code: **TdlQ**.
- Upstream maintenance r237-r239: **BangL**.
- Translations: chrom[K]a (Russian), NewPJzuza (Thai), LycanCHKN (Italian),
  Arknights (Chinese), Kilowide (Spanish).
- Fork maintenance 239.x: **met94**.

## License

The original Keepers archive (r239) ships no license file, and the original mod
page states none. The fork changes in this repository are released under the
**Unlicense** (public-domain dedication); see [LICENSE](LICENSE).

The original mod name, code, localization files, icons and any retained
original content remain credited to their original authors. No ownership is
claimed over those parts. If you are an original author and want different
terms, open an issue.

# saves/

Loaded when working in `saves/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's Saves section; build slices are GitLab #36-#43. How each class works is in its doc comment; this file
keeps the rules, the owner's decisions and the traps.

## Rules for every change

- SQL stays portable between SQLite and PostgreSQL (owner 2026-12-19; MariaDB is not a goal): BIGINT, TEXT and
  DOUBLE PRECISION columns, `?` bindings, `INSERT ... ON CONFLICT DO UPDATE`, no blobs, no JSON. SQLite-only
  features stay behind `SaveStore` methods. Build and recipe: `documentation/sqlite.md`.
- A new or changed table needs a step in `FormatMigrations.steps()` and `WorldSave.FORMAT_VERSION` raised (its
  comment lists what each format added). Never edit a released step.
- Everything that must agree goes in the save's one transaction. Money, cargo and ships above all: saved
  apart, a crash would duplicate cargo or lose what was paid for (owner 2026-12-21).
- Rows are built on the main thread as plain values, then written on the store's writer thread. Reads while
  the game runs use `SaveStore.query_later`, never `query`.
- `players` holds salted hashes: never log them. `--dump-save` (`SaveDump`) hides them.
- Not kept in saves: deck queues, turret aim, doctrines (copied back from the scenario by name), cargo targets
  (the scenario's).

## The pieces

- `WorldSave` (#38): a world's own records. `ObjectSave` (#39): objects, one table per component; it writes only
  changed rows. No row or no table means a null component: the scene's defaults. Destroyed stations and
  gates stay as tombstones, a gone ship's rows go (owner), and so do
  dumped cargo's (#62, `documentation/dumped_cargo.md`).
- `Galaxy.continue_world` (from entry's `_start_world`): records restored, objects built with their IDs, then
  the counters raised (`WorldIds.raise_to`). The save's factions replace the scenario's. A format 1 save has
  no objects: they, their objectives, air groups, members and leaders come from the scenario.
- `WorldSaver` (`Galaxy.saver`): autosave (`--autosave` minutes) and a waiting save in `_exit_tree`.
- `PlayerJournal` (#41, owner 2026-12-20): one latest row per player character, written between saves on spawn,
  launch, dock and jump; death deletes it. Replayed by `continue_world` after content migrations. A craft
  launched after the last save is not rebuilt: its pilot goes back aboard the home carrier (owner). A dock
  that ended a craft saved with cargo is undone, or the cargo would go while its price came back.
  `AbsentPlayers`: who hasn't logged back in after `--absent-grace` is docked, or with `--absent-players=ai`
  flown home.
- `EconomySave` (#42): money, only ever in saves, never journalled. The game keeps history until a save is
  known to be written (`Economy.forget_saved`), so a failed save loses no rows. `--ledger-days` (real days)
  folds old transfers into `transfer_checkpoints`.
- `ContentMigration` scripts (#40), listed in a manifest's `[migration]` section: run once each on a saved
  world's records before they are built. A save without objects, or of a scenario not in the migration's
  `scenarios`, marks it applied without running it.
- `WorldList`, `OpenedWorld` (#43, owner 2026-12-21): the menu's Load Game page. A save is named after its game, a
  taken name is refused, delete goes to the system trash, and a world that can't be loaded is listed with why.
- Hangars: `object_stowed`, `object_hangars`, `object_hangar_out`; rules in `ShipStorage`'s doc comment.

## What is refused or skipped

- Only scenarios with `Scenario.saved` are saved or continued (owner 2026-12-19: not PvE, not PvP), so waves and
  game over (`WorldStatus`) have no tables.
- A save from before `WorldSave.OLDEST_FORMAT` is refused, its file untouched (owner 2026-12-30: names had ranks in
  them), so the steps and content migrations for older ones run only in tests. Format 23 has tables for all the wing leader
  slices (`WING_TABLES`): use those before adding another. `player_merit` is in use; `led_*` are still empty.
- A save from a newer format, or whose scenario no mod has, is refused: starting it would overwrite it.
- A missing content ID (mod removed) is skipped with one warning, its rows kept. Same for a good in a hold.
- Cargo: a good the hold wants and has none of has a row of 0. No rows at all means a hold no save has known,
  which opens with its scenario's stock.
- A failed format migration leaves the save as it was and stops the boot; the copy beside it is
  `<world>.sqlite.format<N>.bak`.

## Traps

- Game time is netfox's tick, carried on by `WorldClock.set_tick` after netfox starts (which resets it to 0).
  `WorldBuilder` sets it again once scenes load: ticks run meanwhile and move stations on rails away from the
  restored ships. Changing the tickrate is unsupported: only the headline tick is converted.
- Children leave the tree last first, so anything Galaxy-level that a shutdown save reads must not be cleared
  in the `_exit_tree` of a child added later.
- SIGTERM and SIGINT save first only with godot-custom's patch 0003 (4.8-itf.7+). A second signal or SIGKILL
  keeps only the last autosave.
- One process per world: `SaveLock`. Never open a lock file, or a save in use, with `FileAccess`: closing it
  drops the process's locks.
- The writer queue is FIFO: a journal note after an autosave lands after it.
- On rails an object has no motion row, only its turn beside its body. A docked capital is held again by
  where it is (`DockingPolicy.hold_at_docks`).

## Tests

`tests/unit/test_*save*.gd`, `test_*migrations.gd`, `test_world_continue.gd`, `test_player_journal.gd`,
`test_journal_recovery.gd` (a crash = the galaxy freed with no save), `test_absent_players.gd`,
`test_world_list.gd`, `test_opened_world.gd`, `test_load_game_page.gd`, `test_host_continues.gd`. Smoke:
`tests/smoke/save_restart_smoke.sh`, `save_on_signal_smoke.sh`; other smoke and lag scripts pass a temporary
`--save-dir`.

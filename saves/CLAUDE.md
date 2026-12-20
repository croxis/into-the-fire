# saves/

Loaded when working in `saves/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's Saves section; build slices are GitLab #36-#43.

- `SaveStore` / `SqliteSaveStore` (#36): one database per world, one writer thread; recipe and build in
  `documentation/sqlite.md`. SQL stays portable between SQLite and PostgreSQL (owner 2026-12-19; MariaDB is
  not a goal): BIGINT, TEXT and DOUBLE PRECISION columns, `?` bindings, `INSERT ... ON CONFLICT DO UPDATE`
  for upserts, no blobs. SQLite-only features stay behind store methods (`get_version`, `version_statement`:
  `PRAGMA user_version`).
- `WorldSave` (#38): a world's own records, one table per kind (`SCHEMA`): `meta` (name, scenario, seed,
  tick, tickrate), `mods`, `id_counters`, factions (+ members, relations, ranks), `players` (salted
  hashes: never log them), objectives (+ claims, params, typed per row), air groups. A save rewrites them in one transaction; `queue_save` builds the rows on the main thread and
  writes on the writer thread. `load_from` gives a `WorldSave.Saved`; `restore` puts it into a Galaxy.
  Format version `FORMAT_VERSION`; raise it with a migration (#40). Tests: `test_world_save.gd`.
- Continuing (`Galaxy.continue_world`, from entry's `_start_world`): records restored, then the scenario
  builds the objects as in a new world (objects are #39) with IDs from 1, after which the saved counters
  are raised to (`WorldIds.raise_to`); the save's factions replace the scenario's, doctrines copied back by
  name (not saved). Objectives, air groups, faction members and leaders name pilots and ships, so until #39
  they come from the scenario, not the save (`restore(galaxy, false)`; members cleared in `WorldBuilder`).
  A save from a newer format is refused, never overwritten (`WorldSave.readable`).
- Only scenarios with `Scenario.saved` (owner 2026-12-19: not PvE, not PvP, which start fresh every time)
  are saved or continued (`Galaxy.saves_world`, checked by entry and `WorldSaver`). So waves and game over
  (`WorldStatus`) have no tables.
- Game time is netfox's tick, carried on (`world/world_clock.gd` `WorldClock.set_tick`, after netfox has
  started: it resets the tick to 0). No separate epoch: `System.seconds_at(tick)` stays right, and so does
  every saved tick. A save from another tickrate converts only its headline tick (`WorldClock.at_rate`);
  the other saved ticks (objective expiry) are not: changing the tickrate is unsupported.
- `WorldSaver` (`Galaxy.saver`): autosave every `--autosave` minutes (frame time: a world paused while empty
  saves nothing new), and a waiting save in `_exit_tree` (a clean shutdown). Children leave the tree last
  first, so anything Galaxy-level a shutdown save reads must not be cleared in the `_exit_tree` of a child
  added later. SIGTERM and SIGINT quit cleanly (and so
  save) only with godot-custom's patch 0003 (4.8-itf.7 and later; stock Godot dies at once); a second signal
  or SIGKILL keeps only the last autosave.
- Not kept yet (#39): objects and their components, so a `survives_zero_hull` object's lost state isn't
  either (`hull_lost` would fire again after a load); the economy's ledger (#42); the journal (#41).
- Smoke: `tests/smoke/save_restart_smoke.sh` (two boots on one save dir), `save_on_signal_smoke.sh` (stopped
  by SIGTERM, then SIGINT). The other smoke and lag scripts
  pass a temporary `--save-dir`, so test runs never touch `user://saves`.

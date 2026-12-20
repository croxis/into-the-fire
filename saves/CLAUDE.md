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
- `ObjectSave` (#39, format 2): `objects` plus one table per component (`object_motion`, `_hull`,
  `_systems`, `_rails`, `_jump_drive`, `_crew`), vectors split into columns. No row, or no table (older
  save): null component, the scene's defaults. Saves write only changed rows: it remembers what it last
  wrote (`WorldSaver.objects`, set per world by `WorldBuilder`); a failed write `forget`s, and the next save
  rewrites every object table. Gone stations and gates stay as tombstones (`destroyed` 1,
  `ObjectRecord.lasting`); a gone ship's rows go (owner). A new world's first save drops an old world's
  tombstones. A loaded object that couldn't be built (mod removed) stays in the save untouched
  (`note_built`). On rails: no motion row. Tests: `test_object_save.gd`.
- Continuing (`Galaxy.continue_world`, from entry's `_start_world`): records restored, objects built from
  the save's records with their IDs, then the saved counters raised to (`WorldIds.raise_to`); objectives,
  air groups, faction members and leaders from the save. The save's factions replace the scenario's,
  doctrines copied back by name (not saved). A format 1 save (no objects) still loads: objects, their
  objectives, air groups, members and leaders come from the scenario (`restore(galaxy, false)`). A save
  from a newer format is refused, never overwritten (`WorldSave.readable`). Tests: `test_world_continue.gd`.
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
- Not kept yet: cargo holds (an economy slice that trades), deck queues, turret aim, players' seats (they
  pick a spawn after a restart; their ship stays where it was), the economy's ledger (#42), the journal (#41).
- Smoke: `tests/smoke/save_restart_smoke.sh` (two boots on one save dir), `save_on_signal_smoke.sh` (stopped
  by SIGTERM, then SIGINT). The other smoke and lag scripts
  pass a temporary `--save-dir`, so test runs never touch `user://saves`.

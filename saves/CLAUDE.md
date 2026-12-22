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
  Format version `FORMAT_VERSION` (10). Tests: `test_world_save.gd`.
- Migrations (#40). Format: `FormatMigrations.steps()`, one step per format (never edit a released one, add
  one), each one transaction with its version stamp; entry runs `WorldSave.migrate` before `load_from`,
  copying the file to `<world>.sqlite.format<N>.bak` first. A failed step leaves the save as it was and stops the
  boot. 1->2 creates nothing (no `objects` table = objects from the scenario). Content: `ContentMigration`
  scripts listed in a manifest's `[migration]` section, run in registration order by `ContentMigrations.run`
  in `continue_world`, on the save's records before they are built; applied names in the `migrations` table
  (`WorldState.migrations`). A new world marks every known one applied; a save without objects, or of another
  scenario (`scenarios`), marks without running. Tests: `test_format_migrations.gd`, `test_content_migrations.gd`.
- A missing content ID (mod removed) is skipped with one warning per ID (`WorldSpawner.spawn_all`), rows kept.
  A save whose scenario no mod has refuses to boot (it would be overwritten). `--dump-save` prints a save
  (`SaveDump`, salts and hashes hidden; `test_save_dump.gd`).
- `ObjectSave` (#39, format 2): `objects` plus one table per component (`object_motion`, `_hull`,
  `_systems`, `_rails`, `_jump_drive`, `_cargo`, `_crew`), vectors split into columns. No row, or no table (older
  save): null component, the scene's defaults. Saves write only changed rows: it remembers what it last
  wrote (`WorldSaver.objects`, set per world by `WorldBuilder`); a failed write `forget`s, and the next save
  rewrites every object table. Gone stations and gates stay as tombstones (`destroyed` 1,
  `ObjectRecord.lasting`); a gone ship's rows go (owner). A new world's first save drops an old world's
  tombstones. A loaded object that couldn't be built (mod removed) stays in the save untouched
  (`note_built`). On rails: no motion row, its turn beside its body (format 7; an older
  save takes the scenario's). A docked capital is held again by where it is (`DockingPolicy.hold_at_docks`). Tests: `test_object_save.gd`.
- Cargo (format 6, `object_cargo`, `CargoHold.contents`/`restore`): one row per good, 0 for a good the hold wants
  and has none of. So no rows means a hold no save has known (an older save, a hold added since), which opens
  with its scenario's stock; any row, and the stock is the save's. Targets always come from the scenario. A
  good no mod has stays in the hold unseen and is written back. Tests: `test_cargo_save.gd`.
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
  `WorldBuilder` sets the tick again once scenes load: ticks ran while they loaded, moving stations on rails
  away from the restored ships.
- `WorldSaver` (`Galaxy.saver`): autosave every `--autosave` minutes (frame time: a world paused while empty
  saves nothing new), and a waiting save in `_exit_tree` (a clean shutdown). Children leave the tree last
  first, so anything Galaxy-level a shutdown save reads must not be cleared in the `_exit_tree` of a child
  added later. SIGTERM and SIGINT save first only with
  godot-custom's patch 0003 (4.8-itf.7+); a second signal or SIGKILL keeps only the last autosave.
- Player journal (#41, format 4, `PlayerJournal`; owner 2026-12-20): `player_characters`, one latest row per
  player character (ship, seat, home carrier, the ship's system and motion), not an event log. Upserted in a
  small queued transaction on spawn, launch, dock, jump (`WorldSaver.note`, called from `SpawnService`,
  `ShipLaunch`, `DockingPolicy`, `ZoneTransfer`); death deletes it; every save rewrites them all, so
  characters come back after any restart. The writer queue is FIFO: a note after an autosave lands after it.
  `continue_world` runs `PlayerJournal.replay` after content migrations: rows newer than the save's tick
  move their ship (a jump), `ObjectSave.drop` the craft a dock ended, and a pilot whose craft the save lacks
  (launched after it) goes back aboard their home carrier (owner: not rebuilt). `WorldBuilder` then
  `restore`s them away (peer 0, `player_connected` false, off duty); a login resumes them as a dropped
  player. `AbsentPlayers` (`Galaxy.absent`): after `--absent-grace` minutes of game time (a paused world
  waits), one not back is docked aboard the nearest carrier on their side in their system
  (`DockingPolicy.bring_aboard`) or, `--absent-players=ai`, given a DOCK order and flown by their brain
  (`Character.ai_flies`) until they log in. A row carries its player's login (`players` upsert), and loading
  keeps the journal's player IDs taken, so one who joined after the save gets their own character back;
  `WorldBuilder` opens the wallet the save lacks with starting money (`SpawnService.open_wallet`). Money and cargo are never journalled (below): a dock that ended a craft
  saved with cargo is undone, its pilot back at its helm, or the cargo would go while its price came back. Tests:
  `test_player_journal.gd`, `test_journal_recovery.gd` (crash = galaxy freed with no save),
  `test_absent_players.gd`.
- `EconomySave` (#42, format 5): `accounts`, each faction's rules, allowances spent, requests, payments and
  service, rewritten by every save; `transfers` and `faction_audit` only grow. In the save's one transaction
  (owner 2026-12-21, not journalled as it moves): cargo and ships are only in that transaction too, so money saved
  ahead of them would be duplicated or paid for nothing. Keep them together.
  - The game holds only history the database isn't known to have. A save writes it all again
    (`DELETE ... seq > saved_through`, then inserts); once `WorldSaver` learns the write worked (its next
    flush, or a save waited for) `Economy.forget_saved` drops it. So a failed save loses no rows, and a new
    world (`saved_through` 0) clears an old one's. IDs come from `id_counters`: the last rows may be archived.
  - Retention: `--ledger-days` (real days; each row has `tick` and `unix`). `EconomySave.archive`, a transaction
    of its own after the save, folds old transfers into `transfer_checkpoints` (one running row per account;
    it plus the transfers left = the balance) and deletes old audit rows; never a row still in memory.
  - Reads while the game runs use `SaveStore.query_later` (answers on the main thread), never `query`.
  - Tests: `test_economy_save.gd`.
- Choosing a world (#43, owner 2026-12-21): `WorldList` lists a folder for the menu's `LoadGamePage`, reading
  each save from a temporary copy (opening one changes its files; the binding's read-only mode can't read WAL).
  Unloadable worlds are listed with why. A new world's save is named after its game (`name_for`), a taken name
  refused; delete goes to the system trash. `OpenedWorld.open` is what the server and the menu both start from;
  a menu host logs in to the save's players before hosting, and `Galaxy._host_enters` resumes their character.
  Tests: `test_world_list.gd`, `test_opened_world.gd`, `test_load_game_page.gd`, `test_host_continues.gd`.
- One process per world: `SaveStore.open(path, true)` takes `SaveLock`, an SQLite lock on an empty
  `W.sqlite.lock` (the OS frees it on a crash; the file staying means nothing), else `ERR_BUSY`. Never open a
  lock file, or a save in use, with `FileAccess`: closing it drops the process's locks (POSIX). Test:
  `test_save_lock.gd` (a second real process).
- Hangars (#45, format 8): `object_stowed`, `_hangars`, `_hangar_out`, rules: `ShipStorage`'s doc; owners
  (#46, 9): `object_owner`, `_access` (`test_hangar_save.gd`). Production (#32, 10): `object_production`,
  `economy/CLAUDE.md`. Not kept: deck queues, turret aim.
- Smoke: `tests/smoke/save_restart_smoke.sh` (two boots, one save dir), `save_on_signal_smoke.sh` (stopped
  by SIGTERM, then SIGINT). Other smoke and lag scripts pass a temporary `--save-dir`.

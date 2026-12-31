class_name FormatMigrations
extends RefCounted
## Brings an older save's layout up to this game's format (saves slice 5, #40),
## before it is read. The format is the save's version (SaveStore.get_version,
## SQLite's PRAGMA user_version); WorldSave.FORMAT_VERSION is the last step's.
##
## A step is `{to = int, name = String, statements = Callable(store) -> Array}`:
## the statements take a save from format `to - 1` to `to`. Each step is one
## transaction with its version stamp, so a save is always wholly one format: a
## failed step rolls back and leaves the save at the last format that worked.
## Steps are portable SQL, like every save (SaveStore).
##
## Content added after a world started is not a format step: see
## ContentMigrations.


## The game's steps, in order. Never edit a step once released: add one.
static func steps() -> Array:
	return [
		# Objects and their components (#39). Tables only added, and left
		# uncreated: a save with no objects table takes its objects from its
		# scenario (WorldSave.Saved.objects null), so empty ones would erase them.
		{to = 2, name = "object tables", statements = func(_store: SaveStore) -> Array: return []},
		# Content migrations applied (#40). Empty: a world from before them has
		# applied none, so every one it lacks runs on its next continue.
		{to = 3, name = "content migrations", statements = func(_store: SaveStore) -> Array:
			return [[WorldSave.MIGRATIONS_TABLE]]},
		# The player journal (#41). Empty: a world from before it kept no player
		# characters, so its players pick a spawn as they did.
		{to = 4, name = "player journal", statements = func(_store: SaveStore) -> Array:
			return [[PlayerJournal.TABLE]]},
		# The economy (#42). Empty: a world from before it has no accounts, and
		# opens them as it goes on, as a new world does.
		{to = 5, name = "economy", statements = func(_store: SaveStore) -> Array:
			return EconomySave.SCHEMA.map(func(sql: String) -> Array: return [sql])},
		# Cargo holds (after #42). Empty: a hold without rows is one no save has
		# known, so a station opens with its scenario's stock, as it did then.
		{to = 6, name = "cargo holds", statements = func(_store: SaveStore) -> Array:
			return [[ObjectSave.CARGO_TABLE]]},
		# The turn of what rides rails (2026-12-21). Null: not known, so the
		# scenario's. A save with no object tables has none to change.
		{to = 7, name = "turns on rails", statements = func(store: SaveStore) -> Array:
			return ["qx", "qy", "qz", "qw"].map(func(column: String) -> Array:
				return ["ALTER TABLE object_rails ADD COLUMN %s DOUBLE PRECISION" % column]) \
						if store.has_table("object_rails") else []},
		# Hangars and the ships kept in them (#45). Empty: a carrier no hangar
		# row names starts with its scene's stock, as that game's did. A save
		# with no objects table takes its objects from its scenario, so it gets none.
		{to = 8, name = "hangars", statements = func(store: SaveStore) -> Array:
			return ObjectSave.HANGAR_TABLES.map(func(sql: String) -> Array: return [sql]) \
					if store.has_table("objects") else []},
		# Ship ownership (#46). Empty: a ship with no owner row is its
		# faction's with nobody assigned, as every ship was then.
		{to = 9, name = "ship ownership", statements = func(store: SaveStore) -> Array:
			return ObjectSave.OWNER_TABLES.map(func(sql: String) -> Array: return [sql]) \
					if store.has_table("objects") else []},
		# Production cycles (economy slice 4, #32). Empty: a station with no
		# row starts its cycle afresh, as that game had none under way.
		{to = 10, name = "production", statements = func(store: SaveStore) -> Array:
			return [[ObjectSave.PRODUCTION_TABLE]] if store.has_table("objects") else []},
		# Hangar replacements (#48). Empty: no replacement on the way, as that
		# game had none (lost ships gave their spaces up).
		{to = 11, name = "hangar replacements", statements = func(store: SaveStore) -> Array:
			return [[ObjectSave.REPLACING_TABLE]] if store.has_table("objects") else []},
		# Objectives' rewards (economy slice 6, #34). Empty: none had one.
		{to = 12, name = "objective rewards", statements = func(_store: SaveStore) -> Array:
			return [[WorldSave.REWARDS_TABLE]]},
		# Captains and access (economy slice 7a, #35). Empty: no captain yet
		# (found when asked) and anyone of the side, as every ship was then.
		{to = 13, name = "captains", statements = func(store: SaveStore) -> Array:
			return [[ObjectSave.CAPTAIN_TABLE]] if store.has_table("objects") else []},
		# Players own ships, and are let in, by player ID (owner 2026-12-22): a
		# player's character's pilot ID becomes their player ID, by the journal
		# (each player's character now); a pilot ID no player has now stays (an
		# NPC's, or a life already gone). Moved, not copied.
		{to = 14, name = "player owners", statements = func(store: SaveStore) -> Array:
			if not store.has_table("object_owner"):
				return []
			var out: Array = ObjectSave.PLAYER_OWNER_TABLES.map(func(sql: String) -> Array: return [sql])
			if store.has_table("player_characters"):
				out.append_array([
					["INSERT INTO object_owner_player (object_id, player_id) SELECT o.object_id, p.player_id"
							+ " FROM object_owner o JOIN player_characters p ON p.pilot_id = o.owner_pilot_id"
							+ " WHERE o.owner_pilot_id != 0"],
					["UPDATE object_owner SET owner_pilot_id = 0 WHERE owner_pilot_id IN"
							+ " (SELECT pilot_id FROM player_characters)"],
					["INSERT INTO object_access_players (object_id, player_id) SELECT a.object_id, p.player_id"
							+ " FROM object_access a JOIN player_characters p ON p.pilot_id = a.pilot_id"],
					["DELETE FROM object_access WHERE pilot_id IN (SELECT pilot_id FROM player_characters)"],
				])
			return out},
		# Hacked transponders (#61). Zero and no rows: none fitted. A table a
		# later constant made (a step above, in this run) has its column already.
		{to = 15, name = "transponders", statements = func(store: SaveStore) -> Array:
			var out := [[ObjectSave.TRANSPONDER_TABLE]] if store.has_table("objects") else []
			for table: String in ["object_hangar_replacing", "player_characters"]:
				if store.has_table(table) and not store.has_column(table, "cover_faction_id"):
					out.append(["ALTER TABLE %s ADD COLUMN cover_faction_id BIGINT DEFAULT 0" % table])
			return out},
		# Recurring ships' countdowns (#60). Empty: that game had none, so the
		# first comes a whole interval after the world goes on.
		{to = 16, name = "arrivals", statements = func(_store: SaveStore) -> Array:
			return [[WorldSave.ARRIVALS_TABLE]]},
		# Dumped cargo (#62). Empty: that game had none.
		{to = 17, name = "dumped cargo", statements = func(store: SaveStore) -> Array:
			return [[ObjectSave.ADRIFT_TABLE]] if store.has_table("objects") else []},
		# Timed freight (#73). Empty: that game had none on the way.
		{to = 18, name = "timed freight", statements = func(_store: SaveStore) -> Array:
			return [[WorldSave.FREIGHT_TABLE]]},
		# Who paid for cargo (#97). Empty: cargo in no lot is its ship's owner's, at the
		# normal price (owner, 2026-12-27), and the scenario gives factions their terms.
		{to = 19, name = "cargo payers", statements = func(store: SaveStore) -> Array:
			var out: Array = EconomySave.TRADE_TABLES.map(func(sql: String) -> Array: return [sql])
			if store.has_table("objects"):
				out.append([ObjectSave.LOTS_TABLE])
			return out},
		# Players who lead factions (#102). Zero: none did, only the scenario's NPCs.
		{to = 20, name = "player leaders", statements = func(store: SaveStore) -> Array:
			if not store.has_table("factions") or store.has_column("factions", "leader_player_id"):
				return []
			return [["ALTER TABLE factions ADD COLUMN leader_player_id BIGINT DEFAULT 0"]]},
		# Players' promotions. Empty: nobody had been promoted.
		{to = 21, name = "player ranks", statements = func(_store: SaveStore) -> Array:
			return [[WorldSave.PLAYER_RANKS_TABLE]]},
		# Ships' posts. Empty: none had one (the Hyperion's comes by content migration).
		{to = 22, name = "ship posts", statements = func(store: SaveStore) -> Array:
			return [[ObjectSave.POST_TABLE]] if store.has_table("objects") else []},
		# Wing leaders (#110). No titles, no wing commanders. The game itself refuses the saves
		# this and the steps above are for (WorldSave.OLDEST_FORMAT).
		{to = 23, name = "wing leaders", statements = func(store: SaveStore) -> Array:
			var out: Array = WorldSave.WING_TABLES.map(func(sql: String) -> Array: return [sql])
			for column: Array in [["faction_ranks", "short_title", "TEXT DEFAULT ''"],
					["object_crew", "wing_commander", "BIGINT DEFAULT 0"],
					["faction_payments", "stipend_from_id", "BIGINT DEFAULT 0"]]:
				if store.has_table(column[0]) and not store.has_column(column[0], column[1]):
					out.append(["ALTER TABLE %s ADD COLUMN %s %s" % column])
			return out},
	]


## Runs every step of [param steps] above [param store]'s format, in order.
## A new (empty) database is left alone: its first save writes the current
## format. Before the first step, a copy of the save goes to
## `<save_path>.format<N>.bak` (N: its format before) when [param save_path]
## is given; if the copy fails, nothing is changed.
static func migrate(store: SaveStore, steps: Array, save_path := "") -> Error:
	var version := store.get_version()
	if version == 0:
		return OK
	var copied := save_path.is_empty()
	for step: Dictionary in steps:
		if step.to <= version:
			continue
		if not copied:
			var backup := "%s.format%d.bak" % [save_path, version]
			var err := store.backup_to(backup)
			if err != OK:
				push_error("FormatMigrations: could not copy the save to %s (%s); not migrated"
						% [backup, error_string(err)])
				return err
			copied = true
		var statements: Array = step.statements.call(store)
		statements.append(store.version_statement(step.to))
		var err := store.transaction(statements)
		if err != OK:
			push_error("FormatMigrations: format step %d (%s) failed (%s); the save stays at format %d"
					% [step.to, step.name, error_string(err), version])
			return err
		version = step.to
	return OK

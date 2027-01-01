class_name WorldSave
extends RefCounted
## Saves and loads a world's own records (saves slice 3, #38) in its database
## (SaveStore): the game's name, scenario, seed and time, the mods it was
## saved with, ID counters, factions, player logins, objectives and air
## groups, its money (EconomySave, #42), and its objects (ships, stations,
## gates: ObjectSave, #39), in one transaction. Only scenarios kept in
## saves (Scenario.saved) are: never a match (PvE, PvP), so waves and game
## over (WorldStatus) have no tables.
##
## A save rewrites these tables (they are small) and only the object rows that
## changed (ObjectSave). The rows
## are built on the calling thread (the main one), a copy of the records, so
## queue_save can hand them to the writer thread while the game goes on.
##
## Portable SQL (SaveStore): BIGINT, TEXT and DOUBLE PRECISION columns, one
## table per kind of record, no blobs. Booleans are 0 and 1. A list keeps its
## order in a `place` column. Tables with one row have `singleton` = 1.

## The save format. Raise it with a migration (#40) when a table changes.
## 2: objects and their components (#39); a format 1 save has none, and its
## objects come from its scenario. 3: the content migrations applied (#40).
## 4: the player journal (#41, PlayerJournal). 5: the economy (#42, EconomySave).
## 6: what cargo holds have (ObjectSave's object_cargo). 7: the turn of what
## rides rails. 8: hangars and the ships kept in them (ObjectSave.HANGAR_TABLES).
## 9: who owns ships, flies them and where they are based (OWNER_TABLES, #46).
## 10: production cycles under way (ObjectSave.PRODUCTION_TABLE, #32).
## 11: hangar replacements on their way (ObjectSave.REPLACING_TABLE, #48).
## 12: objectives' rewards and goods contracts (REWARDS_TABLE, #34).
## 13: ships' captains and access (ObjectSave.CAPTAIN_TABLE, #35).
## 14: players' ships and the players let in, by player ID (PLAYER_OWNER_TABLES).
## 16: when recurring ships come next (ARRIVALS_TABLE, #60).
## 17: when dumped cargo is gone (ObjectSave.ADRIFT_TABLE, #62).
## 18: timed freight on its way (FREIGHT_TABLE, #73).
## 19: whose cargo is, and factions' trade terms (ObjectSave.LOTS_TABLE,
## EconomySave.TRADE_TABLES, #97).
## 20: the players who lead factions (factions.leader_player_id, #102).
## 21: the ranks players were promoted to (PLAYER_RANKS_TABLE).
## 22: where ships are stationed (ObjectSave.POST_TABLE).
## 23: wing leaders, once for the whole feature (documentation/wing_leaders.md): ranks' short
## titles, wing commanders, who gives a stipend, and WING_TABLES.
## An older save is brought up to it by FormatMigrations (migrate), from OLDEST_FORMAT.
const FORMAT_VERSION := 23

## Saves of an older format are refused, and left as they are (owner, 2026-12-30): their NPCs
## have a rank typed into their names, and are nearly all Lieutenants.
const OLDEST_FORMAT := 23

## Content migrations applied to this world, by name, in the order they ran.
const MIGRATIONS_TABLE := "CREATE TABLE IF NOT EXISTS migrations (name TEXT PRIMARY KEY, place BIGINT)"

## Player logins (PlayerRecords): salted hashes, never logged. The journal
## writes a player's row too (WorldSaver.note), maybe before the first save.
const PLAYERS_TABLE := "CREATE TABLE IF NOT EXISTS players (name TEXT PRIMARY KEY, player_id BIGINT,"\
		+ " salt TEXT, hash TEXT)"

## The rewards of the objectives that have one (Objective.reward), whose money
## is in its escrow account (EconomySave).
const REWARDS_TABLE := "CREATE TABLE IF NOT EXISTS objective_rewards (objective_id BIGINT PRIMARY KEY,"\
		+ " reward BIGINT, payer_account_id BIGINT, units BIGINT, delivered BIGINT, open_to_outsiders BIGINT)"

## The countdowns of the scenario's recurring ships (WorldState.arrivals): the
## game time left, so another tickrate doesn't matter, and how many have come.
const ARRIVALS_TABLE := "CREATE TABLE IF NOT EXISTS arrivals (name TEXT PRIMARY KEY,"\
		+ " seconds_left DOUBLE PRECISION, made BIGINT)"

## Timed freight on its way (WorldState.freight), in order, with the game time left.
const FREIGHT_TABLE := "CREATE TABLE IF NOT EXISTS freight (place BIGINT PRIMARY KEY, to_id BIGINT,"\
		+ " good TEXT, units BIGINT, seconds_left DOUBLE PRECISION)"

const PLAYER_RANKS_TABLE := "CREATE TABLE IF NOT EXISTS player_ranks (player_id BIGINT, faction TEXT,"\
		+ " title TEXT, PRIMARY KEY (player_id, faction))"

## Players' merit (Merit). since_docking: the part of it earned since the last docking.
const PLAYER_MERIT_TABLE := "CREATE TABLE IF NOT EXISTS player_merit (player_id BIGINT, faction TEXT,"\
		+ " merit BIGINT, since_docking BIGINT, PRIMARY KEY (player_id, faction))"

## For the wing leader feature (documentation/wing_leaders.md, "Saves"), so that a world started
## at one slice of it can go on with the next. led_wing_orders was empty until slice 6.
const WING_TABLES := [
	PLAYER_MERIT_TABLE,
	# A wing led on a mission (objective_id) or a summons (0). Not an air group's (air_group_wings):
	# it exists for one flight.
	"CREATE TABLE IF NOT EXISTS led_wings (id BIGINT PRIMARY KEY, faction_id BIGINT, base_id BIGINT,"
			+ " objective_id BIGINT, leader_pilot_id BIGINT, payer_account_id BIGINT,"
			+ " seconds_to_pay DOUBLE PRECISION, leader_away_seconds DOUBLE PRECISION)",
	# led_seconds: how long each led a mission, which splits the leader's merit. A place below 0: its leader, or
	# somebody who led it and has left, whose time still counts.
	"CREATE TABLE IF NOT EXISTS led_wing_members (wing_id BIGINT, place BIGINT, pilot_id BIGINT,"
			+ " led_seconds DOUBLE PRECISION, PRIMARY KEY (wing_id, place))",
	# pilot_id 0: the whole wing's. kind: a LedWings.Order by name. The place (Hold here) is from body, as ShipPost's.
	"CREATE TABLE IF NOT EXISTS led_wing_orders (wing_id BIGINT, pilot_id BIGINT, kind TEXT, target_id BIGINT,"
			+ " system TEXT, body TEXT, x DOUBLE PRECISION, y DOUBLE PRECISION, z DOUBLE PRECISION,"
			+ " PRIMARY KEY (wing_id, pilot_id))",
]

const SCHEMA := [
	"CREATE TABLE IF NOT EXISTS meta (singleton BIGINT PRIMARY KEY, game_name TEXT, scenario_id TEXT,"
			+ " world_seed BIGINT, tick BIGINT, tickrate BIGINT, saved_unix BIGINT)",
	"CREATE TABLE IF NOT EXISTS mods (load_order BIGINT PRIMARY KEY, namespace TEXT, hash TEXT)",
	"CREATE TABLE IF NOT EXISTS id_counters (name TEXT PRIMARY KEY, next_id BIGINT)",
	"CREATE TABLE IF NOT EXISTS factions (id BIGINT PRIMARY KEY, name TEXT, parent_id BIGINT,"
			+ " accept_players BIGINT, accept_children BIGINT, active BIGINT, leader_id BIGINT,"
			+ " excluded_from_picture BIGINT, leader_player_id BIGINT DEFAULT 0)",
	"CREATE TABLE IF NOT EXISTS faction_members (faction_id BIGINT, place BIGINT, pilot_id BIGINT,"
			+ " PRIMARY KEY (faction_id, place))",
	"CREATE TABLE IF NOT EXISTS faction_relations (faction_id BIGINT, other_id BIGINT, stance BIGINT,"
			+ " PRIMARY KEY (faction_id, other_id))",
	"CREATE TABLE IF NOT EXISTS faction_ranks (faction_id BIGINT, place BIGINT, title TEXT,"
			+ " short_title TEXT DEFAULT '', PRIMARY KEY (faction_id, place))",
	PLAYERS_TABLE,
	PLAYER_RANKS_TABLE,
	"CREATE TABLE IF NOT EXISTS objectives (id BIGINT PRIMARY KEY, type BIGINT, description TEXT,"
			+ " issuer_id BIGINT, faction_id BIGINT, audience BIGINT, assignee_id BIGINT, slots BIGINT,"
			+ " state BIGINT, expires_tick BIGINT)",
	"CREATE TABLE IF NOT EXISTS objective_claims (objective_id BIGINT, place BIGINT, pilot_id BIGINT,"
			+ " PRIMARY KEY (objective_id, place))",
	# One row per parameter (item -1) or per item of a list parameter (item 0..n,
	# after its own row, kind "list"). A value goes in the column its kind uses.
	"CREATE TABLE IF NOT EXISTS objective_params (objective_id BIGINT, key TEXT, item BIGINT, kind TEXT,"
			+ " int_value BIGINT, text_value TEXT, x DOUBLE PRECISION, y DOUBLE PRECISION,"
			+ " z DOUBLE PRECISION, PRIMARY KEY (objective_id, key, item))",
	"CREATE TABLE IF NOT EXISTS air_group_wings (carrier_id BIGINT, place BIGINT, wing TEXT,"
			+ " PRIMARY KEY (carrier_id, place))",
	"CREATE TABLE IF NOT EXISTS air_group_pilots (carrier_id BIGINT, wing TEXT, place BIGINT, pilot_id BIGINT,"
			+ " PRIMARY KEY (carrier_id, wing, place))",
	REWARDS_TABLE,
	ARRIVALS_TABLE,
	FREIGHT_TABLE,
	MIGRATIONS_TABLE,
	PlayerJournal.TABLE,
] + WING_TABLES

## Every table a save rewrites, emptied first.
const TABLES := ["meta", "mods", "id_counters", "factions", "faction_members", "faction_relations",
		"faction_ranks", "players", "objectives", "objective_claims", "objective_params",
		"objective_rewards",
		"air_group_wings", "air_group_pilots", "arrivals", "freight", "migrations", "player_ranks",
		"player_merit", "led_wings", "led_wing_members", "led_wing_orders"]


## Saves [param galaxy]'s records into [param store] now, at server tick
## [param tick] (its game time). Waits for the write. [param objects]: the
## world's ObjectSave (WorldSaver.objects), which writes only what changed;
## none rewrites every object. [param journal]: the world's PlayerJournal
## (WorldSaver.journal), which knows where players launched from.
static func save(galaxy: Galaxy, store: SaveStore, tick: int, objects: ObjectSave = null,
		journal: PlayerJournal = null) -> Error:
	return store.transaction(statements(galaxy, store, tick, objects, journal))


## Like save, but returns at once: the rows are copied now and written on the
## store's writer thread (autosave). store.flush() waits for it.
static func queue_save(galaxy: Galaxy, store: SaveStore, tick: int, objects: ObjectSave = null,
		journal: PlayerJournal = null) -> void:
	store.queue_transaction(statements(galaxy, store, tick, objects, journal))


## Whether this game can read [param store]: empty, or saved in a format it
## knows. Any other is neither loaded nor overwritten (entry stops).
static func readable(store: SaveStore) -> bool:
	return refusal(store.get_version()) == ""


## Why this game can't go on with a save of format [param version], for the
## player, or "" (0: an empty one).
static func refusal(version: int) -> String:
	if version > FORMAT_VERSION:
		return "Saved by a newer version of the game"
	if version > 0 and version < OLDEST_FORMAT:
		return "Saved before names and ranks were kept apart (format %d): this version can't continue it" % version
	return ""


## Brings an older save in [param store] up to FORMAT_VERSION
## (FormatMigrations), first copying it beside [param save_path] when given.
## Call after readable, before load_from.
static func migrate(store: SaveStore, save_path := "") -> Error:
	return FormatMigrations.migrate(store, FormatMigrations.steps(), save_path)


## What the save in [param store] says of itself: its `meta` row (game_name,
## scenario_id, saved_unix, ...), or empty when it holds no world. Any format's,
## a newer one's too: for the list of worlds.
static func meta(store: SaveStore) -> Dictionary:
	# A new database has no tables: asking it for meta would log an SQL error.
	if store.get_version() == 0 or not store.has_table("meta"):
		return {}
	var rows := store.query("SELECT * FROM meta WHERE singleton = 1")
	return rows[0] if not rows.is_empty() else {}


## The world saved in [param store], or null when it holds none (or can't be
## read: check readable first, so a newer save isn't taken for none).
static func load_from(store: SaveStore) -> Saved:
	if not readable(store):
		push_error("WorldSave: %s" % refusal(store.get_version()))
		return null
	var m := meta(store)
	if m.is_empty():
		return null
	var saved := Saved.new()
	saved.game_name = String(m.game_name)
	saved.scenario_id = StringName(m.scenario_id)
	saved.world_seed = int(m.world_seed)
	saved.tick = int(m.tick)
	saved.tickrate = int(m.tickrate)
	saved.saved_unix = int(m.saved_unix)
	for row in store.query("SELECT namespace, hash FROM mods ORDER BY load_order"):
		saved.mods.append({"namespace": String(row.namespace), "hash": String(row.hash)})
	var counters := {}
	for row in store.query("SELECT name, next_id FROM id_counters"):
		counters[String(row.name)] = int(row.next_id)
	saved.ids = WorldIds.from_data(counters)
	saved.factions = _load_factions(store, counters.get("faction", 1))
	saved.journal = PlayerJournal.load_from(store)
	# Past the journal's players too, here rather than in its replay: the menu's
	# host logs in to these records before the world is continued.
	saved.players = PlayerRecords.from_data({
			"next_id": maxi(counters.get("player", 1), PlayerJournal.highest_player_id(saved.journal) + 1),
			"players": store.query("SELECT name, player_id, salt, hash FROM players ORDER BY player_id")})
	saved.objectives = _load_objectives(store)
	saved.air_groups = _load_air_groups(store)
	if store.has_table("arrivals"):  # Format 16 and later.
		for row in store.query("SELECT name, seconds_left, made FROM arrivals ORDER BY name"):
			saved.arrivals[String(row.name)] = ArrivalClock.new(WorldClock.at_rate(saved.tick, saved.tickrate)
					+ roundi(float(row.seconds_left) * NetworkTime.tickrate), int(row.made))
	if store.has_table("freight"):  # Format 18 and later.
		for row in store.query("SELECT to_id, good, units, seconds_left FROM freight ORDER BY place"):
			var l := TimedFreight.Load.new()
			l.to_id = int(row.to_id)
			l.good = StringName(row.good)
			l.units = int(row.units)
			l.due_tick = WorldClock.at_rate(saved.tick, saved.tickrate) + roundi(float(row.seconds_left) * NetworkTime.tickrate)
			saved.freight.append(l)
	if store.has_table("player_ranks"):  # Format 21 and later.
		for row in store.query("SELECT * FROM player_ranks ORDER BY player_id, faction"):
			saved.promotions.get_or_add(int(row.player_id), {})[String(row.faction)] = String(row.title)
	if store.has_table("player_merit"):  # Format 23 and later.
		for row in store.query("SELECT * FROM player_merit ORDER BY player_id, faction"):
			var r := Merit.Record.new()
			r.total = int(row.merit)
			r.since_docking = int(row.since_docking)
			saved.merit.get_or_add(int(row.player_id), {})[String(row.faction)] = r
	if store.has_table("led_wings"):  # Format 23 and later.
		for row in store.query("SELECT * FROM led_wings ORDER BY id"):
			var w := LedWing.new()
			w.id = int(row.id)
			w.faction_id = int(row.faction_id)
			w.base_id = int(row.base_id)
			w.objective_id = int(row.objective_id)
			w.leader_pilot_id = int(row.leader_pilot_id)
			w.payer_account_id = int(row.payer_account_id)
			w.seconds_to_pay = float(row.seconds_to_pay)
			w.leader_away_seconds = float(row.leader_away_seconds)
			for member in store.query("SELECT * FROM led_wing_members WHERE wing_id = ? ORDER BY place", [w.id]):
				if int(member.place) >= 0:
					w.members.append(int(member.pilot_id))
				if float(member.led_seconds) > 0.0:
					w.led[int(member.pilot_id)] = float(member.led_seconds)
			for given in store.query("SELECT * FROM led_wing_orders WHERE wing_id = ? ORDER BY pilot_id", [w.id]):
				if not LedWings.Order.has(String(given.kind)):
					continue  # A later version's: they form up.
				var o := WingOrder.of(LedWings.Order[String(given.kind)])
				o.target_id = int(given.target_id)
				o.system = String(given.system)
				o.body = StringName(String(given.body))
				o.place = Vector3(given.x, given.y, given.z)
				w.orders[int(given.pilot_id)] = o
			saved.led_wings[w.id] = w
	saved.objects = ObjectSave.load_from(store)
	saved.economy = EconomySave.load_from(store, counters)
	if store.has_table("migrations"):  # Format 3 and later.
		for row in store.query("SELECT name FROM migrations ORDER BY place"):
			saved.migrations.append(StringName(row.name))
	return saved


## The whole save as statements for one transaction: the schema (made once),
## every table emptied, then [param galaxy]'s rows, then its objects' changed
## rows ([param objects], see save), then its player characters' journal rows
## ([param journal], see save). Built here, on the caller's thread: plain
## values only, nothing that points back into the world.
static func statements(galaxy: Galaxy, store: SaveStore, tick: int, objects: ObjectSave = null,
		journal: PlayerJournal = null) -> Array:
	var out := []
	for sql: String in SCHEMA:
		out.append([sql])
	for table: String in TABLES:
		out.append(["DELETE FROM " + table])
	out.append(store.version_statement(FORMAT_VERSION))
	var state := galaxy.state
	# Before the counters are read: a stocked ship in a hangar has no ID yet, and
	# its rows are keyed by one (hangars #45). Once given, it keeps it.
	ShipStorage.number_stored(_objects_of(galaxy), state.ids)
	out.append(["INSERT INTO meta (singleton, game_name, scenario_id, world_seed, tick, tickrate, saved_unix)"
			+ " VALUES (1, ?, ?, ?, ?, ?, ?)", [state.game_name, String(galaxy.scenario_id), state.world_seed,
			tick, NetworkTime.tickrate, int(Time.get_unix_time_from_system())]])
	var order := 0
	for mod: Dictionary in Content.registry.signature():
		out.append(["INSERT INTO mods (load_order, namespace, hash) VALUES (?, ?, ?)",
				[order, mod.namespace, mod.hash]])
		order += 1
	var counters := state.ids.to_data()
	counters["faction"] = state.factions.to_data().next_id
	counters["player"] = state.players.to_data().next_id
	counters.merge(state.economy.counters())
	for counter: String in counters:
		out.append(["INSERT INTO id_counters (name, next_id) VALUES (?, ?)", [counter, counters[counter]]])
	_faction_rows(state.factions, out)
	for p: Dictionary in state.players.to_data().players:
		out.append(upsert_player(p))
	for player_id: int in state.promotions:
		out.append_array(upsert_ranks(player_id, state.promotions[player_id]))
	for player_id: int in state.merit:
		out.append_array(upsert_merit(player_id, state.merit[player_id]))
	for w: LedWing in state.led_wings.values():
		out.append(["INSERT INTO led_wings (id, faction_id, base_id, objective_id, leader_pilot_id, payer_account_id,"
				+ " seconds_to_pay, leader_away_seconds) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
				[w.id, w.faction_id, w.base_id, w.objective_id, w.leader_pilot_id, w.payer_account_id,
				w.seconds_to_pay, w.leader_away_seconds]])
		var others := w.led.keys().filter(func(id: int) -> bool: return not id in w.members)
		for i in range(-others.size(), w.members.size()):
			var id: int = w.members[i] if i >= 0 else others[i]
			out.append(["INSERT INTO led_wing_members (wing_id, place, pilot_id, led_seconds) VALUES (?, ?, ?, ?)",
					[w.id, i, id, w.led.get(id, 0.0)]])
		for pilot_id: int in w.orders:
			var o := w.orders[pilot_id]
			out.append(["INSERT INTO led_wing_orders (wing_id, pilot_id, kind, target_id, system, body, x, y, z)"
					+ " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", [w.id, pilot_id, String(LedWings.Order.find_key(o.kind)),
					o.target_id, o.system, String(o.body), o.place.x, o.place.y, o.place.z]])
	for o in state.objectives.all():
		_objective_rows(o, out)
	for carrier: Dictionary in state.air_groups.to_data():
		var place := 0
		for wing: Dictionary in carrier.wings:
			out.append(["INSERT INTO air_group_wings (carrier_id, place, wing) VALUES (?, ?, ?)",
					[carrier.carrier_id, place, wing.name]])
			place += 1
			var slot := 0
			for pilot_id: int in wing.pilots:
				out.append(["INSERT INTO air_group_pilots (carrier_id, wing, place, pilot_id) VALUES (?, ?, ?, ?)",
						[carrier.carrier_id, wing.name, slot, pilot_id]])
				slot += 1
	var place := 0
	for migration: StringName in state.migrations:
		out.append(["INSERT INTO migrations (name, place) VALUES (?, ?)", [String(migration), place]])
		place += 1
	for arrival: String in state.arrivals:
		out.append(["INSERT INTO arrivals (name, seconds_left, made) VALUES (?, ?, ?)",
				[arrival, float(state.arrivals[arrival].next_tick - tick) / NetworkTime.tickrate,
				state.arrivals[arrival].made]])
	for i in state.freight.size():
		var l := state.freight[i]
		out.append(["INSERT INTO freight (place, to_id, good, units, seconds_left) VALUES (?, ?, ?, ?, ?)",
				[i, l.to_id, String(l.good), l.units, float(l.due_tick - tick) / NetworkTime.tickrate]])
	out.append_array(EconomySave.statements(state.economy))
	if objects == null:
		objects = ObjectSave.new()
	out.append_array(objects.statements(WorldSpawner.capture(galaxy)))
	if journal == null:
		journal = PlayerJournal.new()
	out.append_array(journal.statements(galaxy, tick))
	return out


## Every object in [param galaxy]'s systems.
static func _objects_of(galaxy: Galaxy) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	if galaxy.zones == null:
		return out
	for system in galaxy.zones.systems():
		out.append_array(system.get_objects())
	return out


## The statements that write player [param player_id]'s earned [param ranks]
## (WorldState.promotions) over their rows.
static func upsert_ranks(player_id: int, ranks: Dictionary) -> Array:
	return ranks.keys().map(func(faction: String) -> Array:
		return ["INSERT INTO player_ranks (player_id, faction, title) VALUES (?, ?, ?) ON CONFLICT"
				+ " (player_id, faction) DO UPDATE SET title = excluded.title",
				[player_id, faction, ranks[faction]]])


## The same for their merit, [param records] (WorldState.merit).
static func upsert_merit(player_id: int, records: Dictionary) -> Array:
	return records.keys().map(func(faction: String) -> Array:
		return ["INSERT INTO player_merit (player_id, faction, merit, since_docking) VALUES (?, ?, ?, ?)"
				+ " ON CONFLICT (player_id, faction) DO UPDATE SET merit = excluded.merit,"
				+ " since_docking = excluded.since_docking",
				[player_id, faction, records[faction].total, records[faction].since_docking]])


## The statement that writes [param login] (PlayerRecords.login_of) over its
## name's row.
static func upsert_player(login: Dictionary) -> Array:
	return ["INSERT INTO players (name, player_id, salt, hash) VALUES (?, ?, ?, ?) ON CONFLICT (name)"
			+ " DO UPDATE SET player_id = excluded.player_id, salt = excluded.salt, hash = excluded.hash",
			[login.name, login.player_id, login.salt, login.hash]]


static func _faction_rows(registry: FactionRegistry, out: Array) -> void:
	for f in registry.all():
		out.append(["INSERT INTO factions (id, name, parent_id, accept_players, accept_children, active,"
				+ " leader_id, excluded_from_picture, leader_player_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
				[f.faction_id, f.resource_name,
				f.parent_faction.faction_id if f.parent_faction else FactionRegistry.NO_FACTION,
				int(f.accept_players), int(f.accept_children), int(f.active), f.leader_id,
				int(f.excluded_from_picture), f.leader_player_id]])
		for i in f.member_ids.size():
			out.append(["INSERT INTO faction_members (faction_id, place, pilot_id) VALUES (?, ?, ?)",
					[f.faction_id, i, f.member_ids[i]]])
		for i in f.ranks.size():
			out.append(["INSERT INTO faction_ranks (faction_id, place, title, short_title) VALUES (?, ?, ?, ?)",
					[f.faction_id, i, f.ranks[i], f.rank_titles[i] if i < f.rank_titles.size() else ""]])
	# One row for each pair, the lower ID first. Older saves may hold two, one each way
	# (FactionRegistry.from_data takes the worse).
	var scores := registry.scores()
	for p: Vector2i in scores:
		out.append(["INSERT INTO faction_relations (faction_id, other_id, stance) VALUES (?, ?, ?)", [p.x, p.y, scores[p]]])


static func _load_factions(store: SaveStore, next_id: int) -> FactionRegistry:
	var list: Array[Dictionary] = []
	var excluded := {}
	for row in store.query("SELECT * FROM factions ORDER BY id"):
		var id := int(row.id)
		var members := store.query("SELECT pilot_id FROM faction_members WHERE faction_id = ? ORDER BY place", [id])
		var ranks := store.query("SELECT title, short_title FROM faction_ranks WHERE faction_id = ? ORDER BY place", [id])
		var titles: Array = ranks.map(func(r: Dictionary) -> String: return String(r.short_title))
		if titles.all(func(t: String) -> bool: return t.is_empty()):
			titles = []  # It has none (Faction.rank_titles).
		var relations := {}
		for r in store.query("SELECT other_id, stance FROM faction_relations WHERE faction_id = ? ORDER BY other_id", [id]):
			relations[int(r.other_id)] = int(r.stance)
		list.append({"id": id, "name": String(row.name), "parent_id": int(row.parent_id),
				"accept_players": bool(row.accept_players), "accept_children": bool(row.accept_children),
				"active": bool(row.active), "leader_id": int(row.leader_id),
				"leader_player_id": int(row.leader_player_id),
				"member_ids": members.map(func(m: Dictionary) -> int: return int(m.pilot_id)),
				"relations": relations,
				"ranks": PackedStringArray(ranks.map(func(r: Dictionary) -> String: return String(r.title))),
				"rank_titles": PackedStringArray(titles)})
		excluded[id] = bool(row.excluded_from_picture)
	var registry := FactionRegistry.from_data({"next_id": next_id, "factions": list})
	for id: int in excluded:
		registry.get_by_id(id).excluded_from_picture = excluded[id]
	return registry


static func _objective_rows(o: Objective, out: Array) -> void:
	out.append(["INSERT INTO objectives (id, type, description, issuer_id, faction_id, audience, assignee_id,"
			+ " slots, state, expires_tick) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
			[o.id, o.type, o.description, o.issuer_id, o.faction_id, o.audience, o.assignee_id, o.slots,
			o.state, o.expires_tick]])
	if o.reward > 0:
		out.append(["INSERT INTO objective_rewards (objective_id, reward, payer_account_id, units, delivered,"
				+ " open_to_outsiders) VALUES (?, ?, ?, ?, ?, ?)",
				[o.id, o.reward, o.payer_account_id, o.units, o.delivered, int(o.open_to_outsiders)]])
	for i in o.claims.size():
		out.append(["INSERT INTO objective_claims (objective_id, place, pilot_id) VALUES (?, ?, ?)",
				[o.id, i, o.claims[i]]])
	for key: String in o.params:
		var value: Variant = o.params[key]
		if value is Array:
			out.append(_param_row(o.id, key, -1, "list", value.size(), "", Vector3.ZERO))
			for i in (value as Array).size():
				var item := _param(o.id, key, i, value[i])
				if item.is_empty():
					continue
				out.append(item)
		else:
			var row := _param(o.id, key, -1, value)
			if not row.is_empty():
				out.append(row)


## One parameter's row, or [] (logged) for a kind a save can't hold.
static func _param(objective_id: int, key: String, item: int, value: Variant) -> Array:
	match typeof(value):
		TYPE_BOOL:
			return _param_row(objective_id, key, item, "bool", int(value), "", Vector3.ZERO)
		TYPE_INT:
			return _param_row(objective_id, key, item, "int", value, "", Vector3.ZERO)
		TYPE_FLOAT:
			return _param_row(objective_id, key, item, "float", 0, "", Vector3(value, 0.0, 0.0))
		TYPE_STRING:
			return _param_row(objective_id, key, item, "string", 0, value, Vector3.ZERO)
		TYPE_STRING_NAME:
			return _param_row(objective_id, key, item, "name", 0, String(value), Vector3.ZERO)
		TYPE_NODE_PATH:
			return _param_row(objective_id, key, item, "path", 0, String(value), Vector3.ZERO)
		TYPE_VECTOR3:
			return _param_row(objective_id, key, item, "vector3", 0, "", value)
	push_error("WorldSave: objective %d's %s is a %s, which saves don't keep" % [objective_id, key,
			type_string(typeof(value))])
	return []


static func _param_row(objective_id: int, key: String, item: int, kind: String, int_value: int,
		text_value: String, v: Vector3) -> Array:
	return ["INSERT INTO objective_params (objective_id, key, item, kind, int_value, text_value, x, y, z)"
			+ " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", [objective_id, key, item, kind, int_value, text_value,
			v.x, v.y, v.z]]


static func _param_value(row: Dictionary) -> Variant:
	match String(row.kind):
		"bool": return bool(row.int_value)
		"int": return int(row.int_value)
		"float": return float(row.x)
		"string": return String(row.text_value)
		"name": return StringName(row.text_value)
		"path": return NodePath(row.text_value)
		"vector3": return Vector3(float(row.x), float(row.y), float(row.z))
	return null


static func _load_objectives(store: SaveStore) -> Array[Objective]:
	var out: Array[Objective] = []
	var rewards := {}
	if store.has_table("objective_rewards"):  # Format 12 and later.
		for row in store.query("SELECT * FROM objective_rewards"):
			rewards[int(row.objective_id)] = row
	for row in store.query("SELECT * FROM objectives ORDER BY id"):
		row.merge(rewards.get(int(row.id), {}))
		var o := Objective.from_data(row)
		o.id = int(row.id)
		var claims := store.query("SELECT pilot_id FROM objective_claims WHERE objective_id = ? ORDER BY place", [o.id])
		o.claims.assign(claims.map(func(c: Dictionary) -> int: return int(c.pilot_id)))
		var params := {}
		for p in store.query("SELECT * FROM objective_params WHERE objective_id = ? ORDER BY key, item", [o.id]):
			var key := String(p.key)
			if String(p.kind) == "list":
				params[key] = []
			elif int(p.item) >= 0:
				(params[key] as Array).append(_param_value(p))
			else:
				params[key] = _param_value(p)
		o.params = params
		out.append(o)
	return out


static func _load_air_groups(store: SaveStore) -> AirGroups:
	var data := []
	var by_carrier := {}
	for row in store.query("SELECT carrier_id, wing FROM air_group_wings ORDER BY carrier_id, place"):
		var carrier_id := int(row.carrier_id)
		if not by_carrier.has(carrier_id):
			by_carrier[carrier_id] = {"carrier_id": carrier_id, "wings": []}
			data.append(by_carrier[carrier_id])
		var pilots := store.query("SELECT pilot_id FROM air_group_pilots WHERE carrier_id = ? AND wing = ? ORDER BY place",
				[carrier_id, row.wing])
		by_carrier[carrier_id].wings.append({"name": String(row.wing),
				"pilots": pilots.map(func(p: Dictionary) -> int: return int(p.pilot_id))})
	return AirGroups.from_data(data)


## A world as read from a save: its records, apart from any Galaxy.
class Saved:
	extends RefCounted
	var game_name := ""
	var scenario_id: StringName
	var world_seed := 0
	## The server tick it was saved at: its game time (Kepler time is
	## System.seconds_at of it). Restored by WorldClock, not by restore().
	var tick := 0
	var tickrate := 0
	var saved_unix := 0
	## ContentRegistry.signature() when it was saved.
	var mods: Array = []
	var ids: WorldIds
	var factions: FactionRegistry
	var players: PlayerRecords
	var promotions: Dictionary[int, Dictionary] = {}
	var merit: Dictionary[int, Dictionary] = {}
	var led_wings: Dictionary[int, LedWing] = {}
	var objectives: Array[Objective] = []
	var air_groups: AirGroups
	## When its recurring ships come next (WorldState.arrivals), in this game's ticks.
	var arrivals: Dictionary[String, ArrivalClock] = {}
	## Its timed freight on the way (WorldState.freight), due in this game's ticks.
	var freight: Array[TimedFreight.Load] = []
	## Its objects (records) and what their tables hold; null for a format 1
	## save, which kept none.
	var objects: ObjectSave
	## The content migrations applied to it, in order (ContentMigrations).
	var migrations: Array[StringName] = []
	## Where its player characters are (PlayerJournal), possibly written after
	## the rest; Galaxy.continue_world replays them over the records.
	var journal: Array[PlayerJournal.Entry] = []
	## Its money (EconomySave); its history stays in the database.
	var economy := Economy.new()

	## Puts these records into [param galaxy]. [param with_object_records]
	## false leaves out what points at objects (objectives, air groups): for a
	## save that kept no objects (format 1), whose objects come from its
	## scenario, and those come with them.
	func restore(galaxy: Galaxy, with_object_records := true) -> void:
		galaxy.game_name = game_name
		galaxy.scenario_id = scenario_id
		galaxy.state.world_seed = world_seed
		galaxy.factions = factions
		galaxy.state.players = players
		galaxy.state.promotions = promotions
		galaxy.state.merit = merit
		galaxy.ids = ids  # Hands the counter to the objective board too.
		galaxy.state.migrations = migrations
		galaxy.state.economy = economy
		galaxy.state.arrivals = arrivals
		galaxy.state.freight = freight
		if with_object_records:
			galaxy.state.objectives = ObjectiveBoard.restored(ids, objectives)
			galaxy.state.air_groups = air_groups
			galaxy.state.led_wings = led_wings  # Its pilots are among the objects, its order an objective.

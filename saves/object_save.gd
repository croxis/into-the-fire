class_name ObjectSave
extends RefCounted
## A world's objects (ObjectRecord) in its save (saves slice 4, #39): one
## `objects` row each and one table per component, keyed by object ID. A
## component without a row (or whose table an older save lacks) loads as null:
## its scene's defaults. Portable SQL as WorldSave: BIGINT, TEXT and DOUBLE
## PRECISION, vectors split into columns, booleans 0 and 1.
##
## One of these belongs to a saved world (WorldSaver.objects): it remembers the
## rows it last wrote, so a save writes only those that changed, and autosave
## costs what changed rather than the whole world. Until it knows what the
## database holds (a new world, or a write that failed: forget), a save
## rewrites every object table.
##
## A destroyed station or gate (ObjectRecord.lasting) stays as a tombstone,
## `destroyed` 1 and no component rows; a ship's rows go (owner, 2026-12-19).
## It remembers its world's tombstones, so a full rewrite keeps them, and a
## new world's first save drops an old world's.

## What each hold has (CargoHold.contents), one row per good: 0 units for a good
## it wants and has none of, so no rows at all means a hold no save has known.
const CARGO_TABLE := "CREATE TABLE IF NOT EXISTS object_cargo (object_id BIGINT, good_id TEXT, units BIGINT,"\
		+ " PRIMARY KEY (object_id, good_id))"

## Whose cargo is, and what they paid (CargoHold.lots; format 19, #97). Units of
## object_cargo in no lot are the ship's owner's, at the normal price: all of an older save's.
const LOTS_TABLE := "CREATE TABLE IF NOT EXISTS object_cargo_lots (object_id BIGINT, good_id TEXT,"\
		+ " payer BIGINT, payer_id BIGINT, buyer_id BIGINT, units BIGINT, paid BIGINT,"\
		+ " PRIMARY KEY (object_id, good_id, payer, payer_id, buyer_id))"

## Hangars (#45): where a ship kept in one is (its carrier, the hangar's node
## name, its place, oldest first); each carrier's hangars a save knows (none:
## stocked from the scene); and the ships based out of each, keeping a space.
const HANGAR_TABLES := [
	"CREATE TABLE IF NOT EXISTS object_stowed (object_id BIGINT PRIMARY KEY, carrier_id BIGINT, hangar TEXT,"
			+ " place BIGINT)",
	"CREATE TABLE IF NOT EXISTS object_hangars (object_id BIGINT, hangar TEXT, PRIMARY KEY (object_id, hangar))",
	"CREATE TABLE IF NOT EXISTS object_hangar_out (object_id BIGINT, hangar TEXT, ship_id BIGINT,"
			+ " PRIMARY KEY (object_id, hangar, ship_id))",
]

## Replacements on their way to a hangar (#48, format 11), in order (place 0
## is coming now): the type, its owning faction, whether it is paid for and the
## game seconds since. No rows: none on the way.
const REPLACING_TABLE := "CREATE TABLE IF NOT EXISTS object_hangar_replacing (object_id BIGINT, hangar TEXT,"\
		+ " place BIGINT, content_id TEXT, faction_id BIGINT, paid BIGINT, elapsed DOUBLE PRECISION,"\
		+ " cover_faction_id BIGINT DEFAULT 0,"\
		+ " PRIMARY KEY (object_id, hangar, place))"

## Ownership (#46, format 9): who owns a ship (a faction or a pilot), whom it
## is assigned to and where it is based; and the pilots let fly it. No row: its
## faction's, nobody assigned (ShipOwnership.resolve).
const OWNER_TABLES := [
	"CREATE TABLE IF NOT EXISTS object_owner (object_id BIGINT PRIMARY KEY, owner_faction_id BIGINT,"
			+ " owner_pilot_id BIGINT, assigned_pilot_id BIGINT, home_id BIGINT)",
	"CREATE TABLE IF NOT EXISTS object_access (object_id BIGINT, pilot_id BIGINT,"
			+ " PRIMARY KEY (object_id, pilot_id))",
]

## A ship's captain and who may use its consoles (economy slice 7a, #35,
## format 13; the crew list is object_access). No row: no captain yet (found
## when asked, ShipCaptain) and anyone of its side.
const CAPTAIN_TABLE := "CREATE TABLE IF NOT EXISTS object_captain (object_id BIGINT PRIMARY KEY,"\
		+ " captain_pilot_id BIGINT, access BIGINT, access_min_rank BIGINT)"

## Players' ships and the players let in, by player ID (owner 2026-12-22,
## format 14), which outlives each life: object_owner and object_access keep
## NPCs by pilot ID. No row: none.
const PLAYER_OWNER_TABLES := [
	"CREATE TABLE IF NOT EXISTS object_owner_player (object_id BIGINT PRIMARY KEY, player_id BIGINT)",
	"CREATE TABLE IF NOT EXISTS object_access_players (object_id BIGINT, player_id BIGINT,"
			+ " PRIMARY KEY (object_id, player_id))",
]

## Production (economy slice 4, #32, format 10): each module's place among its
## object's Production components, its recipe and its cycle under way. No row:
## a cycle starts afresh.
const PRODUCTION_TABLE := "CREATE TABLE IF NOT EXISTS object_production (object_id BIGINT, place BIGINT,"\
		+ " recipe TEXT, running BIGINT, elapsed DOUBLE PRECISION, PRIMARY KEY (object_id, place))"

## Hacked transponders (#61, format 15): the faction a ship pretends to be of,
## and whether its cover is blown. No row: none fitted.
const TRANSPONDER_TABLE := "CREATE TABLE IF NOT EXISTS object_transponder (object_id BIGINT PRIMARY KEY,"\
		+ " cover_faction_id BIGINT, blown BIGINT)"

## Dumped cargo (#62, format 17): the game tick each container is gone. Its goods
## are in object_cargo, its place in object_rails or object_motion.
const ADRIFT_TABLE := "CREATE TABLE IF NOT EXISTS object_adrift (object_id BIGINT PRIMARY KEY,"\
		+ " expires_tick BIGINT)"

## Where ships are stationed (ShipPost, format 22). No row: nowhere.
const POST_TABLE := "CREATE TABLE IF NOT EXISTS object_post (object_id BIGINT PRIMARY KEY, system TEXT,"\
		+ " body_id TEXT, ox DOUBLE PRECISION, oy DOUBLE PRECISION, oz DOUBLE PRECISION)"

const SCHEMA := [
	"CREATE TABLE IF NOT EXISTS objects (id BIGINT PRIMARY KEY, kind TEXT, content_id TEXT, name TEXT,"
			+ " system TEXT, faction_id BIGINT, invulnerable BIGINT, survives_zero_hull BIGINT,"
			+ " hull_lost BIGINT, excluded_from_picture BIGINT, destroyed BIGINT)",
	"CREATE TABLE IF NOT EXISTS object_motion (object_id BIGINT PRIMARY KEY,"
			+ " px DOUBLE PRECISION, py DOUBLE PRECISION, pz DOUBLE PRECISION,"
			+ " qx DOUBLE PRECISION, qy DOUBLE PRECISION, qz DOUBLE PRECISION, qw DOUBLE PRECISION,"
			+ " vx DOUBLE PRECISION, vy DOUBLE PRECISION, vz DOUBLE PRECISION,"
			+ " wx DOUBLE PRECISION, wy DOUBLE PRECISION, wz DOUBLE PRECISION)",
	"CREATE TABLE IF NOT EXISTS object_hull (object_id BIGINT PRIMARY KEY, hull BIGINT)",
	"CREATE TABLE IF NOT EXISTS object_systems (object_id BIGINT, place BIGINT, points DOUBLE PRECISION,"
			+ " PRIMARY KEY (object_id, place))",
	"CREATE TABLE IF NOT EXISTS object_rails (object_id BIGINT PRIMARY KEY, body_id TEXT,"
			+ " ox DOUBLE PRECISION, oy DOUBLE PRECISION, oz DOUBLE PRECISION,"
			+ " qx DOUBLE PRECISION, qy DOUBLE PRECISION, qz DOUBLE PRECISION, qw DOUBLE PRECISION)",
	"CREATE TABLE IF NOT EXISTS object_jump_drive (object_id BIGINT PRIMARY KEY, target BIGINT,"
			+ " since_tick BIGINT, direction BIGINT)",
	CARGO_TABLE,
	"CREATE TABLE IF NOT EXISTS object_crew (pilot_id BIGINT PRIMARY KEY, object_id BIGINT, place BIGINT,"
			+ " name TEXT, faction_id BIGINT, rank BIGINT, on_duty BIGINT, wing TEXT, wing_carrier_id BIGINT,"
			+ " seat TEXT, wing_commander BIGINT DEFAULT 0)",
	"CREATE INDEX IF NOT EXISTS object_crew_by_object ON object_crew (object_id)",
] + HANGAR_TABLES + OWNER_TABLES + [PRODUCTION_TABLE, REPLACING_TABLE, CAPTAIN_TABLE, TRANSPONDER_TABLE,
		ADRIFT_TABLE, LOTS_TABLE, POST_TABLE] + PLAYER_OWNER_TABLES

## Each table's columns, in insert order; the first is the object's ID.
const COLUMNS := {
	"objects": ["id", "kind", "content_id", "name", "system", "faction_id", "invulnerable",
			"survives_zero_hull", "hull_lost", "excluded_from_picture", "destroyed"],
	"object_motion": ["object_id", "px", "py", "pz", "qx", "qy", "qz", "qw", "vx", "vy", "vz", "wx", "wy", "wz"],
	"object_hull": ["object_id", "hull"],
	"object_systems": ["object_id", "place", "points"],
	"object_rails": ["object_id", "body_id", "ox", "oy", "oz", "qx", "qy", "qz", "qw"],
	"object_jump_drive": ["object_id", "target", "since_tick", "direction"],
	"object_cargo": ["object_id", "good_id", "units"],
	"object_cargo_lots": ["object_id", "good_id", "payer", "payer_id", "buyer_id", "units", "paid"],
	"object_crew": ["object_id", "pilot_id", "place", "name", "faction_id", "rank", "on_duty", "wing",
			"wing_carrier_id", "seat", "wing_commander"],
	"object_stowed": ["object_id", "carrier_id", "hangar", "place"],
	"object_hangars": ["object_id", "hangar"],
	"object_hangar_out": ["object_id", "hangar", "ship_id"],
	"object_owner": ["object_id", "owner_faction_id", "owner_pilot_id", "assigned_pilot_id", "home_id"],
	"object_access": ["object_id", "pilot_id"],
	"object_captain": ["object_id", "captain_pilot_id", "access", "access_min_rank"],
	"object_owner_player": ["object_id", "player_id"],
	"object_access_players": ["object_id", "player_id"],
	"object_production": ["object_id", "place", "recipe", "running", "elapsed"],
	"object_hangar_replacing": ["object_id", "hangar", "place", "content_id", "faction_id", "paid", "elapsed",
			"cover_faction_id"],
	"object_transponder": ["object_id", "cover_faction_id", "blown"],
	"object_adrift": ["object_id", "expires_tick"],
	"object_post": ["object_id", "system", "body_id", "ox", "oy", "oz"],
}

## The component tables, each keyed by object_id.
const COMPONENTS := ["object_motion", "object_hull", "object_systems", "object_rails", "object_jump_drive",
		"object_cargo", "object_cargo_lots", "object_crew", "object_stowed", "object_hangars", "object_hangar_out",
		"object_owner", "object_access", "object_production", "object_hangar_replacing", "object_captain",
		"object_owner_player", "object_access_players", "object_transponder",
		"object_adrift", "object_post"]

## What the last load read: the objects still in the world (not tombstones).
var records: Array[ObjectRecord] = []

## Object ID -> {table: rows}: what the database holds, as last written.
var _written := {}
## Object ID -> whether it stays as a tombstone once gone (ObjectRecord.lasting).
var _lasting := {}
## Object ID -> rows: loaded but not built (its content or system is missing,
## a mod removed). Left in the save as they are, for a boot that can build them.
var _unbuilt := {}
## IDs in _unbuilt the database doesn't hold yet (a content migration added
## them, #40): the next save inserts them.
var _unbuilt_unsaved := {}
## Object ID -> its objects row, destroyed: this world's tombstones. A new
## world has none, so its first save drops an old world's (whose IDs its own
## may reuse).
var _tombstones := {}
## Until the database's rows are known, a save rewrites every object table.
var _full := true
## IDs loaded but gone since that save (drop): never built, and not kept as
## unbuilt either, so the next save deletes their rows.
var _dropped := {}


## The statements that bring the database's object tables up to
## [param objects] (every object in the world now, WorldSpawner.capture):
## the schema, then only the rows that changed since the last save, for one
## transaction with the world's other records. Plain values only: safe to
## hand to the writer thread.
func statements(objects: Array[ObjectRecord]) -> Array:
	var out := []
	for sql: String in SCHEMA:
		out.append([sql])
	# Deletes before inserts: a pilot moved between ships keeps their row's key.
	var deletes := []
	var inserts := []
	# What it last wrote, for finding who's gone; a full rewrite compares the
	# rows with none, since it deletes them all first.
	var known := _written
	if _full:
		for table: String in ["objects"] + COMPONENTS:
			deletes.append(["DELETE FROM " + table])
		_written = {}
		for id: int in _unbuilt:
			_insert_all(_unbuilt[id], inserts)
		_unbuilt_unsaved.clear()
		for id: int in _tombstones:
			inserts.append([_insert_sql("objects"), _tombstones[id]])
	for id: int in _unbuilt_unsaved:
		_insert_all(_unbuilt[id], inserts)
	_unbuilt_unsaved.clear()
	var seen := {}
	for record in objects:
		var id := record.object_id
		seen[id] = true
		_lasting[id] = record.lasting()
		var rows := _rows_of(record)
		var had: Dictionary = _written.get(id, {})
		for table: String in COLUMNS:
			var now: Array = rows.get(table, [])
			var before: Array = had.get(table, [])
			if now == before:
				continue
			if not before.is_empty():
				deletes.append(["DELETE FROM %s WHERE %s = ?" % [table, COLUMNS[table][0]], [id]])
			for row: Array in now:
				inserts.append([_insert_sql(table), row])
		_written[id] = rows
	for id: int in known.keys():
		if seen.has(id):
			continue
		var had: Dictionary = known[id]
		if not _full:
			for table: String in COMPONENTS:
				if not (had.get(table, []) as Array).is_empty():
					deletes.append(["DELETE FROM %s WHERE object_id = ?" % table, [id]])
			deletes.append(["DELETE FROM objects WHERE id = ?", [id]])
		if _lasting.get(id, false):
			var tombstone: Array = (had.objects[0] as Array).duplicate()
			tombstone[-1] = 1
			_tombstones[id] = tombstone
			inserts.append([_insert_sql("objects"), tombstone])
		_written.erase(id)
		_lasting.erase(id)
	_full = false
	return out + deletes + inserts


## How many objects (not tombstones) the last save wrote or the load read.
func size() -> int:
	return _written.size()


## A write of the last statements failed (rolled back): what the database
## holds is unknown, so the next save rewrites every object table.
func forget() -> void:
	_full = true


## [param objects] were built from the loaded records: which stay as
## tombstones once gone (whether one is a station comes from its scene, not
## its rows). A loaded record not among them couldn't be built (its content or
## system is missing): its rows stay in the save as they are. One the save
## doesn't hold yet (a content migration added it) is written by the next save,
## so the migration marked applied never loses it. [param stowed]: the loaded
## records put back in their hangars (ShipStorage.put_all), which are in the
## world too, as records.
func note_built(objects: Array[SpaceObject], stowed: Array[ObjectRecord] = []) -> void:
	var built := {}
	for object in objects:
		built[object.ship_id] = true
		_lasting[object.ship_id] = object.get_component(DumpedCargo) == null \
				and (not (object is Ship) or (object as Ship).is_station)
	for record in stowed:
		built[record.object_id] = true
		_lasting[record.object_id] = false
	for record in records:
		var id := record.object_id
		if not built.has(id) and not _written.has(id):
			_unbuilt[id] = _rows_of(record)
			_unbuilt_unsaved[id] = true
	for id: int in _written.keys():
		if not built.has(id) and not _dropped.has(id):
			_unbuilt[id] = _written[id]
			_written.erase(id)


## The loaded object [param id] is gone since this save was written (the
## journal says a player docked it, #41): it is taken out of [member records],
## so it is not built, and the next save deletes its rows.
func drop(id: int) -> void:
	records.assign(records.filter(func(r: ObjectRecord) -> bool: return r.object_id != id))
	_dropped[id] = true


static func _insert_all(rows: Dictionary, inserts: Array) -> void:
	for table: String in rows:
		for row: Array in rows[table]:
			inserts.append([_insert_sql(table), row])


## The objects saved in [param store], with their records in [member records]
## and itself ready to save only what changes; null when the save holds no
## objects table (an older save: its objects come from its scenario).
static func load_from(store: SaveStore) -> ObjectSave:
	if not store.has_table("objects"):
		return null
	var loaded := ObjectSave.new()
	var by_id := {}
	for row in store.query("SELECT * FROM objects ORDER BY id"):
		if int(row.destroyed):
			# A tombstone: gone for good, kept as it is.
			loaded._tombstones[int(row.id)] = (COLUMNS.objects as Array).map(func(c: String) -> Variant: return row[c])
			continue
		var r := ObjectRecord.new()
		r.object_id = int(row.id)
		r.kind = StringName(row.kind)
		r.content_id = StringName(row.content_id)
		r.name = String(row.name)
		r.system = StringName(row.system)
		r.faction_id = int(row.faction_id)
		r.invulnerable = bool(row.invulnerable)
		r.survives_zero_hull = bool(row.survives_zero_hull)
		r.hull_lost = bool(row.hull_lost)
		r.excluded_from_picture = bool(row.excluded_from_picture)
		by_id[r.object_id] = r
		loaded.records.append(r)
	var motion_rows := {}
	for row in _rows(store, "object_motion", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			motion_rows[r.object_id] = [[r.object_id]]
			for column: String in COLUMNS["object_motion"].slice(1):
				motion_rows[r.object_id][0].append(float(row[column]))
			r.motion = ObjectRecord.Motion.new()
			r.motion.position = Vector3(row.px, row.py, row.pz)
			r.motion.basis = Basis(Quaternion(row.qx, row.qy, row.qz, row.qw))
			r.motion.linear_velocity = Vector3(row.vx, row.vy, row.vz)
			r.motion.angular_velocity = Vector3(row.wx, row.wy, row.wz)
	for row in _rows(store, "object_hull", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.health = ObjectRecord.Hull.new()
			r.health.hull = int(row.hull)
	for row in _rows(store, "object_systems", "object_id, place"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			if r.health == null:  # No hull row: the scene's hull, these systems.
				r.health = ObjectRecord.Hull.new()
				r.health.hull = -1
			r.health.system_points.append(float(row.points))
	for row in _rows(store, "object_rails", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.rails = ObjectRecord.Rails.new()
			r.rails.body_id = StringName(row.body_id)
			r.rails.offset = Vector3(row.ox, row.oy, row.oz)
			if row.get("qw") != null:  # Null: a save from before format 7.
				r.rails.turn = Quaternion(row.qx, row.qy, row.qz, row.qw)
	for row in _rows(store, "object_jump_drive", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.jump_drive = ObjectRecord.Drive.new()
			r.jump_drive.target = int(row.target)
			r.jump_drive.since_tick = int(row.since_tick)
			r.jump_drive.direction = int(row.direction)
	for row in _rows(store, "object_cargo", "object_id, good_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			if r.cargo == null:
				r.cargo = ObjectRecord.Cargo.new()
			r.cargo.units[StringName(row.good_id)] = int(row.units)
	for row in _rows(store, "object_cargo_lots", "object_id, good_id, payer, payer_id, buyer_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.cargo:
			r.cargo.lots.append(CargoLot.of(int(row.payer) as CargoLot.Payer, int(row.payer_id), int(row.buyer_id)) \
					.with(StringName(row.good_id), int(row.units), int(row.paid)))
	for row in _rows(store, "object_crew", "object_id, place"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			var c := ObjectRecord.Crew.new()
			c.pilot_id = int(row.pilot_id)
			c.name = String(row.name)
			c.faction_id = int(row.faction_id)
			c.rank = int(row.rank)
			c.on_duty = bool(row.on_duty)
			c.wing = String(row.wing)
			c.wing_carrier_id = int(row.wing_carrier_id)
			c.seat = NodePath(String(row.seat))
			c.wing_commander = bool(row.wing_commander)
			r.crew.append(c)
	for row in _rows(store, "object_stowed", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.stowed = ObjectRecord.Stowed.new()
			r.stowed.carrier_id = int(row.carrier_id)
			r.stowed.hangar = StringName(row.hangar)
			r.stowed.place = int(row.place)
	for row in _rows(store, "object_hangars", "object_id, hangar"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			if r.hangars == null:
				r.hangars = ObjectRecord.Hangars.new()
			r.hangars.based_out[StringName(row.hangar)] = PackedInt64Array()
	for row in _rows(store, "object_hangar_out", "object_id, hangar, ship_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.hangars and r.hangars.based_out.has(StringName(row.hangar)):
			var ids: PackedInt64Array = r.hangars.based_out[StringName(row.hangar)]
			ids.append(int(row.ship_id))  # A packed array is a copy: put it back.
			r.hangars.based_out[StringName(row.hangar)] = ids
	for row in _rows(store, "object_hangar_replacing", "object_id, hangar, place"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.hangars and r.hangars.based_out.has(StringName(row.hangar)):
			var on_way := ObjectRecord.Replacement.new()
			on_way.content_id = StringName(row.content_id)
			on_way.faction_id = int(row.faction_id)
			on_way.paid = bool(row.paid)
			on_way.elapsed = float(row.elapsed)
			on_way.cover_faction_id = int(row.cover_faction_id)
			var list: Array = r.hangars.replacing.get_or_add(StringName(row.hangar), [])
			list.append(on_way)
	for row in _rows(store, "object_transponder", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.transponder = ObjectRecord.Cover.new()
			r.transponder.faction_id = int(row.cover_faction_id)
			r.transponder.blown = bool(row.blown)
	for row in _rows(store, "object_adrift", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.adrift = ObjectRecord.Adrift.new()
			r.adrift.expires_tick = int(row.expires_tick)
	for row in _rows(store, "object_post", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.post = ShipPost.at(StringName(row.system), StringName(row.body_id), Vector3(row.ox, row.oy, row.oz))
	for row in _rows(store, "object_owner", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			r.ownership = ShipOwnership.new()
			r.ownership.owner_faction_id = int(row.owner_faction_id)
			r.ownership.owner_pilot_id = int(row.owner_pilot_id)
			r.ownership.assigned_pilot_id = int(row.assigned_pilot_id)
			r.ownership.home_id = int(row.home_id)
	for row in _rows(store, "object_access", "object_id, pilot_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.ownership:
			r.ownership.allowed.append(int(row.pilot_id))
	for row in _rows(store, "object_owner_player", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.ownership:
			r.ownership.owner_player_id = int(row.player_id)
	for row in _rows(store, "object_access_players", "object_id, player_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.ownership:
			r.ownership.allowed_players.append(int(row.player_id))
	for row in _rows(store, "object_captain", "object_id"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r and r.ownership:
			r.ownership.captain_pilot_id = int(row.captain_pilot_id)
			r.ownership.access = int(row.access) as ShipOwnership.Access
			r.ownership.access_min_rank = int(row.access_min_rank)
	for row in _rows(store, "object_production", "object_id, place"):
		var r: ObjectRecord = by_id.get(int(row.object_id))
		if r:
			var cycle := ObjectRecord.Cycle.new()
			cycle.place = int(row.place)
			cycle.recipe = StringName(row.recipe)
			cycle.running = bool(row.running)
			cycle.elapsed = float(row.elapsed)
			r.production.append(cycle)
	# What it holds now, in the form a save compares with. Tombstones aren't
	# remembered: never touched again.
	for r in loaded.records:
		loaded._written[r.object_id] = _rows_of(r)
		# As read, not as rebuilt from the record (a quaternion through a
		# Basis and back isn't bit-exact). A built node turns it once more,
		# so its first save rewrites its motion row; later ones compare equal.
		if motion_rows.has(r.object_id) and r.rails == null:
			loaded._written[r.object_id]["object_motion"] = motion_rows[r.object_id]
	loaded._full = false
	return loaded


## Every row of [param table], or none when an older save lacks it.
static func _rows(store: SaveStore, table: String, order: String) -> Array[Dictionary]:
	if not store.has_table(table):
		return []
	return store.query("SELECT * FROM %s ORDER BY %s" % [table, order])


static func _insert_sql(table: String) -> String:
	var columns: Array = COLUMNS[table]
	var marks := []
	marks.resize(columns.size())
	marks.fill("?")
	return "INSERT INTO %s (%s) VALUES (%s)" % [table, ", ".join(columns), ", ".join(marks)]


## [param r] as rows, table -> Array of rows in COLUMNS order; a table it has
## nothing in is left out.
static func _rows_of(r: ObjectRecord) -> Dictionary:
	var id := r.object_id
	var out := {
		"objects": [[id, String(r.kind), String(r.content_id), r.name, String(r.system), r.faction_id,
				int(r.invulnerable), int(r.survives_zero_hull), int(r.hull_lost),
				int(r.excluded_from_picture), 0]],
	}
	# On rails, the rails place it: a motion row would change every save.
	if r.motion and r.rails == null:
		var p := r.motion.position
		var q := r.motion.basis.get_rotation_quaternion()
		var v := r.motion.linear_velocity
		var w := r.motion.angular_velocity
		out["object_motion"] = [[id, p.x, p.y, p.z, q.x, q.y, q.z, q.w, v.x, v.y, v.z, w.x, w.y, w.z]]
	if r.health:
		if r.health.hull >= 0:
			out["object_hull"] = [[id, r.health.hull]]
		var systems := []
		for i in r.health.system_points.size():
			systems.append([id, i, float(r.health.system_points[i])])
		if not systems.is_empty():
			out["object_systems"] = systems
	if r.rails:
		var row := [id, String(r.rails.body_id), r.rails.offset.x, r.rails.offset.y, r.rails.offset.z]
		var turn: Variant = r.rails.turn
		row.append_array([null, null, null, null] if turn == null else [turn.x, turn.y, turn.z, turn.w])
		out["object_rails"] = [row]
	if r.jump_drive:
		out["object_jump_drive"] = [[id, r.jump_drive.target, r.jump_drive.since_tick, r.jump_drive.direction]]
	if r.cargo and not r.cargo.units.is_empty():
		var goods: Array = r.cargo.units.keys().map(func(good: StringName) -> String: return String(good))
		goods.sort()  # In one order, so an unchanged hold compares equal.
		out["object_cargo"] = goods.map(
				func(good: String) -> Array: return [id, good, r.cargo.units[StringName(good)]])
		if not r.cargo.lots.is_empty():
			out["object_cargo_lots"] = r.cargo.lots.map(func(lot: CargoLot) -> Array:
				return [id, String(lot.good_id), lot.payer, lot.payer_id, lot.buyer_id, lot.units, lot.paid])
	var crew := []
	for i in r.crew.size():
		var c := r.crew[i]
		crew.append([id, c.pilot_id, i, c.name, c.faction_id, c.rank, int(c.on_duty), c.wing,
				c.wing_carrier_id, String(c.seat), int(c.wing_commander)])
	if not crew.is_empty():
		out["object_crew"] = crew
	if r.stowed:
		out["object_stowed"] = [[id, r.stowed.carrier_id, String(r.stowed.hangar), r.stowed.place]]
	if r.hangars:
		var names: Array = r.hangars.based_out.keys().map(func(h: StringName) -> String: return String(h))
		names.sort()
		out["object_hangars"] = names.map(func(h: String) -> Array: return [id, h])
		var spaces := []
		for h: String in names:
			for ship_id in r.hangars.based_out[StringName(h)]:
				spaces.append([id, h, ship_id])
		if not spaces.is_empty():
			out["object_hangar_out"] = spaces
		var replacing := []
		for h: String in names:
			var list: Array = r.hangars.replacing.get(StringName(h), [])
			for i in list.size():
				var on_way: ObjectRecord.Replacement = list[i]
				replacing.append([id, h, i, String(on_way.content_id), on_way.faction_id, int(on_way.paid),
						on_way.elapsed, on_way.cover_faction_id])
		if not replacing.is_empty():
			out["object_hangar_replacing"] = replacing
	if r.transponder:
		out["object_transponder"] = [[id, r.transponder.faction_id, int(r.transponder.blown)]]
	if r.adrift:
		out["object_adrift"] = [[id, r.adrift.expires_tick]]
	if r.post:
		out["object_post"] = [[id, String(r.post.system), String(r.post.body_id), r.post.offset.x, r.post.offset.y,
				r.post.offset.z]]
	if r.ownership:
		var o := r.ownership
		out["object_owner"] = [[id, o.owner_faction_id, o.owner_pilot_id, o.assigned_pilot_id, o.home_id]]
		var allowed := Array(o.allowed)
		allowed.sort()  # In one order, so an unchanged list compares equal.
		if not allowed.is_empty():
			out["object_access"] = allowed.map(func(pilot: int) -> Array: return [id, pilot])
		if o.owner_player_id != 0:
			out["object_owner_player"] = [[id, o.owner_player_id]]
		var players := Array(o.allowed_players)
		players.sort()
		if not players.is_empty():
			out["object_access_players"] = players.map(func(player: int) -> Array: return [id, player])
		if o.captain_pilot_id != 0 or o.access != ShipOwnership.Access.FACTION or o.access_min_rank != 0:
			out["object_captain"] = [[id, o.captain_pilot_id, o.access, o.access_min_rank]]
	if not r.production.is_empty():
		out["object_production"] = r.production.map(func(c: ObjectRecord.Cycle) -> Array:
			return [id, c.place, String(c.recipe), int(c.running), c.elapsed])
	return out

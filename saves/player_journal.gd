class_name PlayerJournal
extends RefCounted
## The player journal (saves slice 6, #41): where each player character is, one
## row per player in `player_characters`, in the world's database. A small
## transaction writes a player's row on each important event (spawn, launch,
## dock, jump; death deletes it), between autosaves, so a crash loses little;
## every save rewrites them all too, so characters come back after any restart
## (owner, 2026-12-20). A latest row, not an event log: replay puts each
## character where its row says, in any order.
##
## A row names the ship the character is aboard and, for a craft launched from
## a carrier, that carrier (its home): a craft launched after the last save is
## not in it, so its pilot goes back aboard their home (owner). A dock names
## the craft it ended, which a save from before still holds; a stow (a dock
## into a hangar, #45) names the craft it kept, which replay puts in the hangar. The ship's place
## at the event rides along: a jump after the save moves it.
##
## The player's login goes with the row (WorldSaver.note): one who joined after
## the last save is in no save's `players`, and their character must stay theirs.
##
## Portable SQL as every save (SaveStore). A ship with no motion of its own
## (on rails) has has_motion 0.

const TABLE := "CREATE TABLE IF NOT EXISTS player_characters (player_id BIGINT PRIMARY KEY,"\
		+ " pilot_id BIGINT, name TEXT, faction_id BIGINT, rank BIGINT, wing TEXT, wing_carrier_id BIGINT,"\
		+ " ship_id BIGINT, seat TEXT, home_id BIGINT, left_ship_id BIGINT, system TEXT, has_motion BIGINT,"\
		+ " px DOUBLE PRECISION, py DOUBLE PRECISION, pz DOUBLE PRECISION, qx DOUBLE PRECISION,"\
		+ " qy DOUBLE PRECISION, qz DOUBLE PRECISION, qw DOUBLE PRECISION, vx DOUBLE PRECISION,"\
		+ " vy DOUBLE PRECISION, vz DOUBLE PRECISION, wx DOUBLE PRECISION, wy DOUBLE PRECISION,"\
		+ " wz DOUBLE PRECISION, tick BIGINT, event TEXT, cover_faction_id BIGINT DEFAULT 0)"

## The event of a dock that kept the craft in a hangar (ShipStorage, #45): it
## lives on there, where a plain dock ended it.
const STOW := &"stow"

const COLUMNS := ["player_id", "pilot_id", "name", "faction_id", "rank", "wing", "wing_carrier_id", "ship_id",
		"seat", "home_id", "left_ship_id", "system", "has_motion", "px", "py", "pz", "qx", "qy", "qz", "qw",
		"vx", "vy", "vz", "wx", "wy", "wz", "tick", "event",
		"cover_faction_id"]


## Player ID -> the carrier they last launched from or were aboard: a row
## after a launch still names it, for a crash before the next save.
var _homes := {}


## [param character]'s row now, at [param tick], for [param event]. [param home]:
## the carrier it just launched from or docked with; aboard a capital ship or
## station, that is its home. [param left_ship_id]: the craft a dock ended.
func entry_of(character: Character, event: StringName, tick: int, home: Ship = null,
		left_ship_id := 0) -> Entry:
	var e := Entry.new()
	e.player_id = character.get_player_id()
	e.pilot_id = character.pilot_id
	e.name = String(character.name)
	e.faction_id = character.faction_id
	e.rank = character.rank
	e.cover_faction_id = character.cover_faction_id
	e.wing = character.wing
	e.wing_carrier_id = character.wing_carrier_id
	var ship := character.current_ship
	if home:
		_homes[e.player_id] = home.ship_id
	elif ship and (ship.is_capital or ship.is_station):
		_homes[e.player_id] = ship.ship_id
	e.home_id = _homes.get(e.player_id, 0)
	e.left_ship_id = left_ship_id
	if ship:
		e.ship_id = ship.ship_id
		var console := character.current_console
		e.seat = ship.get_path_to(console) if console and ship.is_ancestor_of(console) else NodePath()
		var record := WorldSpawner.record_of(ship, Content.registry)
		e.system = record.system
		e.motion = record.motion if record.rails == null else null
	e.tick = tick
	e.event = event
	return e


## Player [param player_id]'s character died: no home to go back to.
func forget(player_id: int) -> void:
	_homes.erase(player_id)


## Every living player character in [param galaxy] as rows, for a save at
## [param tick]: the table emptied, then one row each. In the save's
## transaction, so rows and objects agree.
func statements(galaxy: Galaxy, tick: int) -> Array:
	var out := [[TABLE], ["DELETE FROM player_characters"]]
	for c in _player_characters(galaxy):
		out.append(upsert(entry_of(c, &"save", tick)))
	return out


## Puts [param saved]'s journal over its records, before they are built: rows
## written after its save (any event but the save's own, from its tick on: a
## tick spans frames) move their ships (a jump), drop the craft a dock ended,
## and send a pilot whose craft the save lacks (launched after it) back aboard
## their home. A dock is undone when the craft was saved with cargo: whatever
## became of the cargo since, its price is back in the save's wallets, so the
## craft keeps it and its pilot is at its helm again. So is a dock into a
## carrier the save lacks. Oldest first, so the
## latest row about a ship wins. The save's
## ID counters are raised past every ID the journal holds, so nobody's pilot
## ID (or a ship's) is handed out again.
static func replay(saved: WorldSave.Saved) -> void:
	if saved.objects == null:
		return  # A save from before objects: before the journal too.
	var highest := {"pilot": 0, "ship": 0}
	for e in saved.journal:
		highest.pilot = maxi(highest.pilot, e.pilot_id)
		highest.ship = maxi(highest.ship, maxi(e.ship_id, maxi(e.home_id, e.left_ship_id)))
	saved.ids.raise_to(WorldIds.from_data({"pilot": highest.pilot + 1, "ship": highest.ship + 1}))
	var by_id := {}
	for r in saved.objects.records:
		by_id[r.object_id] = r
	var later := saved.journal.filter(
			func(e: Entry) -> bool: return e.tick >= saved.tick and e.event != &"save")
	later.sort_custom(func(a: Entry, b: Entry) -> bool: return a.tick < b.tick)
	for e: Entry in later:
		if e.event == STOW and by_id.has(e.left_ship_id) and not by_id.has(e.ship_id):
			_undo_dock(e)  # Into a carrier that came after the save (ShipArrivals), so isn't rebuilt.
			continue
		if e.event == STOW and e.left_ship_id and by_id.has(e.left_ship_id):
			# Docked into a hangar (#45): the ship lives on there, as the save had it
			# (its cargo too, so nothing to undo), in the carrier it is aboard now.
			var craft: ObjectRecord = by_id[e.left_ship_id]
			if craft.stowed == null:
				craft.stowed = ObjectRecord.Stowed.new()
				craft.stowed.carrier_id = e.ship_id
				craft.stowed.place = 1 << 62  # After the hangar's own.
				craft.motion = null
				craft.system = &""
				# A kept ship has no crew (ShipStorage.store). A player's craft
				# carries no NPCs today (one seat); a crewed one would lose them here.
				craft.crew.clear()
		elif e.left_ship_id and by_id.has(e.left_ship_id):
			if _has_cargo(by_id[e.left_ship_id]):
				_undo_dock(e)
				continue
			saved.objects.drop(e.left_ship_id)
			by_id.erase(e.left_ship_id)
		var r: ObjectRecord = by_id.get(e.ship_id)
		if r == null or r.stowed:
			# Launched after the save: a ship the save lacks, or one it kept in a
			# hangar (#45), where it stays.
			e.ship_id = e.home_id
			e.seat = NodePath()
			continue
		if e.motion and r.rails == null:
			r.system = e.system
			r.motion = e.motion


## [param e]'s pilot is back at the helm of the craft they docked, which is
## where the save had it.
static func _undo_dock(e: Entry) -> void:
	e.ship_id = e.left_ship_id
	e.seat = NodePath()
	e.at_helm = true


static func _has_cargo(r: ObjectRecord) -> bool:
	return r.cargo != null and r.cargo.units.values().any(func(count: int) -> bool: return count > 0)


## Brings back [param entries]' characters into [param galaxy], built from
## the save: each aboard its ship, at its console, away (off duty, its player
## not connected) until its player logs in (SpawnService.resume). One whose
## ship is not in the world is left out: its player picks a spawn. Returns the
## characters brought back.
func restore(galaxy: Galaxy, entries: Array[Entry]) -> Array[Character]:
	var out: Array[Character] = []
	var ships := {}
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			ships[ship.ship_id] = ship
	for e in entries:
		if e.home_id:
			_homes[e.player_id] = e.home_id
		var ship: Ship = ships.get(e.ship_id)
		if ship == null:
			Log.log(["Journal: ", e.name, "'s ship ", e.ship_id, " is not in the world; they pick a spawn"],
					Log.MessageType.WARNING)
			continue
		var data := Character.pilot_data(e.name, e.faction_id, 0, e.pilot_id, e.player_id, e.rank)
		data["on_duty"] = false
		data["cover_faction_id"] = e.cover_faction_id  # Aboard a station under a cover (Transponder).
		data["player_connected"] = false
		var c := ship.spawn_crew(data)
		if c == null:
			continue
		var faction := galaxy.factions.get_by_id(e.faction_id)
		if faction:
			faction.add_member(c)  # A spawn after the save: not among its saved members.
		var groups: AirGroups = galaxy.state.air_groups
		if e.wing and (groups.carrier_of(c.pilot_id) != e.wing_carrier_id or groups.wing_of(c.pilot_id) != e.wing):
			groups.add(e.wing_carrier_id, e.wing, c.pilot_id)
		groups.tag(c)
		if e.at_helm:
			e.seat = _free_helm(ship)
		if not e.seat.is_empty():
			var console := ship.get_node_or_null(e.seat) as Console
			if console and c.current_console != console:
				if c.current_console:
					c.current_console.vacate(c)
				console.occupy(c)
		c.pilot_disconnected()  # Hands off: a one-seat craft brakes, as for a dropped player.
		Log.log(["Journal: ", e.name, " back aboard ", ship.name], Log.MessageType.INFO)
		out.append(c)
	return out


## The path from [param ship] of a helm nobody sits at; empty: none.
static func _free_helm(ship: Ship) -> NodePath:
	for console: Console in ship.get_node("Consoles").get_children().filter(
			func(n: Node) -> bool: return n is Console):
		if console.get_capability(HelmCapability) and console.occupant == null:
			return ship.get_path_to(console)
	return NodePath()


static func _player_characters(galaxy: Galaxy) -> Array[Character]:
	var out: Array[Character] = []
	if galaxy.zones == null:
		return out  # Never in the tree: no world, no characters (records-only tests).
	for node in galaxy.zones.find_children("*", "", true, false):
		var c := node as Character
		if c and c.is_player() and not c.is_queued_for_deletion():
			out.append(c)
	return out


## The statement that writes [param entry] over its player's row.
static func upsert(entry: Entry) -> Array:
	var m := entry.motion
	var q := m.basis.get_rotation_quaternion() if m else Quaternion.IDENTITY
	var p := m.position if m else Vector3.ZERO
	var v := m.linear_velocity if m else Vector3.ZERO
	var w := m.angular_velocity if m else Vector3.ZERO
	var updates := PackedStringArray()
	for column: String in COLUMNS.slice(1):
		updates.append("%s = excluded.%s" % [column, column])
	return ["INSERT INTO player_characters (%s) VALUES (%s) ON CONFLICT (player_id) DO UPDATE SET %s" % [
			", ".join(COLUMNS), ", ".join(COLUMNS.map(func(_c: String) -> String: return "?")),
			", ".join(updates)],
			[entry.player_id, entry.pilot_id, entry.name, entry.faction_id, entry.rank, entry.wing,
			entry.wing_carrier_id, entry.ship_id, String(entry.seat), entry.home_id, entry.left_ship_id,
			String(entry.system), int(m != null), p.x, p.y, p.z, q.x, q.y, q.z, q.w, v.x, v.y, v.z, w.x, w.y, w.z,
			entry.tick, String(entry.event), entry.cover_faction_id]]


## The statement that removes player [param player_id]'s row (their character died).
static func delete(player_id: int) -> Array:
	return ["DELETE FROM player_characters WHERE player_id = ?", [player_id]]


## Every row in [param store], by player ID; none for a save from before the
## journal (format 3 and older).
static func load_from(store: SaveStore) -> Array[Entry]:
	var out: Array[Entry] = []
	if not store.has_table("player_characters"):
		return out
	for row in store.query("SELECT * FROM player_characters ORDER BY player_id"):
		var e := Entry.new()
		e.player_id = int(row.player_id)
		e.pilot_id = int(row.pilot_id)
		e.name = String(row.name)
		e.faction_id = int(row.faction_id)
		e.rank = int(row.rank)
		e.wing = String(row.wing)
		e.wing_carrier_id = int(row.wing_carrier_id)
		e.ship_id = int(row.ship_id)
		e.seat = NodePath(String(row.seat))
		e.home_id = int(row.home_id)
		e.left_ship_id = int(row.left_ship_id)
		e.system = StringName(row.system)
		if int(row.has_motion):
			e.motion = ObjectRecord.Motion.new()
			e.motion.position = Vector3(row.px, row.py, row.pz)
			e.motion.basis = Basis(Quaternion(row.qx, row.qy, row.qz, row.qw))
			e.motion.linear_velocity = Vector3(row.vx, row.vy, row.vz)
			e.motion.angular_velocity = Vector3(row.wx, row.wy, row.wz)
		e.tick = int(row.tick)
		e.event = StringName(row.event)
		e.cover_faction_id = int(row.cover_faction_id)
		out.append(e)
	return out


## The highest player ID in [param entries]; 0 for none.
static func highest_player_id(entries: Array[Entry]) -> int:
	var highest := 0
	for e in entries:
		highest = maxi(highest, e.player_id)
	return highest


## One player character's row.
class Entry:
	extends RefCounted
	var player_id := 0
	var pilot_id := 0
	var name := ""
	var faction_id := FactionRegistry.NO_FACTION
	var rank := 0
	## Its wing in a carrier's air group, and that carrier's ID; empty / 0: none.
	var wing := ""
	var wing_carrier_id := 0
	## The ship it is aboard, and its console there (empty: a passenger).
	var ship_id := 0
	var seat := NodePath()
	## The carrier it launched from (or is aboard); 0: none known.
	var home_id := 0
	## The craft it docked, ended by docking: gone, though an older save holds it. 0: none.
	var left_ship_id := 0
	## Its ship's system (content ID) and motion at [member tick]; null motion: on rails.
	var system: StringName
	var motion: ObjectRecord.Motion
	## The server tick of the event, and which (spawn, launch, dock, jump, save).
	var tick := 0
	var event: StringName
	## The faction they passed for (Character.cover_faction_id); 0: none.
	var cover_faction_id := FactionRegistry.NO_FACTION
	## Not in the row: replay put them back in the craft they docked, to fly it.
	var at_helm := false

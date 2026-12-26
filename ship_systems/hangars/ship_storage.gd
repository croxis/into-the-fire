class_name ShipStorage
extends SpaceObjectComponent
## A hangar (hangars slice 1, #44; owner 2026-12-21): where a carrier or station
## keeps the small ships docked with it, as records (ObjectRecord), not nodes.
## A docked ship's node is freed as before (DockingPolicy.bring_aboard) and its
## record kept here; a launch builds the same ship from it (ShipLaunch.launch),
## with its ID, hull, systems' damage and cargo. Capital ships never come here:
## they stay at their docks (CapitalDocking).
##
## Not HangarCapability, the ready room's Launch button: that is a console's
## ability, this is where the ships are. A station can have several (Babylon 5:
## the cobra bays and the main hangar, #47); SpaceObject.get_components
## finds them all.
##
## It holds capacity ships. A ship launched from it is based here and keeps its
## space while it is out (owner: a full hangar turns visitors away, but its own
## ships can always come home). When it is destroyed, a faction ship whose home
## is this carrier (ShipOwnership.home_id) is replaced (#48): its space stays
## kept for a new one of its type (replacements), which its home base pays for
## once and which arrives replacement_seconds after it is paid for, one at a
## time. Any other ship (a visitor's, a private one) gives its space up. Stored
## ships are repaired over time (repair_per_minute), paid by their home base or
## a private ship's owner; with no money, both wait. HangarUpkeep does both, on
## the economy tick (zone_ticked).
## Server only: clients see what it holds through the ready room's picker
## (HangarCapability, #46), never the records themselves.
##
## Saved with its carrier (#45): each kept ship is a record of its own with a
## `stowed` row (its carrier, this hangar's node name, its place), and the
## carrier's record names its hangars and the ships based out of each
## (ObjectRecord.Hangars). A hangar a save names is not stocked again
## (restore); one it doesn't (an older save, a hangar added since) keeps its
## scene's stock. A kept ship is not built: WorldBuilder puts it back (put_all).
## Stocked ships get their IDs as a save starts, before it reads the counters
## (number_stored): rows are keyed by ID, and a world never saved spends none
## (unless a player opens the ready room's picker, which needs IDs to pick by).
## A player's dock into a hangar is journalled as a stow (PlayerJournal.STOW):
## after a crash, replay puts the craft in the hangar rather than dropping it.
##
## Each hangar launches from its own bays (#47): launch_points, else the
## carrier's Spawner (Babylon 5's cobra bays: their 28 arms; its main hangar:
## the main bay, BayLaunch). Add one to a ship or station as an instance of
## res://ship_systems/hangars/ship_storage.tscn (owner, 2026-12-21).
##
## Stopgap: a ship no hangar of its carrier takes docks as before hangars (its
## node freed, nothing kept). An empty hangar launches nothing (#48: the free
## new fighter it launched before replacements is gone); a carrier with no
## hangar still launches a new launch_ship_id.

## How many ships it holds, counting the spaces kept for its ships that are out.
@export var capacity := 10
## Content IDs of the ships it takes; empty: any small ship.
@export var accepts: Array[StringName] = []
## The ships it starts with: stock_count of stock_id (Babylon 5: 28 Starfuries).
## Stocked ships have no ID until they first fly (ShipLaunch.launch gives one):
## a scene can't reach its world's WorldIds.
@export var stock_id: StringName
@export var stock_count := 0
## Takes only its carrier's own ships (is_own): Babylon 5's cobra bays (owner,
## 2026-12-21: visiting and extra Starfuries go to the main hangar).
@export var own_ships_only := false
## Where its ships launch from: launch points (each with find_free_spawner and
## spawn_ship, as BayLaunch), tried in order. Empty: the carrier's Spawner.
@export var launch_points: Array[Node] = []
## Game seconds each replacement takes once paid for (owner, 2026-12-21: a
## fixed time each, one at a time; 10 minutes to start with, to be tuned).
@export var replacement_seconds := 600.0
## The share of a stored ship's hull, and of each of its systems' points,
## mended each minute of game time (a placeholder: from wrecked to whole in 10
## minutes).
@export var repair_per_minute := 0.1

var _stored: Array[ObjectRecord] = []
var _based_out: Dictionary[int, bool] = {}  # ship_id -> true: based here, out flying.
var _replacing: Array[ObjectRecord.Replacement] = []  # On the way, first first.


func _ready() -> void:
	for i in mini(stock_count, capacity):
		var record := ObjectRecord.new()
		record.kind = &"ship"
		record.content_id = stock_id
		_stored.append(record)


## The ships it holds, oldest first. Read only: store and take change it.
func stored() -> Array[ObjectRecord]:
	return _stored


## The IDs of the ships based here that are out now, each keeping its space.
func based_out() -> Array[int]:
	return _based_out.keys()


## The replacements on their way (#48), the first (the one coming now) first.
## Read only: HangarUpkeep pays for them and brings them in (arrive).
func replacements() -> Array[ObjectRecord.Replacement]:
	return _replacing


## Spaces taken: ships held, and spaces kept for its ships that are out and
## for the replacements on their way.
func spaces_used() -> int:
	return _stored.size() + _based_out.size() + _replacing.size()


## Whether it takes ships like [param ship] at all, full or not. Never a
## capital ship or a station: they stay at their docks.
func takes(ship: Ship) -> bool:
	return not ship.is_capital and not ship.is_station and takes_id(_content_id(ship))


func takes_id(content_id: StringName) -> bool:
	return accepts.is_empty() or content_id in accepts


## Whether [param ship] may come in now: a ship it takes, with a free space or
## its own kept for it.
func has_room_for(ship: Ship) -> bool:
	if not takes(ship):
		return false
	if _based_out.has(ship.ship_id):
		return true
	return spaces_used() < capacity and (not own_ships_only or is_own(ship))


## Whether [param ship] is its carrier's own: based here (out from this
## hangar), or of the carrier's side with its home there (ShipOwnership.home_id)
## or a crew member in the carrier's air group (Character.wing_carrier_id: a
## scenario's fighters, which have no home yet). Anything else is a visitor.
func is_own(ship: Ship) -> bool:
	if _based_out.has(ship.ship_id):
		return true
	var carrier := SpaceObject.owning(self)
	if carrier == null or carrier.ship_id == 0 or carrier.faction == null or ship.faction == null \
			or carrier.faction.top_faction != ship.faction.top_faction:
		return false
	if ship.ownership and ship.ownership.home_id == carrier.ship_id:
		return true
	for c in ship.get_crew():
		if c.wing_carrier_id == carrier.ship_id:
			return true
	return false


## Server: [param replacement], the first on its way, is in: a new ship of
## its type, owned by its faction and based here, in the space kept for it.
## Stocked like a scene's ships: no ID until it first flies or is saved.
func arrive(replacement: ObjectRecord.Replacement) -> void:
	if not _replacing.has(replacement):
		return
	_replacing.erase(replacement)
	var carrier := SpaceObject.owning(self)
	var record := ObjectRecord.new()
	record.kind = &"ship"
	record.content_id = replacement.content_id
	record.faction_id = replacement.faction_id
	record.ownership = ShipOwnership.for_faction(replacement.faction_id, carrier.ship_id if carrier else 0)
	if replacement.cover_faction_id != Transponder.NOBODY:
		record.transponder = ObjectRecord.Cover.new()
		record.transponder.faction_id = replacement.cover_faction_id
	_stored.append(record)


## Whether it has room for one more ship not based here.
func has_room() -> bool:
	return spaces_used() < capacity


## Who owns [param record]'s ship (hangars #46): its own ownership, else a
## faction ship of its faction, else (a stocked ship, which has none yet) of
## this hangar's carrier's side, based here.
func ownership_of(record: ObjectRecord) -> ShipOwnership:
	if record.ownership:
		return record.ownership
	if record.faction_id != FactionRegistry.NO_FACTION:
		return ShipOwnership.for_faction(record.faction_id)
	var carrier := SpaceObject.owning(self)
	return ShipOwnership.for_faction(carrier.faction_id if carrier else FactionRegistry.NO_FACTION,
			carrier.ship_id if carrier else 0)


## Server: keeps [param ship] as a record: its state now (SpaceObject.to_record)
## without its crew, who come aboard the carrier, or where it was. Its node is
## the caller's to free. Returns false when it has no room for it.
func store(ship: Ship) -> bool:
	if not has_room_for(ship):
		return false
	var record := ship.to_record()
	record.crew.clear()
	record.motion = null  # A launch places it.
	record.system = &""
	if RespawnRules.unlimited_for(ship):
		record.health = null  # An arena mends it at once: its next pilot gets it whole.
	for home in homes_of(ship):
		home._based_out.erase(ship.ship_id)  # Kept here now, its home's space is free.
	_based_out.erase(ship.ship_id)
	_stored.append(record)
	return true


## Server: takes [param record] out to fly (ShipLaunch.launch builds it).
func take(record: ObjectRecord) -> void:
	_stored.erase(record)
	record.stowed = null


## Server: puts the saved [param record] back in, after the others (a world
## built from its save, in the saved order: WorldBuilder). A ship based here
## is home: its kept space is its space again.
func put(record: ObjectRecord) -> void:
	_based_out.erase(record.object_id)
	record.motion = null
	record.system = &""
	_stored.append(record)


## Server: its state from a save: empty (no stock: the save's ships come in by
## put), keeping a space for each of [param based_out] and the replacements
## [param replacing] on their way. Who the ships out are is bound later
## (keep_spaces), once the world's ships are built.
func restore(based_out: PackedInt64Array, replacing: Array = []) -> void:
	_stored.clear()
	_based_out.clear()
	_replacing.clear()
	for id in based_out:
		_based_out[id] = true
	_replacing.assign(replacing)


## Server: binds its kept spaces to the ships of [param ships] (ID -> Ship)
## they are kept for, so a loss gives the space up as before the restart. A
## space kept for a ship not in the world (its mod removed) is given up.
func keep_spaces(ships: Dictionary) -> void:
	for id: int in _based_out.keys():
		var ship := ships.get(id) as Ship
		if ship:
			launched(ship)
		else:
			Log.log([name, ": ship ", id, " based here is not in the world; its space is free"],
					Log.MessageType.WARNING)
			_based_out.erase(id)


## Server: [param ship] was launched from here: it keeps its space while it is
## out, until it docks here again or is destroyed.
func launched(ship: Ship) -> void:
	_based_out[ship.ship_id] = true
	# Bound to the ID, never the ship: the signal fires as the ship is freed.
	if not ship.destroyed.is_connected(_on_based_lost):
		ship.destroyed.connect(_on_based_lost.bind(ship.ship_id))
	var home := _home_of(ship)
	if home and home != self and not home._based_out.has(ship.ship_id):
		home.launched(ship)


## The hangar at [param ship]'s home base that takes it, or null. A ship launched
## from a station it was visiting (a shuttle on its way back from a cargo run,
## #63) is its home's again: that gave its space up when it docked here (store),
## and now keeps one, so it can come home, and is replaced if lost.
func _home_of(ship: Ship) -> ShipStorage:
	var here := SpaceObject.owning(self)
	if here == null or here.galaxy == null or ship.ownership == null or ship.ownership.is_private() \
			or ship.ownership.home_id in [0, here.ship_id]:
		return null
	for system in here.galaxy.zones.systems():
		for other in system.get_ships():
			if other.ship_id == ship.ownership.home_id and not other.is_queued_for_deletion():
				for hangar in all_of(other):
					if hangar.takes(ship):
						return hangar
	return null


func _on_based_lost(object: SpaceObject, ship_id: int) -> void:
	if not _based_out.has(ship_id):
		return  # Kept in a hangar since (store).
	_based_out.erase(ship_id)
	var o := replaced_as(object)
	if o:
		var r := ObjectRecord.Replacement.new()
		r.content_id = _content_id(object as Ship)
		r.faction_id = o.owner_faction_id
		if object.transponder:
			r.cover_faction_id = object.transponder.cover_faction_id
		_replacing.append(r)  # In its space.


## Who owns the replacement for [param object], based here and lost: a faction
## ship whose home is this hangar's carrier is replaced for its faction; null:
## not replaced (a visitor's, a private ship: civilians buy theirs).
func replaced_as(object: SpaceObject) -> ShipOwnership:
	var ship := object as Ship
	var carrier := SpaceObject.owning(self)
	if ship == null or carrier == null or carrier.ship_id == 0 or not takes(ship) \
			or RespawnRules.unlimited_for(carrier):
		return null  # An arena launches a new one instead.
	var o := ShipOwnership.resolve(ship.ownership, ship.faction_id)
	if o.is_private() or o.home_id != carrier.ship_id:
		return null
	return o


## The hangars keeping a space for [param ship] while it is out: those it was
## launched from, found through its destroyed signal (launched connects it).
static func homes_of(ship: SpaceObject) -> Array[ShipStorage]:
	var out: Array[ShipStorage] = []
	for c in ship.destroyed.get_connections():
		var hangar := (c.callable as Callable).get_object() as ShipStorage
		if hangar and is_instance_valid(hangar) and not hangar in out:
			out.append(hangar)
	return out


## [param from] became [param to], the same ship (ZoneTransfer.move): its home
## hangars keep its space until the new node docks or is destroyed.
static func carry_over(from: Ship, to: Ship) -> void:
	for hangar in homes_of(from):
		hangar.launched(to)


## Server: gives every ship kept in [param objects]' hangars that has no ID
## yet (a stocked one, which a scene can't number) one from [param ids]. A save
## does, before it reads its counters: every row is keyed by object ID.
static func number_stored(objects: Array[SpaceObject], ids: WorldIds) -> void:
	for object in objects:
		for hangar in all_of(object):
			for record in hangar.stored():
				if record.object_id == 0:
					record.object_id = ids.next_ship()


## Server: puts each of [param records] (stowed: kept in a hangar when saved)
## into its hangar on its carrier among [param carriers] (ID -> SpaceObject),
## in their saved order, then binds every hangar's kept spaces to the ships
## built. Returns the records put away; one whose carrier or hangar isn't
## there (its mod removed, its scene changed) is left out, logged, and stays in
## the save untouched (ObjectSave.note_built).
static func put_all(records: Array[ObjectRecord], carriers: Dictionary) -> Array[ObjectRecord]:
	var sorted := records.duplicate()
	sorted.sort_custom(func(a: ObjectRecord, b: ObjectRecord) -> bool:
		return a.stowed.place < b.stowed.place if a.stowed.carrier_id == b.stowed.carrier_id \
				else a.stowed.carrier_id < b.stowed.carrier_id)
	var out: Array[ObjectRecord] = []
	for r: ObjectRecord in sorted:
		var carrier := carriers.get(r.stowed.carrier_id) as SpaceObject
		var hangar := _hangar_for(carrier, r) if carrier else null
		if hangar == null:
			Log.log(["Hangars: no hangar ", r.stowed.hangar, " on ship ", r.stowed.carrier_id, " for ",
					r.content_id, " ", r.object_id, "; kept in the save"], Log.MessageType.WARNING)
			continue
		hangar.put(r)
		out.append(r)
	for id: int in carriers:
		for hangar in all_of(carriers[id]):
			hangar.keep_spaces(carriers)
	return out


## The hangar of [param carrier] [param record] goes back into: the one it
## names, else (a journalled dock, which names none) the one keeping a space
## for it, else the first that takes it with room for it.
static func _hangar_for(carrier: SpaceObject, record: ObjectRecord) -> ShipStorage:
	for hangar in all_of(carrier):
		if hangar.name == record.stowed.hangar:
			return hangar
	if record.stowed.hangar != &"":
		return null
	for hangar in all_of(carrier):
		if hangar._based_out.has(record.object_id):
			return hangar  # Its home first.
	for hangar in all_of(carrier):
		if hangar.takes_id(record.content_id) and hangar.has_room() and (not hangar.own_ships_only
				or (record.ownership and record.ownership.home_id == carrier.ship_id)):
			return hangar
	return null


static func _content_id(ship: Ship) -> StringName:
	return Content.registry.id_of(ship.scene_file_path)


## Every hangar of [param carrier], in scene order.
static func all_of(carrier: SpaceObject) -> Array[ShipStorage]:
	var out: Array[ShipStorage] = []
	out.assign(carrier.get_components(ShipStorage))
	return out


## Its name as players read it ("Main Hangar"), in the ready room's picker.
func display_name() -> String:
	return String(name).capitalize()


## The hangar of [param carrier] that keeps [param ship] when it docks: the one
## keeping a space for it, else the first with room for it, in scene order
## (Babylon 5: its own Starfury goes to the cobra bays; a visiting one, an
## extra one when they are full, or anything else, to the main hangar); null when none takes ships like it
## (it docks as before hangars: it is freed), or all that do are full
## ([method refusal] says so).
static func for_ship(carrier: SpaceObject, ship: Ship) -> ShipStorage:
	for hangar in all_of(carrier):
		if hangar._based_out.has(ship.ship_id) and hangar.takes(ship):
			return hangar  # Home first.
	for hangar in all_of(carrier):
		if hangar.has_room_for(ship):
			return hangar
	return null


## Why [param carrier]'s hangars can't take [param ship], or "": none takes
## ships like it (it docks as before hangars), or one has room for it.
static func refusal(carrier: SpaceObject, ship: Ship) -> String:
	var typed := false
	for hangar in all_of(carrier):
		if hangar.has_room_for(ship):
			return ""
		typed = typed or hangar.takes(ship)
	return "hangar full" if typed else ""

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
## the cobra bays now, the main hangar in #47); SpaceObject.get_components
## finds them all.
##
## It holds capacity ships. A ship launched from it is based here and keeps its
## space while it is out (owner: a full hangar turns visitors away, but its own
## ships can always come home); it gives the space up when it is destroyed.
## Server only: clients have no use for it yet (the ship picker is #46). Not
## saved yet (#45).
##
## Stopgaps: a ship no hangar of its carrier takes docks as before hangars (its
## node freed, nothing kept) until Babylon 5's main hangar (#47); an empty
## hangar with room launches a new launch_ship_id until replacements (#48).

## How many ships it holds, counting the spaces kept for its ships that are out.
@export var capacity := 10
## Content IDs of the ships it takes; empty: any small ship.
@export var accepts: Array[StringName] = []
## The ships it starts with: stock_count of stock_id (Babylon 5: 28 Starfuries).
## Stocked ships have no ID until they first fly (ShipLaunch.launch gives one):
## a scene can't reach its world's WorldIds.
@export var stock_id: StringName
@export var stock_count := 0

var _stored: Array[ObjectRecord] = []
var _based_out: Dictionary[int, bool] = {}  # ship_id -> true: based here, out flying.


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


## Spaces taken: ships held, and spaces kept for its ships that are out.
func spaces_used() -> int:
	return _stored.size() + _based_out.size()


## Whether it takes ships like [param ship] at all, full or not. Never a
## capital ship or a station: they stay at their docks.
func takes(ship: Ship) -> bool:
	return not ship.is_capital and not ship.is_station and takes_id(_content_id(ship))


func takes_id(content_id: StringName) -> bool:
	return accepts.is_empty() or content_id in accepts


## Whether [param ship] may come in now: a ship it takes, with a free space or
## its own kept for it.
func has_room_for(ship: Ship) -> bool:
	return takes(ship) and (_based_out.has(ship.ship_id) or spaces_used() < capacity)


## Whether it has room for one more ship not based here.
func has_room() -> bool:
	return spaces_used() < capacity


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
	for home in homes_of(ship):
		home._based_out.erase(ship.ship_id)  # Kept here now, its home's space is free.
	_based_out.erase(ship.ship_id)
	_stored.append(record)
	return true


## Server: takes [param record] out to fly (ShipLaunch.launch builds it).
func take(record: ObjectRecord) -> void:
	_stored.erase(record)


## Server: [param ship] was launched from here: it keeps its space while it is
## out, until it docks here again or is destroyed.
func launched(ship: Ship) -> void:
	_based_out[ship.ship_id] = true
	# Bound to the ID, never the ship: the signal fires as the ship is freed.
	if not ship.destroyed.is_connected(_on_based_lost):
		ship.destroyed.connect(_on_based_lost.bind(ship.ship_id))


func _on_based_lost(_object: SpaceObject, ship_id: int) -> void:
	_based_out.erase(ship_id)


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


static func _content_id(ship: Ship) -> StringName:
	return Content.registry.id_of(ship.scene_file_path)


## Every hangar of [param carrier], in scene order.
static func all_of(carrier: SpaceObject) -> Array[ShipStorage]:
	var out: Array[ShipStorage] = []
	out.assign(carrier.get_components(ShipStorage))
	return out


## The hangar of [param carrier] that keeps [param ship] when it docks; null
## when none takes ships like it (it docks as before hangars: it is freed),
## or all that do are full ([method refusal] says so).
static func for_ship(carrier: SpaceObject, ship: Ship) -> ShipStorage:
	for hangar in all_of(carrier):
		if hangar.has_room_for(ship):
			return hangar
	return null


## Why [param carrier]'s hangars can't take [param ship], or "": none takes
## ships like it (until Babylon 5's main hangar, #47, it docks as before), or
## one has room for it.
static func refusal(carrier: SpaceObject, ship: Ship) -> String:
	var typed := false
	for hangar in all_of(carrier):
		if hangar.has_room_for(ship):
			return ""
		typed = typed or hangar.takes(ship)
	return "hangar full" if typed else ""

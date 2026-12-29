class_name CargoDump
extends SpaceObjectComponent
## Server: a damaged ship drops its cargo (#62; owner, 2026-12-22 and 23). A
## setting per type: the ships whose scenes have this node do (the cargo ships
## and the Raider carrier), others keep theirs.
##
## Below half its hull, each further tenth of hull lost drops a tenth of what it
## had when that began, in a container (DumpedCargo) that others can pick up;
## one hit through several tenths drops one container with all of it. Destroyed,
## it leaves half of what is still aboard, and the rest burns. Lost in hyperspace, it
## leaves nothing (LostInHyperspace).
##
## Nothing is remembered, so nothing is saved: the k-th tenth is 1 / (11 - k) of
## what is aboard now (1/10, then 1/9 of the nine tenths left...), which is a
## tenth of the start for a ship that only dumped, and fair to one that traded
## in between.

const CONTAINER := &"b5:cargo_container"
## Tenths dropped on the way down from half its hull: at 50, 40, 30, 20 and 10%.
const STEPS := 5
## Metres between the ship's reach and what it drops.
const CLEARANCE := 30.0


func _enter_tree() -> void:
	super()
	if object and not object.hull_changed.is_connected(_on_hull_changed):
		object.hull_changed.connect(_on_hull_changed)
		object.destroyed.connect(_on_destroyed)


## How many of its STEPS a ship with [param hull] of [param full] has passed.
static func steps_passed(hull: int, full: int) -> int:
	var passed := 0
	for step in range(1, STEPS + 1):
		if hull * 10 < full * (STEPS + 1 - step):  # In whole numbers: exactly half is not below it.
			passed = step
	return passed


## What a ship holding [param held] units of a good drops from step
## [param from] (passed already) to [param to].
static func share(held: int, from: int, to: int) -> int:
	var left := held
	for step in range(from + 1, to + 1):
		left -= roundi(left / float(11 - step))
	return held - left


func _on_hull_changed(from: int, to: int) -> void:
	# At 0 it is destroyed: _on_destroyed, all in one.
	if to >= from or to <= 0 or not multiplayer.is_server():
		return
	var before := steps_passed(from, object.max_health)
	var now := steps_passed(to, object.max_health)
	if now > before:
		_drop(func(held: int) -> int: return share(held, before, now))


func _on_destroyed(_object: SpaceObject) -> void:
	if multiplayer.is_server() and object.leaves_cargo:
		_drop(func(held: int) -> int: return ceili(held / 2.0))


## Moves [param part] (units held -> units dropped) of each good into a new
## container beside the ship, at rest beside the body the ship is near. None if
## that is nothing.
func _drop(part: Callable) -> void:
	# Docked or moved to another zone this frame: its cargo went with its record
	# or its new node, and a shot can still hit the old one.
	if object.is_queued_for_deletion():
		return
	var system := System.find_for(object)
	var going: Dictionary[StringName, int] = {}
	for id in object.cargo.goods():
		var units: int = part.call(object.cargo.units(id))
		if units > 0:
			going[id] = units
	if system == null or going.is_empty():
		return
	var container := Content.instantiate(CONTAINER) as SpaceObject
	container.name = "Cargo"
	container.cargo.content = object.cargo.content
	for id in going:
		for lot in object.cargo.take(id, going[id]):  # Still whoever's it was (DumpedCargo.pick_up).
			container.cargo.put(lot)
	# Any way but ahead, where the ship is going.
	var aside := Vector3.BACK.rotated(Vector3.RIGHT, randf_range(-1.0, 1.0)).rotated(Vector3.UP, randf_range(-1.0, 1.0))
	container.position = object.global_position \
			+ object.global_basis.orthonormalized() * aside * (object.visual_radius() + CLEARANCE)
	DumpedCargo.hold_beside_body(container, system)
	system.add_object(container)
	Log.log([object.name, " dropped ", DumpedCargo.describe(going)], Log.MessageType.INFO)

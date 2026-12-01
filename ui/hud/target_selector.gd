class_name TargetSelector
extends Node
## Client: the ship the local player has selected (deck control slice 3,
## owner 2026-11-30): T selects the next ship, Shift+T the one before, among
## every ship they know of in the zone they are viewing, nearest first, sorted
## again on each press. ContactBrackets frames it (crosshair147); the comms
## menu (C) talks to it. Nothing here reaches the server: what a player may do
## with a target is checked by each request.

signal target_changed(ship: Ship)

var _target: WeakRef = null
var _galaxy: Galaxy


func _init() -> void:
	name = "TargetSelector"


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)


## The selected ship, or null (none, or it is gone).
func target() -> Ship:
	var s: Ship = _target.get_ref() if _target else null
	return s if s and s.is_inside_tree() and not s.is_queued_for_deletion() else null


func select(ship: Ship) -> void:
	_target = weakref(ship) if ship else null
	target_changed.emit(ship)


func _unhandled_input(event: InputEvent) -> void:
	# Shift+T also matches target_next (modifiers aren't exact), so ask first.
	if event.is_action_pressed("target_prev"):
		cycle(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("target_next"):
		cycle(1)
		get_viewport().set_input_as_handled()


## Selects the ship [param by] places on from the current one (1 next, -1
## before) among the ships in view, nearest the player's ship first.
func cycle(by: int) -> void:
	if _galaxy == null or _galaxy.zone_view.zone == null:
		return
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var from := own.global_position if own else (camera.global_position if camera else Vector3.ZERO)
	select(step(ordered(ContactBrackets.contacts_in(_galaxy.zone_view.zone, own), from), target(), by))


## [param ships] nearest [param from] first.
static func ordered(ships: Array[Ship], from: Vector3) -> Array[Ship]:
	var out := ships.duplicate()
	out.sort_custom(func(a: Ship, b: Ship) -> bool:
			return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	return out


## The ship [param by] places from [param current] in [param list], round
## and round; with no current one in it, the first (forward) or the last.
static func step(list: Array[Ship], current: Ship, by: int) -> Ship:
	if list.is_empty():
		return null
	var at := list.find(current)
	if at < 0:
		return list[0] if by >= 0 else list[list.size() - 1]
	return list[posmod(at + by, list.size())]

class_name TargetSelector
extends Node
## Client: the ship the local player has selected (deck control slice 3,
## owner 2026-11-30): T selects the next ship, R the one before, among
## every ship they know of in the zone they are viewing, nearest first, sorted
## again on each press. ContactBrackets frames it (crosshair147); the comms
## menu (C) talks to it. Nothing here reaches the server: what a player may do
## with a target is checked by each request.
##
## Y (owner, 2026-12-03; not Shift+T: Shift is thrust) steps through the
## target's damageable subsystems (its SystemHealths not yet destroyed), then
## back to the whole ship; the lead pip then leads that subsystem. A new target starts on its
## hull. Hits already land on the system nearest them (SystemHealth.hit_by), so
## this only changes where the player is helped to aim.

signal target_changed(ship: SpaceObject)
signal subsystem_changed(health: SystemHealth)

var _target: WeakRef = null
var _subsystem: WeakRef = null
var _galaxy: Galaxy


func _init() -> void:
	name = "TargetSelector"


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)


## The selected object (a ship, or a jump point), or null (none, or it is gone,
## or the host's side no longer detects it: FogOfWar.marks).
func target() -> SpaceObject:
	var s: SpaceObject = _target.get_ref() if _target else null
	if s == null or not s.is_inside_tree() or s.is_queued_for_deletion():
		return null
	return s if _galaxy == null or _galaxy.fog.marks(s) else null


func select(ship: SpaceObject) -> void:
	_target = weakref(ship) if ship else null
	_subsystem = null
	target_changed.emit(ship)


## The selected subsystem of the target, or null (the whole ship). It stays
## selected once destroyed, so the player sees it go to 0%.
func subsystem() -> SystemHealth:
	var h: SystemHealth = _subsystem.get_ref() if _subsystem else null
	var ship := target()
	return h if h and ship and ship.is_ancestor_of(h) else null


## Selects the target's next damageable subsystem, or the whole ship after the last.
func cycle_subsystem() -> void:
	var h := next_subsystem(_parts_of(target()), subsystem())
	_subsystem = weakref(h) if h else null
	subsystem_changed.emit(h)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("target_subsystem"):
		cycle_subsystem()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("target_prev"):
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
static func ordered(ships: Array[SpaceObject], from: Vector3) -> Array[SpaceObject]:
	var out := ships.duplicate()
	out.sort_custom(func(a: SpaceObject, b: SpaceObject) -> bool:
			return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	return out


## The ship [param by] places from [param current] in [param list], round
## and round; with no current one in it, the first (forward) or the last.
static func step(list: Array[SpaceObject], current: SpaceObject, by: int) -> SpaceObject:
	if list.is_empty():
		return null
	var at := list.find(current)
	if at < 0:
		return list[0] if by >= 0 else list[list.size() - 1]
	return list[posmod(at + by, list.size())]


## [param ship]'s subsystems that can still be damaged, in scene order.
static func subsystems_of(ship: SpaceObject) -> Array[SystemHealth]:
	var out: Array[SystemHealth] = []
	for h in _parts_of(ship):
		if not h.is_destroyed():
			out.append(h)
	return out


## [param ship]'s subsystems that can be aimed at, destroyed ones too, in scene order.
static func _parts_of(ship: SpaceObject) -> Array[SystemHealth]:
	var out: Array[SystemHealth] = []
	if ship == null:
		return out
	for h in (ship.system_healths if not ship.system_healths.is_empty() else SystemHealth.all_of(ship)):
		if h.aim_point().is_finite():
			out.append(h)
	return out


## The first subsystem still standing after [param current] in [param list]
## (from the start when none, or one not in it, is selected), or null (the whole
## ship) when there is none. [param current] may be destroyed: it goes on from
## its place.
static func next_subsystem(list: Array[SystemHealth], current: SystemHealth) -> SystemHealth:
	for i in range(list.find(current) + 1, list.size()):
		if not list[i].is_destroyed():
			return list[i]
	return null


## A subsystem's name and health for the HUD: "Thruster3 50%".
static func subsystem_text(h: SystemHealth) -> String:
	return "%s %d%%" % [h.label(), roundi(h.efficiency() * 100.0)]

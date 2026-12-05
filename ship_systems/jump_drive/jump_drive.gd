class_name JumpDrive
extends TimedEffect
## Opens and closes a jump point: a jump gate's, or a capital ship's own jump
## engine (owner, 2026-12-03). Its effect is the maker's own look and sound (a
## gate's and a ship's differ); the vortex itself is the jump point's
## (ship_systems/jump_point/), which the server places at [member vortex_at]
## [member vortex_delay] seconds into the opening, and stays where it opened.
##
## Closing closes the vortex too. With [member hold_open_while_occupied] (a
## gate: owner, 2026-12-03) it refuses while a ship is in the vortex. The vortex
## fails if this drive's object is destroyed (VortexTimeline.bind_maker).

## A Node3D where the vortex opens: the jump point's frame (mouth centre, ships
## entering along its -Z). Empty: this drive makes no vortex.
@export var vortex_at: NodePath
## Seconds into the opening before the vortex appears (a gate's flashes first).
@export var vortex_delay := 0.0
## Refuse to close while a ship is in the vortex.
@export var hold_open_while_occupied := true
## Seconds after it starts closing before it can open again (a gate: 2 minutes,
## owner 2026-12-04; a capital's jump engine recharges too, set in its pass).
@export var recharge_seconds := 120.0

var _point: WeakRef  # The jump point this opening made.
var _point_for := -1  # The since_tick it was made for.
var _direction := JumpVortex.Direction.ENTRY  # This opening's: into hyperspace, or out of it.


func _ready() -> void:
	if multiplayer.is_server():
		NetworkTime.on_tick.connect(_on_tick)


func _on_tick(_delta: float, tick: int) -> void:
	server_tick(tick)


## Whether this drive makes a vortex.
func has_vortex() -> bool:
	return not vortex_at.is_empty()


## The tick this opening's vortex appears.
func vortex_tick() -> int:
	return since_tick + roundi(vortex_delay / NetworkTime.ticktime)


## The jump point this opening made, or null (none yet, or gone).
func jump_point() -> SpaceObject:
	var p: SpaceObject = _point.get_ref() if _point else null
	return p if p and not p.is_queued_for_deletion() else null


## Server: starts opening at [param tick] a vortex going [param direction]
## (a yellow entry into hyperspace, or a blue exit out of it). False if it is
## open or opening, its last vortex is still collapsing (one vortex per drive at
## a time), or it is still recharging.
func open(tick: int = NetworkTime.tick,
		direction: JumpVortex.Direction = JumpVortex.Direction.ENTRY) -> bool:
	if jump_point() or recharge_left(tick) > 0:
		return false
	if not super(tick):
		return false
	_direction = direction
	return true


## recharge_seconds in ticks.
func recharge_ticks() -> int:
	return roundi(recharge_seconds / NetworkTime.ticktime)


## Ticks at [param tick] until it can open again after its last close; 0 when
## ready (never closed, or recharged). Open or opening counts as ready here.
func recharge_left(tick: int = NetworkTime.tick) -> int:
	if target != Target.CLOSED or since_tick < 0:
		return 0
	return maxi(0, since_tick + recharge_ticks() - tick)


## Server: starts closing at [param tick], the vortex with it. False if it is
## closed or closing, or (a gate) a ship is in the vortex.
func close(tick: int = NetworkTime.tick) -> bool:
	if target == Target.CLOSED:
		return false
	var point := jump_point()
	var hazard: VortexHazard = point.get_component(VortexHazard) if point else null
	if hold_open_while_occupied and hazard and not hazard.occupants().is_empty():
		return false
	if not super(tick):
		return false
	var timeline: VortexTimeline = point.get_component(VortexTimeline) if point else null
	if timeline:
		timeline.close(tick)
	return true


## Server, each tick: opens the vortex once the opening reaches it.
func server_tick(tick: int) -> void:
	if not has_vortex() or target != Target.OPEN or _point_for == since_tick or tick < vortex_tick():
		return
	_point_for = since_tick
	_open_vortex(vortex_tick())


func _open_vortex(tick: int) -> void:
	var at := get_node_or_null(vortex_at) as Node3D
	var system := System.find_for(self)
	if at == null or system == null:
		return
	var point := Content.instantiate(&"b5:jump_point") as SpaceObject
	if point == null:
		return
	point.name = String(object.name) + " Vortex"
	var vortex: JumpVortex = point.get_component(JumpVortex)
	if vortex:
		vortex.direction = _direction  # Before it spawns: clients get it with the point.
	point.transform = Transform3D(at.global_basis.orthonormalized(), at.global_position)
	system.add_object(point)
	point.faction_id = object.faction_id
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	timeline.open(tick)
	timeline.bind_maker(object)
	_point = weakref(point)
	Log.log(["Jump point opened by ", object.name], Log.MessageType.INFO)

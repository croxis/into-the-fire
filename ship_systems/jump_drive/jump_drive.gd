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
var _exit: WeakRef  # Its pair in hyperspace (exit_point), if any.
var _point_for := -1  # The since_tick it was made for.
var _restored := -1  # The since_tick of an opening it was given (apply_state: a save's), not its own.
var _direction := JumpVortex.Direction.ENTRY  # This opening's: into hyperspace, or out of it.
## An opening for a ship in hyperspace: where its yellow entry there opens
## (a Transform3D), else null.
var _inbound: Variant = null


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
	return _alive(_point)


## This opening's pair in hyperspace, or null (none, or gone): the blue exit
## of an entry, or the yellow entry of an opening for a ship in hyperspace.
func exit_point() -> SpaceObject:
	return _alive(_exit)


static func _alive(ref: WeakRef) -> SpaceObject:
	var p: SpaceObject = ref.get_ref() if ref else null
	return p if p and not p.is_queued_for_deletion() else null


## Server: starts opening at [param tick] a vortex going [param direction]
## (a yellow entry into hyperspace, or a blue exit out of it). False if it is
## open or opening, its last vortex is still collapsing (one vortex per drive at
## a time), or it is still recharging.
func open(tick: int = NetworkTime.tick,
		direction: JumpVortex.Direction = JumpVortex.Direction.ENTRY) -> bool:
	if jump_point() or exit_point() or recharge_left(tick) > 0:
		return false
	if not super(tick):
		return false
	_direction = direction
	_inbound = null
	return true


## Server: opens at [param tick] for a ship in hyperspace (JumpGateControl):
## a blue exit here and its pair, a yellow entry at [param frame] in hyperspace
## (mouth at its origin, ships going in along its -Z). False as [method open].
func open_from_hyperspace(tick: int, frame: Transform3D) -> bool:
	if not open(tick, JumpVortex.Direction.EXIT):
		return false
	_inbound = frame
	return true


## Whether this opening is for a ship in hyperspace (open_from_hyperspace).
func is_inbound() -> bool:
	return _direction == JumpVortex.Direction.EXIT and _inbound is Transform3D


## Which way this opening goes (into hyperspace or out of it); clients know it
## from the moment it starts opening (a style's forming ring shows it).
func direction() -> JumpVortex.Direction:
	return _direction


func get_state() -> Variant:
	var state: Array = super()
	state.append(_direction)
	return state


func apply_state(state: Variant) -> void:
	if not (state is Array) or state.size() < 2:
		return
	super(state.slice(0, 2))
	_restored = since_tick
	if state.size() >= 3:
		_direction = state[2]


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
	var points := [jump_point(), exit_point()].filter(func(p) -> bool: return p != null)
	if hold_open_while_occupied:
		for point: SpaceObject in points:
			var hazard: VortexHazard = point.get_component(VortexHazard)
			if hazard and not hazard.occupants().is_empty():
				return false  # A ship in it or in its pair (going in, or riding out).
	if not super(tick):
		return false
	for point: SpaceObject in points:
		var timeline: VortexTimeline = point.get_component(VortexTimeline)
		if timeline:
			timeline.close(tick)
	return true


## Server, each tick: opens the vortex once the opening reaches it.
func server_tick(tick: int) -> void:
	if not has_vortex() or target != Target.OPEN or _point_for == since_tick or tick < vortex_tick():
		return
	_point_for = since_tick
	_open_vortex(vortex_tick())
	# A loaded gate that was open already makes its vortex again, but that is no news.
	var news := since_tick != _restored or tick == vortex_tick()
	var galaxy := Galaxy.find_for(self)
	if news and galaxy and jump_point() and not object is Ship:  # Not a ship's own jump engine.
		galaxy.happenings.gate_opened.emit(object.ship_id, _direction)


## Opens this opening's jump point at [param tick]; an entry also opens its
## blue pair in hyperspace (owner, 2026-12-05: one per opening, where its
## ships come out), when the world has hyperspace and this isn't it; an
## opening for a ship in hyperspace opens its yellow pair there.
func _open_vortex(tick: int) -> void:
	var at := get_node_or_null(vortex_at) as Node3D
	var system := System.find_for(self)
	if at == null or system == null:
		return
	var frame := Transform3D(at.global_basis.orthonormalized(), at.global_position)
	var point := _make_point(system, frame, _direction, " Vortex", tick)
	if point == null:
		return
	_point = weakref(point)
	_exit = null
	Log.log(["Jump point opened by ", object.name], Log.MessageType.INFO)
	var galaxy := Galaxy.find_for(self)
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	if hyperspace == null or hyperspace == system:
		return
	if _direction == JumpVortex.Direction.EXIT:
		if _inbound is Transform3D:
			_open_inbound(point, hyperspace, _inbound, tick)
		return
	var exit := _make_point(hyperspace, hyperspace_frame(system, frame), JumpVortex.Direction.EXIT,
			" Exit", tick)
	if exit == null:
		return
	_exit = weakref(exit)
	var entrance: JumpEntrance = point.get_component(JumpEntrance)
	if entrance:
		entrance.pair_with(exit)
	Log.log(["Its exit opened in ", hyperspace.name], Log.MessageType.INFO)


## Where [param frame] (this drive's vortex in [param system]) leads in
## hyperspace: as far from the system's hyperspace point as it is from the
## gate, turned so that ships ride out toward the nearest other beacon
## (System.hyperspace_ahead), along the beam to it; with no point, the same
## coordinates.
func hyperspace_frame(system: System, frame: Transform3D) -> Transform3D:
	if not system.has_hyperspace_point():
		return frame
	var offset := frame.origin - object.global_position
	if system.hyperspace_ahead == Vector3.ZERO:
		return Transform3D(frame.basis, system.hyperspace_point + offset)
	var basis := upright_mouth(-system.hyperspace_ahead)
	return Transform3D(basis, system.hyperspace_point + basis * (frame.basis.inverse() * offset))


## A vortex mouth's basis whose cone runs along [param inward] (its -Z), as an
## upright gate's: its narrow axis (X) up and its wide axis (Y) level (owner,
## 2026-12-12).
static func upright_mouth(inward: Vector3) -> Basis:
	var up := Vector3.UP if absf(inward.normalized().dot(Vector3.UP)) < 0.99 else Vector3.BACK
	var look := Basis.looking_at(inward, up)
	return Basis(look.y, -look.x, look.z)


## The yellow entry at [param frame] in [param hyperspace] that leads out of
## [param exit], this opening's blue exit.
func _open_inbound(exit: SpaceObject, hyperspace: System, frame: Transform3D, tick: int) -> void:
	var entry := _make_point(hyperspace, frame, JumpVortex.Direction.ENTRY, " Entry", tick)
	if entry == null:
		return
	_exit = weakref(entry)
	var entrance: JumpEntrance = entry.get_component(JumpEntrance)
	if entrance:
		entrance.pair_with(exit)
	Log.log(["Its entry opened in ", hyperspace.name], Log.MessageType.INFO)


## A jump point going [param direction] at [param frame] in [param system],
## opening at [param tick] and failing with this drive's object; null if it
## can't be made.
func _make_point(system: System, frame: Transform3D, direction: JumpVortex.Direction, suffix: String,
		tick: int) -> SpaceObject:
	var point := Content.instantiate(&"b5:jump_point") as SpaceObject
	if point == null:
		return null
	point.name = String(object.name) + suffix
	point.kept_in_saves = false  # Its drive's state is kept instead (ObjectRecord.Drive).
	var vortex: JumpVortex = point.get_component(JumpVortex)
	if vortex:
		vortex.direction = direction  # Before it spawns: clients get it with the point.
	point.transform = frame
	# A gate on rails (beside Babylon 5) carries its vortex along, at its mouth
	# (owner, 2026-12-07): the point rides the gate's body as far off as the
	# mouth is from the gate. Not into another system (hyperspace's pair).
	var maker_rails := object.get_component(OrbitRails) as OrbitRails
	var rails := point.get_component(OrbitRails) as OrbitRails
	if rails and maker_rails and maker_rails.is_active() and System.find_for(object) == system:
		rails.body_id = maker_rails.body_id
		rails.offset = maker_rails.offset + frame.origin - object.global_position
	system.add_object(point)
	point.faction_id = object.faction_id
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	timeline.open(tick)
	timeline.bind_maker(object)
	return point

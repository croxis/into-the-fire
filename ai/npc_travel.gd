class_name NpcTravel
extends RefCounted
## Server: an NPC pilot carrying out a TRAVEL order (owner-approved plan,
## 2026-12-14), without nodes of its own: the travel tree's tasks
## (ai/trees/travel.tres, ai/tasks/travel/) call these.
##
## A jump makes a new character (ZoneTransfer: a new AiPilot, its metas gone),
## so nothing here remembers where the ship was: each leg is worked out from
## where it is now (leg), and the tree keeps only plain data on its blackboard
## (a gate's ship_id, never the gate). The order itself is on the board by
## pilot ID, which survives the jump.
##
## Slice 1: the origin leg. Fly to a point APPROACH_DISTANCE outside the gate's
## vortex mouth, ask the gate to open (again while it recharges), wait for the
## vortex. Entering it, crossing hyperspace and leaving are later slices.

## Which part of the trip the ship is on.
enum Leg { ORIGIN, HYPERSPACE, DESTINATION }

## How far outside the gate's vortex mouth (along its axis) the pilot waits, m.
## Clear of the cone (it runs inward from the mouth) with room to line up.
const APPROACH_DISTANCE := 2000.0
## How slow, relative to the gate, a pilot at the approach point must be to
## count as settled there, m/s.
const SETTLED_SPEED := 10.0


## Whether [param character] can fly a TRAVEL order: at a helm of a ship that
## moves (not a station).
static func can_travel(character: Character) -> bool:
	var ship := character.current_ship
	var console := character.current_console
	return ship != null and not ship.is_station and console != null \
			and console.get_capability(HelmCapability) != null


## [param character]'s TRAVEL order, or null. One assigned to it and not yet
## claimed is claimed now: an order given to this pilot comes before anything
## it took on its own (a patrol, an intercept), which it lets go.
static func order_for(character: Character, galaxy: Galaxy) -> Objective:
	var board := galaxy.state.objectives
	var held := board.claimed_by(character.pilot_id)
	for o in held:
		if o.type == Objective.Type.TRAVEL:
			return o
	for o in board.assigned_to(character.pilot_id):
		if o.type != Objective.Type.TRAVEL or not CrewOrders.can_do(character, o):
			continue
		for old in held:
			board.release(old.id, character.pilot_id)
			Log.log([character.name, " lets go of ", old, " to travel"], Log.MessageType.INFO)
		var refusal := board.claim(o.id, character.pilot_id, character.faction, galaxy.factions)
		if refusal:
			Log.log([character.name, " could not take ", o, ": ", refusal], Log.MessageType.WARNING)
			return null
		Log.log([character.name, " took ", o, ": ", o.description], Log.MessageType.INFO)
		return o
	return null


## Which leg of a trip to [param destination] (a system's name) [param ship] is
## on, from where it is.
static func leg(ship: Ship, destination: String, galaxy: Galaxy) -> Leg:
	var here := System.find_for(ship)
	if here and String(here.name) == destination:
		return Leg.DESTINATION
	if here and galaxy and here == galaxy.zones.hyperspace():
		return Leg.HYPERSPACE
	return Leg.ORIGIN


## The gate [param ship] leaves its system by: the one with ship_id
## [param via_gate_id] when given and there, else the nearest gate with a
## vortex. Null when its system has none.
static func gate_for(ship: Ship, via_gate_id: int) -> SpaceObject:
	var here := System.find_for(ship) if ship else null
	if here == null:
		return null
	var best: SpaceObject = null
	for o in here.get_objects():
		var drive := o.get_component(JumpDrive) as JumpDrive
		if o.get_component(JumpGateControl) == null or drive == null or not drive.has_vortex() \
				or o.is_queued_for_deletion():
			continue
		if via_gate_id:
			if o.ship_id == via_gate_id:
				return o
			continue
		if best == null or o.global_position.distance_to(ship.global_position) \
				< best.global_position.distance_to(ship.global_position):
			best = o
	return best


## The gate in [param ship]'s system with ship_id [param gate_id], or null.
static func gate_by_id(ship: Ship, gate_id: int) -> SpaceObject:
	return gate_for(ship, gate_id) if gate_id else null


## Where a pilot waits to go through [param gate]'s vortex, in system space:
## APPROACH_DISTANCE out along the mouth's axis (+Z of its VortexMouth marker,
## since the cone runs along -Z).
static func approach_point(gate: SpaceObject) -> Vector3:
	return PatrolRoute.anchor_frame(gate) * approach_local(gate)


## approach_point relative to [param gate] (its anchor frame, PatrolRoute):
## a route point that moves with a gate on rails.
static func approach_local(gate: SpaceObject) -> Vector3:
	var mouth := gate.get_node("VortexMouth") as Node3D
	var in_gate := PatrolRoute.anchor_frame(gate).affine_inverse() * mouth.global_transform.orthonormalized()
	return in_gate * Vector3(0, 0, APPROACH_DISTANCE)


## Sends [param character]'s AI pilot to [param gate]'s approach point, to hold
## there, moving with the gate.
static func fly_to_approach(character: Character, gate: SpaceObject) -> void:
	var route: Array[Vector3] = [approach_local(gate)]
	character.ai_pilot.follow(route, false, gate)
	Log.log([character.name, " flying to ", gate.name, "'s approach point"], Log.MessageType.INFO)


## Whether [param character]'s ship is holding at [param gate]'s approach point,
## slow relative to the gate.
static func settled(character: Character, gate: SpaceObject) -> bool:
	var ship := character.current_ship
	if ship == null or not character.ai_pilot.is_done():
		return false
	return (ship.linear_velocity - gate_velocity(gate)).length() <= SETTLED_SPEED


## [param gate]'s velocity: its rails', when it rides them (a kinematic body's
## own velocity lags a step), else its body's.
static func gate_velocity(gate: SpaceObject) -> Vector3:
	var rails := gate.get_component(OrbitRails) as OrbitRails
	if rails and rails.is_active():
		return rails.velocity()
	return gate.linear_velocity


## Server: [param ship] asks [param gate] to open at [param tick]. "" when it is
## opening or open (for this ship or another: either will do), else why not
## (recharging: ask again later).
static func request_jump(ship: Ship, gate: SpaceObject, tick: int) -> String:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	if drive and drive.target == TimedEffect.Target.OPEN:
		return ""
	var control := gate.get_component(JumpGateControl) as JumpGateControl
	if control == null:
		return "not a gate"
	var why := control.refusal_for(ship, tick)
	if why:
		return why
	control.request_from(ship, tick)
	return "" if drive and drive.target == TimedEffect.Target.OPEN else "it did not open"


## Whether [param gate]'s vortex is fully open at [param tick] (ships may go
## in); null when it is not opening at all (closed, or closing).
static func vortex_open(gate: SpaceObject, tick: int) -> Variant:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	if drive == null or drive.target != TimedEffect.Target.OPEN:
		return null
	var point := drive.jump_point()
	var timeline := point.get_component(VortexTimeline) as VortexTimeline if point else null
	return timeline != null and timeline.is_open(tick)


## Server: [param character] has reached its destination: its order is done.
static func complete(character: Character, galaxy: Galaxy, objective: Objective) -> void:
	galaxy.state.objectives.complete(objective.id)
	Log.log([character.name, " arrived: ", objective.description], Log.MessageType.INFO)

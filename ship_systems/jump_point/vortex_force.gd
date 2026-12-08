class_name VortexForce
extends SpaceObjectComponent
## What an open jump vortex does to the flight of a ship in it (owner,
## 2026-12-04), by its direction (JumpVortex):
## - A yellow ENTRY pulls the ship in, toward the point of its cone, at
##   [member pull_acceleration]: ships are sucked into hyperspace in seconds.
##   Toward the point, not along the axis: a straight line to the point stays
##   inside the narrowing cone, so the pull alone never takes a ship into the wall.
## - A blue EXIT pushes back [member push_factor] times whatever the ship goes
##   in with, its inward thrust and its inward speed, so a ship can neither
##   enter it nor brake inside it on the way out: it leaves at half of that.
##
## "In it" is VortexHazard.in_reach: inside the cone or partway through the
## mouth. Only while fully open, as the hazard. The pilot's client predicts it
## only if it knows the jump point (fog of war): its EM is seen within 10 km
## at sensitivity 1, which covers the cone up to the entry depth. At the moment
## it opens or closes, a replay judges every tick by its newest state, so
## expect one small correction then. Works on plain values, not the
## ship node, so the server's flight (Ship._fly) and the pilot's prediction
## replays (ShipPrediction.reconcile) work it out the same way.

## Every VortexForce in the tree is in this group, so ships look at the few
## vortices there are, not every object in their system, each tick.
const GROUP := &"vortex_forces"

## How hard an entry pulls, metres per second squared (any mass alike).
@export var pull_acceleration := 600.0
## How much an exit pushes back, times what a ship goes in with.
@export var push_factor := 1.5


## The force, world space, on a ship of [param mass] and [param radius] at
## world [param position] moving at [param velocity] with its own
## [param thrust], over a tick of [param dt] at [param tick]. Zero when it
## isn't in this vortex or the vortex isn't fully open.
func _enter_tree() -> void:
	super()
	add_to_group(GROUP)


func force_on(position: Vector3, velocity: Vector3, thrust: Vector3, mass: float, radius: float,
		dt: float, tick: int) -> Vector3:
	var timeline: VortexTimeline = object.get_component(VortexTimeline) if object else null
	var hazard: VortexHazard = object.get_component(VortexHazard) if object else null
	var vortex: JumpVortex = object.get_component(JumpVortex) if object else null
	if timeline == null or hazard == null or not timeline.is_open(tick):
		return Vector3.ZERO
	# Where the vortex is as the ship is at position (it moves on a gate's rails).
	var frame := hazard.frame_at(tick)
	var local := frame.affine_inverse() * position
	if not hazard.in_reach(local, radius):
		return Vector3.ZERO
	var inward := -frame.basis.z.normalized()  # Deeper into the cone.
	if vortex == null or vortex.is_entry():
		var apex := frame * Vector3(0.0, 0.0, -hazard.length)
		var toward := apex - position
		return toward.normalized() * pull_acceleration * mass if toward.length_squared() > 1.0 \
				else inward * pull_acceleration * mass
	# Exit: what it goes in with (relative to the vortex), pushed back push_factor times.
	var relative := velocity - OrbitRails.velocity_of(object, tick)
	var going_in := maxf(0.0, relative.dot(inward)) * mass / dt + maxf(0.0, thrust.dot(inward))
	return -inward * push_factor * going_in


## The force on [param ship] from every vortex in its system, for a state of
## [param position] and [param velocity] with [param thrust] (see force_on).
static func total_on(ship: Ship, position: Vector3, velocity: Vector3, thrust: Vector3, mass: float,
		dt: float, tick: int) -> Vector3:
	var sum := Vector3.ZERO
	var system: System = null
	for f: VortexForce in ship.get_tree().get_nodes_in_group(GROUP):
		if f.object == null or f.object.is_queued_for_deletion():
			continue
		if system == null:
			system = System.find_for(ship)
		if System.find_for(f) != system:
			continue
		sum += f.force_on(position, velocity, thrust, mass, ship.visual_radius(), dt, tick)
	return sum

extends ConsoleCapability
class_name HelmCapability

@export var autospin := false
@export var autobreak := false
@export var ship: Ship
@export var target_rot = Vector3(0,0,0)
@export var target_pos = Vector3(0,0,0)
@export var target_global_transform := Transform3D()
@export var input_rotation_throttle := Vector3()
@export var rotation_throttle := Vector3()
@export var throttle := Vector3()

## A helm in a reusable console (console_virtual_helm.tscn) can't point at its
## ship by path: the paths resolve inside that scene, before it has a ship above
## it. So an unset ship is the one it sits in, and an unset system its Engines.
func _ready() -> void:
	super()
	if ship == null:
		ship = get_parent().get_parent().get_parent() as Ship  # Ship/Consoles/Console/Helm
	if system == null and ship:
		system = ship.get_node_or_null(^"Engines")


## Flip and burn (autobreak without reverse thrust): below this speed (m/s) it
## doesn't bother; it flips when its thrust against the motion is under this
## share of its main engines'; it burns once its main axis is within this
## angle (radians) of the way to push; seconds to close the speed at full burn.
const FLIP_MIN_SPEED := 1.0
## A ship with small jets every way (the Hyperion) doesn't flip when they can
## stop it within this many seconds: near a dock it keeps its heading.
const JET_STOP_SECONDS := 40.0
const FLIP_SHARE := 0.05
const FLIP_ALIGNED := 0.17
const FLIP_RESPONSE := 0.5
## How it turns (_turn_toward): the share of its jets' stopping power it plans
## to brake its spin with, the rest being in hand; seconds to close the last of
## the angle, and to close a difference in spin.
const FLIP_SPIN_BRAKE_SHARE := 0.8
const FLIP_ANGLE_RESPONSE := 1.5
const FLIP_SPIN_RESPONSE := 0.5


## Called by the ship each tick, before it flies (Ship._rollback_tick), so the
## thruster power set here moves the ship on the same tick.
func _rollback_tick(dt, tick, _is_fresh):
	if not autospin and not autobreak:  # No flight assist (most NPCs): what was set is what it gets.
		rotation_throttle = input_rotation_throttle
		system.request_thrust(throttle, rotation_throttle)
		return
	var local_velocity := Vector3.ZERO
	var local_spin := Vector3.ZERO
	if ship:
		# Relative to what "stopped" means here (Ship.reference_velocity: beside
		# Babylon 5, its velocity), as replays (Ship.replay_thrust) work it out.
		local_velocity = ship.global_transform.basis.transposed() \
				* (ship.linear_velocity - ship.reference_velocity(tick))
		local_spin = ship.local_angular_velocity
	var throttles := assist(input_record(), local_velocity, local_spin, dt)
	throttle = throttles[0]
	rotation_throttle = throttles[1]
	system.request_thrust(throttle, rotation_throttle)


## What the pilot (or NPC) set at this helm this tick: the input a replay of
## this tick needs (own-ship prediction, ShipPrediction).
func input_record() -> Dictionary:
	return {"throttle": throttle, "rotation": input_rotation_throttle,
			"autospin": autospin, "autobreak": autobreak}


## [linear, rotation] throttles for [param input] (an input_record()), with
## flight assist working against [param local_velocity] and
## [param local_spin] (the ship's own frame). Replays call this with the
## replayed state, so it must depend on nothing else: the PIDs have only
## proportional gain (ki = kd = 0), so their own memory doesn't matter. Give
## them integral or derivative gain and replays need the PIDs' state too.
## [param at] is where the ship is in that state (INF: where it is now).
func assist(input: Dictionary, local_velocity: Vector3, local_spin: Vector3,
		dt: float, at := Vector3.INF) -> Array[Vector3]:
	var linear: Vector3 = input.throttle
	var brake: bool = input.autobreak and autobreak_works(at)
	var input_rotation: Vector3 = input.rotation
	# Pilot input drives rotation; autospin only takes over idle axes below.
	var rotation := input_rotation
	if input.autospin:
		# We can just assume local space
		# If there is no input on an axis, we want to stop motion on it
		# If we are spinning left, then a right input would be the same as neutral, until the rotation stops.
		# This is not the same as an "arcade mode". The ship will continue to spin ever faster
		# An arcade mode wouldn't be a bad idea to implement. Still newtonian, but the flight model
		# would act more like X or Wing Commander
		var deadzone := 0.001
		# The X axis of the joystick manipulates the y axis of the ship. Godot accounts for this
		if abs(input_rotation.y) <= deadzone:
			rotation.y = $PIDS/PID_rotate_break_Y._update(0.0 - local_spin.y, dt)
		if abs(input_rotation.x) <= deadzone:
			rotation.x = $PIDS/PID_rotate_break_X._update(0.0 - local_spin.x, dt)
		if abs(input_rotation.z) <= deadzone:
			rotation.z = $PIDS/PID_rotate_break_Z._update(0.0 - local_spin.z, dt)
		# A forward burn's uneven engines (one without a partner) turn the ship before it
		# spins: its jets cancel that torque outright, as a feed-forward, since the PIDs
		# have no integral term to hold a steady one (and replays need no PID state).
		if linear.z < 0.0 and system and system.has_method(&"forward_torque"):
			var uneven: Vector3 = system.forward_torque(-linear.z)
			for i in 3:
				if abs(input_rotation[i]) <= deadzone:
					rotation[i] = clampf(rotation[i] + _cancelling_turn(i, uneven[i]), -1.0, 1.0)

	# A ship that can't push against its motion (no reverse thrusters, like the
	# Hyperion) brakes by turning its main engines into it and burning.
	if brake and linear == Vector3.ZERO:
		var flip := flip_and_burn(local_velocity, local_spin)
		if not flip.is_empty():
			for i in 3:
				if abs(input_rotation[i]) <= 0.001:  # The pilot's own steering wins.
					rotation[i] = flip.rotation[i]
			return [flip.linear, rotation]

	if brake:
		if linear.x == 0:
			linear.x = $PIDS/PID_X._update(0.0 - local_velocity.x, dt)
			if abs(linear.x) < 0.02:
				linear.x = 0.0
		if linear.y == 0:
			linear.y = $PIDS/PID_X._update(0.0 - local_velocity.y, dt)
			if abs(linear.y) < 0.02:
				linear.y = 0.0
		if linear.z == 0:
			linear.z = $PIDS/PID_X._update(0.0 - local_velocity.z, dt)
			if abs(linear.z) < 0.02:
				linear.z = 0.0
	return [linear, rotation]


## Autobreak for a ship with no reverse thrust (under FLIP_SHARE of its main
## engines' force backwards, like the Hyperion): {"rotation": turn its main
## axis into the motion, "linear": burn the main engines once within
## FLIP_ALIGNED of it}, or {} for a ship that brakes directly (reverse
## thrusters) or is (nearly) still. A function of the state and the engines
## only, so replays agree.
func flip_and_burn(local_velocity: Vector3, local_spin: Vector3) -> Dictionary:
	var engines := system
	if engines == null or not engines.has_method(&"main_axis") or local_velocity.length() < FLIP_MIN_SPEED:
		return {}
	var main: Vector3 = engines.main_axis()
	var main_force: float = engines.max_force_along(main)
	if main_force <= 0.0 or engines.max_force_along(-main) >= main_force * FLIP_SHARE:
		return {}  # It has reverse thrusters: the per-axis autobreak brakes it.
	if _jets_can_stop(local_velocity):
		return {}  # Slow enough for its jets, axis by axis too.
	var need := -local_velocity.normalized()  # Push this way to slow down.
	var axis := main.cross(need)
	var angle := main.angle_to(need)
	var about := Vector3.ZERO
	if axis.length() > 0.0001:
		about = axis.normalized()
	elif angle > 1.0:
		about = Vector3.UP  # Straight the wrong way: turn either way.
	var linear := Vector3.ZERO
	if angle < FLIP_ALIGNED:
		var accel: float = main_force / ship.mass if ship and ship.mass > 0.0 else 1.0
		linear = main * clampf(local_velocity.length() / (accel * FLIP_RESPONSE), 0.0, 1.0)
	return {"rotation": _turn_toward(about, angle, local_spin), "linear": linear}


## Rotation throttle to turn [param angle] radians about [param about] (a unit
## axis of the ship; zero: only stop turning), spinning at [param local_spin],
## and be still on arrival. It never spins faster than its jets can stop in the
## angle left (v² = 2 a s), so a heavy ship starts slowing half way round. A
## fixed gain, as before, kept a capital ship at full throttle until it was far
## too late, and it swung back and forth for minutes.
func _turn_toward(about: Vector3, angle: float, local_spin: Vector3) -> Vector3:
	# What its jets can do about each axis (rad/s²), the weaker way round: it
	# needs one way to start and the other to stop.
	var can := Vector3.ZERO
	var inverse_inertia := _inverse_inertia()
	for i in 3:
		can[i] = minf(system.max_torque_about(i, 1.0), system.max_torque_about(i, -1.0)) * inverse_inertia[i]
		if can[i] <= 0.0:
			about[i] = 0.0  # Those jets are shot out: turn about the others.
	if about.length() < 0.1 and angle > 1.0:
		# None of the shortest way round is left: go round the other way, yaw or
		# pitch, on in the direction it already spins.
		var other := 1 if can.y > 0.0 else 0
		about = Vector3.ZERO
		about[other] = -1.0 if local_spin[other] < 0.0 else 1.0
	var brake := INF  # About the axis of the turn: the axis that runs out first.
	for i in 3:
		if absf(about[i]) > 0.01:
			brake = minf(brake, can[i] / absf(about[i]))
	var want := Vector3.ZERO
	if brake < INF:
		want = about * minf(sqrt(2.0 * brake * FLIP_SPIN_BRAKE_SHARE * angle), angle / FLIP_ANGLE_RESPONSE)
	var turn := Vector3.ZERO
	for i in 3:
		var change := want[i] - local_spin[i]
		var push: float = system.max_torque_about(i, signf(change)) * inverse_inertia[i]  # The way it needs now.
		if push > 0.0:
			turn[i] = clampf(change / (push * FLIP_SPIN_RESPONSE), -1.0, 1.0)
	return turn


## One over the ship's inertia about each of its own axes: as it is flown
## (Ship.flight, from Jolt), or before its first flown tick, as its scene sets it.
func _inverse_inertia() -> Vector3:
	if ship == null:
		return Vector3.ZERO  # It can't tell, so it doesn't turn.
	if ship.flight:
		var own: Basis = ship.flight.inverse_inertia
		return Vector3(own.x.x, own.y.y, own.z.z)
	var set_by_hand := ship.inertia
	if set_by_hand.x > 0.0 and set_by_hand.y > 0.0 and set_by_hand.z > 0.0:
		return Vector3.ONE / set_by_hand
	return Vector3.ONE / maxf(ship.mass, 1.0)  # A rough guess for one tick.


## The rotation throttle (about axis [param i]) whose jets give back [param torque] (N m):
## the way opposite to it, as far as the jets on that side reach.
func _cancelling_turn(i: int, torque: float) -> float:
	if absf(torque) < 1e-6:
		return 0.0
	var way := -signf(torque)
	var most: float = system.jet_torque_about(i, way)
	if most <= 0.0:
		return 0.0
	return way * minf(absf(torque) / most, 1.0)


## Whether thrust on each axis stops [param local_velocity] within
## JET_STOP_SECONDS as the ship points now.
func _jets_can_stop(local_velocity: Vector3) -> bool:
	if ship == null or ship.mass <= 0.0:
		return false
	for i in 3:
		var against := Vector3.ZERO
		against[i] = -signf(local_velocity[i])
		if absf(local_velocity[i]) > JET_STOP_SECONDS * system.max_force_along(against) / ship.mass:
			return false
	return true


func toggle_autospin() -> bool:
	autospin = !autospin
	if autospin:
		target_global_transform = ship.global_transform
	return autospin


## Whether autobreak does anything with the ship at [param at] (INF: where it is
## now): not in hyperspace outside the beacons' halos (System.autobreak_works_at).
func autobreak_works(at := Vector3.INF) -> bool:
	var system_here := System.find_for(self)
	if system_here == null or system_here.autobreak_works:
		return true
	if not at.is_finite():
		if ship == null:
			return false
		at = ship.global_position
	return system_here.autobreak_works_at(at)


## Flight assist brings the ship to rest: autobreak stops it moving, autospin
## holds its heading. For a pilot who left. Where autobreak doesn't work
## (hyperspace, out of any halo) the ship drifts on and the pilot's setting is left as it was.
func bring_to_rest() -> void:
	if autobreak_works():
		autobreak = true
	if not autospin:
		toggle_autospin()


## Server: the last pilot left the seat (Console.vacate). The stick and throttle
## go neutral, or the ship would fly on with their last input, and autospin
## stops it turning. It coasts on as it was: braking would swing a capital ship
## round (flip_and_burn), its crew may want that speed.
func let_go() -> void:
	throttle = Vector3.ZERO
	input_rotation_throttle = Vector3.ZERO
	if not autospin:
		toggle_autospin()


## Switches autobreak over, unless it doesn't work here: the setting then waits,
## as it was, for a zone where it does.
func toggle_autobreak() -> bool:
	if autobreak_works():
		autobreak = !autobreak
	return autobreak


func _debug_all_stop():
	ship._debug_all_stop = true
	target_rot = ship.rotation


func launch_completed():
	target_global_transform = ship.global_transform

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
## angle (radians) of the way to push; turn gain per radian and spin damping;
## seconds to close the speed at full burn.
const FLIP_MIN_SPEED := 1.0
## A ship with small jets every way (the Hyperion) doesn't flip when they can
## stop it within this many seconds: near a dock it keeps its heading.
const JET_STOP_SECONDS := 40.0
const FLIP_SHARE := 0.05
const FLIP_ALIGNED := 0.17
const FLIP_TURN_GAIN := 2.0
const FLIP_SPIN_DAMPING := 1.0
const FLIP_RESPONSE := 0.5


## Called by the ship each tick, before it flies (Ship._rollback_tick), so the
## thruster power set here moves the ship on the same tick.
func _rollback_tick(dt, tick, _is_fresh):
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
func assist(input: Dictionary, local_velocity: Vector3, local_spin: Vector3,
		dt: float) -> Array[Vector3]:
	var linear: Vector3 = input.throttle
	var brake: bool = input.autobreak and autobreak_works()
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
	var turn := Vector3.ZERO
	if axis.length() > 0.0001:
		turn = axis.normalized() * angle * FLIP_TURN_GAIN
	elif angle > 1.0:
		turn = Vector3.UP * angle * FLIP_TURN_GAIN  # Straight the wrong way: turn either way.
	turn -= local_spin * FLIP_SPIN_DAMPING
	var linear := Vector3.ZERO
	if angle < FLIP_ALIGNED:
		var accel: float = main_force / ship.mass if ship and ship.mass > 0.0 else 1.0
		linear = main * clampf(local_velocity.length() / (accel * FLIP_RESPONSE), 0.0, 1.0)
	return {"rotation": turn.clamp(-Vector3.ONE, Vector3.ONE), "linear": linear}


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


## Whether autobreak does anything where the ship is: not in hyperspace
## (System.autobreak_works). The zone is the same on every machine, so replays
## agree with the server.
func autobreak_works() -> bool:
	var system_here := System.find_for(self)
	return system_here == null or system_here.autobreak_works


## Flight assist brings the ship to rest: autobreak stops it moving, autospin
## holds its heading. For a pilot who left. Where autobreak doesn't work
## (hyperspace) the ship drifts on and the pilot's setting is left as it was.
func bring_to_rest() -> void:
	if autobreak_works():
		autobreak = true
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

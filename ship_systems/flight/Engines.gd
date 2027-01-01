extends Node3D
## A ship's engines: its chemical thrusters, and on a Centauri or Minbari ship a GravimetricDrive
## beside them. Helms, AI pilots and replays ask this, never the parts.

var thrusters: Array[Node]
## The ship's gravimetric drive, or null (found by calculate_thrusters).
var gravimetric: GravimetricDrive
var main_thrusters: Array[Node]
var reverse_thrusters: Array[Node]
var left_lateral_thrusters: Array[Node]
var right_lateral_thrusters: Array[Node]
var dorsal_thrusters: Array[Node]
var ventral_thrusters: Array[Node]
## The thrusters fired to turn the ship: about its x, y and z axes, the positive
## way then the negative way for each. Looked up when a turn is asked for, then kept
## until a thruster says it changed (_turning_thrusters).
var _turning: Array[Array] = []
## Each main engine's mirror partner (main_partner): the other main engine on the far side of
## the ship's centre line, found by calculate_thrusters.
var _main_partner := {}
var thruster_vector_matrix: Array[Array]
var thruster_control_vector: Array[float]
var thruster_control_vectors: Array[Array]
var twelve_control_vectors: Array[Array]

var min_control_vector := []
var max_control_vector := []
var initial_guess_control_vector := []

var linear_force: Vector3:
	get:
		var force := gravimetric.force_vector if gravimetric else Vector3.ZERO
		for thruster in thrusters:
			force += thruster.force_vector
		return force
var torque_force: Vector3:
	get:
		var turning := gravimetric.torque_vector if gravimetric else Vector3.ZERO
		var pushing := Vector3.ZERO  # From engines that don't steer: the drive trims it.
		for thruster in thrusters:
			if thruster.steers:
				turning += thruster.torque_vector
			else:
				pushing += thruster.torque_vector
		return turning + trimmed(pushing)


# Called when the node enters the scene tree for the first time.
func _ready():
	#bootup_thrusters()
	calculate_thrusters()


func calculate_thrusters():
	gravimetric = null
	thrusters = []
	for child in get_children():
		if child is GravimetricDrive:
			gravimetric = child
			if not gravimetric.health_changed.is_connected(_on_drive_health_changed):
				gravimetric.health_changed.connect(_on_drive_health_changed)
		else:
			thrusters.append(child)
	# Lateral Calculation
	main_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.z.normalized()) < -0.9)
	reverse_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.z.normalized()) > 0.9)
	dorsal_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.y.normalized()) < -0.9)
	ventral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.y.normalized()) > 0.9)
	left_lateral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.x.normalized()) > 0.9)
	right_lateral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.normalized().dot(transform.basis.x.normalized()) < -0.9)
	
	for thruster in thrusters:
		if not thruster.turning_changed.is_connected(_forget_turning):
			thruster.turning_changed.connect(_forget_turning)
		if not thruster.health_changed.is_connected(_forget_asked):
			thruster.health_changed.connect(_forget_asked)
		thruster.calculate_vectors()
	_pair_main_thrusters()
	_forget_turning()


## How far a main engine's mirror partner is from the point mirrored through the ship's
## centre line (metres) for the two to count as a pair.
const PAIR_REACH := 0.5


## Pairs the main engines that sit mirror-image through the ship's centre line: its
## x and y zero, so the Starfury's diagonal ones. Equal pushes from a pair cancel
## each other's turn on a forward burn; the same-row pair would not (the pitch
## from the engines' height would stay). An engine with no partner is left alone.
func _pair_main_thrusters() -> void:
	_main_partner.clear()
	for thruster in main_thrusters:
		if _main_partner.has(thruster):
			continue
		var mirror := -_centre_xy(thruster)
		for other in main_thrusters:
			if other != thruster and not _main_partner.has(other) \
					and _centre_xy(other).distance_to(mirror) <= PAIR_REACH:
				_main_partner[thruster] = other
				_main_partner[other] = thruster
				break


## [param thruster]'s x and y in the ship's frame.
func _centre_xy(thruster: Node) -> Vector2:
	var at: Vector3 = transform * thruster.position
	return Vector2(at.x, at.y)


## The main engine that is [param thruster]'s mirror partner (see _pair_main_thrusters),
## or null when it has none.
func main_partner(thruster: Node) -> Node:
	return _main_partner.get(thruster)


## The health a main engine works at on a forward burn: a pair burns as its weaker engine
## can, so both give the lower of the two healths.
func _burn_health(thruster: Node) -> float:
	var partner: Node = main_partner(thruster)
	if partner == null:
		return thruster.health
	return minf(thruster.health, partner.health)


## The power a main engine is set to on a forward burn at [param throttle]: the one whose
## push its pair's weaker engine can match, so the healthier engine runs less.
func _forward_power(thruster: Node, throttle: float) -> float:
	if main_partner(thruster) == null:
		return throttle
	if thruster.health <= 0.0:
		return 0.0
	return throttle * _burn_health(thruster) / thruster.health


func _forget_turning() -> void:
	_turning = []
	_asked_linear = Vector3.INF


## Thruster health changed: a held throttle must be worked out again (request_thrust).
func _forget_asked() -> void:
	_asked_linear = Vector3.INF


## A drive damaged or repaired changes what the whole ship can do: NPC pilots measure it once
## and keep it (Steering), so have them measure again.
func _on_drive_health_changed() -> void:
	_forget_asked()
	var ship := get_parent()
	for measure: StringName in [&"ai_accelerations", &"ai_turn_gains"]:
		if ship.has_meta(measure):
			ship.remove_meta(measure)


## [member _turning], worked out if need be: a thruster that steers counts for each
## way over 0.4 of its torque goes.
func _turning_thrusters() -> Array[Array]:
	if _turning.is_empty():
		_turning = [[], [], [], [], [], []]
		for thruster in thrusters:
			if not thruster.steers:  # Main engines that would push it along too.
				continue
			var turns: Vector3 = thruster.max_torque_vector.normalized()
			for axis in 3:
				if turns[axis] > 0.4:
					_turning[axis * 2].append(thruster)
				elif turns[axis] < -0.4:
					_turning[axis * 2 + 1].append(thruster)
	return _turning


## Whether any of its thrusters still works (ConsoleCapability.is_available).
func is_operational() -> bool:
	if gravimetric and gravimetric.residual > 0.0:
		return true
	for thruster in get_children():
		if SystemHealth.efficiency_of(thruster) > 0.0:
			return true
	return false


## The force (newtons) its thrusters can push the ship along [param direction]
## (a unit vector in the ship's own frame) at full power: each thruster counts
## for the part of its push along it. A ship with no reverse thrusters (the
## Hyperion) has none backwards. A damaged main engine counts as its pair does
## on a forward burn (_burn_health), as request_thrust balances them.
func max_force_along(direction: Vector3) -> float:
	var total := 0.0
	for thruster in thrusters:
		# As damaged as it is (Thruster.health, from its SystemHealth).
		total += maxf(0.0, thruster.max_force_vector.dot(direction)) * _burn_health(thruster)
	if gravimetric:
		total += gravimetric.max_force_along(direction)
	return total


## The torque (N m, the ship's frame, about its centre of mass) its main engines give on
## a forward burn at [param throttle] (0 to 1): a balanced pair gives none, so what is left
## is the spin an engine without a partner puts on the ship.
func forward_torque(throttle: float) -> Vector3:
	var total := Vector3.ZERO
	var chemical := _chemical_throttle(throttle, main_thrusters, 2, -1.0)
	for thruster in main_thrusters:
		total += thruster.max_torque_vector * _forward_power(thruster, chemical) * thruster.health
	return trimmed(total)


## What is left of [param torque] (N m, the ship's frame), the turn of chemical engines that
## don't steer, once the gravimetric drive has trimmed it: it cancels up to what it can turn
## with about each axis, over and above the turn asked of it. Without a working drive, all.
func trimmed(torque: Vector3) -> Vector3:
	if gravimetric == null:
		return torque
	var most := gravimetric.torque.abs() * gravimetric.output
	return torque - torque.clamp(-most, most)


## Like max_torque_about, but for the jets alone: a forward burn holds the main engines at
## their power, so a turn can't cancel what they give (helm feed-forward).
func jet_torque_about(i: int, way: float) -> float:
	var total := _gravimetric_torque(i)
	for thruster in _turning_thrusters()[i * 2 if way > 0.0 else i * 2 + 1]:
		if not thruster in main_thrusters:
			total += thruster.max_torque_vector[i] * way * thruster.health
	return total


## The torque (N m) its jets give about the ship's own axis [param i] (0 pitch,
## 1 yaw, 2 roll), turning [param way] (1 or -1), at full throttle: the thrusters
## request_thrust fires for that turn, as damaged as they are, and its gravimetric drive.
func max_torque_about(i: int, way: float) -> float:
	var total := _gravimetric_torque(i)
	for thruster in thrusters:
		if thruster.steers and thruster.max_torque_vector.normalized()[i] * way > 0.4:
			total += thruster.max_torque_vector[i] * way * thruster.health
	return total


## The way its main engines push (a unit axis of the ship's own frame): the one
## of the six with the most force behind it.
func main_axis() -> Vector3:
	var best := Vector3.FORWARD
	var most := -1.0
	for axis in [Vector3.FORWARD, Vector3.BACK, Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT]:
		var f := max_force_along(axis)
		if f > most:
			most = f
			best = axis
	return best


## The throttles its thrusters are set to (request_thrust); INF: set them whatever is asked.
var _asked_linear := Vector3.INF
var _asked_rotation := Vector3.ZERO


## Sets its thrusters for these throttles. Asked for what they already have (an NPC steers only
## every AiPilot.STEER_TICKS), it leaves them be. Nothing else may set a thruster's power.
func request_thrust(linear_throttle: Vector3, rotation_throttle: Vector3):
	if linear_throttle == _asked_linear and rotation_throttle == _asked_rotation:
		return
	_asked_linear = linear_throttle
	_asked_rotation = rotation_throttle
	# NOTE: I am cheating here. We're just summing up the appropriate vectors
	# instead of modeling actual ship orientation software
	if linear_throttle.z > 0:
		# Backwards
		var power := _chemical_throttle(linear_throttle.z, reverse_thrusters, 2, 1.0)
		for thruster in reverse_thrusters:
			thruster.requested_power = power
	elif linear_throttle.z < 0:
		# Forward
		var power := _chemical_throttle(-linear_throttle.z, main_thrusters, 2, -1.0)
		for thruster in main_thrusters:
			thruster.requested_power = _forward_power(thruster, power)
	
	if linear_throttle.y > 0:
		# Backwards
		var power := _chemical_throttle(linear_throttle.y, ventral_thrusters, 1, 1.0)
		for thruster in ventral_thrusters:
			thruster.requested_power = power
	elif linear_throttle.y < 0:
		# Forward
		var power := _chemical_throttle(-linear_throttle.y, dorsal_thrusters, 1, -1.0)
		for thruster in dorsal_thrusters:
			thruster.requested_power = power
			
	if linear_throttle.x > 0:
		# Backwards
		var power := _chemical_throttle(linear_throttle.x, left_lateral_thrusters, 0, 1.0)
		for thruster in left_lateral_thrusters:
			thruster.requested_power = power
	elif linear_throttle.x < 0:
		# Forward
		var power := _chemical_throttle(-linear_throttle.x, right_lateral_thrusters, 0, -1.0)
		for thruster in right_lateral_thrusters:
			thruster.requested_power = power
	
	if gravimetric:
		_set_gravimetric(linear_throttle, rotation_throttle)
	
	# A thruster asked twice keeps the higher request (Thruster.requested_power).
	if rotation_throttle != Vector3.ZERO:
		var turning := _turning_thrusters()
		for axis in 3:
			var turn := rotation_throttle[axis]
			if turn != 0.0:
				for thruster in turning[axis * 2 if turn > 0.0 else axis * 2 + 1]:
					thruster.requested_power = absf(turn)
	
	for thruster in thrusters:
		var asked: float = thruster.requested_power
		thruster.power = asked
		if asked != 0.0:
			thruster.requested_power = 0


## The drive's share of these throttles. A way that chemical engines push too, it is at full
## by its chemical_from.
func _set_gravimetric(linear_throttle: Vector3, rotation_throttle: Vector3) -> void:
	var groups := [[right_lateral_thrusters, left_lateral_thrusters],
			[dorsal_thrusters, ventral_thrusters], [main_thrusters, reverse_thrusters]]
	var power := Vector3.ZERO
	for axis in 3:
		var throttle := clampf(linear_throttle[axis], -1.0, 1.0)
		if gravimetric.health > 0.0 and not groups[axis][0 if throttle < 0.0 else 1].is_empty():
			throttle = clampf(throttle / maxf(_chemical_from(), 0.01), -1.0, 1.0)
		power[axis] = throttle
	gravimetric.linear_power = power
	gravimetric.rotation_power = rotation_throttle.clampf(-1.0, 1.0)


## The throttle for the chemical engines [param group], which push along axis [param axis] the
## [param way] of that number's sign, when [param throttle] (0 to 1) is asked that way. Where a
## working gravimetric drive pushes that way too, they light only above its chemical_from.
func _chemical_throttle(throttle: float, group: Array[Node], axis: int, way: float) -> float:
	if gravimetric == null or group.is_empty() or gravimetric.health <= 0.0 \
			or gravimetric.max_force(axis, way) <= 0.0:
		return throttle
	var from := _chemical_from()
	return clampf((throttle - from) / (1.0 - from), 0.0, 1.0)


## The drive's chemical_from, lower as it is damaged: a failing drive hands the throttle to the
## chemical engines bit by bit.
func _chemical_from() -> float:
	return gravimetric.chemical_from * gravimetric.health


func _gravimetric_torque(i: int) -> float:
	return gravimetric.torque[i] * gravimetric.output if gravimetric else 0.0


# One of these days I'll properly simulate the thrusters
# https://github.com/XEonAX/PolitePonderous/blob/master/Assets/Scripts/Spaceship.cs
func bootup_thrusters():
	thrusters = get_children()
	main_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(transform.basis.z) > 0.9)
	reverse_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(- transform.basis.z) > 0.9)
	dorsal_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(- transform.basis.y) > 0.9)
	ventral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(transform.basis.y) > 0.9)
	left_lateral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(transform.basis.x) > 0.9)
	right_lateral_thrusters = thrusters.filter(func(thruster): return thruster.transform.basis.z.dot(- transform.basis.x) > 0.9)
	
	print_debug("Main Thrusters: ", main_thrusters)
	print_debug(reverse_thrusters)
	print_debug(dorsal_thrusters)
	print_debug(ventral_thrusters)
	print_debug(left_lateral_thrusters)
	print_debug(right_lateral_thrusters)
	
	for thruster in thrusters:
		thruster.calculate_vectors()
		thruster_vector_matrix.append([thruster.torque_vector.x,
									thruster.torque_vector.y,
									thruster.torque_vector.z,
									thruster.force_vector.x,
									thruster.force_vector.y,
									thruster.force_vector.z])
	
	#NormalizeRows
	#https://github.com/mathnet/mathnet-numerics/blob/c05c32645c43cb80db45a59a6e99d09bd8a1fab0/src/Numerics/LinearAlgebra/Double/Matrix.cs#L693
	var norminv: Array[float]
	
	for row in thruster_vector_matrix:
		var sum := 0.0
		for n in row:
			sum += abs(n)
		norminv.append(sum)
	
	for i in range(norminv.size()):
		if norminv[i] == 0:
			norminv[i] == 1.0
		else:
			norminv[i] = 1.0/norminv[i]
	
	for i in range(norminv.size()):
		for y in range(thruster_vector_matrix[i].size()):
			thruster_vector_matrix[i][y] *= norminv[i]
	
	#Resume PolitePonderous
	min_control_vector.resize(thrusters.size())
	min_control_vector.fill(0)
	max_control_vector.resize(thrusters.size())
	max_control_vector.fill(1)
	initial_guess_control_vector.resize(thrusters.size())
	initial_guess_control_vector.fill(0)
	#12 = 6 Components (Tx,Ty,Tz,Fx,Fy,Fz) in 2 (+,-) directions
	#{Tx,Ty,Tz,Fx,Fy,Fz}
	var twelve_input_vectors := [
		[ 1, 0, 0, 0, 0, 0],
		[-1, 0, 0, 0, 0, 0],
		[ 0, 1, 0, 0, 0, 0],
		[ 0,-1, 0, 0, 0, 0],
		[ 0, 0, 1, 0, 0, 0],
		[ 0, 0,-1, 0, 0, 0],
		[ 0, 0, 0, 1, 0, 0],
		[ 0, 0, 0,-1, 0, 0],
		[ 0, 0, 0, 0, 1, 0],
		[ 0, 0, 0, 0,-1, 0],
		[ 0, 0, 0, 0, 0, 1],
		[ 0, 0, 0, 0, 0,-1],
	]
	
	twelve_control_vectors.resize(12)
	for i in range(twelve_control_vectors.size()):
		twelve_control_vectors[i] = []
		twelve_control_vectors[i].resize(thrusters.size())
	
	var i := 0
	for row in twelve_input_vectors:
		# Find minimum of function constrained
		twelve_control_vectors[i] = ["TODO", min_control_vector, max_control_vector, initial_guess_control_vector]
	print_debug(thruster_vector_matrix)
	print_debug(twelve_control_vectors)

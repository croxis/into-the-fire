extends Node3D

var thrusters: Array[Node]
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
var thruster_vector_matrix: Array[Array]
var thruster_control_vector: Array[float]
var thruster_control_vectors: Array[Array]
var twelve_control_vectors: Array[Array]

var min_control_vector := []
var max_control_vector := []
var initial_guess_control_vector := []

var linear_force: Vector3:
	get:
		var force := Vector3(0.0, 0.0, 0.0)
		for thruster in thrusters:
			force += thruster.force_vector
		return force
var torque_force: Vector3:
	get:
		var force := Vector3(0.0, 0.0, 0.0)
		for thruster in thrusters:
			force += thruster.torque_vector
		return force


# Called when the node enters the scene tree for the first time.
func _ready():
	#bootup_thrusters()
	calculate_thrusters()


func calculate_thrusters():
	thrusters = get_children()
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
		thruster.calculate_vectors()
	_forget_turning()


func _forget_turning() -> void:
	_turning = []
	_asked_linear = Vector3.INF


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
	for thruster in get_children():
		if SystemHealth.efficiency_of(thruster) > 0.0:
			return true
	return false


## The force (newtons) its thrusters can push the ship along [param direction]
## (a unit vector in the ship's own frame) at full power: each thruster counts
## for the part of its push along it. A ship with no reverse thrusters (the
## Hyperion) has none backwards.
func max_force_along(direction: Vector3) -> float:
	var total := 0.0
	for thruster in thrusters:
		# As damaged as it is (Thruster.health, from its SystemHealth).
		total += maxf(0.0, thruster.max_force_vector.dot(direction)) * thruster.health
	return total


## The torque (N m) its jets give about the ship's own axis [param i] (0 pitch,
## 1 yaw, 2 roll), turning [param way] (1 or -1), at full throttle: the thrusters
## request_thrust fires for that turn, as damaged as they are.
func max_torque_about(i: int, way: float) -> float:
	var total := 0.0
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
		for thruster in reverse_thrusters:
			thruster.requested_power = linear_throttle.z
	elif linear_throttle.z < 0:
		# Forward
		for thruster in main_thrusters:
			thruster.requested_power = -linear_throttle.z
	
	if linear_throttle.y > 0:
		# Backwards
		for thruster in ventral_thrusters:
			thruster.requested_power = linear_throttle.y
	elif linear_throttle.y < 0:
		# Forward
		for thruster in dorsal_thrusters:
			thruster.requested_power = -linear_throttle.y
			
	if linear_throttle.x > 0:
		# Backwards
		for thruster in left_lateral_thrusters:
			thruster.requested_power = linear_throttle.x
	elif linear_throttle.x < 0:
		# Forward
		for thruster in right_lateral_thrusters:
			thruster.requested_power = -linear_throttle.x
	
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

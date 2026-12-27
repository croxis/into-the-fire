class_name StationKeeping
extends Manoeuvre
## Stays at one point without turning, no faster than its weakest jets can stop it
## (AiPilot.keep_station).

## It closes this share of the distance per second, and takes this many seconds over a
## velocity difference.
const RATE := 0.05
const RESPONSE := 4.0

var point: Vector3


func _init(at: Vector3) -> void:
	point = at


func target() -> Vector3:
	return point


## The velocity that closes the distance without overshooting on its jets, and no turn
## but to stop turning.
func steer(ship: Ship) -> Array[Vector3]:
	var to_point := point - ship.global_position
	var a := Steering.accelerations(ship)
	var jets := minf(a.reverse, minf(a.lateral, a.vertical)) * Steering.BRAKE_MARGIN
	var distance := to_point.length()
	var speed := minf(sqrt(2.0 * jets * distance), distance * RATE)
	var wanted := to_point / maxf(distance, 0.01) * speed + ship.reference_velocity()
	var to_local := ship.global_basis.orthonormalized().transposed()
	var damping := -ship.local_angular_velocity * (Steering.turn_gains(ship).damping as Vector3)
	return [Steering.throttle_toward(to_local * (wanted - ship.linear_velocity), a, RESPONSE),
			damping.clamp(-Vector3.ONE, Vector3.ONE)]

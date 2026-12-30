class_name StationKeeping
extends Manoeuvre
## Stays at one point without turning, no faster than its weakest jets can stop it
## (AiPilot.keep_station, keep_station_beside).

## It closes this share of the distance per second, and takes this many seconds over a
## velocity difference.
const RATE := 0.05
const RESPONSE := 4.0

var _place: Vector3  # In the anchor's frame.
var _anchor: FlightAnchor


## At [param place], from [param anchor]; without one, a point of system space.
func _init(place: Vector3, anchor: FlightAnchor = null) -> void:
	_place = place
	_anchor = anchor if anchor else FlightAnchor.new()


func target() -> Vector3:
	return _anchor.refresh() * _place


## The velocity that closes the distance without overshooting on its jets, and no turn
## but to stop turning.
func steer(ship: Ship) -> Array[Vector3]:
	var to_point := target() - ship.global_position
	var a := Steering.accelerations(ship)
	var jets := minf(a.reverse, minf(a.lateral, a.vertical)) * Steering.BRAKE_MARGIN
	var distance := to_point.length()
	var speed := minf(sqrt(2.0 * jets * distance), distance * RATE)
	var wanted := to_point / maxf(distance, 0.01) * speed + _anchor.velocity(ship)
	var to_local := ship.global_basis.orthonormalized().transposed()
	var damping := -ship.local_angular_velocity * (Steering.turn_gains(ship).damping as Vector3)
	return [Steering.throttle_toward(to_local * (wanted - ship.linear_velocity), a, RESPONSE),
			damping.clamp(-Vector3.ONE, Vector3.ONE)]

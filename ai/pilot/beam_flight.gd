class_name BeamFlight
extends Manoeuvre
## Follows the tachyon beam to a beacon and stops short of it (AiPilot.follow_beam).

## The share of the zone's speed limit
## it cruises at, leaving room under the limit (which holds through the medium,
## Ship.forces.medium) for the push back toward the beam; and that push, m/s at
## no signal, scaled by (1 - strength): 20 m/s 300 m off, 110 m/s 900 m off.
## Currents (60 m/s rms) are corrected by this feedback alone, no forecast.
const SPEED_SHARE := 0.9
const GAIN := 200.0

var beacon: Vector3  # Its place in the zone.
var short: float  # How far short of it it stops, m.


func _init(to: Vector3, stop_short: float) -> void:
	beacon = to
	short = stop_short


func keeps_out_of_vortices() -> bool:
	return false


## The velocity wanted_velocity gives, then thrust and turn toward it as for a route.
func steer(ship: Ship) -> Array[Vector3]:
	var a := Steering.accelerations(ship)
	var system := System.find_for(ship)
	var limit := system.speed_limit if system and system.speed_limit > 0.0 else Steering.CRUISE_SPEED
	var to_beacon := beacon - ship.global_position
	var strength := ship.beam.strength
	var toward := ship.beam.toward
	# Back to the beam that goes there, received or not: a gate's exit points down the beam to
	# the nearest beacon, so a ship bound for another starts off its own, and off every beam
	# it would be lost (LostInHyperspace). The pilot knows the line as it knows the beacon's place.
	var middle := system.beams.nearest_point_toward(beacon, ship.global_position) if system else Vector3.INF
	if middle.is_finite():
		strength = TachyonBeams.strength_at(ship.global_position.distance_to(middle),
				ship.sensor.tachyon_sensitive if ship.sensor else 0.0)
		toward = ship.global_position.direction_to(middle)
	var wanted := wanted_velocity(to_beacon, short, limit, brake_for(a), strength, toward)
	var change := wanted + ship.reference_velocity() - ship.linear_velocity
	return Steering.toward(ship, change, to_beacon)


## The deceleration a ship with accelerations [param a] (Steering.accelerations)
## plans its braking with following a beam (owner, 2026-12-16, #22): turned
## tail-first on its main engines, FLIP_BRAKE_SHARE of them (room for the turn;
## turn_toward points the nose along the change wanted, so it flips when it brakes),
## or BRAKE_MARGIN of its reverse thrust if that is more. On reverse thrust
## alone a Starfury began braking from 1350 m/s 85 km out; on this, 49 km.
static func brake_for(a: Dictionary) -> float:
	return maxf(a.reverse * Steering.BRAKE_MARGIN, a.forward * Steering.FLIP_BRAKE_SHARE)


## The velocity a ship [param to_beacon] from a beacon wants, following the
## beam to it (steer): straight for it at SPEED_SHARE of
## [param limit], no faster than it can brake from at [param brake] to stop
## [param stop_short] before it, plus a sideways push toward the beam's middle
## ([param toward], a direction) of GAIN * (1 - [param strength]).
## Sideways only: how fast it goes along the way is the beacon's to say.
static func wanted_velocity(to_beacon: Vector3, stop_short: float, limit: float, brake: float, strength: float,
		toward: Vector3) -> Vector3:
	var distance := to_beacon.length()
	if distance < 0.01:
		return Vector3.ZERO
	var way := to_beacon / distance
	var reach := maxf(distance - stop_short, 0.0)
	var speed := minf(limit * SPEED_SHARE, minf(sqrt(2.0 * brake * reach), reach * Steering.APPROACH_RATE))
	var push := toward * GAIN * (1.0 - clampf(strength, 0.0, 1.0))
	push -= way * push.dot(way)
	return way * speed + push.limit_length(speed)

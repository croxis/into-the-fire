class_name BeamFlight
extends Manoeuvre
## Follows the tachyon beams to a place and stops short of it (AiPilot.follow_beam). The way is
## HyperspaceNav's: past each beacon between, turning there from one beam to the next.

## The share of the zone's speed limit
## it cruises at, leaving room under the limit (which holds through the medium,
## Ship.forces.medium) for the push back toward the beam; and that push, m/s at
## no signal, scaled by (1 - strength): 20 m/s 300 m off, 110 m/s 900 m off.
## Currents (60 m/s rms) are corrected by this feedback alone, no forecast.
const SPEED_SHARE := 0.9
const GAIN := 200.0
## A turn is over when no more than this is left of the way it went before, m/s, and the ship is on the new beam.
const TURNED := 60.0
## It counts as past a beacon this near at the latest, m.
const PASSED := 1000.0
## Not steering for this many ticks (a fight), it may be anywhere: it works its way out again.
const INTERRUPTED := 60

var goal: Vector3  # Its place in the zone.
var short: float  # How far short of it it stops, m.

var _way := PackedVector3Array()  # From the place it flies to now (a beacon it passes) to the goal.
var _past := Vector3.INF  # Where it goes by that beacon (HyperspaceNav.pass_point), or INF: not passing one.
var _turn := 0.0  # The angle it turns there.
var _turns_at := 0.0  # Turning onto a beam: the least it goes along it meanwhile, m/s; 0: not turning.
var _steered := 0  # The tick it last steered at.
var _near_beacon := false  # In the halo of the one it passes.


func _init(to: Vector3, stop_short: float) -> void:
	goal = to
	short = stop_short


## The place it flies to now: the next beacon on its way, or its goal.
func next() -> Vector3:
	return _way[0] if _way else goal


## Passing a beacon, where another ship's vortex may stand. Else no: it means to go near them.
func keeps_out_of_vortices() -> bool:
	return _near_beacon or _turns_at > 0.0


## The velocity wanted_velocity gives, then thrust and turn toward it as for a route.
func steer(ship: Ship) -> Array[Vector3]:
	var a := Steering.accelerations(ship)
	var brake := brake_for(a)
	var system := System.find_for(ship)
	var limit := system.speed_limit if system and system.speed_limit > 0.0 else Steering.CRUISE_SPEED
	var at := ship.global_position
	var moving := ship.linear_velocity - ship.reference_velocity()
	# Back to the beam that goes there, received or not: a gate's exit points down the beam to
	# the nearest beacon, so a ship bound for another starts off its own, and off every beam
	# it would be lost (LostInHyperspace). The pilot knows the line as it knows the beacon's place.
	if NetworkTime.tick - _steered > INTERRUPTED:
		_way.clear()
		_turns_at = 0.0
	_steered = NetworkTime.tick
	var middle := _middle(system, at)
	if system and (_way.is_empty() or (_way.size() > 1 and not middle.is_finite())):  # Or that beam is gone.
		_way = HyperspaceNav.way(system, at, goal)
		_look_ahead(system, at)
		middle = _middle(system, at)
	if _past.is_finite() and _is_at_turn(at, moving, brake):
		_turns_at = minf(HyperspaceNav.corner_speed(_turn, brake), limit * SPEED_SHARE)
		_way.remove_at(0)
		_look_ahead(system, at)
		middle = _middle(system, at)
	var strength := ship.beam.strength
	var toward := ship.beam.toward
	if middle.is_finite():
		strength = TachyonBeams.strength_at(at.distance_to(middle),
				ship.sensor.tachyon_sensitive if ship.sensor else 0.0)
		toward = at.direction_to(middle)
	var to := (_past if _past.is_finite() else next()) - at
	_near_beacon = _past.is_finite() and at.distance_to(next()) < HyperspaceCurrents.CALM_WITHIN
	if _near_beacon:
		strength = 1.0  # Off the beam, past the beacon: its halo is signal enough.
	var wanted := wanted_velocity(to, HyperspaceNav.TURN_ROOM if _past.is_finite() else short, limit, brake, strength,
			toward, HyperspaceNav.corner_speed(_turn, brake) if _past.is_finite() else 0.0)
	if _turns_at > 0.0:
		wanted = _turning(wanted, moving, to.normalized(), at.distance_to(middle) if middle.is_finite() else 0.0)
	return Steering.toward(ship, wanted - moving, to)


## Where on the beam to next() a ship at [param at] should be, or Vector3.INF with none.
func _middle(system: System, at: Vector3) -> Vector3:
	return system.beams.nearest_point_toward(next(), at) if system else Vector3.INF


## Works out how it goes past the beacon next on its way, coming from [param at]. Its goal it doesn't pass.
func _look_ahead(system: System, at: Vector3) -> void:
	_past = Vector3.INF
	_turn = 0.0
	if _way.size() > 1:
		_past = HyperspaceNav.pass_point(_way[0], HyperspaceNav.ahead_at(system, _way[0]), at, _way[1])
		_turn = at.direction_to(_past).angle_to(_past.direction_to(_way[1]))


## Whether a ship at [param at], going at [param moving], begins its turn onto the next beam now.
func _is_at_turn(at: Vector3, moving: Vector3, brake: float) -> bool:
	var to := _past - at
	var from_it := to.length()
	var room := minf(HyperspaceNav.TURN_ROOM, HyperspaceNav.turn_distance(moving.length(), _turn, brake))
	return from_it <= maxf(PASSED, room) \
			or (from_it < HyperspaceNav.TURN_ROOM and moving.dot(to) < 0.0)


## [param wanted], but no faster [param along] the new beam until the ship has lost what
## it still has of the old way and is on that beam, [param off] metres from its middle: speeding up
## sooner, its engines had too little left to get there before the halo ended (a shuttle at Sol, 2026-12-31).
func _turning(wanted: Vector3, moving: Vector3, along: Vector3, off: float) -> Vector3:
	var ahead := wanted.dot(along)
	var aside := wanted - along * ahead
	if (moving - along * moving.dot(along) - aside).length() < TURNED and off < TachyonBeams.HALF_M:
		_turns_at = 0.0
		return wanted
	return aside + along * minf(ahead, maxf(moving.dot(along), _turns_at))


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
## ([param toward], a direction) of GAIN * (1 - [param strength]). With [param end_speed] it
## need only be down to that there, not stopped.
## Sideways only: how fast it goes along the way is the beacon's to say.
static func wanted_velocity(to_beacon: Vector3, stop_short: float, limit: float, brake: float, strength: float,
		toward: Vector3, end_speed := 0.0) -> Vector3:
	var distance := to_beacon.length()
	if distance < 0.01:
		return Vector3.ZERO
	var way := to_beacon / distance
	var reach := maxf(distance - stop_short, 0.0)
	var speed := minf(limit * SPEED_SHARE, minf(sqrt(end_speed * end_speed + 2.0 * brake * reach),
			end_speed + reach * Steering.APPROACH_RATE))
	var push := toward * GAIN * (1.0 - clampf(strength, 0.0, 1.0))
	push -= way * push.dot(way)
	return way * speed + push.limit_length(speed)

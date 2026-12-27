class_name EscortFlight
extends Manoeuvre
## Keeps a place beside a ship under way (AiPilot.escort; Formation has the places).

## However hard its leader can brake, an escort plans its last stretch with this share of
## its own reverse thrust.
const BRAKE_LEAST := 0.25
## It holds its nose the way the formation goes while its jets can make the change of velocity it needs
## in this long (s); more is real catching up, for its main engines.
const JETS_SECONDS := 5.0
## Once it has turned to use them, it turns back when its jets need only this share of that.
const JETS_AGAIN := 0.4

var place: int  # Which place (Formation.offset).

var _leader: WeakRef
var _detour: HullDetour  # The pilot's.
var _on_mains := false  # Turned to push with its main engines.
var _lead_was := Vector3.INF  # Its leader's velocity when last looked at, and that tick.
var _lead_tick := 0
var _lead_pushes := Vector3.ZERO  # Its leader's acceleration, smoothed (m/s²).


func _init(of: Ship, at: int, detour: HullDetour) -> void:
	_leader = weakref(of)
	place = at
	_detour = detour


## The ship it keeps its place beside, or null once that is gone.
func leader() -> Ship:
	var l: Ship = _leader.get_ref()
	return l if l and l.is_inside_tree() and not l.is_queued_for_deletion() else null


## Where [param ship]'s place is now, system space.
func place_of(ship: Ship) -> Vector3:
	var lead := leader()
	if lead == null:
		return ship.global_position
	return lead.global_position + Formation.frame(lead) * Formation.offset_beside(ship, lead, place)


## The leader's velocity, and toward its place on top.
func steer(ship: Ship) -> Array[Vector3]:
	var a := Steering.accelerations(ship)
	var to_local := ship.global_basis.orthonormalized().transposed()
	var lead := leader()
	if lead == null or System.find_for(lead) != System.find_for(ship):
		var stopping := ship.reference_velocity() - ship.linear_velocity
		return Steering.toward(ship, stopping, Vector3.ZERO)
	var there := place_of(ship)
	var detour := _detour.corner(ship, there)
	if detour.is_finite():
		return _detour.steer(ship, detour, Steering.CRUISE_SPEED)
	var from := ship.global_position - lead.global_position
	var to := there - lead.global_position
	var by := Formation.way_past(from, to, lead.visual_radius() + ship.visual_radius() + Formation.PASS)
	var distance := from.distance_to(by) + by.distance_to(to)
	var reverse: float = a.reverse if a.reverse >= a.forward * HelmCapability.FLIP_SHARE \
			else a.forward * Steering.FLIP_BRAKE_SHARE
	# Its leader may brake at any moment (a charge that waits for it): an escort closing at
	# 200 m/s that didn't allow for it, close in, overshot its place, 54 m from the shuttle.
	var its := Steering.accelerations(lead)
	var its_brake := maxf(its.reverse, its.forward * Steering.FLIP_BRAKE_SHARE)
	var spare := maxf(reverse * Steering.BRAKE_MARGIN - its_brake, reverse * BRAKE_LEAST)
	var on_jets := Steering.stops_any_way(a)
	var brake := reverse * Steering.BRAKE_MARGIN
	var closing := minf(Steering.closing_speed(distance, brake), Steering.careful_speed(distance, brake, spare))
	if on_jets:
		closing = minf(closing, _speed_on_jets(distance, brake,
				minf(spare, minf(a.lateral, a.vertical) * Steering.BRAKE_MARGIN)))
	var wanted := lead.motion_velocity() + Formation.spin(lead).cross(to) + (by - from).normalized() * closing
	wanted += Formation.apart(ship, lead, wanted, true)
	var change := wanted - ship.linear_velocity
	_watch(lead)
	if on_jets:
		var facing := Formation.frame(lead)
		var needed := change / JETS_SECONDS + _lead_pushes
		if distance > Steering.DOCK_CAREFUL and closing < Steering.CRUISE_SPEED and change.dot(by - from) <= 0.0:
			needed -= (by - from).normalized() * brake  # Braking from far out: turned about once, for all of it.
		_on_mains = _jets_share(facing.inverse() * needed, a) > (JETS_AGAIN if _on_mains else 1.0)
		var nose := needed if _on_mains else -facing.z
		return [Steering.throttle_toward(to_local * change, a, Steering.RESPONSE if _on_mains else Steering.HOLD_RESPONSE),
				Steering.turn_toward(ship, to_local, Vector3.ZERO, nose)]
	# Without side jets or reverse thrust it turns for every change, but not for small ones in its place.
	var settled := distance < Steering.SETTLE_DISTANCE and change.length() < Steering.SETTLE_SPEED * 4.0
	var aim := -Formation.frame(lead).z if settled else change
	return [Steering.throttle_toward(to_local * change, a, Steering.HOLD_RESPONSE if settled else Steering.RESPONSE),
			Steering.turn_toward(ship, to_local, aim, aim)]


## The speed to close at from [param distance]: braking no harder than [param jets] can over the last
## Steering.DOCK_CAREFUL metres, before that at [param brake]. Steering.closing_speed eases in at up to
## twice what it plans with, which its side jets can't.
static func _speed_on_jets(distance: float, brake: float, jets: float) -> float:
	var ease := jets / (2.0 * Steering.APPROACH_RATE * Steering.APPROACH_RATE)
	var last := sqrt(2.0 * jets) * (sqrt(minf(distance, Steering.DOCK_CAREFUL) + ease) - sqrt(ease))
	return sqrt(last * last + 2.0 * brake * maxf(distance - Steering.DOCK_CAREFUL, 0.0))


## How much of what a ship with accelerations [param a] can do without turning its nose
## [param needed] takes (m/s², the ship's frame): over 1, more than it has.
static func _jets_share(needed: Vector3, a: Dictionary) -> float:
	return maxf(maxf(absf(needed.x) / a.lateral, absf(needed.y) / a.vertical),
			-needed.z / a.forward if needed.z < 0.0 else needed.z / a.reverse)


## Keeps how hard its leader accelerates.
func _watch(lead: Ship) -> void:
	var tick := NetworkTime.tick
	var velocity := lead.motion_velocity()  # Not linear_velocity: zero while it rides a vortex.
	if _lead_was.is_finite() and tick > _lead_tick:
		var passed := (tick - _lead_tick) * NetworkTime.ticktime
		var pushes := (velocity - _lead_was) / passed
		_lead_pushes = _lead_pushes.lerp(pushes, minf(1.0, passed / 0.5))
	_lead_was = velocity
	_lead_tick = tick

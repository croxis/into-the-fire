class_name EscortFlight
extends Manoeuvre
## Keeps a place beside a ship under way (AiPilot.escort; Formation has the places).

## However hard its leader can brake, an escort plans its last stretch with this share of
## its own reverse thrust.
const BRAKE_LEAST := 0.25

var place: int  # Which place (Formation.offset).

var _leader: WeakRef
var _detour: HullDetour  # The pilot's.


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
	var wanted := lead.motion_velocity() + Formation.spin(lead).cross(to) \
			+ (by - from).normalized() * minf(
					Steering.closing_speed(distance, reverse * Steering.BRAKE_MARGIN),
					Steering.careful_speed(distance, reverse * Steering.BRAKE_MARGIN, spare))
	wanted += Formation.apart(ship, lead, wanted, true)
	var change := wanted - ship.linear_velocity
	# In place: nose the way the leader goes, corrections on its jets.
	var settled := distance < Steering.SETTLE_DISTANCE and change.length() < Steering.SETTLE_SPEED * 4.0
	var aim := -Formation.frame(lead).z if settled else change
	return [Steering.throttle_toward(to_local * change, a, Steering.HOLD_RESPONSE if settled else Steering.RESPONSE),
			Steering.turn_toward(ship, to_local, aim, aim)]

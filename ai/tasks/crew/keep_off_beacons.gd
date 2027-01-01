@tool
extends CharacterAction
## The helm of a capital ship in hyperspace with no other orders (owner,
## 2026-12-22: the Raider carrier's pilot "knows how to maintain distance in
## hyperspace"): keeps station where the ship is (AiPilot.keep_station), but
## never nearer a nav beacon than CLEARANCE beyond the distance its gate opens
## at (BeaconRoute.arrival_range), and moves out if it is. A ship that launches
## inside that distance never crosses it inward, so its own exit stayed shut.
##
## Its commander may say where (a HOLD_STATION order, CommanderProwl). It goes there beside the
## beams, from beacon to beacon (owner, 2026-12-31), far enough out to read them at TRAVEL_SIGNAL.
##
## Nothing else is saved: after a restart it stays where the save put the ship.
## Fails for any other ship, so the rest of the pilot's tree runs.

## 18 km from a beacon whose gate opens at 10 km: clear of the gate's vortex, which
## reaches 13 km from the beacon, in the beacon's halo (no current), and still in the
## picture of its fighters' route home.
const CLEARANCE := 8000.0
## How much nearer than that it may be before it moves its station: the
## currents push it about while it corrects.
const SLACK := 500.0
## The beam's signal it travels at, 0 to 1 (owner, 2026-12-31): lower is further out. On the Raider
## carrier's sensor that is 3.3 km, where it waits too: ships on the beam see it from 3 km, and its own
## sensor loses the beam at 3.7. (25%, tried first, is 1.9 km.)
const TRAVEL_SIGNAL := 0.1

var _seated := false  # It has flown since this pilot sat down: a seat gets a new tree.


func _generate_name() -> String:
	return "KeepOffBeacons"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var ship := get_ship()
	var system := System.find_for(ship) if ship else null
	if system == null or ship.galaxy == null or system != ship.galaxy.zones.hyperspace() \
			or not ship.is_capital or ship.is_station:
		return FAILURE
	var pilot := character.ai_pilot
	var at := pilot.station()
	if not _seated or not at.is_finite():  # Not a place kept from an earlier time at the helm.
		at = ship.global_position
	var ordered := CommanderProwl.station_for(ship.galaxy, character)
	if ordered.is_finite():
		at = ordered
	var clear := clear_of_beacons(at, system)
	if clear != pilot.station():
		if ordered.is_finite():
			pilot.keep_station_by_beams(clear, TachyonBeams.off_at(TRAVEL_SIGNAL,
					ship.sensor.tachyon_sensitive if ship.sensor else 1.0), _range(system) + CLEARANCE)
		else:
			pilot.keep_station(clear)
	_seated = true
	return RUNNING


## [param at], or if a beacon of [param system] is too near it, the point
## straight out from that beacon that is far enough. A point already far
## enough, within SLACK, stays as it is.
static func clear_of_beacons(at: Vector3, system: System) -> Vector3:
	for route: BeaconRoute in system.get_tree().get_nodes_in_group(BeaconRoute.GROUP):
		if route.object == null or not route.object.is_inside_tree() or route.object.get_viewport() != system:
			continue
		var beacon := route.object.global_position
		var out := at - beacon
		var far := route.arrival_range + CLEARANCE
		if out.length() < far - SLACK:
			at = beacon + (out.normalized() if out.length() > 1.0 else Vector3.UP) * far
	return at


## The furthest from a beacon of [param system] that its gate opens at.
static func _range(system: System) -> float:
	var out := 0.0
	for route: BeaconRoute in system.get_tree().get_nodes_in_group(BeaconRoute.GROUP):
		if route.object and route.object.is_inside_tree() and route.object.get_viewport() == system:
			out = maxf(out, route.arrival_range)
	return out

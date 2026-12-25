@tool
extends BTCondition
## Pilot, a CARGO_RUN: whether the shuttle can go on to its next station. When it
## can't (CargoRun.trouble, or no room or bay for it there in
## CargoRun.PATIENCE_TICKS), it turns back. FAILURE whenever where it goes
## changed, so the dock tasks after it start afresh for the new station.

var _bound_for := 0  # The ship_id it was going to at the last tick; 0: none yet.
var _near_since := -1  # The tick it came near that station; -1: not near.


func _generate_name() -> String:
	return "CargoRunOnCourse"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	var ship := character.current_ship if character else null
	if run == null or ship == null or ship.is_queued_for_deletion():
		return FAILURE  # Docked: its pilot is aboard the station already, a new character.
	var why := CargoRun.trouble(ship, run, galaxy)
	var station := CargoRun.destination(galaxy, run)
	if CargoAlarm.is_running(run):
		_near_since = -1  # Beside its shelter it waits for the threat, not for room.
	elif why == "" and station and _waited_too_long(ship, station) \
			and run.params.step != CargoRun.Step.HOME:
		why = "no room for it at " + station.name
	if why:
		CargoRun.turn_back(galaxy, run, why)
		station = CargoRun.destination(galaxy, run)
	if run.params.step == CargoRun.Step.HOME:
		station = CargoRun.destination(galaxy, run) \
				if CargoRun.find_way_home(galaxy, run, System.find_for(ship)) else null
	if station == null:
		CargoRun.strand(galaxy, run)
		return FAILURE
	if station.ship_id == _bound_for:
		return SUCCESS
	var first := _bound_for == 0
	_bound_for = station.ship_id
	_near_since = -1
	return SUCCESS if first else FAILURE


func _waited_too_long(ship: Ship, station: Ship) -> bool:
	if station.ship_id != _bound_for or not CargoRun.is_near(ship, station):
		_near_since = -1
		return false
	var now := NetworkTime.tick
	if _near_since < 0 or now < _near_since:
		_near_since = now
	return now - _near_since >= CargoRun.PATIENCE_TICKS

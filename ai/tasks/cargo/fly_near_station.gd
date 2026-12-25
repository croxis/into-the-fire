@tool
extends BTAction
## Pilot, a CARGO_RUN: flies to its next station until it is near
## and there is room for it (CargoRun.may_ask), then FAILURE, so it asks to dock.
## Only then: a bay is held for a ship cleared from far off too, and a trade
## station has just one. No room: it holds beside the way in.


func _generate_name() -> String:
	return "FlyNearStation"


func _enter() -> void:
	_go()


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var station := _station(character)
	if station == null or character.current_ship == null or CargoRun.may_ask(character.current_ship, station):
		return FAILURE
	if not character.ai_pilot.has_orders():
		_go()
	var run := CargoRun.held_by(character, Galaxy.find_for(character))
	character.ai_pilot.hurries = run != null and CargoAlarm.is_running(run)
	return RUNNING


func _go() -> void:
	var character := CommanderPatrol.character_of(agent)
	var station := _station(character)
	var ship := character.current_ship if character else null
	if station and ship and not CargoRun.may_ask(ship, station) \
			and character.ai_pilot.hold_off(station, ship.global_position):
		Log.log([character.name, " flying to ", station.name], Log.MessageType.INFO)


func _station(character: Character) -> Ship:
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	return CargoRun.destination(galaxy, run) if run else null

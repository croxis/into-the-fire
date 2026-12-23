@tool
extends BTAction
## Pilot, a CARGO_RUN: flies straight out of the bay it was launched from
## (AiPilot.leave_bay) before it turns for its next station: a cargo shuttle that
## turned inside a trade station's hangar wedged itself there (2026-12-23).
## RUNNING until it is clear (CargoRun.bay_around), then FAILURE.

var _leaving := false


func _generate_name() -> String:
	return "LeaveBay"


func _enter() -> void:
	_leaving = false


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	if run == null or character.current_ship == null:
		return FAILURE
	var around := CargoRun.bay_around(character.current_ship, CargoRun.destination(galaxy, run))
	if around.is_empty():
		return FAILURE
	if not _leaving:
		_leaving = character.ai_pilot.leave_bay(around.station, around.bay)
	return RUNNING if _leaving else FAILURE

@tool
extends CharacterAction
## Pilot, a CARGO_RUN: looks for threats twice a second (CargoAlarm.look), and notes when
## the shuttle has been hit since the last look. Always SUCCESS: what it finds is in the
## order, and the tasks after it go by that.

const LOOK_TICKS := 30

var _hull := -1.0  # At the last look; -1: none yet.


func _generate_name() -> String:
	return "WatchForThreats"


func _tick(_delta: float) -> Status:
	if not look_due(LOOK_TICKS):
		return SUCCESS
	var character := get_character()
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	var ship := get_ship()
	if run == null or ship == null or ship.is_queued_for_deletion():
		return SUCCESS
	CargoAlarm.look(character, galaxy, run, ship.health < _hull)
	_hull = ship.health
	return SUCCESS

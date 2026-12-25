@tool
extends BTAction
## Pilot, a CARGO_RUN: looks for threats twice a second (CargoAlarm.look), and notes when
## the shuttle has been hit since the last look. Always SUCCESS: what it finds is in the
## order, and the tasks after it go by that.

const LOOK_TICKS := 30

var _looked_at := -1
var _hull := -1.0  # At the last look; -1: none yet.


func _generate_name() -> String:
	return "WatchForThreats"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if _looked_at >= 0 and now >= _looked_at and now - _looked_at < LOOK_TICKS:
		return SUCCESS
	_looked_at = now
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	var ship := character.current_ship if character else null
	if run == null or ship == null or ship.is_queued_for_deletion():
		return SUCCESS
	CargoAlarm.look(character, galaxy, run, ship.health < _hull)
	_hull = ship.health
	return SUCCESS

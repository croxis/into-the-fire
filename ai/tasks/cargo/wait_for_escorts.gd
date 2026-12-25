@tool
extends BTAction
## Pilot, a CARGO_RUN with an escort: clear of its home station, stops until the
## escorts are with it (EscortDuty.charge_waits), for EscortDuty.CHARGE_WAIT_TICKS at
## most, once each time it launches. RUNNING while it waits, else FAILURE, so it
## flies on. Looked at twice a second: it goes through the system's stations.

const LOOK_TICKS := 30

var _looked_at := -1
var _since := -1  # The tick it stopped at; -1: not yet.
var _done := false


func _generate_name() -> String:
	return "WaitForEscorts"


func _tick(_delta: float) -> Status:
	if _done:
		return FAILURE
	var now := NetworkTime.tick
	if _looked_at < 0 or now < _looked_at or now - _looked_at >= LOOK_TICKS:
		_looked_at = now
		_look(now)
	return RUNNING if _since >= 0 and not _done else FAILURE


func _look(now: int) -> void:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	var ship := character.current_ship if character else null
	var bound_for := CargoRun.next_station(galaxy, run) if run else null
	var outward := bound_for != null and bound_for.ship_id != int(run.params.anchor_ship_id)  # Not coming home.
	var waits := outward and ship != null and not CargoAlarm.is_running(run) and EscortDuty.charge_waits(galaxy, ship)
	if _since < 0:
		if waits:
			_since = now
			character.ai_pilot.halt()
			Log.log([character.name, " waits for its escorts"], Log.MessageType.INFO)
	elif not waits or now - _since >= EscortDuty.CHARGE_WAIT_TICKS:
		_done = true
		Log.log([character.name, " goes on, ", "its escorts are late" if waits else "with its escorts"],
				Log.MessageType.INFO)

@tool
extends BTAction
## Pilot, an ESCORT: while the charge is docked, or near a station (EscortDuty.waits_at),
## holds off that station's bay, out of the way of ships going in. RUNNING while it
## waits; FAILURE once the charge is out again, so the tree goes on to its place.

## Ticks between looks (half a second): looking goes through the system's stations.
const LOOK_TICKS := 30

var _looked_at := -1
var _at_id := 0  # The station it waits at; 0 for none.
var _holding_for := 0  # The station the AI pilot was sent to hold off.


func _generate_name() -> String:
	return "WaitForCharge"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if _looked_at < 0 or now < _looked_at or now - _looked_at >= LOOK_TICKS:
		_looked_at = now
		var galaxy := Galaxy.find_for(character) if character else null
		var order := EscortDuty.held_by(character, galaxy)
		var station := EscortDuty.waits_at(galaxy, order) if order else null
		_at_id = station.ship_id if station else 0
		if station and (_holding_for != _at_id or not character.ai_pilot.has_orders() or character.ai_pilot.escorting()):
			if not character.ai_pilot.hold_off(station, ship.global_position, EscortDuty.hold_spot(order, character.pilot_id)):
				character.ai_pilot.halt()  # No bay for small craft: wait where it is.
			Log.log([character.name, " waits for its charge at ", station.name], Log.MessageType.INFO)
		if station:
			character.ai_pilot.keep_clear_of(EscortDuty.charge_of(galaxy, order))  # Going in or out.
		_holding_for = _at_id
	return RUNNING if _at_id else FAILURE
